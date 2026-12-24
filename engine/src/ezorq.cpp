// EZOrchestra — implementation.
//  · scanLibrary: walks an Alpine-Project-style tree and generates one
//    JSON program per (instrument, articulation). Note names in filenames
//    (C4, Bb0, G5) are used directly; files without note names (freesound
//    strings) get their pitch from autocorrelation. Dynamics (_f/_ff/…)
//    become velocity layers; repeated roots become round-robins.
//  · Processor: juce::Synthesiser with custom sampler voices (velocity
//    layers + RR + resampled nearest-sample mapping).
#include "ezorq.h"

#include <juce_audio_formats/juce_audio_formats.h>
#include <juce_dsp/juce_dsp.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <filesystem>

#include <map>
#include <memory>

namespace ezorq {
namespace {

static juce::String u8(const char* s) { return juce::String::fromUTF8(s); }

juce::AudioFormatManager& sharedFormats()
{
    static juce::AudioFormatManager m;
    static bool registered = false;
    if (! registered)
    {
        registered = true;
        m.registerBasicFormats();
        m.registerFormat(new juce::OggVorbisAudioFormat(), true);
#ifdef JUCE_USE_MP3AUDIOFORMAT
        m.registerFormat(new juce::MP3AudioFormat(), true);
#endif
    }
    return m;
}

// In-place radix-2 FFT (real signal in re/zeroed im). Used by the pitch
// detector below: the brute-force 1 Hz Goertzel scan cost ~100 ms per
// sample (18 s to load the 145-sample flute program); a 16384-point FFT
// gives the same harmonic-sum fit over a wider band in ~1 ms.
void fftRadix2(std::vector<double>& re, std::vector<double>& im)
{
    const int n = (int) re.size();
    for (int i = 1, j = 0; i < n; ++i)
    {
        int bit = n >> 1;
        for (; j & bit; bit >>= 1)
            j ^= bit;
        j ^= bit;
        if (i < j)
        {
            std::swap(re[(size_t) i], re[(size_t) j]);
            std::swap(im[(size_t) i], im[(size_t) j]);
        }
    }
    for (int len = 2; len <= n; len <<= 1)
    {
        const double ang =
            -2.0 * juce::MathConstants<double>::pi / (double) len;
        const double wr = std::cos(ang), wi = std::sin(ang);
        const int half = len >> 1;
        for (int i = 0; i < n; i += len)
        {
            double cr = 1.0, ci = 0.0;
            for (int k = 0; k < half; ++k)
            {
                const int a = i + k, b = a + half;
                const double xr =
                    re[(size_t) b] * cr - im[(size_t) b] * ci;
                const double xi =
                    re[(size_t) b] * ci + im[(size_t) b] * cr;
                re[(size_t) b] = re[(size_t) a] - xr;
                im[(size_t) b] = im[(size_t) a] - xi;
                re[(size_t) a] += xr;
                im[(size_t) a] += xi;
                const double ncr = cr * wr - ci * wi;
                ci = cr * wi + ci * wr;
                cr = ncr;
            }
        }
    }
}

} // namespace

// ---- pitch detection v4: FFT peak scan + harmonic-sum fit ----------------
// Loudest window (attack-skipped for plucks), Hann-windowed 16384-point
// FFT, candidate fundamentals from every strong peak / k, scored by
// summed harmonic power. Immune to formant capture and HPS octave locks.
// At ezorq:: scope (declared in ezorq.h): root correction and the
// chromatic audits share this one function, so tests measure with the
// exact accuracy the sampler tunes with.
double detectPitchHzEx(const float* data, int numSamples, double sampleRate,
                       double labelHz, double* covMeasuredOut,
                       double* covLabelOut, bool adaptiveMix)
{
    constexpr int N = 8192;
    if (data == nullptr || numSamples < N / 2 || sampleRate < 8000.0)
        return 0.0;

    // Loudest N/2-sample window (skips silence and recording heads).
    const int win = N / 2;
    int loudWin = 0;
    double loudRms = 0.0;
    for (int wstart = 0; wstart + win <= numSamples; wstart += win)
    {
        double r = 0.0;
        for (int i = wstart; i < wstart + win; ++i)
            r += (double) data[i] * data[i];
        if (r > loudRms)
        {
            loudRms = r;
            loudWin = wstart;
        }
    }
    if (loudRms / win < 4e-6)
        return 0.0; // near-silence

    // Does the sound still ring 0.15 s after its loudest moment? Sustains
    // and long plucked rings do; short field-recorded plucks (the Alpine
    // "ldk1609" violin takes) decay into room noise there, and skipping
    // into that noise measures the ambient rumble instead of the note.
    const int skip = (int) (0.15 * sampleRate);
    double laterRms = 0.0;
    if (loudWin + skip + win <= numSamples)
        for (int i = 0; i < win; ++i)
        {
            const double v = data[loudWin + skip + i];
            laterRms += v * v;
        }
    const bool sustains = laterRms >= loudRms * 0.25;

    // For a sustaining note (and for the early window of a short note)
    // start at the loudest block. Short non-sustaining plucks are also
    // analysed 0.15 s later below: if the attack window is dominated by
    // a transient/phantom, the later window's candidate has the stronger
    // autocorrelation at its own fundamental and wins.
    int anaStart = loudWin;
    int anaLen = juce::jmin(1 << 14, numSamples - anaStart);
    if (anaLen < (1 << 13))
    {
        anaStart = juce::jmax(0, numSamples - (1 << 14));
        anaLen = juce::jmin(1 << 14, numSamples - anaStart);
    }
    if (anaLen < 4096)
        return 0.0;

    // Full instrument register: piccolo A#7 = 3729 Hz (folded before
    // because both the scan and the candidate list stopped at 1.6-2.1 kHz).
    constexpr int kFFT = 16384;
    constexpr int kFlo = 28;
    const double kFhi = juce::jmin(0.45 * sampleRate, 4400.0);
    if (kFhi <= (double) kFlo + 10.0)
        return 0.0;

    const double binHz = sampleRate / (double) kFFT;

    // One analysis pass over a time window. Returns the refined Hz and,
    // when asked, the autocorrelation and coverage score of the winner
    // plus the coverage of the nominal label.
    auto runAt = [&](int aStart, int aLen, double* acfOut,
                     double* covMeasOut, double* covLabelResult,
                     double* qualityOut) {
        int kFFTActual = 1;
        while (kFFTActual < (1 << 14))
            kFFTActual <<= 1;
        std::vector<double> re((size_t) kFFTActual, 0.0),
            im((size_t) kFFTActual, 0.0);
        {
            const double denom = aLen > 1 ? (double) (aLen - 1) : 1.0;
            for (int i = 0; i < aLen; ++i)
            {
                const double w =
                    0.5
                    - 0.5
                          * std::cos(2.0 * juce::MathConstants<double>::pi
                                     * (double) i / denom);
                re[(size_t) i] = (double) data[aStart + i] * w;
            }
        }
        fftRadix2(re, im);

        const int binLo =
            juce::jmax(1, (int) std::ceil((double) kFlo / binHz));
        const int binHi =
            juce::jmin((kFFTActual / 2) - 1,
                       (int) std::floor(kFhi / binHz));
        const int nBins = binHi - binLo + 1;
        if (nBins < 8)
            return 0.0;
        std::vector<float> pw((size_t) nBins);
        for (int i = 0; i < nBins; ++i)
        {
            const int k = binLo + i;
            pw[(size_t) i] = (float) (re[(size_t) k] * re[(size_t) k]
                                      + im[(size_t) k] * im[(size_t) k]);
        }

        // Noise-floor subtraction is what makes the harmonic sum unbiased:
        // a SUB-harmonic candidate (f0/2) otherwise wins on weak-fundamental
        // sources by collecting NOISE in its odd slots — with the floor at
        // ~0, score(f0) is exactly double score(f0/2) and can never lose.
        {
            std::vector<float> sorted(pw);
            const size_t mid = sorted.size() / 2;
            std::nth_element(sorted.begin(), sorted.begin() + (long) mid,
                             sorted.end());
            const float floorV = sorted[mid] * 1.5f;
            for (int i = 0; i < nBins; ++i)
                pw[(size_t) i] = juce::jmax(0.f, pw[(size_t) i] - floorV);
        }

        float pmax = 0.f;
        for (int i = 0; i < nBins; ++i)
            pmax = juce::jmax(pmax, pw[(size_t) i]);
        if (pmax <= 0.f)
            return 0.0;

        // Peak picking: local maxima with parabolic (log-power)
        // interpolation for sub-bin frequency accuracy.
        std::vector<std::pair<double, double>> peaks;
        for (int i = 1; i + 1 < nBins; ++i)
        {
            const float p0 = pw[(size_t) (i - 1)];
            const float p1 = pw[(size_t) i];
            const float p2 = pw[(size_t) (i + 1)];
            if (p1 > p0 && p1 >= p2 && p1 > pmax * 0.02f)
            {
                const double y0 = std::log((double) p0 + 1e-20);
                const double y1 = std::log((double) p1 + 1e-20);
                const double y2 = std::log((double) p2 + 1e-20);
                const double den = y0 - 2.0 * y1 + y2;
                double delta =
                    std::abs(den) > 1e-12 ? 0.5 * (y0 - y2) / den : 0.0;
                delta = juce::jlimit(-0.5, 0.5, delta);
                const double f = ((double) (binLo + i) + delta) * binHz;
                peaks.push_back({ f, (double) p1 });
            }
        }
        std::sort(peaks.begin(), peaks.end(),
                  [](const auto& a, const auto& b) {
                      return a.second > b.second;
                  });
        if (peaks.size() > 16)
            peaks.resize(16);

        auto acfAt = [&](double f0) {
            const double tau = sampleRate / f0;
            if (! (tau > 1.0) || tau >= (double) aLen - 1.0)
                return 0.0;
            const int itau = (int) std::floor(tau);
            const double fr = tau - itau;
            double num = 0.0, e1 = 0.0, e2 = 0.0;
            for (int i = 0; i + itau + 1 < aLen; ++i)
            {
                const double a = data[aStart + i];
                const double b =
                    data[aStart + i + itau] * (1.0 - fr)
                    + data[aStart + i + itau + 1] * fr;
                num += a * b;
                e1 += a * a;
                e2 += b * b;
            }
            return (e1 > 1e-20 && e2 > 1e-20)
                       ? num / std::sqrt(e1 * e2)
                       : 0.0;
        };

        auto scoreAt = [&](double f0) {
            double covered = 0.0, unexplained = 0.0;
            bool lowSupport = false;
            for (const auto& pk : peaks)
            {
                if (pk.first < 0.5 * f0)
                    continue; // sub-harmonic residual/room tone
                double h = std::round(pk.first / f0);
                if (h < 1.0)
                    h = 1.0;
                const double tolH = juce::jmax(3.0, 0.03 * h * f0);
                double w = std::pow(h, -0.2);
                const double contrib =
                    adaptiveMix ? pk.second * pk.second : pk.second;
                if (std::abs(pk.first - h * f0) <= tolH)
                {
                    covered += contrib * w;
                    if (h <= 2.0)
                        lowSupport = true;
                }
                else
                    unexplained += contrib;
            }
            double sc = covered - 0.5 * unexplained;
            if (! lowSupport)
                sc *= 0.7;
            return sc;
        };

        // Candidates: each strong peak divided by k = a possible
        // fundamental. k up to 24 reaches bass fundamentals whose direct
        // peak is weak while high harmonics dominate the spectrum.
        std::vector<double> cand;
        for (const auto& pk : peaks)
            for (int k = 1; k <= 24; ++k)
            {
                const double f0 = pk.first / (double) k;
                if (f0 < (double) kFlo || f0 > kFhi)
                    continue;
                bool dup = false;
                for (const double c : cand)
                    if (std::abs(c - f0) < 4.0)
                    {
                        dup = true;
                        break;
                    }
                if (! dup)
                    cand.push_back(f0);
            }
        if (cand.empty())
            return 0.0;

        // Spectral fit alone loves sub-harmonic ghosts that collect weak
        // high partials. Multiplying by the normalised autocorrelation at
        // the candidate's own period rewards a real periodic fundamental
        // while leaving a phantom (constructed from unrelated peaks) low.
        // The ACF is clamped to [0, 1], so evaluate all cheap spectral
        // scores first and only run expensive ACF while a candidate can
        // still beat the current winner.
        std::vector<std::pair<double, double>> ranked;
        ranked.reserve(cand.size());
        for (const double c : cand)
            ranked.push_back({ c, scoreAt(c) });
        std::sort(ranked.begin(), ranked.end(),
                  [](const auto& a, const auto& b) {
                      if (a.second != b.second)
                          return a.second > b.second;
                      return a.first < b.first;
                  });

        double bestF = ranked.front().first;
        double bestS = ranked.front().second
                       * juce::jlimit(0.0, 1.0, acfAt(bestF));
        for (size_t i = 1; i < ranked.size(); ++i)
        {
            const double spectral = ranked[i].second;
            const double upper = juce::jmax(0.0, spectral);
            if (bestS >= upper)
                break;
            const double s =
                spectral * juce::jlimit(0.0, 1.0, acfAt(ranked[i].first));
            if (s > bestS)
            {
                bestS = s;
                bestF = ranked[i].first;
            }
        }

        if (qualityOut != nullptr)
        {
            double sumPow = 0.0;
            for (const auto& pk : peaks)
                sumPow += pk.second * pk.second;
            *qualityOut = sumPow > 0.0 ? bestS / sumPow : 0.0;
        }

        // Parabolic refinement on the score curve (one FFT bin either side).
        // The coverage score is piecewise-constant between harmonic-window
        // edges, so a wild 1/denom excursion must be clamped to half a bin.
        const double step = binHz;
        const double s0 = scoreAt(bestF - step), s1v = scoreAt(bestF),
                     s2v = scoreAt(bestF + step);
        const double denom = s0 - 2.0 * s1v + s2v;
        if (std::abs(denom) > 1e-12)
            bestF += step
                     * juce::jlimit(-0.5, 0.5,
                                    0.5 * (s0 - s2v) / denom);

        const double hz =
            juce::jlimit((double) kFlo, kFhi, bestF);
        if (acfOut != nullptr)
            *acfOut = acfAt(hz);
        if (covMeasOut != nullptr)
            *covMeasOut = scoreAt(hz);
        if (covLabelResult != nullptr)
            *covLabelResult = labelHz > 0.0 ? scoreAt(labelHz) : 0.0;
        return hz;
    };

    double acfEarly = 0.0, covMeasEarly = 0.0, covLabelEarly = 0.0,
           qualEarly = 0.0;
    double bestHz = runAt(anaStart, anaLen, &acfEarly, &covMeasEarly,
                          &covLabelEarly, &qualEarly);
    double covMeas = covMeasEarly, covLabel = covLabelEarly;

    // Short non-sustaining notes: also try the later 16384-sample window
    // 0.15 s after the loudest block. Choose it when its winner has a
    // stronger normalised autocorrelation (periodicity) than the early
    // winner. This fixes transient-dominated plucks without moving
    // well-behaved plucks to a noisy tail.
    if (adaptiveMix || ! sustains)
    {
        const int lateStart = loudWin + skip;
        const int lateLen = juce::jmin(1 << 14, numSamples - lateStart);
        if (lateStart + lateLen <= numSamples && lateLen >= 4096
            && laterRms > loudRms * 0.03)
        {
            double acfLate = 0.0, covMeasLate = 0.0, covLabelLate = 0.0,
                   qualLate = 0.0;
            const double lateHz = runAt(
                lateStart, lateLen, &acfLate, &covMeasLate, &covLabelLate,
                &qualLate);
            if (adaptiveMix ? (qualLate > qualEarly)
                            : (acfLate > acfEarly))
            {
                bestHz = lateHz;
                covMeas = covMeasLate;
                covLabel = covLabelLate;
            }
        }
    }

    if (covMeasuredOut != nullptr)
        *covMeasuredOut = covMeas;
    if (covLabelOut != nullptr)
        *covLabelOut = covLabel;
    return bestHz;
}

double detectPitchHz(const float* data, int numSamples, double sampleRate)
{
    return detectPitchHzEx(data, numSamples, sampleRate, 0.0, nullptr,
                           nullptr);
}

namespace {

int noteFromHz(double hz)
{
    return (int) std::lround(69.0 + 12.0 * std::log2(hz / 440.0));
}

int pcFromName(char letter)
{
    switch (letter)
    {
        case 'C': return 0;
        case 'D': return 2;
        case 'E': return 4;
        case 'F': return 5;
        case 'G': return 7;
        case 'A': return 9;
        case 'B': return 11;
        default: return -1;
    }
}

// Parses "C4", "Bb0", "F#3" → MIDI note, or -1.
int noteFromToken(const juce::String& tok)
{
    static const std::map<juce::String, int> pc = {
        {"c", 0},  {"c#", 1},  {"db", 1}, {"d", 2},  {"d#", 3}, {"eb", 4},
        {"e", 4},  {"f", 5},   {"f#", 6}, {"gb", 7}, {"g", 7},  {"g#", 8},
        {"ab", 8}, {"a", 9},   {"a#", 10},{"bb", 10},{"b", 11}};
    const juce::String t = tok.trim().toLowerCase();
    if (t.length() < 2 || t.length() > 4)
        return -1;
    int digitPos = -1;
    for (int i = 1; i < t.length(); ++i)
        if (juce::CharacterFunctions::isDigit(t[i]))
        {
            digitPos = i;
            break;
        }
    if (digitPos <= 0)
        return -1;
    const juce::String letters = t.substring(0, digitPos);
    const int octave = t.substring(digitPos).getIntValue();
    const auto it = pc.find(letters);
    if (it == pc.end() || octave < -1 || octave > 9)
        return -1;
    return (octave + 1) * 12 + it->second;
}

// Standard orchestral low notes (MIDI) — used to anchor numbered sample
// sets: a chromatic run starting at the instrument's lowest note. The high
// bound keeps an octave-locked detector from dragging a whole pack out of
// the instrument's physical register.
int instrumentRangeLow(const juce::String& instrumentLower)
{
    struct P { const char* key; int low; };
    static const P table[] = {
        { "piccolo", 72 }, { "flute", 60 }, { "oboe", 58 },
        { "bass clarinet", 46 }, { "clarinet", 50 }, { "bassoon", 34 },
        { "e horn", 52 }, { "english horn", 52 }, { "horn", 34 },
        { "bass trombone", 34 }, { "trombone", 40 }, { "tuba", 28 },
        { "trumpet", 52 }, { "sax", 44 }, { "violin", 55 },
        { "viola", 48 }, { "cello", 36 }, { "basses", 28 },
        { "bass", 28 },
    };
    for (const auto& p : table)
        if (instrumentLower.contains(p.key))
            return p.low;
    return -1;
}

int instrumentRangeHigh(const juce::String& instrumentLower)
{
    struct P { const char* key; int high; };
    static const P table[] = {
        { "piccolo", 108 }, { "flute", 98 }, { "oboe", 93 },
        { "bass clarinet", 88 }, { "clarinet", 94 }, { "bassoon", 75 },
        { "e horn", 81 }, { "english horn", 81 }, { "horn", 81 },
        { "bass trombone", 72 }, { "trombone", 74 }, { "tuba", 60 },
        { "trumpet", 94 }, { "sax", 82 }, { "violin", 103 },
        { "viola", 91 }, { "cello", 79 }, { "basses", 67 },
        { "bass", 67 },
    };
    for (const auto& p : table)
        if (instrumentLower.contains(p.key))
            return p.high;
    return -1;
}

// Transposing-instrument tables are NOT applied here: sample libraries are
// labelled in CONCERT pitch (a recording has no "written" pitch — that
// concept belongs to notation import, not to sample mapping). Applying
// them shifted every horn/clarinet pack exactly a fifth/second off.

int velocityFromDynamic(const juce::String& dyn)
{
    if (dyn == "pp") return 24;
    if (dyn == "p" || dyn == "soft") return 48;
    if (dyn == "mp" || dyn == "mid") return 72;
    if (dyn == "mf") return 88;
    if (dyn == "f" || dyn == "loud" || dyn == "hard") return 104;
    if (dyn == "ff") return 120;
    return 100;
}

// Library layer tags (`_v1.._v3` in Alpine/VSCO, `_vel_1.._vel_5` in the
// Violas spiccato pack) are ordinal dynamics: 1 = softest, 5 = loudest.
// Some packs repeat the five layers for a second take set (`_vel_6..10`);
// wrapping beyond 5 merges those takes into the same velocity range so the
// loader cycles them as round-robins instead of inventing middle layers
// that jump loud→soft.
int velocityFromLayer(int layer)
{
    if (layer < 1)
        layer = 1;
    const int wrapped = ((layer - 1) % 5) + 1;
    return wrapped * 24;
}

// Dynamics tag encoded in a sample filename, or -1 if it has none.
// Explicit words (pp..ff, SOFT/MID/LOUD/HARD) win over ordinal layer tags
// `_vN` / `_vel_N`. Require the underscore separator and a token boundary so
// version markers such as "Violin v2 C4.wav" are not read as layers.
// Libraries naming layers `Violin-v2` or `VlnV2` (no underscore) are
// intentionally not detected here: the supported convention is `_vN`.
int velocityTagFromStem(const juce::String& stem)
{
    const auto tokens = juce::StringArray::fromTokens(stem, "_- .", "");
    for (const auto& tok : tokens)
    {
        const juce::String d = tok.toLowerCase();
        if (d == "pp" || d == "p" || d == "mp" || d == "mf"
            || d == "f" || d == "ff" || d == "soft" || d == "mid"
            || d == "loud" || d == "hard")
            return velocityFromDynamic(d);
    }
    const auto lower = stem.toLowerCase();
    auto hasUnderscoreTag = [&](const juce::String& tagLower) {
        const auto needle = "_" + tagLower;
        int pos = lower.indexOf(needle);
        while (pos >= 0)
        {
            const int after = pos + needle.length();
            if (after >= lower.length()
                || juce::String("_- .").containsChar(lower[after]))
                return true;
            pos = lower.indexOf(pos + 1, needle);
        }
        return false;
    };
    for (int ti = 0; ti < tokens.size(); ++ti)
    {
        const juce::String d = tokens[ti].toLowerCase();
        if (d.length() >= 2 && d[0] == 'v'
            && d.substring(1).containsOnly("0123456789")
            && hasUnderscoreTag(d))
            return velocityFromLayer(d.substring(1).getIntValue());
        if (d == "vel" && ti + 1 < tokens.size()
            && tokens[ti + 1].containsOnly("0123456789")
            && hasUnderscoreTag("vel"))
            return velocityFromLayer(tokens[ti + 1].getIntValue());
    }
    return -1;
}

// Source-family key: separates different sample packs that a scanned JSON
// may have merged under one nominal note label (e.g. library takes named
// after their file pitch next to chromatic "CE SUS" takes, or two string
// libraries with different octave conventions). Keep the leading words
// before the first note token/number.
juce::String sampleSourceKey(const juce::String& fileName)
{
    const auto lower = fileName.toLowerCase();
    if (lower.contains("ldk1609")) return "ldk";
    juce::StringArray tok;
    tok.addTokens(lower, " _-.()[]", "");
    tok.removeEmptyStrings();
    juce::StringArray keep;
    for (const auto& t : tok)
    {
        bool hasDigit = false;
        for (int i = 0; i < t.length(); ++i)
            if (juce::CharacterFunctions::isDigit(t[i])) { hasDigit = true; break; }
        if (hasDigit) break;
        if (t.length() == 1 && t[0] >= 'a' && t[0] <= 'g') break;
        keep.add(t);
        if (keep.size() >= 4) break;
    }
    return keep.joinIntoString("_");
}

int sampleNumberFromName(const juce::String& fileName)
{
    juce::StringArray tok;
    tok.addTokens(fileName.toLowerCase(), " _-.()[]", "");
    tok.removeEmptyStrings();
    for (const auto& t : tok)
    {
        bool allDigits = t.isNotEmpty();
        for (int i = 0; i < t.length(); ++i)
            if (! juce::CharacterFunctions::isDigit(t[i])) { allDigits = false; break; }
        if (allDigits) return t.getIntValue();
    }
    return -1;
}

// Articulation guess from the path/name tokens. Single-word values keep the
// program stem parseable ("Family_Instrument_Artic") and are what the
// resolver scores against. Specific articulations must win over the generic
// "long/sustain" words: a "spicc_41" file inside a folder whose name contains
// "longs" is a short note, not a sustain.
juce::String articulationFrom(const juce::String& lowerPath)
{
    if (lowerPath.contains("pizz")) return "Pizzicato";
    if (lowerPath.contains("spic")) return "Spiccato";
    if (lowerPath.contains("stac") || lowerPath.contains("shrt")
        || lowerPath.contains("short"))
        return "Staccato";
    if (lowerPath.contains("marc")) return "Marcato";
    if (lowerPath.contains("trem")) return "Tremolo";
    if (lowerPath.contains("harmon")) return "Harmon";
    if (lowerPath.contains("straight") || lowerPath.contains("mute"))
        return "Straight";
    if (lowerPath.contains("non-vib") || lowerPath.contains("nonvib")
        || lowerPath.contains("novib") || lowerPath.contains("non vib"))
        return "Longs";
    if (lowerPath.contains("vib")) return "Vibrato";
    if (lowerPath.contains("sustain") || lowerPath.contains("long")
        || lowerPath.contains("sust"))
        return "Sustain";
    return "Longs";
}

// Human-readable instrument from the sample folder. Alpine's tree mixes
// mute words, "Samples" suffixes, part prefixes ("c - Oboe (new) Samples")
// and shorthand ("b bone", "t bone"). Everything that is not the instrument
// itself belongs to the articulation, so it is stripped here. An empty
// result means the folder is the family/pack root (or a generic "Samples"
// bucket) and the files must not become an instrument.
juce::String instrumentFromFolder(juce::String dn, const juce::String& family)
{
    dn = dn.replace("_", " ").trim();
    dn = dn.replace("  ", " ").trim();
    // "c - Oboe" part prefix → "Oboe".
    if (dn.length() > 2 && juce::CharacterFunctions::isLetter(dn[0])
        && juce::CharacterFunctions::isWhitespace(dn[1]))
    {
        const int dash = dn.indexOfAnyOf("-");
        if (dash > 0 && dash <= 3)
            dn = dn.substring(dash + 1).trim();
    }
    // Drop parenthesised qualifiers: "(new)", "(2)".
    for (;;)
    {
        const int open = dn.indexOfChar('(');
        const int close = dn.indexOfChar(')');
        if (open < 0 || close < open)
            break;
        dn = (dn.substring(0, open) + dn.substring(close + 1)).trim();
    }
    auto stripSuffix = [&](const char* suffix) {
        const auto l = dn.toLowerCase().trim();
        const juce::String s(suffix);
        if (l.endsWith(s))
        {
            dn = dn.dropLastCharacters(s.length()).trim();
            return true;
        }
        return false;
    };
    // "… Samples"/"… sample", "… Model", "… New".
    for (;;)
    {
        if (stripSuffix("samples") || stripSuffix("sample")
            || stripSuffix("model") || stripSuffix("new"))
            continue;
        break;
    }
    // Mute qualifiers belong to the articulation.
    for (;;)
    {
        if (stripSuffix("harmon mute") || stripSuffix("harmon")
            || stripSuffix("straight mute") || stripSuffix("straight")
            || stripSuffix("mute"))
            continue;
        break;
    }
    dn = dn.replace("  ", " ").replace("   ", " ").trim();
    const auto l = dn.toLowerCase();
    if (l.isEmpty() || l == "samples" || l == "sample"
        || l == "instruments"
        || l == family.toLowerCase())
        return {};
    if (l == "b bone") return "Bass Trombone";
    if (l == "t bone") return "Trombone";
    if (l == "e horn" || l == "english horn" || l == "cor anglais")
        return "English Horn";
    if (l.contains("clarinet normal")) return "Clarinet";
    return dn;
}

struct SampleInfo
{
    juce::File file;
    int note = -1;
    int vel = 100;
    juce::String rrKey;
    int index = -1;      // trailing number in the filename, if any
    bool noteFromName = false;
    float peakRms = 0.f; // reliability of the pitch detection
};

struct Program
{
    juce::String family, instrument, artic;
    std::vector<SampleInfo> samples;

    juce::String name() const
    {
        return instrument + " - " + artic;
    }
};

std::vector<juce::File> programDirectories()
{
    // The CLI scanner writes to the JUCE dir; the BUNDLED app resolves
    // userApplicationDataDirectory to Application Support — search both.
    return {
        juce::File::getSpecialLocation(juce::File::userHomeDirectory)
            .getChildFile("Library/EZMusicProduction/Orchestra"),
        juce::File::getSpecialLocation(
            juce::File::userApplicationDataDirectory)
            .getChildFile("EZMusicProduction")
            .getChildFile("Orchestra"),
    };
}

} // namespace

juce::StringArray availablePrograms()
{
    juce::StringArray out;
    for (const auto& dir : programDirectories())
    {
        // Use std::filesystem for cross-platform directory listing.
        const std::filesystem::path path(dir.getFullPathName().toRawUTF8());
        if (!std::filesystem::exists(path) || !std::filesystem::is_directory(path))
            continue;
        for (const auto& entry : std::filesystem::directory_iterator(path))
        {
            if (!entry.is_regular_file())
                continue;
            const auto filename = entry.path().filename().string();
            if (filename.size() < 6 || filename.substr(filename.size() - 5) != ".json")
                continue;
            const auto stem = filename.substr(0, filename.size() - 5);
            const juce::String name = juce::String::fromUTF8(stem.c_str());
            if (!out.contains(name))
                out.add(name);
        }
    }
    out.sort(true);
    return out;
}

int scanLibrary(const juce::File& root, const juce::File& outDir)
{
    outDir.createDirectory();
    // NOTE: never wipe the dir here — tests scan into the REAL programs
    // dir, and wiping it would delete the user's programs. Programs not
    // regenerated this pass simply stay.
    auto& formats = sharedFormats();

    // family directories: anything containing Strings/Brass/Woodwinds.
    juce::Array<juce::File> familyDirs;
    for (const auto& d : root.findChildFiles(juce::File::findDirectories,
                                             false, "*"))
    {
        const auto n = d.getFileName().toLowerCase();
        if (n.contains("string") || n.contains("brass")
            || n.contains("woodwind"))
            familyDirs.add(d);
    }

    std::map<juce::String, Program> programs;
    int detected = 0, named = 0;
    float detectRms_ = 0.f;

    for (const auto& famDir : familyDirs)
    {
        const juce::String family = famDir.getFileName().contains("String")
                                        ? "Cuerdas"
                                    : famDir.getFileName().contains("Brass")
                                        ? "Metal"
                                        : "Viento";

        for (const auto& f : famDir.findChildFiles(
                 juce::File::findFiles, true, "*.wav;*.ogg;*.aiff"))
        {
            const auto lowerPath = f.getRelativePathFrom(root).toLowerCase();
            // Skip non-sample clutter.
            if (lowerPath.contains(".DS_"))
                continue;

            const juce::String stem = f.getFileNameWithoutExtension();
            // Alpine's "ldk1609" packs lost the sharp sign when named
            // ("violin-pizz-vib-c-3" is C#3, "violin-arco-vib-a-2" is A#2 —
            // only the five sharps per octave exist, never "-b" or "-e").
            // Splitting on '-' turned the letter into a stray "c" and the
            // octave into a chromatic index; rewrite "<letter>-<digit>" to
            // "<letter>#<digit>" before tokenizing.
            juce::String parseStem;
            {
                const auto& s = stem;
                for (int i = 0; i < s.length(); ++i)
                {
                    const char c = s[i];
                    const bool sepBefore =
                        i == 0
                        || juce::String("_- .").containsChar(s[i - 1]);
                    const bool letter = (c >= 'a' && c <= 'g')
                                        || (c >= 'A' && c <= 'G');
                    if (sepBefore && letter)
                    {
                        int j = i + 1;
                        if (j < s.length() && (s[j] == '#' || s[j] == 'b'))
                            ++j;
                        if (j + 1 < s.length() && s[j] == '-'
                            && s[j + 1] >= '0' && s[j + 1] <= '9')
                        {
                            parseStem << s.substring(i, j) << '#'
                                      << juce::String::charToString(s[j + 1]);
                            i = j + 1;
                            continue;
                        }
                    }
                    parseStem << juce::String::charToString(c);
                }
            }
            // Alpine-style names separate with SPACES ("FL FF SUS 002"),
            // others with _/- — tokenize with all three.
            const auto tokens =
                juce::StringArray::fromTokens(parseStem, "_- .", "");

            // Note: explicit note token (C4 / Bb0 / F#3) or pitch detection.
            // A bare trailing NUMBER token is kept as a chromatic index
            // ("FL FF NOVIB 022" → 22) — packs number their samples
            // consecutively; the real note is calibrated per program below.
            int note = -1, index = -1;
            bool fromName = false;
            for (const auto& tok : tokens)
            {
                const int n = noteFromToken(tok);
                if (n >= 0 && n <= 108)
                {
                    note = n;
                    fromName = true;
                    named++;
                    break;
                }
            }
            // "..._10_vel_1": the NOTE index is before the velocity token;
            // taking the last number would read vel 1..5 as the chromatic
            // position (the whole spiccato pack collapsed).
            {
                int velPos = -1;
                for (int ti = 0; ti < tokens.size(); ++ti)
                    if (tokens[ti].equalsIgnoreCase("vel"))
                    {
                        velPos = ti;
                        break;
                    }
                if (velPos > 0 && tokens[velPos - 1].length() >= 1
                    && tokens[velPos - 1].length() <= 3
                    && tokens[velPos - 1].containsOnly("0123456789"))
                {
                    index = tokens[velPos - 1].getIntValue();
                }
                else
                {
                    // A single number is the chromatic position. TWO numbers
                    // mean a note plus a take ("DBL BAS SUS 2_ 012"): which
                    // is which cannot be guessed, and treating the take as
                    // a semitone detuned the whole program. Leave those to
                    // pitch detection.
                    juce::StringArray nums;
                    for (const auto& t : tokens)
                        if (t.length() >= 1 && t.length() <= 3
                            && t.containsOnly("0123456789"))
                            nums.add(t);
                    if (nums.size() == 1)
                        index = nums[0].getIntValue();
                }
            }
            if (note < 0)
            {
                auto* reader = formats.createReaderFor(f);
                if (reader == nullptr)
                    continue;
                const double sr = reader->sampleRate;
                juce::AudioBuffer<float> buf(
                    juce::jmin(2, (int) reader->numChannels),
                    (int) juce::jmin((juce::int64) (sr * 1.0),
                                     reader->lengthInSamples));
                reader->read(&buf, 0, buf.getNumSamples(), 0, true, true);
                delete reader;
                float peakRms = 0.f;
                for (int c = 0; c < buf.getNumChannels(); ++c)
                    for (int i = 0; i < buf.getNumSamples(); ++i)
                        peakRms = juce::jmax(peakRms,
                                             std::abs(buf.getSample(c, i)));
                const double hz =
                    detectPitchHz(buf.getReadPointer(0), buf.getNumSamples(),
                                  sr);
                if (hz <= 0)
                    continue;
                note = juce::jlimit(12, 108, noteFromHz(hz));
                detected++;
                detectRms_ = peakRms;
                std::fprintf(stderr, "[ezorq] detectado %s -> nota %d (%.1f Hz)\n",
                             f.getFileName().toRawUTF8(), note, hz);
            }

            // Dynamics token (_ff/_f/_p/_pp/_mf/_mp, SOFT/MID/LOUD/HARD) if
            // present; otherwise ordinal layer tags `_vN` / `_vel_N` (Alpine,
            // VSCO). Without this every take landed in the same layer and
            // real soft/loud layers alternated as bogus round-robins.
            int vel = velocityTagFromStem(parseStem);
            if (vel < 0)
                vel = 100;

            // Articulation from path tokens; instrument = the file's parent
            // folder ("Trumpet 1 Samples" → "Trumpet 1", "Violins" → …).
            const juce::String artic = articulationFrom(lowerPath);
            juce::String instrument;
            {
                auto dir = f.getParentDirectory();
                juce::String dn = dir.getFileName();
                const auto dl = dn.toLowerCase().trim();
                // A bare "Samples" folder is a bucket, not an instrument:
                // the instrument lives one level up. Folders that merely
                // END in "Samples" name themselves ("Trumpet 2 Samples").
                if (dl == "samples" || dl == "sample" || dl == "instruments")
                    dn = dir.getParentDirectory().getFileName();
                instrument = instrumentFromFolder(dn, family);
                if (instrument.isEmpty())
                    continue; // generic bucket: never invent an instrument
            }

            const juce::String key =
                family + "|" + instrument + "|" + artic;
            auto& prog = programs[key];
            prog.family = family;
            prog.instrument = instrument;
            prog.artic = artic;
            prog.samples.push_back({ f, note, vel, stem, index,
                                     fromName, detectRms_ });
        }
    }

    int written = 0;
    juce::StringArray writtenStems;
    for (auto& [key, prog] : programs)
    {
        if (prog.samples.size() < 2)
            continue;

        // Chromatic-number calibration: for packs numbering their samples
        // consecutively ("… 002/003/004"), autocorrelation has ±1-semitone
        // and octave errors — the FILE index is the truth, detection only
        // calibrates the group's base offset. The MEDIAN (not the loudest
        // sample) keeps one bad octave lock from transposing the whole pack.
        {
            int minIndex = 1 << 30;
            std::vector<int> idxs;
            std::vector<int> offs; // detected note - file index
            for (const auto& smp : prog.samples)
            {
                if (smp.index >= 0 && ! smp.noteFromName)
                {
                    minIndex = juce::jmin(minIndex, smp.index);
                    idxs.push_back(smp.index);
                    if (smp.note >= 0)
                        offs.push_back(smp.note - smp.index);
                }
            }
            // Only CHROMATIC numberings are indices. Field packs often number
            // takes arbitrarily ("DBL BAS SUS 002, 003, 009… 114"); treating
            // those as semitones scattered the map over 8 octaves and the
            // whole program was dropped. A semitone run is dense and spans
            // at most ~5 octaves; anything wider (or mostly empty) is an ID.
            std::sort(idxs.begin(), idxs.end());
            idxs.erase(std::unique(idxs.begin(), idxs.end()), idxs.end());
            bool chromatic = false;
            if (idxs.size() >= 3)
            {
                const int span = idxs.back() - idxs.front();
                chromatic = span <= 60
                            && (int) idxs.size() * 2 >= span;
            }
            int base = 1 << 30;
            const int prior = instrumentRangeLow(
                prog.instrument.toLowerCase());
            if (chromatic && ! offs.empty())
            {
                std::sort(offs.begin(), offs.end());
                base = offs[offs.size() / 2];
                if (prior >= 0 && minIndex < (1 << 30))
                {
                    // Octave snap: the offset may be an octave off; the
                    // prior knows the right octave, not the semitone.
                    // A pack may be recorded from a note above the
                    // instrument's absolute low (viola spiccato starts on
                    // G3), so allow up to an octave above the prior and
                    // only reject clearly-below mappings.
                    while (minIndex + base > prior + 11)
                        base -= 12;
                    while (minIndex + base < prior - 6)
                        base += 12;
                }
            }
            else if (chromatic && prior >= 0 && minIndex < (1 << 30))
            {
                base = prior - minIndex;
            }
            if (base != (1 << 30))
            {
                for (auto& smp : prog.samples)
                    if (smp.index >= 0 && ! smp.noteFromName)
                        smp.note = smp.index + base;
            }
            else
            {
                for (auto& smp : prog.samples)
                    if (smp.index >= 0 && ! smp.noteFromName)
                        smp.index = -1; // take number, not a semitone
            }
        }

        // Sanity gate: a real instrument spans <= 4 octaves inside MIDI
        // 12..120. Anything else means the naming guess failed (mixed
        // sources, non-chromatic indices) — random-note salvos. Known
        // instruments get a wider budget: the loader measures and clamps
        // every root against the instrument's physical register anyway, and
        // dropping the program outright loses the whole instrument.
        {
            int lo = 1 << 30, hi = -1;
            for (const auto& smp : prog.samples)
            {
                lo = juce::jmin(lo, smp.note);
                hi = juce::jmax(hi, smp.note);
            }
            const int prior = instrumentRangeLow(
                prog.instrument.toLowerCase());
            if (hi > 120 || lo < 12 || ((hi - lo) > 60 && prior < 0))
            {
                juce::Logger::writeToLog("[ezorq] descartado " + key
                                         + " (mapeo no fiable)");
                continue;
            }
        }
        std::sort(prog.samples.begin(), prog.samples.end(),
                  [](const SampleInfo& a, const SampleInfo& b) {
                      if (a.note != b.note)
                          return a.note < b.note;
                      return a.vel < b.vel;
                  });
        auto x = std::make_unique<juce::XmlElement>("program");
        x->setAttribute("family", prog.family);
        x->setAttribute("instrument", prog.instrument);
        x->setAttribute("artic", prog.artic);
        auto* ss = new juce::XmlElement("samples");
        for (const auto& s : prog.samples)
        {
            auto* e = new juce::XmlElement("s");
            e->setAttribute("f", s.file.getFullPathName());
            e->setAttribute("n", s.note);
            e->setAttribute("v", s.vel);
            e->setAttribute("rr", s.rrKey);
            e->setAttribute("k", s.noteFromName ? "n"
                                                : (s.index >= 0 ? "i" : "d"));
            ss->addChildElement(e);
        }
        x->addChildElement(ss);
        auto writeProgram = [&](const juce::File& out, bool shortVariant) {
            if (shortVariant)
                x->setAttribute("short", 1);
            else
                x->removeAttribute("short");
            if (out.existsAsFile())
                out.deleteFile();
            auto stream = out.createOutputStream();
            if (stream != nullptr)
            {
                stream->writeText(x->toString(), false, false, "\n");
                return true;
            }
            return false;
        };

        juce::String fname = prog.family + "_" + prog.instrument + "_"
                             + prog.artic;
        fname = fname.replace(" ", "_") + ".json";
        if (writeProgram(outDir.getChildFile(fname), false))
        {
            written++;
            writtenStems.add(fname.dropLastCharacters(5));
        }

        // Alpine's script plays sustains SHORT via fast envelopes — provide
        // the synthetic staccato variant for every long articulation.
        if (prog.artic == "Longs" || prog.artic == "Sustain"
            || prog.artic == "Vibrato" || prog.artic == "Arco")
        {
            juce::String sname = prog.family + "_" + prog.instrument + "_St";
            sname = sname.replace(" ", "_") + ".json";
            auto xs = std::make_unique<juce::XmlElement>(*x);
            if (writeProgram(outDir.getChildFile(sname), true))
            {
                written++;
                writtenStems.add(sname.dropLastCharacters(5));
            }
        }
    }

    // Remove STALE programs generated from this same sample root in a
    // previous scan (renamed instruments, articulation fixes, the old mixed
    // "Samples" buckets). Programs that reference files outside this root
    // are user material and are never touched; test scans into /tmp keep
    // the user's Alpine programs intact.
    {
        const auto rootPath = root.getFullPathName();
        for (const auto& f : outDir.findChildFiles(juce::File::findFiles,
                                                   false, "*.json"))
        {
            if (writtenStems.contains(f.getFileNameWithoutExtension()))
                continue;
            auto x = juce::parseXML(f);
            if (x == nullptr)
                continue;
            auto* ss = x->getChildByName("samples");
            if (ss == nullptr)
                continue;
            bool fromRoot = false;
            for (auto* e : ss->getChildWithTagNameIterator("s"))
                if (e->getStringAttribute("f").startsWith(rootPath))
                {
                    fromRoot = true;
                    break;
                }
            if (fromRoot)
                f.deleteFile();
        }
    }

    juce::Logger::writeToLog(
        "[ezorq] scan: " + juce::String(programs.size())
        + " programas, " + juce::String(written) + " escritos ("
        + juce::String(named) + " por nombre, " + juce::String(detected)
        + " por detección)");
    return written;
}

// ---- Runtime: processor ----------------------------------------------------
namespace {

// Synthesiser::noteOn only starts voices for registered sounds — a bare
// marker sound unlocks our custom voices (the same gotcha as EZInstruments).
struct AnySound : juce::SynthesiserSound
{
    bool appliesToNote(int) override { return true; }
    bool appliesToChannel(int) override { return true; }
};

struct OrqSound
{
    juce::String name;
    std::unique_ptr<juce::AudioBuffer<float>> data;
    double sampleRate = 48000.0;
    int onset = 0; // first audible sample (field recordings have head noise)
    int rootNote = 60;
    // Fine tuning from the measured pitch (Kontakt-style root + tune):
    // the sample is stretched this many cents so a pressed note sounds
    // EXACTLY in tune even when the recording sits a fraction of a
    // semitone off (field packs drift ±50 cents).
    float tuneCents = 0.f;
    int keyLo = 0, keyHi = 127;
    int velLo = 0, velHi = 127;
    // Dynamics label written by the scanner (p=48, mf=88, ff=120, layer
    // tags 24..120). Used to group true velocity layers; duplicates with
    // the same label are round-robin takes, not extra layers.
    int velTag = 100;
    // False only for a JSON without `v`/`vel` whose filename also carries no
    // dynamics marker: such legacy entries fall back to count-based tiling.
    bool velTagExplicit = true;
    bool velTagInJson = false;
    juce::String rrKey;
    bool shortMode = false;
    // Provenance of rootNote: 'n' = filename note name, 'i' = calibrated
    // chromatic index, 'd' = pitch detection only. Indexed roots are
    // already absolute; the loader must not "correct" them with a detector
    // that has trouble with tremolo/noise.
    char rootKind = 'd';
    // Envelope analysis (computed once at load, see analyseSampleEnvelope):
    //  * naturalEnd: where the first recorded note has decayed to ~-28 dB.
    //    Decaying articulations (pizzicato, spiccato, staccato) stop there
    //    even when the key is held — a held pluck must fall silent, and a
    //    multi-take file must not run into the next take cut into it.
    //  * sustain loop [loopStart, loopEnd) with crossfade xfade: sustaining
    //    articulations (strings arco, winds, brass) loop inside their steady
    //    plateau, so holding the key sustains at a natural, constant level.
    //    loopEnd == 0 means the sound plays through once and dies naturally.
    int naturalEnd = -1;
    int loopStart = 0, loopEnd = 0, xfade = 0;
    bool xfadeEqualPower = false;
};

using Snd = std::shared_ptr<OrqSound>;
using SndList = std::vector<Snd>;

// Can a real player hold this articulation indefinitely? Plucked, struck
// and short articulation samples decay on their own: holding the key must
// NOT loop them. Sustained articulations (across strings arco/longs,
// vibrato/tremolo, blown longs/sustain/straight/harmon) can be held and
// their recording is looped inside its steady plateau.
static bool articulationSustains(const juce::String& artic,
                                 const juce::String& instrument)
{
    const auto text = (artic + " " + instrument).toLowerCase();
    for (const char* word :
         { "pizz", "spic", "stacc", "stac", "short", "shrt", "marc",
           "piano", "pluck", "guitar", "harp", "banjo", "mandolin",
           "perc", "drum", "timpani", "marimba", "xylophone",
           "vibraphone", "celesta", "harpsichord", "clav" })
        if (text.contains(word))
            return false;
    return true;
}

// Envelope analysis run once per sample when a program loads.
//
// Why: the old sustain loop wrapped the LAST half second of the file. On
// packs whose recording reaches the end of the file (horns, oboes, tuba,
// trumpets...) that stretch is the recorded release tail — and the tail
// ramp multiplied it too — so while the key was held the level climbed,
// faded almost to zero, jumped back to full level and faded again, forever
// ("se oye y baja, se oye y baja"). Decaying instruments had the opposite
// problem: they looped the tail/noise forever while held (and multi-take
// files could even repeat a later pluck cut into the same file).
//
// Now:
//  * every sample gets naturalEnd (first note decayed below ~-28 dB);
//  * sustaining articulations get a loop region chosen inside the steadiest
//    stretch of the recorded plateau (never the release tail), crossfaded
//    into itself with a correlation-aligned boundary so the level stays
//    flat; plucked/struck articulations get no loop and simply die.
static void analyseSampleEnvelope(OrqSound& snd, bool allowLoop)
{
    snd.naturalEnd = -1;
    snd.loopStart = snd.loopEnd = snd.xfade = 0;
    snd.xfadeEqualPower = false;
    if (snd.data == nullptr || snd.data->getNumChannels() < 1)
        return;
    const auto& d = *snd.data;
    const int len = d.getNumSamples();
    if (len < 64)
        return;
    const float* x = d.getReadPointer(0);
    const double sr = snd.sampleRate > 0.0 ? snd.sampleRate : 44100.0;

    // 50 ms RMS frames every 25 ms: long enough to average several periods
    // of a bass note. A shorter window ripples with the waveform itself
    // below ~100 Hz and made the envelope analysis meaningless there.
    const int win = juce::jmax(1, (int) (0.05 * sr));
    const int hop = juce::jmax(1, (int) (0.025 * sr));
    const int nF = (len - win) / hop + 1;
    if (nF < 4)
        return;
    std::vector<float> env((size_t) nF, 0.f);
    float peak = 0.f;
    for (int f = 0; f < nF; ++f)
    {
        const float* p = x + f * hop;
        double acc = 0.0;
        for (int i = 0; i < win; ++i)
            acc += (double) p[i] * (double) p[i];
        env[(size_t) f] = (float) std::sqrt(acc / (double) win);
        peak = juce::jmax(peak, env[(size_t) f]);
    }
    if (peak <= 1e-6f)
        return;
    const double hopSec = (double) hop / sr;
    const int onsetF = juce::jlimit(0, nF - 1, snd.onset / hop);

    // ---- Where the first note naturally dies --------------------------
    {
        // Reference peak: loudest frame of the FIRST note (first 0.75 s from
        // the onset) — a louder later take cut into the same file must not
        // move the reference or the end scan.
        const int scanEnd = juce::jmin(nF, onsetF + (int) (0.75 / hopSec));
        float anchorPeak = 0.f;
        int anchor = onsetF;
        for (int f = onsetF; f < scanEnd; ++f)
            if (env[(size_t) f] > anchorPeak)
            {
                anchorPeak = env[(size_t) f];
                anchor = f;
            }
        if (anchorPeak <= 0.f)
            anchorPeak = peak;
        const float quiet = anchorPeak * 0.04f; // ~-28 dB
        const int holdFrames = juce::jmax(1, (int) (0.10 / hopSec));
        int run = 0;
        for (int f = anchor; f < nF; ++f)
        {
            if (env[(size_t) f] < quiet)
            {
                if (++run >= holdFrames)
                {
                    snd.naturalEnd = (f - run + 1) * hop;
                    break;
                }
            }
            else
                run = 0;
        }
        if (snd.naturalEnd > 0)
            snd.naturalEnd = juce::jlimit(0, len - 1, snd.naturalEnd);
    }

    if (! allowLoop)
        return;

    // ---- Sustain loop: steadiest stretch of the plateau ---------------
    std::vector<float> active;
    active.reserve((size_t) nF);
    for (int f = onsetF; f < nF; ++f)
        if (env[(size_t) f] >= peak * 0.10f)
            active.push_back(env[(size_t) f]);
    if (active.size() < 6)
        return;
    std::nth_element(active.begin(),
                     active.begin() + (std::ptrdiff_t) (active.size() / 2),
                     active.end());
    const float ref = active[active.size() / 2];
    const float steadyThr = ref * 0.45f;

    // Longest contiguous steady run from the onset (the plateau; the
    // recorded release fall-off is below steadyThr and stays out).
    int runStart = 0, runLen = 0;
    for (int f = onsetF; f < nF;)
    {
        if (env[(size_t) f] < steadyThr)
        {
            ++f;
            continue;
        }
        int g = f;
        while (g < nF && env[(size_t) g] >= steadyThr)
            ++g;
        if (g - f > runLen)
        {
            runLen = g - f;
            runStart = f;
        }
        f = g;
    }
    if (runLen * hopSec < 0.45) // too short to loop convincingly
        return;

    // Trim the attack and the start of the recorded release.
    const int trimA = (int) std::lround(
        juce::jmin(0.15, 0.15 * runLen * hopSec) / hopSec);
    const int trimB = (int) std::lround(
        juce::jmin(0.25, 0.20 * runLen * hopSec) / hopSec);
    const int a0 = runStart + trimA;
    const int a1 = runStart + runLen - trimB;
    if (a1 <= a0 || (a1 - a0) * hopSec < 0.30)
        return;

    // Best ~1 s window: low level variance, similar level at both edges,
    // representative loudness (prefer the body over a whisper).
    const int wFrames
        = juce::jmin(a1 - a0, (int) std::lround(1.0 / hopSec));
    if (wFrames < 8)
        return;
    double bestScore = 1e30;
    int bestStart = a0;
    for (int s = a0; s + wFrames <= a1; ++s)
    {
        double mean = 0.0;
        for (int k = 0; k < wFrames; ++k)
            mean += (double) env[(size_t) (s + k)];
        mean /= (double) wFrames;
        if (mean <= 1e-9)
            continue;
        double var = 0.0;
        for (int k = 0; k < wFrames; ++k)
        {
            const double dv = (double) env[(size_t) (s + k)] - mean;
            var += dv * dv;
        }
        const double cv = std::sqrt(var / (double) wFrames) / mean;
        const double edge
            = std::abs((double) env[(size_t) s]
                       - (double) env[(size_t) (s + wFrames - 1)])
              / mean;
        const double score = cv + 0.5 * edge + 0.05 * (1.0 - mean / peak);
        if (score < bestScore)
        {
            bestScore = score;
            bestStart = s;
        }
    }
    int L = bestStart * hop;
    int R = (bestStart + wFrames) * hop;
    if (R > len - 1)
        R = len - 1;
    if (L < 0)
        L = 0;

    // Crossfade window: 30 ms — short enough that vibrato cannot rotate its
    // phase much, long enough to smooth the splice.
    int X = (int) (0.03 * sr);
    X = juce::jlimit(8, juce::jmax(8, (R - L) / 4), X);

    // Phase alignment: choose the exact position R where the blend lands by
    // correlating [R-X, R) with [L, L+X). A quasi-periodic tone lines up
    // within one period, and then a linear blend is level-flat (no dip, no
    // +3 dB bump). Uncorrelated boundaries use an equal-power blend.
    auto correlation = [&](int r) {
        const int w = juce::jmin(X, 1024);
        const float* pb = x + L;
        const float* pa = x + r - X;
        double ab = 0.0, aa = 0.0, bb = 0.0;
        for (int k = 0; k < w; ++k)
        {
            ab += (double) pa[k] * (double) pb[k];
            aa += (double) pa[k] * (double) pa[k];
            bb += (double) pb[k] * (double) pb[k];
        }
        if (aa <= 1e-12 || bb <= 1e-12)
            return 0.0;
        return ab / std::sqrt(aa * bb);
    };
    const double rootHz
        = 440.0 * std::pow(2.0, (double) (snd.rootNote - 69) / 12.0);
    const double period
        = (sr / rootHz) * std::pow(2.0, (double) snd.tuneCents / 1200.0);
    {
        const int minR = L + juce::jmax(3 * X, (int) (0.25 * sr));
        // Only search at or BEFORE the chosen window end: moving past R
        // would push the loop end toward the recorded release and could
        // bring back the very level fall-off the plateau loop avoids.
        const int span = (int) (1.5 * period) + 2;
        const int hi = R;
        const int lo = juce::jmin(hi, juce::jmax(minR, R - span));
        if (hi > lo)
        {
            const int coarse = juce::jmax(1, (int) period / 32);
            double bestC = -2.0;
            int bestR = R;
            for (int r = lo; r <= hi; r += coarse)
            {
                const double c = correlation(r);
                if (c > bestC) { bestC = c; bestR = r; }
            }
            for (int r = juce::jmax(lo, bestR - coarse);
                 r <= juce::jmin(hi, bestR + coarse); ++r)
            {
                const double c = correlation(r);
                if (c > bestC) { bestC = c; bestR = r; }
            }
            if (bestC > 0.5)
            {
                R = bestR;
                snd.xfadeEqualPower = false;
            }
            else
                snd.xfadeEqualPower = true;
        }
        else
            snd.xfadeEqualPower = true;
    }
    if (R - L <= 2 * X)
        return; // degenerate: fall back to natural play-through
    snd.loopStart = L;
    snd.loopEnd = R;
    snd.xfade = X;
}

// The published sound table. Voices copy the list (cheap shared_ptr
// copies) at note-start; a program swap therefore never frees a sound a
// voice is still playing — the old list dies with its last user.
struct TableRef
{
    juce::SpinLock lock;
    std::shared_ptr<const SndList> list;
    const void* lista() const { return list.get(); }

    SndList copy() const
    {
        juce::SpinLock::ScopedLockType l(lock);
        return list ? *list : SndList {};
    }
    void publish(SndList&& v)
    {
        auto p = std::make_shared<const SndList>(std::move(v));
        juce::SpinLock::ScopedLockType l(lock);
        list = std::move(p);
    }
};

// Decode-once program cache shared by every instance (live + offline
// renders). Keyed by program file name.
static std::mutex g_cacheMtx;
static std::map<juce::String, std::shared_ptr<const SndList>> g_programCache;

// Test hook: when >= 0, every new instance loads this program instead of
// the default flute (see setProbeProgram in ezorq.h).
static std::atomic<int> g_probeProgram { -1 };

// Shared, lock-free performance state. The editor writes the parameters;
// the audio thread copies them here once per block so voices never touch
// juce::AudioParameter objects directly.
//
// EZOrchestra is a sampled orchestral instrument, not a synth: only the
// controllers a real player uses are kept here. Pitch bend is a fixed
// ±2 semitone performance gesture; there is no glide, pitch envelope or
// synthetic vibrato. Those effects fought the recorded performances and
// made sustained notes sound artificial.
struct PerformanceParams
{
    std::atomic<float> pitchBend { 0.f };
    std::atomic<float> expression { 1.f };
    std::atomic<float> velocitySensitivity { 0.65f };
};

// Equal-power crossfade gains (cos/sin) sampled once into a table so the
// audio loop never calls trigonometry per sample.
struct CrossfadeTable
{
    float cosv[4097];
    float sinv[4097];
    CrossfadeTable()
    {
        for (int k = 0; k <= 4096; ++k)
        {
            const float t = (float) k / 4096.f;
            cosv[k] = std::cos(t * 1.5707963f);
            sinv[k] = std::sin(t * 1.5707963f);
        }
    }
};

// Constructed once at library load (not lazily on the audio thread): the
// audio loop must not pay ~8k trig calls on its first crossfade.
static const CrossfadeTable g_crossfadeTable;

struct OrqVoice : juce::SynthesiserVoice
{
    bool canPlaySound(juce::SynthesiserSound*) override { return true; }

    void startNote(int midiNote, float velocity,
                   juce::SynthesiserSound*, int) override
    {
        if (tables_ == nullptr)
        {
            active_ = false;
            return;
        }
        local_ = tables_->copy(); // own the sounds for this note's lifetime
        current_ = pick(local_, midiNote, (int) (velocity * 127.f));
        if (current_ == nullptr)
        {
            active_ = false;
            clearCurrentNote();
            return;
        }
        // Nearest-sample resampling ratio: note interval, fine tuning in
        // cents, plus the file's rate converted INTO the engine clock — a
        // 48 kHz file must be consumed FASTER (48000/44100 frames per
        // output sample), not slower; the inverted factor played
        // everything ~3 semitones flat.
        ratio_ = std::pow(2.0, (midiNote - current_->rootNote) / 12.0
                                + current_->tuneCents / 1200.0)
                 * current_->sampleRate / sampleRate_;

        // Velocity is part of the performance, not just a sample selector.
        // Soft playing must be quieter, not only darker. `velSens` lets the
        // player choose how much MIDI velocity controls loudness.
        velocity_ = juce::jlimit(0.f, 1.f, velocity);
        const float velSens = perf_ != nullptr
                                  ? juce::jlimit(0.f, 1.f,
                                                 perf_->velocitySensitivity.load())
                                  : 0.65f;
        velocityGain_ = (1.f - velSens)
                        + velSens * std::pow(velocity_, 1.35f);

        std::fprintf(stderr,
                     "[ezorq] nota %d vel=%d -> %s root=%d cents=%+.0f "
                     "onset=%d len=%d keys=%d-%d velr=%d-%d\n",
                     midiNote, (int) (velocity * 127.f),
                     current_->name.toRawUTF8(), current_->rootNote,
                     current_->tuneCents, current_->onset,
                     current_->data->getNumSamples(), current_->keyLo,
                     current_->keyHi, current_->velLo, current_->velHi);
        note_ = midiNote;
        setKeyBit(true);
        pos_ = current_->onset;
        active_ = true;
        releasing_ = false;
        // Only a short attack fade-in and the release are applied. The
        // recording keeps its own natural decay, vibrato and dynamics; a
        // synthetic sustain/decay on top of a real orchestral take is what
        // made the instrument sound like a synthesiser.
        if (adsr_ != nullptr)
        {
            const float atk = juce::jmax(0.001f, (*adsr_)[0].load());
            const float rel = juce::jmax(0.005f, (*adsr_)[1].load());
            env_ = 0.f;
            attacking_ = true;
            atkRate_ = 1.f / (atk * (float) sampleRate_);
            releaseCoef_ = std::exp(-1.0 / (rel * sampleRate_));
        }
        else
        {
            env_ = 1.0;
            attacking_ = false;
            releaseCoef_ =
                std::exp(-1.0 / (0.08 * juce::jmax(1.0, sampleRate_)));
        }
        // Sustain loop, analysed once per sample at load: sustaining
        // articulations loop inside their steady plateau (crossfaded, not
        // the old tail wrap that pulsed "loud → fade → loud → fade");
        // plucked/struck articulations have no loop and die naturally.
        loopStart_ = current_->loopStart;
        loopEnd_ = current_->loopEnd;
        xfade_ = current_->xfade;
        xfadeEqualPower_ = current_->xfadeEqualPower;
        naturalEnd_ = current_->naturalEnd;
        // A short decay for the synthetic staccato variants (Alpine's
        // script plays its sustains SHORT with a fast envelope). Holding a
        // key on a `_St` program must behave like a staccato — a brief stab
        // that dies — not like a held long note.
        shortMode_ = current_->shortMode;
        // 0.35 s time constant: a staccato-like stab that dies well within
        // ~2.5 s even if the key stays down, while keeping enough body in
        // the first 0.8 s for the chromatic pitch audit to identify it.
        shortDecay_ = shortMode_
                          ? (float) std::exp(-1.0 / (0.35 * sampleRate_))
                          : 1.f;
        loopActive_ = loopStart_ > 0 && loopEnd_ - loopStart_ > 2 * xfade_;
    }

    void stopNote(float, bool allowTailOff) override
    {
        releasing_ = true;
        setKeyBit(false);
        // Lifted inside the loop's crossfade zone: let this pass finish its
        // blend (cutting it mid-fade would click); anywhere else the loop
        // simply stops and the recording continues into its natural tail.
        if (loopActive_ && pos_ < (double) (loopEnd_ - xfade_))
            loopActive_ = false;
        if (! allowTailOff)
        {
            active_ = false;
            loopActive_ = false;
            clearCurrentNote();
        }
    }

    void pitchWheelMoved(int newValue) override
    {
        if (perf_ != nullptr)
            perf_->pitchBend.store(
                juce::jlimit(-1.f, 1.f, (float) (newValue - 8192) / 8192.f));
    }

    void controllerMoved(int controller, int newValue) override
    {
        if (perf_ == nullptr || controller != 11)
            return;
        perf_->expression.store(
            juce::jlimit(0.f, 1.f, (float) newValue / 127.f));
    }

    bool isVoiceActive() const override { return active_; }

    void setCurrentPlaybackSampleRate(double rate) override
    {
        sampleRate_ = rate > 0.0 ? rate : 48000.0;
    }

    void renderNextBlock(juce::AudioBuffer<float>& out, int startSample,
                         int numSamples) override
    {
        if (! active_ || current_ == nullptr)
            return;
        const auto& d = *current_->data;
        const int ch = d.getNumChannels();
        const int len = d.getNumSamples();
        const float lvl = level_->load(std::memory_order_relaxed);

        // Natural tail: fade out over the last 1s of the sample so it
        // doesn't end abruptly. This is how a wind player runs out of air.
        // Only applied OUTSIDE the sustain loop — the old code multiplied
        // this ramp into the loop region at the end of the file, which made
        // every loop pass fade out again.
        const double srcRate
            = current_->sampleRate > 0.0 ? current_->sampleRate : 44100.0;
        const int fadeStart = juce::jmax(0, len - (int) srcRate);
        const int stopAt = naturalEnd_ > 0
                               ? juce::jmin(naturalEnd_, len - 1)
                               : len - 1;
        const double edgeFade = juce::jmax(1.0, 0.03 * sampleRate_);

        // Pitch bend is the only pitch gesture. Fixed ±2 semitones, sampled
        // once per block: no synthetic vibrato or pitch envelope fighting
        // the recorded performance.
        const double bendSemis = perf_ != nullptr
                                     ? perf_->pitchBend.load() * 2.0
                                     : 0.0;
        const double ratioNow = ratio_ * std::exp2(bendSemis / 12.0);
        // Channel 0 holds the mono image made at load time (the same
        // signal the pitch detector measured).
        auto readAt = [&d, len](double p) -> float {
            if (p <= 0.0)
                return d.getSample(0, 0);
            const int i0 = (int) p;
            if (i0 >= len - 1)
                return d.getSample(0, len - 1);
            const float frac = (float) (p - (double) i0);
            return d.getSample(0, i0) * (1.f - frac)
                   + d.getSample(0, i0 + 1) * frac;
        };

        for (int i = 0; i < numSamples; ++i)
        {
            bool blending = false;
            double bpos = 0.0;
            if (loopActive_)
            {
                // Sustain: while held, wrap back to the loop body (the
                // crossfade already landed on loopStart + xfade).
                if (pos_ >= (double) loopEnd_)
                {
                    pos_ -= (double) (loopEnd_ - loopStart_ - xfade_);
                    if (releasing_)
                        loopActive_ = false;
                }
                if (loopActive_)
                {
                    const double blendStart
                        = (double) (loopEnd_ - xfade_);
                    if (pos_ >= blendStart)
                    {
                        blending = true;
                        bpos = (double) loopStart_ + (pos_ - blendStart);
                    }
                }
            }
            if (! loopActive_ && pos_ >= (double) stopAt)
            {
                // A decaying articulation (pizzicato, spiccato...) has run
                // out of sound even though the key is still down: stop it
                // instead of looping its silence.
                setKeyBit(false);
                active_ = false;
                clearCurrentNote();
                break;
            }
            float sm = readAt(pos_);
            if (blending)
            {
                const float t = juce::jlimit(
                    0.f, 1.f,
                    (float) ((pos_ - (double) (loopEnd_ - xfade_))
                             / (double) xfade_));
                const float b = readAt(bpos);
                if (xfadeEqualPower_)
                {
                    const int idx = juce::jlimit(
                        0, 4096, (int) (t * 4096.f + 0.5f));
                    sm = sm * g_crossfadeTable.cosv[idx]
                         + b * g_crossfadeTable.sinv[idx];
                }
                else
                    sm = sm * (1.f - t) + b * t;
            }
            else if (! loopActive_)
            {
                // Natural tail fade at the end of the recording, plus a
                // short fade right before the stop point (naturalEnd or the
                // end of the sample) so the voice never cuts in a click.
                float tail = 1.f;
                const int ip = (int) pos_;
                if (ip >= fadeStart)
                    tail = (float) (len - ip) / (float) (len - fadeStart);
                const double fadeLen = juce::jmin(
                    edgeFade, juce::jmax(1.0, (double) stopAt * 0.5));
                const double remain = (double) stopAt - pos_;
                if (remain < fadeLen)
                    tail *= (float) juce::jmax(0.0, remain / fadeLen);
                sm *= tail;
            }
            sm *= env_ * lvl * velocityGain_;
            for (int c = 0; c < out.getNumChannels(); ++c)
                out.addSample(c, startSample + i, sm);
            pos_ += ratioNow;
            // Only two envelope edges: a short attack to avoid a click and
            // the release when the key is lifted. The recording itself
            // supplies decay, sustain and vibrato.
            if (attacking_)
            {
                env_ += atkRate_;
                if (env_ >= 1.f)
                {
                    env_ = 1.f;
                    attacking_ = false;
                }
            }
            if (releasing_)
                env_ *= releaseCoef_;
            else if (shortMode_)
                env_ *= shortDecay_;
            if (env_ < 0.0005)
            {
                setKeyBit(false);
                active_ = false;
                clearCurrentNote();
                break;
            }
        }
    }

public:
    Snd pick(const SndList& sounds, int note, int vel) const
    {
        auto keyDist = [&](const Snd& s) {
            return s->keyLo <= note && note <= s->keyHi
                       ? 0
                       : (note < s->keyLo ? s->keyLo - note
                                          : note - s->keyHi);
        };

        // 1) Exact: key in range AND velocity layer matches.
        Snd best;
        int bestKey = 1 << 30;
        for (const auto& s : sounds)
        {
            if (note < s->keyLo || note > s->keyHi)
                continue;
            if (vel < s->velLo || vel > s->velHi)
                continue;
            const int d = keyDist(s);
            if (d < bestKey
                || (d == bestKey
                    && std::abs(s->rootNote - note)
                           < std::abs(best->rootNote - note)))
            {
                best = s;
                bestKey = d;
            }
        }
        if (best != nullptr)
        {
            // Round-robin among equal candidates.
            std::vector<Snd> same;
            for (const auto& s : sounds)
                if (s->keyLo == best->keyLo && s->keyHi == best->keyHi
                    && s->velLo == best->velLo && s->velHi == best->velHi
                    && s->rootNote == best->rootNote)
                    same.push_back(s);
            if (same.size() > 1)
            {
                // Shared per-note counter: a per-voice counter starts at 0
                // on every fresh voice, so repeated notes sung by different
                // voices restarted on the same take (machine-gun effect).
                const auto n = (std::uint32_t) same.size();
                const std::uint32_t tick =
                    rrCounters_ != nullptr
                        ? (*rrCounters_)[(size_t) (note & 127)].fetch_add(
                              1, std::memory_order_relaxed)
                        : (std::uint32_t) rr_++;
                best = same[(size_t) (tick % n)];
            }
            return best;
        }

        // 2) Fallback: nearest-key sample ignoring velocity — a sparse
        // dynamics layer beats silence.
        for (const auto& s : sounds)
        {
            const int d = keyDist(s);
            if (best == nullptr || d < bestKey)
            {
                best = s;
                bestKey = d;
            }
        }
        return best;
    }

public:
    void bind(TableRef* tables, const std::atomic<float>* level,
              std::atomic<std::uint64_t>* mask,
              const std::array<std::atomic<float>, 2>* adsr = nullptr,
              PerformanceParams* perf = nullptr,
              std::array<std::atomic<std::uint32_t>, 128>* rrCounters = nullptr)
    {
        tables_ = tables;
        level_ = level;
        mask_ = mask;
        adsr_ = adsr;
        perf_ = perf;
        rrCounters_ = rrCounters;
    }

private:
    void setKeyBit(bool on)
    {
        if (mask_ == nullptr || note_ < 36 || note_ >= 100)
            return;
        const std::uint64_t bit = 1ull << (note_ - 36);
        if (on)
            mask_->fetch_or(bit, std::memory_order_relaxed);
        else
            mask_->fetch_and(~bit, std::memory_order_relaxed);
    }
    double sampleRate_ = 48000.0;
    double pos_ = 0.0, ratio_ = 1.0;
    int loopStart_ = 0, loopEnd_ = 0, xfade_ = 0;
    int naturalEnd_ = -1;
    bool loopActive_ = false, xfadeEqualPower_ = false;
    bool shortMode_ = false;
    float shortDecay_ = 1.f;
    float env_ = 1.0f, releaseCoef_ = 0.999f;
    float atkRate_ = 0.f;
    bool attacking_ = false;
    const std::array<std::atomic<float>, 2>* adsr_ = nullptr;
    float stacDecay_ = 1.0f;
    TableRef* tables_ = nullptr;
    const std::atomic<float>* level_ = nullptr;
    std::atomic<std::uint64_t>* mask_ = nullptr;
    PerformanceParams* perf_ = nullptr;
    std::array<std::atomic<std::uint32_t>, 128>* rrCounters_ = nullptr;

    float velocity_ = 0.8f;
    float velocityGain_ = 1.f;
    SndList local_;
    Snd current_;
    int note_ = 60;
    mutable int rr_ = 0;
    bool active_ = false, releasing_ = false;
};

class EzOrqProcessor : public juce::AudioProcessor
{
public:
    static inline juce::SpinLock& liveLock()
    {
        static juce::SpinLock l;
        return l;
    }
    static inline std::vector<EzOrqProcessor*>& liveList()
    {
        static std::vector<EzOrqProcessor*> v;
        return v;
    }
    bool ready() const
    {
        return loadedProgram_.load(std::memory_order_relaxed)
               == pendingProgram_.load(std::memory_order_relaxed);
    }

    // Editors can outlive their processor if the host destroys the plugin
    // instance before the native window (project switches do exactly that).
    // The token is independent of the processor allocation, so a timer or a
    // queued parameter callback can check it without touching freed memory.
    std::shared_ptr<std::atomic<bool>> lifeToken() const { return life_; }

    EzOrqProcessor()
        : AudioProcessor(BusesProperties().withOutput(
              "Output", juce::AudioChannelSet::stereo(), true))
    {
        juce::StringArray names{ u8("— sin programas —") };
        auto programs = listPrograms();
        {
            const auto dirs = programsDirs();
            for (const auto& d : dirs)
            {
                const auto probe = d.getChildFile("Viento_Flute_Longs.json");
                std::fprintf(
                    stderr,
                    "[ezorq] ctor dir %s -> readdir=%ju exists=%d dir=%d\n",
                    d.getFullPathName().toRawUTF8(),
                    (unsigned long) d.findChildFiles(
                        juce::File::findFiles, false, "*.json")
                        .size(),
                    (int) probe.existsAsFile(), (int) d.isDirectory());
            }
        }
        std::fprintf(stderr, "[ezorq] ctor: %lu programas\n",
                     (unsigned long) programs.size());
        if (! programs.isEmpty())
            names = programs;

        program_ = new juce::AudioParameterChoice(
            juce::ParameterID{"prog", 1}, u8("Programa"), names, 0);
        addParameter(program_);
        lvl_ = new juce::AudioParameterFloat(
            juce::ParameterID{"lvl", 1}, u8("Nivel"),
            juce::NormalisableRange<float>(0.f, 2.f, 0.01f), 1.f);
        addParameter(lvl_);
        atk_ = new juce::AudioParameterFloat(
            juce::ParameterID{"atk", 1}, u8("Ataque"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 0.f);
        addParameter(atk_);
        rel_ = new juce::AudioParameterFloat(
            juce::ParameterID{"rel", 1}, u8("Release"),
            juce::NormalisableRange<float>(0.01f, 4.f, 0.01f, 0.3f), 0.15f);
        addParameter(rel_);
        // ---- Orchestral controls. Everything here maps to a real
        // performance decision: loudness, bow/breath force, room, and the
        // two envelope edges that prevent clicks. No modulation effects. ----
        velSens_ = new juce::AudioParameterFloat(
            juce::ParameterID{"vel", 1}, u8("Sensibilidad a velocidad"),
            juce::NormalisableRange<float>(0.f, 100.f, 0.1f), 65.f);
        addParameter(velSens_);
        expression_ = new juce::AudioParameterFloat(
            juce::ParameterID{"expr", 1}, u8("Expresión"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 1.f);
        addParameter(expression_);
        reverbMix_ = new juce::AudioParameterFloat(
            juce::ParameterID{"rmix", 1}, u8("Reverb"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 0.18f);
        addParameter(reverbMix_);
        reverbSize_ = new juce::AudioParameterFloat(
            juce::ParameterID{"rsize", 1}, u8("Tamaño de sala"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 0.68f);
        addParameter(reverbSize_);
        reverbDamp_ = new juce::AudioParameterFloat(
            juce::ParameterID{"rdamp", 1}, u8("Absorción"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 0.38f);
        addParameter(reverbDamp_);

        synth_.addSound(new AnySound());
        for (auto& c : rrCounter_)
            c.store(0, std::memory_order_relaxed);
        for (int v = 0; v < 16; ++v)
        {
            auto* voice = new OrqVoice();
            voice->bind(&tableRef_, &voiceLevel_, &activeMask_, &adsr_,
                        &perf_, &rrCounter_);
            synth_.addVoice(voice);
        }
        {
            juce::SpinLock::ScopedLockType lk(liveLock());
            liveList().push_back(this);
        }
        loader_ = std::thread([this] { loaderLoop(); });

        // Default to the string section (the heart of an orchestra), with
        // the flute as a fallback for libraries without violins. Tests can
        // override with setProbeProgram().
        const int probeIdx = g_probeProgram.load(std::memory_order_relaxed);
        bool chosen = false;
        if (probeIdx >= 0 && probeIdx < names.size())
        {
            pendingProgram_.store(probeIdx, std::memory_order_relaxed);
            program_->setValueNotifyingHost(
                program_->convertTo0to1((float) probeIdx));
            chosen = true;
        }
        auto chooseByName = [&](const juce::String& target) {
            for (int i = 0; i < names.size(); ++i)
                if (names[i] == target)
                {
                    pendingProgram_.store(i, std::memory_order_relaxed);
                    program_->setValueNotifyingHost(
                        program_->convertTo0to1((float) i));
                    return true;
                }
            return false;
        };
        if (! chosen)
            chosen = chooseByName("Cuerdas_Violins_Ensemble_Arco");
        if (! chosen)
            chosen = chooseByName("Cuerdas_Violins_Arco");
        if (! chosen)
            for (int i = 0; i < names.size(); ++i)
                if (names[i].containsIgnoreCase("Flute")
                    && names[i].containsIgnoreCase("Longs"))
                {
                    pendingProgram_.store(i, std::memory_order_relaxed);
                    program_->setValueNotifyingHost(
                        program_->convertTo0to1((float) i));
                    break;
                }
        // The default program loads synchronously in prepareToPlay (called
        // by reconcile/offline render — deterministic there); only LIVE
        // program changes load on a background thread.
    }

    std::atomic<int> loadedProgram_ { -1 };
    std::atomic<int> pendingProgram_ { 0 };
    std::atomic<bool> loading_ { false };
    std::shared_ptr<std::atomic<bool>> life_
        = std::make_shared<std::atomic<bool>>(true);
    std::atomic<float> voiceLevel_ { 0.9f };
    std::atomic<std::uint64_t> activeMask_ { 0 };
    std::atomic<int> rangeLo_ { -1 };
    std::atomic<int> rangeHi_ { -1 };
    // Keys 36..99 that have their OWN sample (bit = note-36).
    std::atomic<std::uint64_t> rootsMask_ { 0 };

    // Persistent loader thread: the ONLY place loadProgram runs.
    std::thread loader_;
    std::mutex loaderMutex_;
    std::condition_variable loaderCv_;
    bool loaderWake_ = false;
    bool loaderExit_ = false;

    ~EzOrqProcessor() override
    {
        if (life_ != nullptr)
            life_->store(false, std::memory_order_release);
        {
            juce::SpinLock::ScopedLockType lk(liveLock());
            std::erase(liveList(), this);
        }
        {
            std::lock_guard<std::mutex> lk(loaderMutex_);
            loaderExit_ = true;
            loaderWake_ = true;
        }
        loaderCv_.notify_one();
        if (loader_.joinable())
            loader_.join();
    }

    // Editor keyboard preview.
    void previewNote(int note, bool on)
    {
        if (on)
            synth_.noteOn(1, note, 0.8f);
        else
            synth_.noteOff(1, note, 0.8f, false);
    }

    void requestLoad(int index)
    {
        pendingProgram_.store(index, std::memory_order_relaxed);
        {
            std::lock_guard<std::mutex> lk(loaderMutex_);
            loaderWake_ = true;
        }
        loaderCv_.notify_one();
    }

    void loaderLoop()
    {
        for (;;)
        {
            bool exit = false;
            {
                std::unique_lock<std::mutex> lk(loaderMutex_);
                loaderCv_.wait(lk, [&] {
                    return loaderExit_
                           || loaderWake_
                                  && pendingProgram_.load()
                                         != loadedProgram_.load();
                });
                if (loaderExit_)
                    return;
                loaderWake_ = false;
            }
            const int want = pendingProgram_.load(std::memory_order_relaxed);
            if (want != loadedProgram_.load(std::memory_order_relaxed))
            {
                loading_.store(true, std::memory_order_release);
                loadProgram(want);
                loading_.store(false, std::memory_order_release);
            }
        }
    }

public:
    // ---- editor-facing state ----
    bool isLoading() const { return loading_.load(std::memory_order_relaxed); }
    int rangeLo() const { return rangeLo_.load(std::memory_order_relaxed); }
    int rangeHi() const { return rangeHi_.load(std::memory_order_relaxed); }
    std::vector<std::pair<int, int>> velocityRanges() const
    {
        const auto list = tableRef_.copy();
        std::vector<std::pair<int, int>> out;
        out.reserve(list.size());
        for (const auto& snd : list)
            out.emplace_back(snd->velLo, snd->velHi);
        return out;
    }
    std::vector<int> velocityTags() const
    {
        const auto list = tableRef_.copy();
        std::vector<int> out;
        out.reserve(list.size());
        for (const auto& snd : list)
            out.push_back(snd->velTag);
        return out;
    }
    std::uint64_t activeMask() const
    {
        return activeMask_.load(std::memory_order_relaxed);
    }
    std::uint64_t rootsMask() const
    {
        return rootsMask_.load(std::memory_order_relaxed);
    }
    juce::StringArray programNames() const { return listPrograms(); }
    int loadedIndex() const { return loadedProgram_.load(); }
    juce::AudioParameterChoice* programParam() { return program_; }
    juce::AudioParameterFloat* lvlParam() { return lvl_; }
    juce::AudioParameterFloat* atkParam() { return atk_; }
    juce::AudioParameterFloat* relParam() { return rel_; }
    juce::AudioParameterFloat* velSensParam() { return velSens_; }
    juce::AudioParameterFloat* expressionParam() { return expression_; }
    juce::AudioParameterFloat* reverbMixParam() { return reverbMix_; }
    juce::AudioParameterFloat* reverbSizeParam() { return reverbSize_; }
    juce::AudioParameterFloat* reverbDampParam() { return reverbDamp_; }
    juce::File programsFolder() const
    {
        const auto dirs = programsDirs();
        return dirs.empty() ? juce::File{} : dirs.front();
    }
    float midiBend() const { return perf_.pitchBend.load(); }
    float midiExpression() const
    {
        return perf_.expression.load();
    }

private:

    const juce::String getName() const override { return {"EZOrchestra"}; }
    bool acceptsMidi() const override { return true; }
    bool producesMidi() const override { return false; }
    double getTailLengthSeconds() const override { return 2.0; }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return {"Default"}; }
    void changeProgramName(int, const juce::String&) override {}

    void prepareToPlay(double sr, int) override
    {
        synth_.setCurrentPlaybackSampleRate(sr);
        reverb_.setSampleRate(sr > 0.0 ? sr : 48000.0);
        limiterGain_ = 1.f;
        // Decoding must NEVER run on the UI/audio threads (a program is
        // tens of MB of WAV): the loader thread does it.
        requestLoad(pendingProgram_.load());
    }
    void releaseResources() override { reverb_.reset(); }

    bool isBusesLayoutSupported(const BusesLayout& l) const override
    {
        return l.getMainInputChannelSet().isDisabled()
            && (l.getMainOutputChannelSet() == juce::AudioChannelSet::stereo()
                || l.getMainOutputChannelSet()
                       == juce::AudioChannelSet::mono());
    }

    void processBlock(juce::AudioBuffer<float>& buffer,
                      juce::MidiBuffer& midi) override
    {
        buffer.clear();
        // Live program changes reload OFF the audio/UI thread: the
        // persistent loader thread does it (requestLoad just nudges it).
        // The old detached-thread path ran loadProgram with no join — a
        // processor destroyed mid-load touched freed memory (SIGSEGV in
        // the offline audits).
        const int want = program_->getIndex();
        if (want != pendingProgram_.load(std::memory_order_relaxed))
            pendingProgram_.store(want, std::memory_order_relaxed);
        if (want != loadedProgram_.load(std::memory_order_relaxed))
            requestLoad(want);

        // MIDI performance controllers. CC1 (mod wheel) and CC11
        // (expression) both control orchestral dynamics; pitch wheel is a
        // fixed ±2 semitone bend. No CC is mapped to a modulation effect.
        for (const auto metadata : midi)
        {
            const auto m = metadata.getMessage();
            if (m.isController())
            {
                const auto cc = m.getControllerNumber();
                if (cc == 1 || cc == 11)
                {
                    const float norm =
                        juce::jlimit(0.f, 1.f,
                                     (float) m.getControllerValue() / 127.f);
                    perf_.expression.store(norm, std::memory_order_relaxed);
                }
            }
            else if (m.isPitchWheel())
                perf_.pitchBend.store(
                    juce::jlimit(-1.f, 1.f,
                                 (float) (m.getPitchWheelValue() - 8192)
                                     / 8192.f),
                    std::memory_order_relaxed);
        }

        perf_.velocitySensitivity.store(velSens_->get() / 100.f,
                                        std::memory_order_relaxed);
        const float expr = juce::jlimit(
            0.f, 1.f, expression_->get()
                          * perf_.expression.load(std::memory_order_relaxed));
        voiceLevel_.store(juce::jmax(0.f, lvl_->get()) * expr,
                          std::memory_order_relaxed);
        adsr_[0].store(atk_->get(), std::memory_order_relaxed);
        adsr_[1].store(rel_->get(), std::memory_order_relaxed);
        synth_.renderNextBlock(buffer, midi, 0, buffer.getNumSamples());

        // ---- Orchestral room. This is a real hall reverb, not a
        // modulation effect: it restores the space the close samples were
        // recorded without. ----
        const float mix = juce::jlimit(0.f, 1.f, reverbMix_->get());
        if (mix > 0.0001f && buffer.getNumChannels() > 0)
        {
            juce::Reverb::Parameters rp;
            rp.roomSize = juce::jlimit(0.f, 1.f, reverbSize_->get());
            rp.damping = juce::jlimit(0.f, 1.f, reverbDamp_->get());
            rp.wetLevel = mix;
            rp.dryLevel = 1.f - 0.35f * mix;
            rp.width = 1.f;
            rp.freezeMode = 0.f;
            reverb_.setParameters(rp);
            if (buffer.getNumChannels() >= 2)
                reverb_.processStereo(buffer.getWritePointer(0),
                                      buffer.getWritePointer(1),
                                      buffer.getNumSamples());
            else
                reverb_.processMono(buffer.getWritePointer(0),
                                    buffer.getNumSamples());
        }

        // Transparent peak limiter: chords and reverb tails must never
        // hard-clip the interface. Instant attack, slow release, no
        // waveshaping — this is safety headroom, not distortion.
        const int n = buffer.getNumSamples();
        const int channels = buffer.getNumChannels();
        for (int i = 0; i < n; ++i)
        {
            float peak = 0.f;
            for (int c = 0; c < channels; ++c)
                peak = juce::jmax(peak,
                                  std::abs(buffer.getSample(c, i)));
            const float target = peak > 0.98f ? 0.98f / peak : 1.f;
            if (target < limiterGain_)
                limiterGain_ = target;
            else
                limiterGain_ += (1.f - limiterGain_) * 0.0005f;
            limiterGain_ = juce::jlimit(0.f, 1.f, limiterGain_);
            for (int c = 0; c < channels; ++c)
                buffer.setSample(c, i,
                                 buffer.getSample(c, i) * limiterGain_);
        }
    }

    // ---- state: program name + orchestral controls ----
    void getStateInformation(juce::MemoryBlock& dest) override
    {
        juce::XmlElement x("EZORQ");
        x.setAttribute("prog", program_->getIndex());
        x.setAttribute("progname", program_->getCurrentChoiceName());
        x.setAttribute("lvl", lvl_->get());
        x.setAttribute("atk", atk_->get());
        x.setAttribute("rel", rel_->get());
        x.setAttribute("vel", velSens_->get());
        x.setAttribute("expr", expression_->get());
        x.setAttribute("rmix", reverbMix_->get());
        x.setAttribute("rsize", reverbSize_->get());
        x.setAttribute("rdamp", reverbDamp_->get());
        copyXmlToBinary(x, dest);
    }
    void setStateInformation(const void* data, int size) override
    {
        auto x = getXmlFromBinary(data, size);
        if (x == nullptr || x->getTagName() != "EZORQ")
            return;
        auto set = [](auto* p, double v) {
            p->setValueNotifyingHost(p->convertTo0to1((float) v));
        };

        // Prefer the program NAME. The library gained violins, so old
        // project files that stored only an index would otherwise load the
        // wrong instrument. The index remains a fallback for legacy files.
        int programIndex = x->getIntAttribute("prog", 0);
        const auto savedName = x->getStringAttribute("progname");
        if (savedName.isNotEmpty())
        {
            const int named = program_->choices.indexOf(savedName);
            if (named >= 0)
                programIndex = named;
        }
        program_->setValueNotifyingHost(program_->convertTo0to1(
            (float) juce::jlimit(
                0, juce::jmax(0, (int) program_->choices.size() - 1),
                programIndex)));

        set(lvl_, x->getDoubleAttribute("lvl", 1.0));
        set(atk_, x->getDoubleAttribute("atk", 0.0));
        set(rel_, x->getDoubleAttribute("rel", 0.15));
        set(velSens_, x->getDoubleAttribute("vel", 65.0));
        set(expression_, x->getDoubleAttribute("expr", 1.0));
        set(reverbMix_, x->getDoubleAttribute("rmix", 0.18));
        set(reverbSize_, x->getDoubleAttribute("rsize", 0.68));
        set(reverbDamp_, x->getDoubleAttribute("rdamp", 0.38));
    }

    juce::AudioProcessorEditor* createEditor() override;
    bool hasEditor() const override { return true; }

    friend class EzOrqEditor;

private:
    std::vector<juce::File> programsDirs() const
    {
        return programDirectories();
    }

    juce::File fileForProgram(const juce::String& name) const
    {
        for (const auto& dir : programsDirs())
        {
            const auto f = dir.getChildFile(name.replace(" ", "_") + ".json");
            if (f.existsAsFile())
                return f;
        }
        return {};
    }

    std::vector<juce::File> soundFilesForProgram(const juce::String& name) const
    {
        const auto f = fileForProgram(name);
        return f.existsAsFile() ? std::vector<juce::File>{ f }
                                : std::vector<juce::File>{};
    }

    juce::StringArray listPrograms() const
    {
        // RAW stems (underscores intact) — the editor parses family /
        // instrument / articulation back out of them.
        return availablePrograms();
    }

    void loadProgram(int index)
    {
        const auto names = listPrograms();
        if (index < 0 || index >= names.size())
        {
            std::fprintf(stderr, "[ezorq] loadProgram(%d) indice fuera (%d nombres)\n",
                         index, names.size());
            return;
        }
        const auto file = fileForProgram(names[index]);
        std::fprintf(stderr, "[ezorq] loadProgram(%d) -> %s (%lu bytes)\n",
                     index, file.getFullPathName().toRawUTF8(),
                     (unsigned long) file.getSize());

        // Global cache: decode+correct each program ONCE per process.
        // The live instance and every offline render source share it —
        // without this each render re-decoded ~1 GB of WAVs (and the
        // bounded waitProgramsLoaded expired mid-load: silent notes).
        {
            std::lock_guard<std::mutex> l(g_cacheMtx);
            const auto it = g_programCache.find(file.getFileName());
            if (it != g_programCache.end())
            {
                SndList copy = *it->second;
                tableRef_.publish(std::move(copy));
                loadedProgram_ = index;
                std::fprintf(stderr, "[ezorq] loadProgram(%d) cache\n", index);
                return;
            }
        }

        auto x = juce::parseXML(file);
        if (x == nullptr)
        {
            std::fprintf(stderr, "[ezorq] parseXML FALLO\n");
            return;
        }

        // Decode everything first, then swap atomically for the voices.
        const bool shortProgram
            = x->getBoolAttribute("short", false)
              || file.getFileNameWithoutExtension().endsWithIgnoreCase("_St");
        // Only genuinely sustained articulations may loop while held;
        // plucked/struck/staccato ones must die naturally.
        const bool allowLoop
            = ! shortProgram
              && articulationSustains(x->getStringAttribute("artic"),
                                      x->getStringAttribute("instrument"));
        SndList fresh;
        auto& formats = sharedFormats();

        struct Entry
        {
            int note, vel;
            OrqSound* sound;
        };
        std::vector<Entry> entries;

        if (auto* ss = x->getChildByName("samples"))
            for (auto* e : ss->getChildWithTagNameIterator("s"))
            {
                const juce::File f(e->getStringAttribute("f"));
                auto* reader = formats.createReaderFor(f);
                if (reader == nullptr)
                    continue;
                auto snd = std::make_shared<OrqSound>();
                snd->name = f.getFileName();
                snd->rootNote = e->getIntAttribute("n", 60);
                const auto kind = e->getStringAttribute("k", "d");
                snd->rootKind = kind.isNotEmpty() ? kind[0] : 'd';
                if (e->hasAttribute("v"))
                {
                    snd->velTagInJson = true;
                    snd->velTag = e->getIntAttribute("v", 100);
                    // JSON from the previous scanner collapsed Alpine `_vN`
                    // and SOFT/LOUD packs to v=100. Recover their real layers
                    // from the filename; files with no marker stay at 100.
                    if (snd->velTag == 100)
                    {
                        const int fromName = velocityTagFromStem(
                            f.getFileNameWithoutExtension());
                        if (fromName >= 0)
                            snd->velTag = fromName;
                    }
                }
                else if (e->hasAttribute("vel"))
                {
                    // Alternate/legacy schema that named the field `vel`.
                    snd->velTagInJson = true;
                    snd->velTag = e->getIntAttribute("vel", 100);
                }
                else
                {
                    // No stored tag: recover it from the filename dynamics
                    // (same parser as the scanner). If the name has none,
                    // grouping falls back to legacy count tiling below.
                    const int fromName =
                        velocityTagFromStem(f.getFileNameWithoutExtension());
                    snd->velTag = fromName >= 0 ? fromName : 100;
                    snd->velTagExplicit = fromName >= 0;
                }
                snd->velLo = snd->velTag - 16;
                snd->velHi = snd->velTag + 16;
                snd->rrKey = e->getStringAttribute("rr");
                snd->shortMode = shortProgram;
                // AudioBuffer::read does NOT resize the destination —
                // an unsized buffer reads 0 samples (silent instrument).
                const int fileCh = juce::jmax(
                    1, juce::jmin(2, (int) reader->numChannels));
                const int numFrames = (int) reader->lengthInSamples;
                snd->data = std::make_unique<juce::AudioBuffer<float>>(
                    fileCh, numFrames);
                reader->read(snd->data.get(), 0, numFrames, 0, true, true);
                if (fileCh > 1 && numFrames > 0)
                {
                    // One mono image from the start: pitch detection and
                    // playback both read channel 0. Leaving detection on the
                    // left channel while playback averaged L+R made a
                    // stereo sample measure one pitch and sound another.
                    float* d0 = snd->data->getWritePointer(0);
                    for (int c = 1; c < fileCh; ++c)
                    {
                        const float* dc = snd->data->getReadPointer(c);
                        for (int i = 0; i < numFrames; ++i)
                            d0[i] += dc[i];
                    }
                    const float inv = 1.0f / (float) fileCh;
                    for (int i = 0; i < numFrames; ++i)
                        d0[i] *= inv;
                }
                snd->sampleRate = reader->sampleRate;
                delete reader;
                // Trim head noise: field-recording samples start with room
                // tone of varying length — without this every note fires
                // late by a different amount and the rhythm falls apart.
                {
                    auto* d = snd->data.get();
                    float peak = 0.f;
                    for (int i = 0; i < d->getNumSamples(); ++i)
                        peak = juce::jmax(peak, std::abs(d->getSample(0, i)));
                    const float thr = peak * 0.05f;
                    int onset = 0;
                    while (onset < d->getNumSamples()
                           && std::abs(d->getSample(0, onset)) <= thr)
                        ++onset;
                    // Cap: never start so late the note has no body left.
                    snd->onset = juce::jlimit(
                        0, juce::jmax(0, d->getNumSamples() - 240),
                        onset - (int) (0.005 * snd->sampleRate));
                }
                entries.push_back({ snd->rootNote, snd->velLo, snd.get() });
                fresh.push_back(std::move(snd));
            }

        // ---- Root mapping: one decision per NOTE, not per sample --------
        // A sample library's filename may use a non-standard octave
        // convention (Alpine's basses write A1 for 110 Hz; its Trumpet 2
        // pack writes C0 for C4), a transposing convention, or a wrong
        // label. What matters is the TRUE pitch of each recording. Group
        // the velocity layers of the same nominal note, measure their pitch
        // (octave-folded, so one detector slip cannot move the group), and
        // give the whole group ONE root. A program-level shift absorbs a
        // systematic offset and the physical-range prior clamps octave
        // errors below the detector's reliable register.
        {
            const auto hzOfNote = [](int n) {
                return 440.0 * std::pow(2.0, (n - 69) / 12.0);
            };
            struct Measurement
            {
                double cont = 0.0;
                double covRatio = 1.0;
                bool valid = false;
            };
            std::map<OrqSound*, Measurement> meas;
            for (const auto& snd : fresh)
            {
                if (snd->data->getNumChannels() < 1
                    || snd->data->getNumSamples() < 4096)
                    continue;
                const double labelHz = hzOfNote(snd->rootNote);
                double covM = 0.0, covL = 0.0;
                const double hz = detectPitchHzEx(
                    snd->data->getReadPointer(0), snd->data->getNumSamples(),
                    snd->sampleRate, labelHz, &covM, &covL);
                if (hz <= 0.0)
                    continue;
                const double cont = 69.0 + 12.0 * std::log2(hz / 440.0);
                if (cont < 20.0 || cont > 110.0)
                    continue;
                const double covRatio =
                    covL > 1e-9 ? covM / covL : (covM > 1e-9 ? 99.0 : 1.0);
                meas[snd.get()] = { cont, covRatio, true };
            }

            // Group ONLY velocity layers from the same nominal note AND the
            // same source/notation kind. Mixing chromatic indexed takes with
            // named takes (or two libraries with different octave
            // conventions) under one label used to corrupt the root of the
            // whole group.
            std::map<std::string, std::vector<OrqSound*>> groups;
            for (const auto& snd : fresh)
            {
                const char kind = snd->rootKind;
                const auto src = sampleSourceKey(snd->name);
                // Detection-only takes have no trustworthy note label at
                // all (the scanner's old detection may have filed two
                // different pitches under the same integer). Keep each take
                // independent; named/indexed layers stay grouped.
                const auto key = std::string(1, kind) + "|"
                                 + src.toStdString() + "|"
                                 + juce::String(snd->rootNote).toStdString()
                                 + (kind == 'd' ? ("|" + snd->name.toStdString())
                                                : std::string());
                groups[key].push_back(snd.get());
            }

            struct Group
            {
                int label = 60;
                std::vector<OrqSound*> snds;
                double pitch = 60.0;
                int measuredNote = 60;
                bool measured = false;
                bool consistent = false;
                char kind = 'n';
                juce::String source;
                int srcIndex = -1;
            };
            std::vector<Group> gs;
            gs.reserve(groups.size());
            for (auto& [key, snds] : groups)
            {
                Group g;
                g.snds = snds;
                g.label = snds.front()->rootNote;
                g.kind = snds.front()->rootKind;
                g.source = sampleSourceKey(snds.front()->name);
                g.srcIndex = sampleNumberFromName(snds.front()->name);
                g.pitch = (double) g.label;
                g.measuredNote = g.label;
                std::vector<double> cts;
                for (auto* s : snds)
                {
                    const auto it = meas.find(s);
                    if (it != meas.end() && it->second.valid)
                        cts.push_back(it->second.cont);
                }
                if (! cts.empty())
                {
                    // Indexed chromatic packs already know their octave;
                    // fold detector octave slips back into the label's
                    // octave. Named/detected sources keep their measured
                    // octave: their filename octave is exactly what is not
                    // trusted.
                    if (g.kind == 'i')
                    {
                        std::vector<double> folded;
                        for (const double c : cts)
                            folded.push_back(
                                c - 12.0 * std::round((c - (double) g.label) / 12.0));
                        std::sort(folded.begin(), folded.end());
                        int bestStart = 0, bestCount = 0;
                        for (int i = 0; i < (int) folded.size(); ++i)
                        {
                            int j = i;
                            while (j < (int) folded.size()
                                   && folded[j] - folded[i] <= 0.75)
                                ++j;
                            if (j - i > bestCount)
                            {
                                bestCount = j - i;
                                bestStart = i;
                            }
                        }
                        g.pitch = folded[bestStart + bestCount / 2];
                        g.consistent =
                            bestCount * 2 > (int) folded.size();
                    }
                    else
                    {
                        std::sort(cts.begin(), cts.end());
                        int bestStart = 0, bestCount = 0;
                        for (int i = 0; i < (int) cts.size(); ++i)
                        {
                            int j = i;
                            while (j < (int) cts.size()
                                   && cts[j] - cts[i] <= 0.75)
                                ++j;
                            if (j - i > bestCount)
                            {
                                bestCount = j - i;
                                bestStart = i;
                            }
                        }
                        g.pitch = cts[bestStart + bestCount / 2];
                        g.consistent =
                            bestCount * 2 > (int) cts.size();
                    }
                    g.measuredNote =
                        juce::jlimit(12, 120, (int) std::lround(g.pitch));
                    g.measured = true;
                }
                gs.push_back(std::move(g));
            }

            // Source-family octave convention for named takes. Only a clear
            // majority (>=60%) overrides a single isolated detector octave
            // slip; irregular packs such as Trumpet 2 (two filename octave
            // conventions in the same folder) keep their direct measurements.
            std::map<std::string, int> sourceShift;
            {
                std::map<std::string, std::map<int, int>> votes;
                std::map<std::string, int> totals;
                for (const auto& g : gs)
                    if (g.kind == 'n' && g.measured && g.consistent)
                    {
                        const auto src = g.source.toStdString();
                        votes[src][g.measuredNote - g.label]++;
                        totals[src]++;
                    }
                for (const auto& [src, v] : votes)
                {
                    int bestCount = 0, bestDelta = 0;
                    for (const auto& [d, c] : v)
                        if (c > bestCount) { bestCount = c; bestDelta = d; }
                    if (totals[src] >= 2 && bestCount * 5 >= totals[src] * 3)
                        sourceShift[src] = bestDelta;
                }
            }

            // Physical register prior: a pack must stay inside the
            // instrument it claims to be.
            const auto instrumentLower =
                x->getStringAttribute("instrument").toLowerCase();
            const int priorLo = instrumentRangeLow(instrumentLower);
            const int priorHi = instrumentRangeHigh(instrumentLower);
            auto clampRegister = [&](int v) {
                if (priorLo >= 0)
                    while (v < priorLo - 5) v += 12;
                if (priorHi >= 0)
                    while (v > priorHi + 5) v -= 12;
                return juce::jlimit(12, 120, v);
            };

            std::map<std::string, std::map<int, int>> indexedRootByIndex;
            for (const auto& g : gs)
            {
                if (g.kind != 'i') continue;
                int root = g.label;
                if (g.measured && std::abs(g.measuredNote - g.label) <= 2)
                    root = g.measuredNote;
                if (g.srcIndex >= 0)
                    indexedRootByIndex[g.source.toStdString()][g.srcIndex] = root;
            }
            // Fill indexed outliers/gaps by neighbour interpolation when the
            // filename numbering is a true chromatic run (tremolo sidebands
            // can throw individual files far off).
            for (const auto& g : gs)
            {
                if (g.kind != 'i' || g.srcIndex < 0) continue;
                const bool accepted = g.measured
                                      && std::abs(g.measuredNote - g.label) <= 2;
                if (accepted) continue;
                const auto& m = indexedRootByIndex[g.source.toStdString()];
                auto itNext = m.lower_bound(g.srcIndex);
                auto itPrev = itNext;
                if (itPrev != m.begin()) --itPrev;
                if (itPrev != m.end() && itNext != m.end()
                    && itPrev->first != itNext->first)
                {
                    const int span = itNext->first - itPrev->first;
                    const int at = g.srcIndex - itPrev->first;
                    if (span > 0 && span <= 4)
                    {
                        const int v = (int) std::lround(
                            itPrev->second
                            + (double) (itNext->second - itPrev->second)
                                  * at / span);
                        indexedRootByIndex[g.source.toStdString()][g.srcIndex] = v;
                    }
                }
            }

            // Final root per group + per-sample fine tuning.
            int logShift = 0;
            for (auto& g : gs)
            {
                int final = g.label;
                if (g.kind == 'i')
                {
                    const auto& m = indexedRootByIndex[g.source.toStdString()];
                    if (g.srcIndex >= 0)
                    {
                        const auto it = m.find(g.srcIndex);
                        if (it != m.end()) final = it->second;
                    }
                    else if (g.measured
                             && std::abs(g.measuredNote - g.label) <= 2)
                        final = g.measuredNote;
                }
                else if (g.kind == 'n')
                {
                    const auto src = g.source.toStdString();
                    const auto sit = sourceShift.find(src);
                    const bool hasShift = sit != sourceShift.end();
                    const int expect = g.label + (hasShift ? sit->second : 0);
                    if (g.measured)
                    {
                        final = g.measuredNote;
                        if (hasShift && std::abs(final - expect) > 2)
                        {
                            bool layerNearExpect = false;
                            for (auto* s : g.snds)
                            {
                                const auto mit = meas.find(s);
                                if (mit != meas.end() && mit->second.valid
                                    && std::abs(mit->second.cont - expect) <= 2.5)
                                { layerNearExpect = true; break; }
                            }
                            // A lone outlier is a detector octave slip.
                            // For a multi-layer group keep direct when every
                            // layer consistently belongs to another
                            // (irregularly named) convention; when even one
                            // layer confirms the family convention, use it.
                            if (g.snds.size() == 1 || layerNearExpect)
                                final = expect;
                        }
                    }
                    else
                        final = expect;
                    if (hasShift) logShift = sit->second;
                }
                else // detected-only takes: measurement is the truth
                {
                    final = g.measured ? g.measuredNote : g.label;
                }
                final = clampRegister(final);
                for (auto* s : g.snds)
                {
                    int sRoot = final;
                    float tune = 0.f;
                    const auto it = meas.find(s);
                    if (it != meas.end() && it->second.valid)
                    {
                        const double cont =
                            it->second.cont
                            - 12.0
                                  * std::round(
                                      (it->second.cont - (double) final)
                                      / 12.0);
                        const double dev = cont - (double) final;
                        if (std::abs(dev) <= 1.0)
                        {
                            tune = (float) juce::jlimit(
                                -75.0, 75.0, ((double) final - cont) * 100.0);
                        }
                        else if (std::abs(dev) <= 2.25)
                        {
                            const int own = (int) std::lround(cont);
                            if (own != final)
                            {
                                sRoot = juce::jlimit(final - 2, final + 2, own);
                                tune = (float) juce::jlimit(
                                    -75.0, 75.0,
                                    ((double) sRoot - cont) * 100.0);
                            }
                        }
                    }
                    s->rootNote = sRoot;
                    s->tuneCents = tune;
                }
            }

            int lo = 127, hi = 0;
            for (const auto& snd : fresh)
            {
                lo = juce::jmin(lo, snd->rootNote);
                hi = juce::jmax(hi, snd->rootNote);
            }
            rangeLo_.store(fresh.empty() ? -1 : lo, std::memory_order_relaxed);
            rangeHi_.store(fresh.empty() ? -1 : hi, std::memory_order_relaxed);
            std::fprintf(stderr,
                         "[ezorq] mapa(%d): %zu grupos, %zu sonidos, "
                         "shift %+d, rango %d-%d\n",
                         index, gs.size(), fresh.size(), logShift, lo, hi);
        }

        // Envelope analysis (sustain loop inside the plateau + natural end
        // of the first note) needs the FINAL root note and tuning of every
        // sample. Done once per program (results are cached with it).
        for (const auto& snd : fresh)
            analyseSampleEnvelope(*snd, allowLoop);

        // Key ranges: per UNIQUE root note, now that every root is FINAL —
        // the trigger zone follow the true pitch of the recording. Keeping
        // zones on the filename label made the sampler stretch the wrong
        // sample by up to three octaves: correct pitch, wrong timbre.
        for (auto& e : entries)
            e.note = e.sound->rootNote;
        std::sort(entries.begin(), entries.end(),
                  [](const Entry& a, const Entry& b) {
                      if (a.note != b.note)
                          return a.note < b.note;
                      return a.vel < b.vel;
                  });
        {
            size_t i = 0;
            while (i < entries.size())
            {
                size_t j = i;
                while (j < entries.size() && entries[j].note == entries[i].note)
                    ++j;
                const int lo = i == 0
                                   ? 0
                                   : (entries[i - 1].note + entries[i].note) / 2 + 1;
                const int hi = j == entries.size()
                                   ? 127
                                   : (entries[i].note + entries[j].note) / 2;
                for (size_t k = i; k < j; ++k)
                {
                    entries[k].sound->keyLo = lo;
                    entries[k].sound->keyHi = hi;
                }
                i = j;
            }
        }

        // Loudness normalization: field-recording packs sit at wildly
        // different levels (Alpine flutes peak at -34 dB). Scale the whole
        // program to 0.5 peak, preserving relative dynamics.
        {
            float peak = 0.f;
            for (const auto& snd : fresh)
                for (int c = 0; c < snd->data->getNumChannels(); ++c)
                    for (int i = 0; i < snd->data->getNumSamples(); ++i)
                        peak = juce::jmax(
                            peak, std::abs(snd->data->getSample(c, i)));
            if (peak > 0.0001f)
            {
                const float g = 0.5f / peak;
                for (const auto& snd : fresh)
                    snd->data->applyGain(g);
                std::fprintf(stderr, "[ezorq] normalizado x%.1f (peak %.4f)\n",
                             g, peak);
            }
        }

        // Velocity layers must TILE 0..127 per root note — packs ship sparse
        // dynamics (pp=24, ff=120) and a velocity in the gap (e.g. 100)
        // matches NO layer: silent notes.
        //
        // Group by the dynamics label, not by sample count: several takes
        // with the same label are round-robin alternatives of ONE layer.
        // Counting them as separate layers made repeated notes alternate
        // between a soft and a loud take ("phantom round-robin") instead of
        // varying timbre with real dynamics.
        {
            size_t i = 0;
            while (i < entries.size())
            {
                size_t j = i;
                while (j < entries.size() && entries[j].note == entries[i].note)
                    ++j;
                bool anyJsonTag = false, anyUnexplicit = false;
                for (size_t k = i; k < j; ++k)
                {
                    if (entries[k].sound->velTagInJson)
                        anyJsonTag = true;
                    if (! entries[k].sound->velTagExplicit)
                        anyUnexplicit = true;
                }
                // Only a note whose entries carry NO stored JSON tag and
                // include entries with no name-derived tag is truly legacy.
                // If any entry came with `v`/`vel`, mixed metadata must not
                // override the explicit tags with count-based tiling.
                if (! anyJsonTag && anyUnexplicit)
                {
                    // Old JSON without any dynamics metadata: preserve the
                    // previous count-based layer tiling.
                    const size_t layers = j - i;
                    for (size_t k = i; k < j; ++k)
                    {
                        entries[k].sound->velLo =
                            (int) (((k - i) * 128) / layers);
                        entries[k].sound->velHi =
                            (int) ((((k - i) + 1) * 128) / layers) - 1;
                    }
                }
                else
                {
                    std::vector<int> tags;
                    tags.reserve(j - i);
                    for (size_t k = i; k < j; ++k)
                        tags.push_back(entries[k].sound->velTag);
                    std::sort(tags.begin(), tags.end());
                    tags.erase(std::unique(tags.begin(), tags.end()),
                               tags.end());
                    const int layers = (int) tags.size();
                    for (size_t k = i; k < j; ++k)
                    {
                        auto* snd = entries[k].sound;
                        const int rank = (int) (std::lower_bound(
                                                    tags.begin(), tags.end(),
                                                    snd->velTag)
                                                - tags.begin());
                        snd->velLo = (rank * 128) / layers;
                        snd->velHi = (((rank + 1) * 128) / layers) - 1;
                    }
                }
                i = j;
            }
        }

        {
            std::lock_guard<std::mutex> l(g_cacheMtx);
            g_programCache[file.getFileName()]
                = std::make_shared<const SndList>(fresh);
        }
        // Old sounds stay alive (shared_ptr) until no voice uses them.
        tableRef_.publish(std::move(fresh));
        loadedProgram_ = index;
    }

    juce::AudioParameterChoice* program_ = nullptr;
    juce::AudioParameterFloat* lvl_ = nullptr;
    juce::AudioParameterFloat* atk_ = nullptr;
    juce::AudioParameterFloat* rel_ = nullptr;
    std::array<std::atomic<float>, 2> adsr_ { { 0.f, 0.15f } };

    PerformanceParams perf_;
    // Round-robin tick per MIDI note, shared by all voices so repeated
    // notes rotate takes even when the synthesizer hands them to a
    // different voice each time.
    std::array<std::atomic<std::uint32_t>, 128> rrCounter_ {};
    juce::Synthesiser synth_;
    TableRef tableRef_;
    juce::Reverb reverb_;
    float limiterGain_ = 1.f;
    juce::AudioParameterFloat* velSens_ = nullptr;
    juce::AudioParameterFloat* expression_ = nullptr;
    juce::AudioParameterFloat* reverbMix_ = nullptr;
    juce::AudioParameterFloat* reverbSize_ = nullptr;
    juce::AudioParameterFloat* reverbDamp_ = nullptr;
};

// ---- Editor: professional orchestral instrument UI ------------------------
// Palette: charcoal blue panels, aged-brass accents, mint for performance
// feedback. The layout is deliberately instrument-like: library on the
// left, the big pitch gesture in the middle, voice shaping on the right.
namespace ui {
static const juce::Colour bg        { 0xff0a0f14 };
static const juce::Colour panel     { 0xff101820 };
static const juce::Colour panel2    { 0xff16222c };
static const juce::Colour panel3    { 0xff1b2a35 };
static const juce::Colour line      { 0xff253642 };
static const juce::Colour text      { 0xffe7eef4 };
static const juce::Colour muted     { 0xff8ba0af };
static const juce::Colour gold      { 0xffe9b872 };
static const juce::Colour mint      { 0xff75e0c2 };
static const juce::Colour blue      { 0xff78aaf7 };
static const juce::Colour coral     { 0xffe88973 };
} // namespace ui

struct ProgramRef
{
    juce::String family, instrument, artic;
    int index = -1;
};

// Parses "Family_Instrument_Artic" (first _ and last _ are separators).
ProgramRef parseProgramName(const juce::String& name)
{
    ProgramRef r;
    const int first = name.indexOf("_");
    const int last = name.lastIndexOf("_");
    if (first < 0 || last <= first)
    {
        r.family = name;
        return r;
    }
    r.family = name.substring(0, first);
    r.instrument = name.substring(first + 1, last);
    r.artic = name.substring(last + 1);
    return r;
}

static juce::String prettyName(juce::String value)
{
    return value.replace("_", " ").trim();
}

// ---- Look and feel ---------------------------------------------------------
class OrqLookAndFeel : public juce::LookAndFeel_V4
{
public:
    OrqLookAndFeel()
    {
        setColour(juce::Slider::rotarySliderFillColourId, ui::gold);
        setColour(juce::Slider::rotarySliderOutlineColourId, ui::line);
        setColour(juce::Slider::thumbColourId, ui::text);
        setColour(juce::TextButton::buttonColourId, ui::panel2);
        setColour(juce::TextButton::buttonOnColourId, ui::gold);
        setColour(juce::TextButton::textColourOffId, ui::muted);
        setColour(juce::TextButton::textColourOnId, ui::bg);
        setColour(juce::ComboBox::backgroundColourId, ui::panel2);
        setColour(juce::ComboBox::outlineColourId, ui::line);
        setColour(juce::ComboBox::textColourId, ui::text);
        setColour(juce::PopupMenu::backgroundColourId, ui::panel2);
        setColour(juce::PopupMenu::textColourId, ui::text);
        setColour(juce::ScrollBar::thumbColourId, ui::line.brighter(0.25f));
        setColour(juce::ScrollBar::backgroundColourId, juce::Colours::transparentBlack);
    }

    void drawRotarySlider(juce::Graphics& g, int x, int y, int width,
                          int height, float pos, float startAngle,
                          float endAngle, juce::Slider& slider) override
    {
        const auto bounds = juce::Rectangle<int>(x, y, width, height)
                                .toFloat().reduced(4.f);
        const float radius = juce::jmin(bounds.getWidth(),
                                        bounds.getHeight()) * 0.5f;
        const auto centre = bounds.getCentre();
        const float angle = startAngle + pos * (endAngle - startAngle);
        const auto accent = slider.findColour(
            juce::Slider::rotarySliderFillColourId);

        juce::Path track;
        track.addCentredArc(centre.x, centre.y, radius, radius, 0.f,
                            startAngle, endAngle, true);
        g.setColour(ui::line);
        g.strokePath(track, juce::PathStrokeType(2.4f,
            juce::PathStrokeType::curved, juce::PathStrokeType::rounded));

        juce::Path value;
        value.addCentredArc(centre.x, centre.y, radius, radius, 0.f,
                            startAngle, angle, true);
        g.setColour(accent);
        g.strokePath(value, juce::PathStrokeType(2.6f,
            juce::PathStrokeType::curved, juce::PathStrokeType::rounded));

        const auto body = juce::Rectangle<float>(
            centre.x - radius * 0.68f, centre.y - radius * 0.68f,
            radius * 1.36f, radius * 1.36f);
        juce::ColourGradient gradient(ui::panel3.brighter(0.10f),
                                      body.getTopLeft(),
                                      ui::panel2.darker(0.15f),
                                      body.getBottomRight(), false);
        g.setGradientFill(gradient);
        g.fillEllipse(body);
        g.setColour(ui::line.brighter(0.10f));
        g.drawEllipse(body, 1.f);

        juce::Path pointer;
        pointer.startNewSubPath(centre);
        pointer.lineTo(centre.x + std::cos(angle - juce::MathConstants<float>::halfPi)
                                      * radius * 0.54f,
                       centre.y + std::sin(angle - juce::MathConstants<float>::halfPi)
                                      * radius * 0.54f);
        g.setColour(accent);
        g.strokePath(pointer, juce::PathStrokeType(
                          1.8f, juce::PathStrokeType::curved,
                          juce::PathStrokeType::rounded));
        g.setColour(accent.brighter(0.65f));
        g.fillEllipse(centre.x - 2.0f, centre.y - 2.0f, 4.0f, 4.0f);
    }

    void drawButtonBackground(juce::Graphics& g, juce::Button& b,
                              const juce::Colour& background,
                              bool highlighted, bool down) override
    {
        auto area = b.getLocalBounds().toFloat().reduced(0.5f);
        const bool on = b.getToggleState();
        auto fill = on ? ui::gold : background;
        if (down) fill = fill.brighter(0.12f);
        else if (highlighted) fill = fill.brighter(0.07f);
        g.setColour(fill);
        g.fillRoundedRectangle(area, 5.f);
        g.setColour(on ? ui::gold.brighter(0.25f) : ui::line);
        g.drawRoundedRectangle(area, 5.f, 1.f);
    }

    void drawToggleButton(juce::Graphics& g, juce::ToggleButton& b,
                          bool highlighted, bool down) override
    {
        auto area = b.getLocalBounds().toFloat().reduced(0.5f);
        const bool on = b.getToggleState();
        g.setColour(on ? ui::gold.withAlpha(0.18f) : ui::panel2);
        g.fillRoundedRectangle(area, 5.f);
        g.setColour(on ? ui::gold : ui::line);
        g.drawRoundedRectangle(area, 5.f, 1.f);
        auto dot = area.removeFromLeft(22.f).reduced(6.f);
        g.setColour(on ? ui::gold : ui::muted);
        g.fillEllipse(dot);
        g.setColour(on ? ui::bg : ui::muted);
        g.setFont(juce::FontOptions(10.0f).withStyle("Bold"));
        g.drawText(b.getButtonText(), area.reduced(3.f, 0.f),
                   juce::Justification::centredLeft);
        juce::ignoreUnused(highlighted, down);
    }

    juce::Font getTextButtonFont(juce::TextButton&, int height) override
    {
        return juce::FontOptions(juce::jmin(12.0f, (float) height * 0.52f))
            .withStyle("Bold");
    }
};

// ---- Small widgets ---------------------------------------------------------
class Card : public juce::Component
{
public:
    Card(juce::String title, juce::Colour accent)
        : title_(std::move(title)), accent_(accent) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat().reduced(0.5f);
        g.setColour(ui::panel);
        g.fillRoundedRectangle(r, 9.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(r, 9.f, 1.f);

        g.setColour(accent_.withAlpha(0.85f));
        g.fillRoundedRectangle(r.getX() + 13.f, r.getY() + 12.f, 3.f, 13.f,
                               1.5f);
        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(10.5f).withStyle("Bold"));
        g.drawText(title_, getLocalBounds().reduced(24, 0)
                              .removeFromTop(34),
                   juce::Justification::centredLeft);
    }

private:
    juce::String title_;
    juce::Colour accent_;
};

class Knob : public juce::Component
{
public:
    Knob()
    {
        addAndMakeVisible(slider_);
        slider_.setSliderStyle(juce::Slider::RotaryHorizontalVerticalDrag);
        slider_.setTextBoxStyle(juce::Slider::NoTextBox, false, 0, 0);
        slider_.setMouseDragSensitivity(180);
        slider_.setColour(juce::Slider::rotarySliderFillColourId, accent_);
        slider_.setColour(juce::Slider::rotarySliderOutlineColourId, ui::line);
        slider_.onValueChange = [this] {
            refreshValueText();
            if (onChange_)
                onChange_((float) slider_.getValue());
        };
        slider_.onDragStart = [this] {
            if (onDragStart_)
                onDragStart_();
        };
        slider_.onDragEnd = [this] {
            if (onDragEnd_)
                onDragEnd_();
        };
    }

    void setTitle(juce::String title)
    {
        title_ = std::move(title);
        repaint();
    }
    void setAccent(juce::Colour accent)
    {
        accent_ = accent;
        slider_.setColour(juce::Slider::rotarySliderFillColourId, accent_);
        repaint();
    }
    void setRange(double lo, double hi, double step, double skew)
    {
        slider_.setRange(lo, hi, step > 0.0 ? step : 0.001);
        if (skew > 0.0 && skew != 1.0)
            slider_.setSkewFactor(skew);
    }
    void setValue(double value, bool notify = false)
    {
        slider_.setValue(value, notify ? juce::sendNotificationSync
                                       : juce::dontSendNotification);
        refreshValueText();
    }
    double getValue() const { return slider_.getValue(); }
    void setDecimals(int decimals) { decimals_ = decimals; refreshValueText(); }
    void setSuffix(juce::String suffix)
    {
        suffix_ = std::move(suffix);
        refreshValueText();
    }
    void setFormat(std::function<juce::String(double)> format)
    {
        format_ = std::move(format);
        refreshValueText();
    }
    void setOnChange(std::function<void(float)> callback)
    {
        onChange_ = std::move(callback);
    }
    void setOnDragStart(std::function<void()> callback)
    {
        onDragStart_ = std::move(callback);
    }
    void setOnDragEnd(std::function<void()> callback)
    {
        onDragEnd_ = std::move(callback);
    }

    void paint(juce::Graphics& g) override
    {
        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(9.0f).withStyle("Bold"));
        g.drawText(title_.toUpperCase(), getLocalBounds().removeFromTop(12),
                   juce::Justification::centred);
        g.setColour(accent_);
        g.setFont(juce::FontOptions(10.0f).withStyle("Bold"));
        g.drawText(valueText_, getLocalBounds().removeFromBottom(13),
                   juce::Justification::centred);
    }

    void resized() override
    {
        slider_.setBounds(getLocalBounds().withTrimmedTop(11)
                              .withTrimmedBottom(13).reduced(2));
    }

private:
    void refreshValueText()
    {
        auto value = slider_.getValue();
        if (std::abs(value) < 0.0005)
            value = 0.0;
        valueText_ = format_ ? format_(value)
                             : juce::String(value, decimals_) + suffix_;
        repaint();
    }

    juce::Slider slider_;
    juce::String title_, valueText_, suffix_;
    juce::Colour accent_ { ui::gold };
    int decimals_ = 2;
    std::function<juce::String(double)> format_;
    std::function<void(float)> onChange_;
    std::function<void()> onDragStart_, onDragEnd_;

    friend class EzOrqEditor;
    friend class EnvelopeCanvas;
};

static juce::String uiText(const char* s)
{
    return juce::String::fromUTF8(s);
}

// Orchestral hall visual. The old Pitch Lab plotted modulation gestures;
// this plots the space around the instrument instead: a source on stage,
// early reflections and a decaying tail. Values come from the reverb
// parameters, so the drawing follows automation.
class RoomView : public juce::Component
{
public:
    explicit RoomView(ezorq::EzOrqProcessor& proc) : proc_(proc) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(ui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto plot = getPlot();
        const float mix = proc_.reverbMixParam()->get();
        const float size = proc_.reverbSizeParam()->get();
        const float damp = proc_.reverbDampParam()->get();

        // Simple stage perspective: a floor and a back wall. It gives the
        // controls a musical reference instead of a synth-style graph.
        g.setColour(ui::line.withAlpha(0.45f));
        for (int i = 1; i <= 5; ++i)
        {
            const float y = plot.getY() + plot.getHeight() * i / 6.f;
            g.drawHorizontalLine((int) y, plot.getX(), plot.getRight());
        }
        for (int i = 1; i < 6; ++i)
        {
            const float x = plot.getX() + plot.getWidth() * i / 6.f;
            g.drawLine(x, plot.getY(), plot.getX() + plot.getWidth() * 0.5f,
                       plot.getBottom(), 0.6f);
        }

        const auto source = juce::Point<float>(
            plot.getX() + plot.getWidth() * 0.20f,
            plot.getCentreY() + plot.getHeight() * 0.06f);

        // Reverb tail: the number of visible reflections grows with room
        // size, their opacity with mix, and damping shortens the tail.
        const int reflections = 3 + juce::roundToInt(size * 7.f);
        for (int i = 0; i < reflections; ++i)
        {
            const float t = (float) i / (float) juce::jmax(1, reflections - 1);
            const float radius = plot.getWidth()
                                 * (0.10f + 0.38f * size)
                                 * (0.55f + 0.85f * t);
            const float fade = (1.f - t) * (1.f - 0.55f * damp);
            g.setColour(ui::gold.withAlpha(0.34f * mix * fade));
            g.drawEllipse(source.x - radius, source.y - radius * 0.55f,
                          radius * 2.f, radius * 1.10f, 1.2f);
        }

        g.setColour(ui::gold.withAlpha(0.18f));
        g.fillEllipse(source.x - 11.f, source.y - 11.f, 22.f, 22.f);
        g.setColour(ui::gold);
        g.fillEllipse(source.x - 4.f, source.y - 4.f, 8.f, 8.f);

        g.setColour(ui::text);
        g.setFont(juce::FontOptions(9.0f).withStyle("Bold"));
        g.drawText(uiText("FUENTE"),
                   (int) source.x - 24, (int) source.y + 14, 48, 14,
                   juce::Justification::centred);
        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(8.5f));
        g.drawText(uiText("SALA  ") + juce::String(juce::roundToInt(size * 100.f))
                       + uiText("%   ·   MEZCLA  ")
                       + juce::String(juce::roundToInt(mix * 100.f))
                       + uiText("%   ·   ABSORCIÓN  ")
                       + juce::String(juce::roundToInt(damp * 100.f)) + "%",
                   12, 8, getWidth() - 24, 14,
                   juce::Justification::centredRight);
    }

private:
    juce::Rectangle<float> getPlot() const
    {
        return getLocalBounds().toFloat().reduced(14.f)
            .withTrimmedTop(20.f).withTrimmedBottom(12.f);
    }
    ezorq::EzOrqProcessor& proc_;
};

// Dynamic response: how MIDI velocity becomes loudness. This is the
// central control for an orchestral performance, so it gets the space that
// used to be occupied by the pitch-modulation gesture.
class DynamicsView : public juce::Component
{
public:
    explicit DynamicsView(ezorq::EzOrqProcessor& proc) : proc_(proc) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(ui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto plot = getPlot();
        const float sens = juce::jlimit(
            0.f, 1.f, proc_.velSensParam()->get() / 100.f);
        const float expr = juce::jlimit(
            0.f, 1.f, proc_.expressionParam()->get());

        g.setColour(ui::line.withAlpha(0.5f));
        for (int i = 1; i < 4; ++i)
        {
            g.drawVerticalLine(
                (int) (plot.getX() + plot.getWidth() * i / 4.f),
                plot.getY(), plot.getBottom());
            g.drawHorizontalLine(
                (int) (plot.getY() + plot.getHeight() * i / 4.f),
                plot.getX(), plot.getRight());
        }

        juce::Path curve;
        for (int i = 0; i <= 96; ++i)
        {
            const float v = (float) i / 96.f;
            const float gain = ((1.f - sens) + sens * std::pow(v, 1.35f))
                               * expr;
            const float x = plot.getX() + v * plot.getWidth();
            const float y = plot.getBottom() - gain * plot.getHeight();
            if (i == 0)
                curve.startNewSubPath(x, y);
            else
                curve.lineTo(x, y);
        }
        juce::Path fill(curve);
        fill.lineTo(plot.getRight(), plot.getBottom());
        fill.lineTo(plot.getX(), plot.getBottom());
        fill.closeSubPath();
        g.setColour(ui::mint.withAlpha(0.12f));
        g.fillPath(fill);
        g.setColour(ui::mint);
        g.strokePath(curve, juce::PathStrokeType(
                               2.2f, juce::PathStrokeType::curved,
                               juce::PathStrokeType::rounded));

        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(8.5f));
        g.drawText(uiText("SUAVE"), (int) plot.getX(), (int) plot.getBottom() + 2,
                   50, 12, juce::Justification::centredLeft);
        g.drawText(uiText("FUERTE"), (int) plot.getRight() - 50,
                   (int) plot.getBottom() + 2, 50, 12,
                   juce::Justification::centredRight);
        g.drawText(uiText("VELOCIDAD → VOLUMEN"),
                   12, 8, getWidth() - 24, 14,
                   juce::Justification::centredLeft);
        g.setColour(ui::text);
        g.setFont(juce::FontOptions(9.0f).withStyle("Bold"));
        g.drawText(juce::String(juce::roundToInt(sens * 100.f))
                       + uiText("% sens · ")
                       + juce::String(juce::roundToInt(expr * 100.f))
                       + uiText("% expr"),
                   12, 8, getWidth() - 24, 14,
                   juce::Justification::centredRight);
    }

private:
    juce::Rectangle<float> getPlot() const
    {
        return getLocalBounds().toFloat().reduced(14.f)
            .withTrimmedTop(24.f).withTrimmedBottom(20.f);
    }
    ezorq::EzOrqProcessor& proc_;
};

class EnvelopeCanvas : public juce::Component
{
public:
    explicit EnvelopeCanvas(ezorq::EzOrqProcessor& proc) : proc_(proc) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(ui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto plot = getPlot();
        const float a = juce::jmax(0.001f, proc_.atkParam()->get());
        const float rel = juce::jmax(0.005f, proc_.relParam()->get());
        // The recording supplies its own decay and sustain. The envelope
        // only shows the two edges we actually apply: fade-in and release.
        const float total = a + 0.35f + rel;
        const float aw = a / total * plot.getWidth();
        const float rw = rel / total * plot.getWidth();
        const float top = plot.getY() + 3.f;

        g.setColour(ui::line.withAlpha(0.45f));
        for (int i = 1; i < 4; ++i)
            g.drawVerticalLine((int) (plot.getX() + plot.getWidth() * i / 4.f),
                               plot.getY(), plot.getBottom());
        g.setColour(ui::muted.withAlpha(0.45f));
        g.drawHorizontalLine((int) plot.getBottom(), plot.getX(),
                             plot.getRight());

        juce::Path path;
        path.startNewSubPath(plot.getX(), plot.getBottom());
        path.lineTo(plot.getX() + aw, top);
        path.lineTo(plot.getRight() - rw, top);
        path.quadraticTo(plot.getRight() - rw * 0.35f,
                         plot.getBottom() - (plot.getBottom() - top) * 0.18f,
                         plot.getRight(), plot.getBottom());

        juce::Path fill(path);
        fill.lineTo(plot.getRight(), plot.getBottom());
        fill.lineTo(plot.getX(), plot.getBottom());
        fill.closeSubPath();
        g.setColour(ui::gold.withAlpha(0.12f));
        g.fillPath(fill);
        g.setColour(ui::gold);
        g.strokePath(path, juce::PathStrokeType(
                              2.1f, juce::PathStrokeType::curved,
                              juce::PathStrokeType::rounded));

        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(8.5f));
        g.drawText("ATAQUE", (int) plot.getX(), (int) plot.getBottom() + 2,
                   60, 12, juce::Justification::centredLeft);
        g.drawText("RELEASE", (int) plot.getRight() - 60,
                   (int) plot.getBottom() + 2, 60, 12,
                   juce::Justification::centredRight);
    }

private:
    juce::Rectangle<float> getPlot() const
    {
        return getLocalBounds().toFloat().reduced(12.f)
            .withTrimmedTop(8.f).withTrimmedBottom(16.f);
    }
    ezorq::EzOrqProcessor& proc_;
};

// ---- Keyboard --------------------------------------------------------------
class PianoKeys : public juce::Component
{
public:
    explicit PianoKeys(ezorq::EzOrqProcessor& proc) : proc_(proc)
    {
        setMouseCursor(juce::MouseCursor::PointingHandCursor);
    }

    ~PianoKeys() override
    {
        if (previewing_ >= 0)
            proc_.previewNote(previewing_, false);
    }

    void paint(juce::Graphics& g) override
    {
        const float w = (float) getWidth();
        const float h = (float) getHeight();
        constexpr int kLo = 36, kHi = 107;

        const int rlo = proc_.rangeLo(), rhi = proc_.rangeHi();
        const std::uint64_t mask = proc_.activeMask();
        const std::uint64_t roots = proc_.rootsMask();
        auto lit = [&](int n) {
            return n >= 36 && n < 100 && (mask & (1ull << (n - 36))) != 0;
        };
        auto hasOwn = [&](int n) {
            return n >= 36 && n < 100 && (roots & (1ull << (n - 36))) != 0;
        };
        auto inRange = [&](int n) {
            return rlo >= 0 && n >= rlo && n <= rhi;
        };

        const int whiteCount = whiteKeysBelow(kHi + 1);
        const float ww = w / (float) whiteCount;
        const float bw = ww * 0.62f;

        g.setColour(ui::panel2);
        g.fillRoundedRectangle(getLocalBounds().toFloat(), 7.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(getLocalBounds().toFloat(), 7.f, 1.f);

        // White keys.
        int wi = 0;
        for (int n = kLo; n <= kHi; ++n)
        {
            if (juce::MidiMessage::isMidiNoteBlack(n))
                continue;
            auto base = inRange(n) ? juce::Colour(0xffdfe6ec)
                                   : juce::Colour(0xff737d87);
            if (! hasOwn(n) && inRange(n))
                base = juce::Colour(0xffb5bec8);
            if (lit(n))
                base = ui::gold;
            const auto key = juce::Rectangle<float>(
                wi * ww + 0.5f, 9.f, ww - 1.f, h - 10.f);
            juce::ColourGradient grad(base.brighter(0.06f), key.getTopLeft(),
                                      base.darker(0.12f), key.getBottomLeft(),
                                      false);
            g.setGradientFill(grad);
            g.fillRoundedRectangle(key, 2.5f);
            g.setColour(ui::bg.withAlpha(0.55f));
            g.drawRoundedRectangle(key, 2.5f, 0.6f);
            if (hasOwn(n) && inRange(n))
            {
                g.setColour(ui::gold.withAlpha(0.85f));
                g.fillEllipse(key.getCentreX() - 1.5f, key.getBottom() - 9.f,
                              3.f, 3.f);
            }
            if (n % 12 == 0)
            {
                g.setColour(inRange(n) ? ui::muted.darker(0.30f)
                                       : ui::muted.withAlpha(0.55f));
                g.setFont(juce::FontOptions(7.5f).withStyle("Bold"));
                g.drawText(juce::MidiMessage::getMidiNoteName(n, true, true, 3),
                           (int) key.getX(), (int) key.getBottom() - 13,
                           (int) key.getWidth(), 11,
                           juce::Justification::centred);
            }
            ++wi;
        }

        // Black keys.
        for (int n = kLo; n <= kHi; ++n)
        {
            if (! juce::MidiMessage::isMidiNoteBlack(n))
                continue;
            const float x = (float) whiteKeysBelow(n) * ww - bw * 0.5f;
            auto base = inRange(n) ? juce::Colour(0xff1b252d)
                                   : juce::Colour(0xff424d57);
            if (! hasOwn(n) && inRange(n))
                base = juce::Colour(0xff2a343c);
            if (lit(n))
                base = ui::gold.darker(0.35f);
            const auto key = juce::Rectangle<float>(
                x, 9.f, bw, h * 0.60f);
            juce::ColourGradient grad(base.brighter(0.22f), key.getTopLeft(),
                                      base.darker(0.35f), key.getBottomLeft(),
                                      false);
            g.setGradientFill(grad);
            g.fillRoundedRectangle(key, 2.f);
            g.setColour(ui::bg.withAlpha(0.65f));
            g.drawRoundedRectangle(key, 2.f, 0.7f);
        }

        // Root-range bracket.
        if (rlo >= 0 && rhi >= rlo)
        {
            const float x0 = xOfNote(rlo, ww);
            const float x1 = xOfNote(rhi, ww) + ww * 0.5f;
            g.setColour(ui::mint);
            g.fillRoundedRectangle(x0, 3.f,
                                   juce::jmax(3.f, x1 - x0), 2.5f, 1.25f);
            g.setColour(ui::mint.withAlpha(0.65f));
            g.setFont(juce::FontOptions(7.5f).withStyle("Bold"));
            g.drawText("RANGO " + juce::MidiMessage::getMidiNoteName(
                           rlo, true, true, 3) + "–"
                           + juce::MidiMessage::getMidiNoteName(
                               rhi, true, true, 3),
                       (int) x0, 2, juce::jmax(80, (int) (x1 - x0)), 10,
                       juce::Justification::centredLeft);
        }
    }

    void mouseDown(const juce::MouseEvent& e) override
    {
        startPreview(noteAt(e.position));
    }
    void mouseDrag(const juce::MouseEvent& e) override
    {
        const int note = noteAt(e.position);
        if (note != previewing_)
            startPreview(note);
    }
    void mouseUp(const juce::MouseEvent&) override
    {
        if (previewing_ >= 0)
        {
            proc_.previewNote(previewing_, false);
            previewing_ = -1;
            repaint();
        }
    }

private:
    static int whiteKeysBelow(int note)
    {
        int count = 0;
        for (int m = 36; m < note; ++m)
            if (! juce::MidiMessage::isMidiNoteBlack(m))
                ++count;
        return count;
    }
    float xOfNote(int note, float ww) const
    {
        return (float) whiteKeysBelow(note) * ww;
    }
    void startPreview(int note)
    {
        if (note == previewing_)
            return;
        if (previewing_ >= 0)
            proc_.previewNote(previewing_, false);
        previewing_ = note;
        if (previewing_ >= 0)
            proc_.previewNote(previewing_, true);
        repaint();
    }
    int noteAt(juce::Point<float> point) const
    {
        constexpr int kLo = 36, kHi = 107;
        if (point.y < 9.f || point.y >= (float) getHeight())
            return -1;
        const int whiteCount = whiteKeysBelow(kHi + 1);
        const float ww = (float) getWidth() / (float) whiteCount;
        const float bw = ww * 0.62f;
        if (point.y < 9.f + (getHeight() - 10.f) * 0.60f)
        {
            for (int n = kLo; n <= kHi; ++n)
            {
                if (! juce::MidiMessage::isMidiNoteBlack(n))
                    continue;
                const float x = (float) whiteKeysBelow(n) * ww - bw * 0.5f;
                if (point.x >= x && point.x < x + bw)
                    return n;
            }
        }
        int wi = (int) std::floor(point.x / juce::jmax(1.f, ww));
        wi = juce::jlimit(0, whiteCount - 1, wi);
        int count = 0;
        for (int n = kLo; n <= kHi; ++n)
        {
            if (juce::MidiMessage::isMidiNoteBlack(n))
                continue;
            if (count == wi)
                return n;
            ++count;
        }
        return -1;
    }

    ezorq::EzOrqProcessor& proc_;
    int previewing_ = -1;
};

// ---- Main editor -----------------------------------------------------------
class EzOrqEditor : public juce::AudioProcessorEditor,
                    private juce::AudioProcessorParameter::Listener,
                    private juce::Timer
{
public:
    explicit EzOrqEditor(ezorq::EzOrqProcessor& proc)
        : juce::AudioProcessorEditor(&proc), proc_(proc),
          life_(proc.lifeToken()),
          browserCard_(u8("BIBLIOTECA"), ui::blue),
          spaceCard_(u8("SALA ORQUESTAL"), ui::gold),
          dynamicsCard_(u8("DINÁMICA"), ui::mint),
          voiceCard_(u8("ENVOLVENTE"), ui::coral),
          roomView_(proc), dynamicsView_(proc), envCanvas_(proc),
          keys_(proc)
    {
        setLookAndFeel(&lookAndFeel_);
        setOpaque(true);
        setResizable(true, true);
        setResizeLimits(1000, 640, 1800, 1200);

        params_ = {
            proc_.programParam(), proc_.lvlParam(), proc_.atkParam(),
            proc_.relParam(), proc_.velSensParam(),
            proc_.expressionParam(), proc_.reverbMixParam(),
            proc_.reverbSizeParam(), proc_.reverbDampParam()
        };
        for (auto* p : params_)
            p->addListener(this);

        // Header.
        brand_.setText(u8("EZORCHESTRA"), juce::dontSendNotification);
        brand_.setFont(juce::FontOptions(23.0f).withStyle("Bold"));
        brand_.setColour(juce::Label::textColourId, ui::text);
        addAndMakeVisible(brand_);
        subtitle_.setText(u8("ORCHESTRAL SAMPLER · SALA Y DINÁMICA"),
                          juce::dontSendNotification);
        subtitle_.setFont(juce::FontOptions(9.5f).withStyle("Bold"));
        subtitle_.setColour(juce::Label::textColourId, ui::gold);
        addAndMakeVisible(subtitle_);
        programLabel_.setFont(juce::FontOptions(10.0f));
        programLabel_.setColour(juce::Label::textColourId, ui::muted);
        programLabel_.setJustificationType(juce::Justification::centredRight);
        addAndMakeVisible(programLabel_);
        status_.setFont(juce::FontOptions(10.0f).withStyle("Bold"));
        status_.setColour(juce::Label::textColourId, ui::mint);
        status_.setJustificationType(juce::Justification::centredRight);
        addAndMakeVisible(status_);

        // Cards.
        for (auto* c : { &browserCard_, &spaceCard_, &dynamicsCard_,
                         &voiceCard_ })
            addAndMakeVisible(*c);

        // Browser.
        search_.setFont(juce::FontOptions(11.5f));
        search_.setColour(juce::TextEditor::backgroundColourId, ui::panel2);
        search_.setColour(juce::TextEditor::outlineColourId, ui::line);
        search_.setColour(juce::TextEditor::focusedOutlineColourId, ui::blue);
        search_.setColour(juce::TextEditor::textColourId, ui::text);
        search_.setColour(juce::TextEditor::highlightColourId,
                          ui::blue.withAlpha(0.30f));
        search_.setTextToShowWhenEmpty(u8("Buscar programa…"), ui::muted);
        search_.onTextChange = [this] { applyFilter(); };
        addAndMakeVisible(search_);

        reloadButton_.setButtonText(u8("RECARGAR"));
        reloadButton_.onClick = [this] {
            allNames_ = proc_.programNames();
            search_.clear();
            applyFilter();
            updateFromParam();
        };
        addAndMakeVisible(reloadButton_);
        folderButton_.setButtonText(u8("CARPETA"));
        folderButton_.onClick = [this] {
            const auto folder = proc_.programsFolder();
            if (folder.isDirectory())
                folder.revealToUser();
        };
        addAndMakeVisible(folderButton_);

        for (auto* l : { &famList_, &insList_, &artList_ })
        {
            l->setRowHeight(21);
            l->setColour(juce::ListBox::backgroundColourId,
                         juce::Colours::transparentBlack);
            l->setColour(juce::ListBox::outlineColourId, ui::line);
            l->setOutlineThickness(1);
            l->setMultipleSelectionEnabled(false);
            addAndMakeVisible(*l);
        }
        famModel_.e = this;
        insModel_.e = this;
        artModel_.e = this;
        famList_.setModel(&famModel_);
        insList_.setModel(&insModel_);
        artList_.setModel(&artModel_);

        sectionLabels_[0].setText(u8("FAMILIA"), juce::dontSendNotification);
        sectionLabels_[1].setText(u8("INSTRUMENTO"), juce::dontSendNotification);
        sectionLabels_[2].setText(u8("ARTICULACIÓN"), juce::dontSendNotification);
        for (auto& label : sectionLabels_)
        {
            label.setFont(juce::FontOptions(8.5f).withStyle("Bold"));
            label.setColour(juce::Label::textColourId, ui::muted);
            addAndMakeVisible(label);
        }
        libraryInfo_.setFont(juce::FontOptions(8.5f));
        libraryInfo_.setColour(juce::Label::textColourId, ui::muted);
        addAndMakeVisible(libraryInfo_);

        // Space card: real room, not a modulation effect.
        addAndMakeVisible(roomView_);
        setupKnob(reverbMixKnob_, u8("REVERB"), ui::gold,
                  proc_.reverbMixParam(), 0, " %",
                  [](double v) {
                      return juce::String(juce::roundToInt(v * 100.0))
                             + " %";
                  });
        setupKnob(reverbSizeKnob_, u8("TAMAÑO"), ui::gold,
                  proc_.reverbSizeParam(), 0, " %",
                  [](double v) {
                      return juce::String(juce::roundToInt(v * 100.0))
                             + " %";
                  });
        setupKnob(reverbDampKnob_, u8("ABSORCIÓN"), ui::gold,
                  proc_.reverbDampParam(), 0, " %",
                  [](double v) {
                      return juce::String(juce::roundToInt(v * 100.0))
                             + " %";
                  });

        // Dynamics card: volume, expression and velocity response.
        addAndMakeVisible(dynamicsView_);
        setupKnob(levelKnob_, u8("VOLUMEN"), ui::mint,
                  proc_.lvlParam(), 0, " %",
                  [](double v) {
                      return juce::String(juce::roundToInt(v * 100.0))
                             + " %";
                  });
        setupKnob(exprKnob_, u8("EXPRESIÓN"), ui::mint,
                  proc_.expressionParam(), 0, " %",
                  [](double v) {
                      return juce::String(juce::roundToInt(v * 100.0))
                             + " %";
                  });
        setupKnob(velSensKnob_, u8("VELOCIDAD"), ui::mint,
                  proc_.velSensParam(), 0, " %");

        // Envelope card: only the edges that prevent clicks.
        addAndMakeVisible(envCanvas_);
        setupKnob(atkKnob_, u8("ATAQUE"), ui::coral,
                  proc_.atkParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(relKnob_, u8("RELEASE"), ui::coral,
                  proc_.relParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });

        addAndMakeVisible(keys_);
        hints_.setFont(juce::FontOptions(8.5f));
        hints_.setColour(juce::Label::textColourId, ui::muted);
        addAndMakeVisible(hints_);

        allNames_ = proc_.programNames();
        applyFilter();
        updateFromParam();
        status_.setText(u8("LISTO · ") + juce::String(allNames_.size())
                            + u8(" PROGRAMAS"),
                        juce::dontSendNotification);
        hints_.setText(u8("BEND 0.0 st   ·   EXPR 100%"
                          "      CC1/CC11 dinámica · reverb y velocidad "
                          "automatizables"),
                       juce::dontSendNotification);
        startTimerHz(30);
        setSize(1120, 720);
    }

    ~EzOrqEditor() override
    {
        stopTimer();
        // If the processor is still alive, detach cleanly from its
        // parameters and clear its activeEditor pointer. If it was already
        // destroyed, the token tells us not to touch any of it.
        if (alive())
        {
            for (auto* p : params_)
                p->removeListener(this);
            getAudioProcessor()->editorBeingDeleted(this);
        }
        setLookAndFeel(nullptr);
    }

    void parameterValueChanged(int, float) override
    {
        juce::Component::SafePointer<EzOrqEditor> safe(this);
        auto life = life_;
        juce::MessageManager::callAsync([safe, life] {
            if (safe != nullptr && life != nullptr
                && life->load(std::memory_order_acquire))
                safe->updateFromParam();
        });
    }
    void parameterGestureChanged(int, bool) override {}

    void timerCallback() override
    {
        if (!alive())
        {
            stopTimer();
            return;
        }
        const bool loading = proc_.isLoading();
        const auto state = loading ? u8("DECODIFICANDO…")
                                   : u8("LISTO · ")
                                         + juce::String(allNames_.size())
                                         + u8(" PROGRAMAS");
        if (status_.getText() != state)
        {
            status_.setText(state, juce::dontSendNotification);
            status_.setColour(juce::Label::textColourId,
                              loading ? ui::gold : ui::mint);
        }
        const float bend = proc_.midiBend() * 2.f;
        const int expr = juce::roundToInt(proc_.midiExpression() * 100.f);
        hints_.setText(u8("BEND ") + juce::String(bend, 1)
                           + u8(" st   ·   EXPR ") + juce::String(expr)
                           + u8("%      CC1/CC11 dinámica · reverb y "
                                "velocidad automatizables"),
                       juce::dontSendNotification);
        roomView_.repaint();
        dynamicsView_.repaint();
        envCanvas_.repaint();
        keys_.repaint();
    }

    void paint(juce::Graphics& g) override
    {
        juce::ColourGradient gradient(ui::bg, 0.f, 0.f,
                                      ui::bg.brighter(0.22f),
                                      (float) getWidth(), (float) getHeight(),
                                      false);
        g.setGradientFill(gradient);
        g.fillAll();
        g.setColour(ui::gold.withAlpha(0.035f));
        g.fillEllipse((float) getWidth() * 0.62f, -150.f,
                      520.f, 300.f);

        auto header = getLocalBounds().removeFromTop(66);
        g.setColour(ui::line);
        g.drawHorizontalLine(header.getBottom() - 1,
                             (float) header.getX() + 14.f,
                             (float) header.getRight() - 14.f);
        g.setColour(ui::gold);
        g.fillRoundedRectangle(16.f, 62.f, 44.f, 2.f, 1.f);
    }

    void resized() override
    {
        auto area = getLocalBounds();
        auto header = area.removeFromTop(66);
        auto brandArea = header.removeFromLeft(320).reduced(16, 9);
        brand_.setBounds(brandArea.removeFromTop(27));
        subtitle_.setBounds(brandArea);
        status_.setBounds(header.removeFromRight(228).reduced(10, 10));
        programLabel_.setBounds(header.removeFromRight(330).reduced(12, 10));

        auto footer = area.removeFromBottom(24);
        hints_.setBounds(footer.reduced(16, 0));
        auto keyboard = area.removeFromBottom(
            juce::jlimit(104, 132, (int) (getHeight() * 0.17f)));
        keys_.setBounds(keyboard.reduced(14, 7));

        auto main = area.reduced(14, 7);
        const int leftW = juce::jlimit(224, 274, (int) (getWidth() * 0.235f));
        const int rightW = juce::jlimit(254, 292, (int) (getWidth() * 0.255f));
        browserCard_.setBounds(main.removeFromLeft(leftW));
        main.removeFromLeft(10);
        auto right = main.removeFromRight(rightW);
        main.removeFromRight(10);
        auto center = main;
        const int topH = juce::jlimit(250, 304,
                                      (int) (center.getHeight() * 0.56f));
        spaceCard_.setBounds(center.removeFromTop(topH));
        center.removeFromTop(10);
        dynamicsCard_.setBounds(center);
        voiceCard_.setBounds(right);

        layoutBrowser();
        layoutSpace();
        layoutDynamics();
        layoutVoice();
    }

private:
    static juce::String u8(const char* s)
    {
        return juce::String::fromUTF8(s);
    }
    static juce::String formatTime(float seconds)
    {
        return seconds < 1.f ? juce::String(juce::roundToInt(seconds * 1000.f))
                                 + " ms"
                             : juce::String(seconds, 2) + " s";
    }

    void setupKnob(Knob& knob, const juce::String& title,
                   juce::Colour accent, juce::AudioParameterFloat* param,
                   int decimals, const juce::String& suffix,
                   std::function<juce::String(double)> format = {})
    {
        knob.setTitle(title);
        knob.setAccent(accent);
        const auto& range = param->getNormalisableRange();
        knob.setRange(range.start, range.end,
                      range.interval > 0.f ? range.interval : 0.001f,
                      range.skew);
        knob.setDecimals(decimals);
        knob.setSuffix(suffix);
        if (format)
            knob.setFormat(std::move(format));
        knob.setValue(param->get(), false);
        knob.setOnChange([param](float value) {
            param->setValueNotifyingHost(param->convertTo0to1(value));
        });
        knob.setOnDragStart([param] { param->beginChangeGesture(); });
        knob.setOnDragEnd([param] { param->endChangeGesture(); });
        addAndMakeVisible(knob);
    }

    void layoutGrid(juce::Rectangle<int> area,
                    std::initializer_list<Knob*> knobs, int columns)
    {
        const int count = (int) knobs.size();
        const int rows = (count + columns - 1) / columns;
        const int cw = area.getWidth() / juce::jmax(1, columns);
        const int rh = area.getHeight() / juce::jmax(1, rows);
        int i = 0;
        for (auto* knob : knobs)
        {
            const int row = i / columns;
            const int col = i % columns;
            knob->setBounds(area.getX() + col * cw,
                            area.getY() + row * rh, cw, rh);
            ++i;
        }
    }

    void layoutBrowser()
    {
        auto inner = browserCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        search_.setBounds(inner.removeFromTop(27));
        inner.removeFromTop(6);
        auto buttons = inner.removeFromTop(24);
        reloadButton_.setBounds(buttons.removeFromLeft(
            juce::jmax(70, buttons.getWidth() / 2 - 3)));
        buttons.removeFromLeft(6);
        folderButton_.setBounds(buttons);
        inner.removeFromTop(5);
        libraryInfo_.setBounds(inner.removeFromBottom(15));

        const int gap = 6;
        const int blockH = juce::jmax(36, (inner.getHeight() - 2 * gap) / 3);
        for (int i = 0; i < 3; ++i)
        {
            auto block = inner.removeFromTop(blockH);
            sectionLabels_[(size_t) i].setBounds(block.removeFromTop(13));
            (i == 0 ? famList_ : i == 1 ? insList_ : artList_)
                .setBounds(block);
            if (i < 2)
                inner.removeFromTop(gap);
        }
    }

    void layoutSpace()
    {
        auto inner = spaceCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        const int knobW = juce::jlimit(128, 160,
                                       (int) (inner.getWidth() * 0.30f));
        auto knobArea = inner.removeFromRight(knobW);
        inner.removeFromRight(8);
        roomView_.setBounds(inner);
        layoutGrid(knobArea,
                   { &reverbMixKnob_, &reverbSizeKnob_, &reverbDampKnob_ },
                   1);
    }

    void layoutDynamics()
    {
        auto inner = dynamicsCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        const int knobW = juce::jlimit(128, 160,
                                       (int) (inner.getWidth() * 0.30f));
        auto knobArea = inner.removeFromRight(knobW);
        inner.removeFromRight(8);
        dynamicsView_.setBounds(inner);
        layoutGrid(knobArea,
                   { &levelKnob_, &exprKnob_, &velSensKnob_ },
                   1);
    }

    void layoutVoice()
    {
        auto inner = voiceCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        envCanvas_.setBounds(inner.removeFromTop(
            juce::jlimit(104, 170, (int) (inner.getHeight() * 0.40f))));
        inner.removeFromTop(8);
        layoutGrid(inner, { &atkKnob_, &relKnob_ }, 2);
    }

    // ---- Library / browser ----
    void applyFilter()
    {
        const auto query = search_.getText().trim();
        names_.clear();
        for (const auto& name : allNames_)
            if (query.isEmpty()
                || prettyName(name).containsIgnoreCase(query)
                || name.containsIgnoreCase(query))
                names_.add(name);
        rebuildFamilies();
        libraryInfo_.setText(
            juce::String(names_.size()) + u8(" de ")
                + juce::String(allNames_.size()) + u8(" programas"),
            juce::dontSendNotification);
    }

    void rebuildFamilies()
    {
        families_.clear();
        for (const auto& name : names_)
        {
            const auto ref = parseProgramName(name);
            if (! families_.contains(ref.family))
                families_.add(ref.family);
        }
        if (! families_.contains(curFamily_))
            curFamily_ = families_.isEmpty() ? juce::String{}
                                             : families_[0];
        famList_.updateContent();
        const int row = families_.indexOf(curFamily_);
        {
            juce::ScopedValueSetter<bool> guard(updating_, true);
            if (row >= 0)
                famList_.selectRow(row, true, true);
            else
                famList_.deselectAllRows();
        }
        rebuildInstruments();
    }

    void rebuildInstruments()
    {
        instruments_.clear();
        instrumentsRaw_.clear();
        for (const auto& name : names_)
        {
            const auto ref = parseProgramName(name);
            if (ref.family == curFamily_
                && ! instrumentsRaw_.contains(ref.instrument))
            {
                instrumentsRaw_.add(ref.instrument);
                instruments_.add(prettyName(ref.instrument));
            }
        }
        if (! instrumentsRaw_.contains(curInstrument_))
            curInstrument_ = instrumentsRaw_.isEmpty()
                                 ? juce::String{}
                                 : instrumentsRaw_[0];
        insList_.updateContent();
        const int row = instrumentsRaw_.indexOf(curInstrument_);
        {
            juce::ScopedValueSetter<bool> guard(updating_, true);
            if (row >= 0)
                insList_.selectRow(row, true, true);
            else
                insList_.deselectAllRows();
        }
        rebuildArtics();
    }

    void rebuildArtics()
    {
        artics_.clear();
        articsRaw_.clear();
        for (const auto& name : names_)
        {
            const auto ref = parseProgramName(name);
            if (ref.family == curFamily_ && ref.instrument == curInstrument_)
            {
                articsRaw_.add(ref.artic);
                artics_.add(prettyName(ref.artic));
            }
        }
        if (! articsRaw_.contains(curArtic_))
            curArtic_ = articsRaw_.isEmpty() ? juce::String{}
                                             : articsRaw_[0];
        artList_.updateContent();
        const int row = articsRaw_.indexOf(curArtic_);
        juce::ScopedValueSetter<bool> guard(updating_, true);
        if (row >= 0)
            artList_.selectRow(row, true, true);
        else
            artList_.deselectAllRows();
    }

    void chooseCurrentProgram()
    {
        if (curFamily_.isEmpty() || curInstrument_.isEmpty()
            || curArtic_.isEmpty())
            return;
        const auto target =
            curFamily_ + "_" + curInstrument_ + "_" + curArtic_;
        for (int i = 0; i < names_.size(); ++i)
            if (names_[i] == target)
            {
                auto* p = proc_.programParam();
                p->beginChangeGesture();
                p->setValueNotifyingHost(p->convertTo0to1((float) i));
                p->endChangeGesture();
                return;
            }
        // The filtered list may not contain the selected program because
        // the parameter index refers to the unfiltered library.
        const auto all = proc_.programNames();
        for (int i = 0; i < all.size(); ++i)
            if (all[i] == target)
            {
                auto* p = proc_.programParam();
                p->beginChangeGesture();
                p->setValueNotifyingHost(p->convertTo0to1((float) i));
                p->endChangeGesture();
                return;
            }
    }

    void updateFromParam()
    {
        if (updating_ || !alive())
            return;
        juce::ScopedValueSetter<bool> guard(updating_, true);

        knobValue(levelKnob_, proc_.lvlParam());
        knobValue(exprKnob_, proc_.expressionParam());
        knobValue(atkKnob_, proc_.atkParam());
        knobValue(relKnob_, proc_.relParam());
        knobValue(velSensKnob_, proc_.velSensParam());
        knobValue(reverbMixKnob_, proc_.reverbMixParam());
        knobValue(reverbSizeKnob_, proc_.reverbSizeParam());
        knobValue(reverbDampKnob_, proc_.reverbDampParam());

        const auto& all = allNames_;
        if (all.isEmpty())
        {
            programLabel_.setText(u8("SIN PROGRAMAS"), juce::dontSendNotification);
            return;
        }
        const int index = juce::jlimit(0, all.size() - 1,
                                       proc_.programParam()->getIndex());
        const auto ref = parseProgramName(all[index]);
        curFamily_ = ref.family;
        curInstrument_ = ref.instrument;
        curArtic_ = ref.artic;
        programLabel_.setText(prettyName(ref.family) + u8("  /  ")
                                  + prettyName(ref.instrument) + u8("  /  ")
                                  + prettyName(ref.artic),
                              juce::dontSendNotification);
        rebuildFamilies();
        roomView_.repaint();
        dynamicsView_.repaint();
        envCanvas_.repaint();
    }

    static void knobValue(Knob& knob, juce::AudioParameterFloat* param)
    {
        knob.setValue(param->get(), false);
    }

    // ---- List models ----
    struct FamModel : juce::ListBoxModel
    {
        EzOrqEditor* e = nullptr;
        int getNumRows() override
        {
            return e != nullptr ? e->families_.size() : 0;
        }
        void paintListBoxItem(int row, juce::Graphics& g, int w, int h,
                              bool selected) override
        {
            if (e == nullptr || row >= e->families_.size())
                return;
            paintRow(g, w, h, selected, e->families_[row], ui::blue);
        }
        void selectedRowsChanged(int row) override
        {
            if (e == nullptr || row < 0 || e->updating_
                || row >= e->families_.size())
                return;
            e->curFamily_ = e->families_[row];
            e->curInstrument_.clear();
            e->curArtic_.clear();
            e->rebuildInstruments();
            e->rebuildArtics();
            e->chooseCurrentProgram();
        }
        static void paintRow(juce::Graphics& g, int w, int h, bool selected,
                             const juce::String& text, juce::Colour accent)
        {
            if (selected)
            {
                g.setColour(accent.withAlpha(0.16f));
                g.fillRoundedRectangle(0.f, 0.f, (float) w, (float) h, 3.f);
                g.setColour(accent);
                g.fillRoundedRectangle(0.f, 3.f, 2.f, (float) h - 6.f, 1.f);
            }
            g.setColour(selected ? ui::text : ui::muted);
            g.setFont(juce::FontOptions(11.0f));
            g.drawText(text, 9, 0, w - 12, h,
                       juce::Justification::centredLeft);
        }
    } famModel_;

    struct InsModel : juce::ListBoxModel
    {
        EzOrqEditor* e = nullptr;
        int getNumRows() override
        {
            return e != nullptr ? e->instruments_.size() : 0;
        }
        void paintListBoxItem(int row, juce::Graphics& g, int w, int h,
                              bool selected) override
        {
            if (e == nullptr || row >= e->instruments_.size())
                return;
            FamModel::paintRow(g, w, h, selected, e->instruments_[row],
                              ui::blue);
        }
        void selectedRowsChanged(int row) override
        {
            if (e == nullptr || row < 0 || e->updating_
                || row >= e->instrumentsRaw_.size())
                return;
            e->curInstrument_ = e->instrumentsRaw_[row];
            e->curArtic_.clear();
            e->rebuildArtics();
            e->chooseCurrentProgram();
        }
    } insModel_;

    struct ArtModel : juce::ListBoxModel
    {
        EzOrqEditor* e = nullptr;
        int getNumRows() override
        {
            return e != nullptr ? e->artics_.size() : 0;
        }
        void paintListBoxItem(int row, juce::Graphics& g, int w, int h,
                              bool selected) override
        {
            if (e == nullptr || row >= e->artics_.size())
                return;
            FamModel::paintRow(g, w, h, selected, e->artics_[row], ui::mint);
        }
        void selectedRowsChanged(int row) override
        {
            if (e == nullptr || row < 0 || e->updating_
                || row >= e->articsRaw_.size())
                return;
            e->curArtic_ = e->articsRaw_[row];
            e->chooseCurrentProgram();
        }
    } artModel_;

    ezorq::EzOrqProcessor& proc_;
    std::shared_ptr<std::atomic<bool>> life_;
    bool alive() const
    {
        return life_ != nullptr && life_->load(std::memory_order_acquire);
    }
    OrqLookAndFeel lookAndFeel_;
    juce::Label brand_, subtitle_, programLabel_, status_, hints_;
    juce::Label sectionLabels_[3], libraryInfo_;
    juce::TextEditor search_;
    juce::TextButton reloadButton_, folderButton_;
    Card browserCard_, spaceCard_, dynamicsCard_, voiceCard_;
    RoomView roomView_;
    DynamicsView dynamicsView_;
    EnvelopeCanvas envCanvas_;
    PianoKeys keys_;

    Knob levelKnob_, exprKnob_, velSensKnob_;
    Knob reverbMixKnob_, reverbSizeKnob_, reverbDampKnob_;
    Knob atkKnob_, relKnob_;

    juce::ListBox famList_, insList_, artList_;
    juce::StringArray allNames_, names_;
    juce::StringArray families_, instruments_, instrumentsRaw_;
    juce::StringArray artics_, articsRaw_;
    juce::String curFamily_, curInstrument_, curArtic_;
    bool updating_ = false;
    std::vector<juce::AudioProcessorParameter*> params_;
};

} // namespace

void waitProgramsLoaded()
{
    // Generous bound: the FIRST decode of a program streams ~0.5 GB of
    // WAVs; the old 7.5 s bound expired mid-load and rendered silence.
    for (int attempt = 0; attempt < 1200; ++attempt)
    {
        bool all = true;
        {
            juce::SpinLock::ScopedLockType lk(EzOrqProcessor::liveLock());
            for (auto* p : EzOrqProcessor::liveList())
                if (! p->ready())
                    all = false;
        }
        if (all)
            return;
        std::this_thread::sleep_for(std::chrono::milliseconds(25));
    }
}

void setProbeProgram(int index)
{
    g_probeProgram.store(index, std::memory_order_relaxed);
}

void clearProgramCache()
{
    std::lock_guard<std::mutex> l(g_cacheMtx);
    g_programCache.clear();
}

bool probeRange(int* lo, int* hi)
{
    juce::SpinLock::ScopedLockType lk(EzOrqProcessor::liveLock());
    for (auto* p : EzOrqProcessor::liveList())
        if (p->ready())
        {
            const int l = p->rangeLo(), h = p->rangeHi();
            if (l >= 0 && h >= l)
            {
                if (lo != nullptr)
                    *lo = l;
                if (hi != nullptr)
                    *hi = h;
                return true;
            }
        }
    return false;
}

std::vector<std::pair<int, int>> probeVelocityRanges()
{
    juce::SpinLock::ScopedLockType lk(EzOrqProcessor::liveLock());
    for (auto* p : EzOrqProcessor::liveList())
        if (p->ready())
            return p->velocityRanges();
    return {};
}

std::vector<int> probeVelocityTags()
{
    juce::SpinLock::ScopedLockType lk(EzOrqProcessor::liveLock());
    for (auto* p : EzOrqProcessor::liveList())
        if (p->ready())
            return p->velocityTags();
    return {};
}

bool programSustains(const juce::String& programStem)
{
    const juce::String fname = programStem.replace(" ", "_") + ".json";
    for (const auto& dir : programDirectories())
    {
        const auto f = dir.getChildFile(fname);
        if (! f.existsAsFile())
            continue;
        auto x = juce::parseXML(f);
        if (x == nullptr)
            return false;
        const bool shortProgram
            = x->getBoolAttribute("short", false)
              || programStem.endsWithIgnoreCase("_St");
        return ! shortProgram
               && articulationSustains(x->getStringAttribute("artic"),
                                       x->getStringAttribute("instrument"));
    }
    return false;
}

juce::AudioProcessor* create() { return new EzOrqProcessor(); }

juce::AudioProcessorEditor* EzOrqProcessor::createEditor()
{
    return new EzOrqEditor(*this);
}
} // namespace ezorq
