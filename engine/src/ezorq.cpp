// EZOrquestra — implementation.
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

} // namespace

// ---- pitch detection v3: Goertzel scan + harmonic-sum fit ------------------
// Loudest window (attack-skipped for plucks), 1 Hz Goertzel power scan
// 28..2100 Hz, candidate fundamentals from every strong peak / k, scored
// by summed harmonic power. Immune to formant capture and HPS octave
// locks. At ezorq:: scope (declared in ezorq.h): root correction and the
// chromatic audits share this one function, so tests measure with the
// exact accuracy the sampler tunes with.
double detectPitchHzEx(const float* data, int numSamples, double sampleRate,
                       double labelHz, double* covMeasuredOut,
                       double* covLabelOut)
{
    constexpr int N = 8192;
    if (data == nullptr || numSamples < N / 2 || sampleRate < 8000.0)
        return 0.0;

    // Loudest N/2-sample window (skips silence and recording heads).
    const int win = N / 2;
    int bestWin = 0;
    double bestRms = 0.0;
    for (int wstart = 0; wstart + win <= numSamples; wstart += win)
    {
        double r = 0.0;
        for (int i = wstart; i < wstart + win; ++i)
            r += (double) data[i] * data[i];
        if (r > bestRms)
        {
            bestRms = r;
            bestWin = wstart;
        }
    }
    if (bestRms / win < 4e-6)
        return 0.0; // near-silence

    // Pluck/pizz recordings bend SHARP in the attack (string tension) —
    // measure the window ~80 ms after the loudest one instead (the ring,
    // not the hit). Sustains are unaffected (every window reads the same).
    if (bestWin + win <= numSamples - (int) (0.08 * sampleRate))
    {
        const int from = bestWin + (int) (0.08 * sampleRate);
        int best2 = -1;
        double bestRms2 = 0.0;
        for (int wstart = from; wstart + win <= numSamples;
             wstart += win / 2)
        {
            double r = 0.0;
            for (int i = wstart; i < wstart + win; ++i)
                r += (double) data[i] * data[i];
            if (r > bestRms2)
            {
                bestRms2 = r;
                best2 = wstart;
            }
        }
        if (best2 >= 0 && bestRms2 / win > 2e-6)
            bestWin = best2;
    }

    // ---- Robust measurement: Goertzel power scan + harmonic-sum fit ----
    // FFT+HPS failed twice in the field: it locked onto BROAD FORMANTS
    // (bassoon/tuba read +12..+30 st) and octave-up on rich timbres. A
    // true fundamental has ALL its harmonics aligned with real partials;
    // a formant is one broad bump with no harmonic series — so candidate
    // fundamentals are scored by their summed, decay-weighted harmonic
    // power. Self-consistent by construction: root correction AND the
    // chromatic audits use this same function.
    constexpr int kFlo = 28, kFhi = 2100;
    const int nFreq = kFhi - kFlo + 1;
    // Analyse DEEP in the steady state: attacks/transitions carry
    // broadband bumps that spawn phantom sub-harmonic candidates.
    if (bestWin + (int) (0.15 * sampleRate) + (1 << 14) <= numSamples)
        bestWin += (int) (0.15 * sampleRate);
    int anaStart = bestWin;
    int anaLen = juce::jmin(1 << 14, numSamples - anaStart);
    if (anaLen < 1 << 13)
    {
        anaStart = juce::jmax(0, numSamples - (1 << 14));
        anaLen = juce::jmin(1 << 14, numSamples - anaStart);
    }
    if (anaLen < 4096)
        return 0.0;

    std::vector<float> pw((size_t) nFreq);
    for (int fi = 0; fi < nFreq; ++fi)
    {
        const double f = (double) (kFlo + fi);
        const double coeff = 2.0
                             * std::cos(2.0
                                        * juce::MathConstants<double>::pi
                                        * f / sampleRate);
        double s1 = 0.0, s2 = 0.0;
        for (int i = 0; i < anaLen; ++i)
        {
            const double s0 = (double) data[anaStart + i] + coeff * s1 - s2;
            s2 = s1;
            s1 = s0;
        }
        pw[(size_t) fi] = (float) (s1 * s1 + s2 * s2 - coeff * s1 * s2);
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
        for (int i = 0; i < nFreq; ++i)
            pw[(size_t) i] = juce::jmax(0.f, pw[(size_t) i] - floorV);
    }

    float pmax = 0.f;
    for (int i = 0; i < nFreq; ++i)
        pmax = juce::jmax(pmax, pw[(size_t) i]);
    if (pmax <= 0.f)
        return 0.0;

    // Peak picking: local maxima over a small noise floor.
    std::vector<std::pair<double, double>> peaks;
    for (int i = 1; i + 1 < nFreq; ++i)
        if (pw[(size_t) i] > pw[(size_t) (i - 1)]
            && pw[(size_t) i] >= pw[(size_t) (i + 1)]
            && pw[(size_t) i] > pmax * 0.02f)
            peaks.push_back({ (double) (kFlo + i), (double) pw[(size_t) i] });
    std::sort(peaks.begin(), peaks.end(),
              [](const auto& a, const auto& b) { return a.second > b.second; });
    if (peaks.size() > 16)
        peaks.resize(16);

    auto scoreAt = [&](double f0) {
        // EXPLANATORY COVERAGE: a true fundamental explains EVERY strong
        // observed peak as one of its harmonics. A 2f0-dominant spectrum
        // (flutes: weak f0, strong 2nd harmonic) can only be claimed by
        // f0 — the 2f0 candidate leaves the odd partials unexplained. A
        // broad formant explains itself but not the series. Unexplained
        // peak power is penalised half-weight.
        const double tol = juce::jmax(4.0, f0 * 0.015);
        double covered = 0.0, unexplained = 0.0;
        for (const auto& pk : peaks)
        {
            const double h = juce::jmax(1.0, std::round(pk.first / f0));
            if (std::abs(pk.first - h * f0) <= tol)
                covered += pk.second;
            else
                unexplained += pk.second;
        }
        return covered - 0.5 * unexplained;
    };

    // Candidates: each strong peak divided by k = a possible fundamental.
    std::vector<double> cand;
    for (const auto& pk : peaks)
        for (int k = 1; k <= 6; ++k)
        {
            const double f0 = pk.first / (double) k;
            if (f0 < (double) kFlo || f0 > 1600.0)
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

    double bestF = cand[0], bestS = scoreAt(bestF);
    for (const double c : cand)
    {
        const double s = scoreAt(c);
        // NOTE: no tie toward higher octaves — weak-f0 spectra (flutes)
        // make f0/2 explain a superset, but the coverage comparison in
        // the ROOT CORRECTION (covRatio vs the label) is what rejects
        // detector octave locks; preferring higher here re-broke them.
        if (s > bestS)
        {
            bestS = s;
            bestF = c;
        }
    }

    // Label-vs-measured coverage: how much peak power each series explains.
    // A ratio >= 1.3 means the label's series is NOT what's in the file
    // (real mislabel) while a ratio near 1 means the measured candidate
    // merely explained the label's own partials (detector octave lock).
    if (covMeasuredOut != nullptr)
        *covMeasuredOut = scoreAt(bestF);
    if (covLabelOut != nullptr)
        *covLabelOut = labelHz > 0.0 ? scoreAt(labelHz) : 0.0;

    // Parabolic refinement on the score curve (points 1.5 Hz apart).
    const double s0 = scoreAt(bestF - 1.5), s1v = scoreAt(bestF),
                 s2v = scoreAt(bestF + 1.5);
    const double denom = s0 - 2.0 * s1v + s2v;
    if (std::abs(denom) > 1e-12)
        bestF += 1.5 * 0.5 * (s0 - s2v) / denom;

    const double hz = juce::jlimit((double) kFlo, (double) kFhi, bestF);
    return hz;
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
// sets: a chromatic run starting at the instrument's lowest note.
int instrumentRangeLow(const juce::String& instrumentLower)
{
    struct P { const char* key; int low; };
    static const P table[] = {
        { "piccolo", 72 }, { "flute", 60 }, { "oboe", 58 },
        { "bass clarinet", 46 }, { "clarinet", 50 }, { "bassoon", 34 },
        { "e horn", 47 }, { "horn", 47 }, { "bass trombone", 34 },
        { "trombone", 40 }, { "tuba", 28 }, { "trumpet", 52 },
        { "sax", 48 }, { "violin", 55 }, { "viola", 48 },
        { "cello", 36 }, { "basses", 28 }, { "bass", 28 },
    };
    for (const auto& p : table)
        if (instrumentLower.contains(p.key))
            return p.low;
    return -1;
}

// Transposing-instrument tables are NOT applied here: sample libraries are
// labelled in CONCERT pitch (a recording has no "written" pitch — that
// concept belongs to notation import, not to sample mapping). Applying
// them shifted every horn/clarinet pack exactly a fifth/second off.

int velocityFromDynamic(const juce::String& dyn)
{
    if (dyn == "pp") return 24;
    if (dyn == "p") return 48;
    if (dyn == "mp") return 72;
    if (dyn == "mf") return 88;
    if (dyn == "f") return 104;
    if (dyn == "ff") return 120;
    return 100;
}

// Articulation guess from the path/name tokens.
juce::String articulationFrom(const juce::String& lowerPath)
{
    if (lowerPath.contains("pizz")) return "Pizzicato";
    if (lowerPath.contains("stacc")) return "Staccato";
    if (lowerPath.contains("sustain") || lowerPath.contains("long")
        || lowerPath.contains("sust"))
        return "Sustain";
    if (lowerPath.contains("non-vib") || lowerPath.contains("nonvib"))
        return "Longs";
    if (lowerPath.contains("vib")) return "Vibrato";
    if (lowerPath.contains("trem")) return "Tremolo";
    if (lowerPath.contains("harmon")) return "Harmon mute";
    if (lowerPath.contains("straight")) return "Straight mute";
    return "Longs";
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
            // Alpine-style names separate with SPACES ("FL FF SUS 002"),
            // others with _/- — tokenize with all three.
            const auto tokens = juce::StringArray::fromTokens(stem, "_- ", "");

            // Note: explicit note token (C4 / Bb0 / F#3) or pitch detection.
            // A bare trailing NUMBER token is kept as a chromatic index
            // ("FL FF NOVIB 022" → 22) — packs number their samples
            // consecutively; the real note is calibrated per program below.
            int note = -1, index = -1;
            for (const auto& tok : tokens)
            {
                const int n = noteFromToken(tok);
                if (n >= 0 && n <= 108)
                {
                    note = n;
                    named++;
                    break;
                }
            }
            for (int ti = (int) tokens.size() - 1; ti >= 0; --ti)
            {
                const juce::String t = tokens[ti];
                if (t.length() >= 2 && t.length() <= 3
                    && t.containsOnly("0123456789"))
                {
                    index = t.getIntValue();
                    break;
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

            // Dynamics token (_ff/_f/_p/_pp/_mf/_mp) if present.
            int vel = 100;
            for (const auto& tok : tokens)
            {
                const juce::String d = tok.toLowerCase();
                if (d == "pp" || d == "p" || d == "mp" || d == "mf"
                    || d == "f" || d == "ff")
                {
                    vel = velocityFromDynamic(d);
                    break;
                }
            }

            // Articulation from path tokens; instrument = the file's parent
            // folder ("Trumpet 1 Samples" → "Trumpet 1", "Violins" → …).
            const juce::String artic = articulationFrom(lowerPath);
            juce::String instrument;
            {
                auto dir = f.getParentDirectory();
                juce::String dn = dir.getFileName();
                if (dn.toLowerCase().contains("sample")
                    || dn.equalsIgnoreCase("Instruments")
                    || dn.toLowerCase().contains("muted"))
                {
                    dn = dir.getParentDirectory().getFileName();
                }
                instrument = dn.replace(" Samples", "").trim();
                if (instrument.equalsIgnoreCase(famDir.getFileName())
                    || instrument.isEmpty())
                    instrument = family;
            }

            const juce::String key =
                family + "|" + instrument + "|" + artic;
            auto& prog = programs[key];
            prog.family = family;
            prog.instrument = instrument;
            prog.artic = artic;
            prog.samples.push_back({ f, note, vel, stem, index,
                                     note >= 0, detectRms_ });
        }
    }

    int written = 0;
    for (auto& [key, prog] : programs)
    {
        if (prog.samples.size() < 2)
            continue;

        // Chromatic-number calibration: for packs numbering their samples
        // consecutively ("… 002/003/004"), autocorrelation has ±1-semitone
        // and octave errors — the FILE index is the truth, detection only
        // calibrates the group's base offset (median = outlier-proof).
        {
            // Numbered chromatic sets: the pack's trailing number indexes
            // a chromatic run. Anchor the base on the LOUDEST sample's
            // detected pitch (best SNR), snapped to the instrument's
            // standard octave. Pure-detection or pure-prior both drift;
            // the combination is exact.
            int minIndex = 1 << 30;
            std::vector<std::tuple<float, int, int>> detections; // rms, det, idx
            for (const auto& smp : prog.samples)
            {
                if (smp.index >= 0)
                    minIndex = juce::jmin(minIndex, smp.index);
                if (smp.index >= 0 && ! smp.noteFromName && smp.note >= 0)
                    detections.push_back({ smp.peakRms, smp.note,
                                           smp.index });
            }
            int base = 1 << 30;
            const int prior = instrumentRangeLow(
                prog.instrument.toLowerCase());
            if (minIndex < (1 << 30) && ! detections.empty())
            {
                std::sort(detections.begin(), detections.end(),
                          [](const auto& a, const auto& b) {
                              return std::get<0>(a) > std::get<0>(b);
                          });
                // detections[0] = (rms, detectedMidi, fileIndex).
                base = std::get<1>(detections[0])
                       - std::get<2>(detections[0]);
                if (prior >= 0)
                {
                    // Octave snap: the anchor may be an octave off; the
                    // prior knows the right octave, not the semitone.
                    while (minIndex + base > prior + 6)
                        base -= 12;
                    while (minIndex + base < prior - 6)
                        base += 12;
                }
            }
            else if (prior >= 0 && minIndex < (1 << 30))
            {
                base = prior - minIndex;
            }
            else if (detections.size() >= 3)
            {
                std::vector<int> offs;
                for (const auto& d : detections)
                    offs.push_back(std::get<1>(d) - std::get<2>(d));
                std::sort(offs.begin(), offs.end());
                base = offs[(size_t) (offs.size() / 2)];
            }
            if (base != (1 << 30))
            if (base != (1 << 30))
                for (auto& smp : prog.samples)
                    if (smp.index >= 0)
                        smp.note = smp.index + base;
        }

        // Sanity gate: a real instrument spans <= 4 octaves inside MIDI
        // 12..120. Anything else means the naming guess failed (mixed
        // sources, non-chromatic indices) — random-note salvos.
        {
            int lo = 1 << 30, hi = -1;
            for (const auto& smp : prog.samples)
            {
                lo = juce::jmin(lo, smp.note);
                hi = juce::jmax(hi, smp.note);
            }
            if (hi > 120 || lo < 12 || (hi - lo) > 48)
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
            written++;

        // Alpine's script plays sustains SHORT via fast envelopes — provide
        // the synthetic staccato variant for every long articulation.
        if (prog.artic == "Longs" || prog.artic == "Sustain"
            || prog.artic == "Vibrato")
        {
            juce::String sname = prog.family + "_" + prog.instrument + "_St";
            sname = sname.replace(" ", "_") + ".json";
            auto xs = std::make_unique<juce::XmlElement>(*x);
            if (writeProgram(outDir.getChildFile(sname), true))
                written++;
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
    juce::String rrKey;
    bool shortMode = false;
};

using Snd = std::shared_ptr<OrqSound>;
using SndList = std::vector<Snd>;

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
struct PitchParams
{
    std::atomic<float> bendRange { 2.f };
    std::atomic<float> glide { 0.f };
    std::atomic<float> glideCurve { 0.f };
    std::atomic<float> pitchEnvDepth { 0.f };
    std::atomic<float> pitchEnvTime { 0.2f };
    std::atomic<float> pitchEnvCurve { 0.f };
    std::atomic<float> vibratoRate { 5.f };
    std::atomic<float> vibratoDepth { 0.f };
    std::atomic<float> vibratoDelay { 0.15f };
    std::atomic<float> vibratoFade { 0.25f };
    std::atomic<float> velocityPitch { 0.f };
    std::atomic<float> pitchBend { 0.f };
    std::atomic<float> modWheel { 0.f };
    std::atomic<float> expression { 1.f };
    std::atomic<bool> mono { false };
    std::atomic<int> lastNote { -1 };
};

// Synthesiser with a real mono mode. JUCE's stock Synthesiser always
// allocates one voice per note; in mono we retrigger a single voice so the
// portamento/glide engine still has a previous note to start from.
class OrqSynthesiser : public juce::Synthesiser
{
public:
    void setMono(bool shouldBeMono)
    {
        if (shouldBeMono && ! mono_)
            for (int i = 0; i < getNumVoices(); ++i)
                if (auto* voice = getVoice(i); voice->isVoiceActive())
                    stopVoice(voice, 0.f, false);
        mono_ = shouldBeMono;
    }

    void noteOn(int channel, int note, float velocity) override
    {
        if (mono_)
            for (int i = 0; i < getNumVoices(); ++i)
                if (auto* voice = getVoice(i); voice->isVoiceActive())
                    stopVoice(voice, 0.f, false);
        juce::Synthesiser::noteOn(channel, note, velocity);
    }

private:
    bool mono_ = false;
};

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

        // ---- Portamento / pitch acceleration ----
        // Only mono performances glide: in poly mode a chord would make
        // every voice slide from the previously played key, which is not
        // what an orchestral player expects. `lastNote` is shared, so a
        // newly started mono voice knows where the previous note was.
        const float glideTime = pitch_ != nullptr
                                    ? juce::jmax(0.f, pitch_->glide.load())
                                    : 0.f;
        const int previousNote = pitch_ != nullptr
                                     ? pitch_->lastNote.load()
                                     : -1;
        if (pitch_ != nullptr)
            pitch_->lastNote.store(midiNote);
        const bool glideNow = pitch_ != nullptr && pitch_->mono.load()
                              && glideTime > 0.001f && previousNote >= 0;
        if (glideNow)
        {
            glideStart_ = std::pow(
                              2.0,
                              (previousNote - current_->rootNote) / 12.0
                                  + current_->tuneCents / 1200.0)
                          * current_->sampleRate / sampleRate_;
            glideTarget_ = ratio_;
            glideCurrent_ = glideStart_;
            glideProgress_ = 0.0;
            glideInc_ = 1.0 / (glideTime * sampleRate_);
        }
        else
        {
            glideStart_ = ratio_;
            glideTarget_ = ratio_;
            glideCurrent_ = ratio_;
            glideProgress_ = 1.0;
            glideInc_ = 1.0;
        }

        // ---- Pitch envelope (scoop / fall-off) ----
        pitchEnvDepth_ = pitch_ != nullptr ? pitch_->pitchEnvDepth.load() : 0.f;
        pitchEnvTime_ = pitch_ != nullptr
                            ? juce::jmax(0.005f, pitch_->pitchEnvTime.load())
                            : 1.f;
        pitchEnvCurve_ = pitch_ != nullptr ? pitch_->pitchEnvCurve.load() : 0.f;
        pitchEnvPhase_ = 0.0;
        pitchEnvInc_ = 1.0 / (pitchEnvTime_ * sampleRate_);

        // ---- Vibrato ----
        vibratoRate_ = pitch_ != nullptr ? pitch_->vibratoRate.load() : 5.f;
        vibratoDepth_ = pitch_ != nullptr ? pitch_->vibratoDepth.load() : 0.f;
        vibratoDelay_ = pitch_ != nullptr ? pitch_->vibratoDelay.load() : 0.f;
        vibratoFade_ = pitch_ != nullptr
                           ? juce::jmax(0.001f, pitch_->vibratoFade.load())
                           : 0.2f;
        vibratoPhase_ = 0.0;
        vibratoAge_ = 0.0;
        aftertouch_ = 0.f;
        velocity_ = velocity;
        pitchCounter_ = 0;
        pitchMul_ = 1.0;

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
        const double hz = 440.0
                          * std::pow(2.0, (midiNote - 69) / 12.0);
        pos_ = current_->onset;
        active_ = true;
        releasing_ = false;
        // ADSR: attack ramps 0→1 linearly, decay settles exponentially on
        // the sustain level, release fades from wherever the env is. Short
        // (staccato) programs override the sustain target to 0 with a fast
        // tau — the recording dies like a real staccato take.
        if (adsr_ != nullptr)
        {
            const float atk = juce::jmax(0.001f, (*adsr_)[0].load());
            const float dec = juce::jmax(0.005f, (*adsr_)[1].load());
            const float sus = juce::jlimit(0.f, 1.f, (*adsr_)[2].load());
            const float rel = juce::jmax(0.005f, (*adsr_)[3].load());
            env_ = 0.f;
            envPhase_ = 0; // attack
            atkRate_ = 1.f / (atk * (float) sampleRate_);
            decCoef_ = std::exp(-1.0 / (dec * 0.35 * sampleRate_));
            susTarget_ = current_->shortMode ? 0.f : sus;
            shortCoef_ = current_->shortMode
                             ? std::exp(-1.0 / (0.15 * sampleRate_))
                             : 1.0f;
            releaseCoef_ = std::exp(-1.0 / (rel * sampleRate_));
        }
        else
        {
            env_ = 1.0;
            envPhase_ = 2; // straight sustain
            releaseCoef_ =
                std::exp(-1.0 / (0.08 * juce::jmax(1.0, sampleRate_)));
        }
        // Phase-coherent sustain loop: length = whole periods of the played
        // note (in INPUT frames), so the wrap lands on the same waveform
        // phase — no click. While the note is held the sound sustains
        // indefinitely; on release it continues to the natural tail.
        {
            const double periodSmp = sampleRate_ / hz; // output smp/period
            const double target = 0.5 * sampleRate_;   // ~0.5s of loop
            const double periods =
                juce::jmax(1.0, std::floor(target / periodSmp));
            loopLen_ = (int) (periodSmp * periods * ratio_);
            if (current_->shortMode)
                loopLen_ = 0; // staccato: let the recording die naturally
            // Wrap just before the file's final noise floor.
            loopEnd_ = juce::jmax(
                current_->onset + 2,
                current_->data->getNumSamples() - (int) (0.05 * sampleRate_)
                    - 1);
            if (loopLen_ <= 0 || loopLen_ > loopEnd_ - current_->onset)
                loopLen_ = 0; // too short to loop — play through
        }
    }

    void stopNote(float, bool allowTailOff) override
    {
        releasing_ = true;
        setKeyBit(false);
        if (! allowTailOff)
        {
            active_ = false;
            clearCurrentNote();
        }
    }

    void pitchWheelMoved(int newValue) override
    {
        if (pitch_ != nullptr)
            pitch_->pitchBend.store(
                juce::jlimit(-1.f, 1.f, (float) (newValue - 8192) / 8192.f));
    }

    void controllerMoved(int controller, int newValue) override
    {
        if (pitch_ == nullptr)
            return;
        const float norm = juce::jlimit(0.f, 1.f, (float) newValue / 127.f);
        if (controller == 1)
            pitch_->modWheel.store(norm);
        else if (controller == 11)
            pitch_->expression.store(norm);
    }

    void aftertouchChanged(int newAftertouchValue) override
    {
        aftertouch_ = juce::jlimit(
            0.f, 1.f, (float) newAftertouchValue / 127.f);
    }

    void channelPressureChanged(int newChannelPressureValue) override
    {
        aftertouch_ = juce::jlimit(
            0.f, 1.f, (float) newChannelPressureValue / 127.f);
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
        const int fadeStart = juce::jmax(0, len - (int) sampleRate_);

        for (int i = 0; i < numSamples; ++i)
        {
            // Pitch modulation runs at control rate (~6 kHz at 48 kHz).
            // Expensive pow/sin calls stay out of the per-sample path.
            if (glideProgress_ < 1.0)
                glideProgress_ = juce::jmin(1.0,
                                            glideProgress_ + glideInc_);
            if (pitchEnvPhase_ < 1.0)
                pitchEnvPhase_ = juce::jmin(1.0,
                                            pitchEnvPhase_ + pitchEnvInc_);
            vibratoAge_ += 1.0 / sampleRate_;
            vibratoPhase_ += (pitch_ != nullptr
                                  ? pitch_->vibratoRate.load()
                                  : 5.f)
                             / sampleRate_;
            if (vibratoPhase_ >= 1.0)
                vibratoPhase_ -= 1.0;
            if (--pitchCounter_ <= 0)
            {
                pitchCounter_ = 8;
                updatePitchModulation();
            }
            const double ratioNow = glideCurrent_ * pitchMul_;

            int ip = (int) pos_;
            // Sustain: while held, wrap back a whole-period length instead
            // of running off the end of the recording.
            if (! releasing_ && loopLen_ > 0 && ip >= loopEnd_)
            {
                pos_ -= loopLen_;
                ip = (int) pos_;
            }
            if (ip >= len - 1)
            {
                setKeyBit(false);
                active_ = false;
                clearCurrentNote();
                break;
            }
            const float frac = (float) (pos_ - ip);
            float sm = 0.f;
            for (int c = 0; c < ch; ++c)
                sm += d.getSample(c, ip) * (1.f - frac)
                      + d.getSample(c, ip + 1) * frac;
            if (ch > 1)
                sm *= 0.5f;
            // Natural tail fade at the end of the recording.
            float tail = 1.f;
            if (ip >= fadeStart)
                tail = (float) (len - ip) / (float) (len - fadeStart);
            sm *= tail;
            sm *= env_ * lvl;
            for (int c = 0; c < out.getNumChannels(); ++c)
                out.addSample(c, startSample + i, sm);
            pos_ += ratioNow;
            // Envelope advance (attack → decay/sustain; release fade).
            if (envPhase_ == 0)
            {
                env_ += atkRate_;
                if (env_ >= 1.f)
                {
                    env_ = 1.f;
                    envPhase_ = 1;
                }
            }
            else if (envPhase_ == 1)
                env_ = susTarget_ + (env_ - susTarget_) * decCoef_;
            if (shortCoef_ < 1.f)
                env_ *= shortCoef_;
            if (releasing_)
                env_ *= releaseCoef_;
            if (env_ < 0.0005)
            {
                setKeyBit(false);
                active_ = false;
                clearCurrentNote();
                break;
            }
        }
    }

private:
    void updatePitchModulation()
    {
        // Pitch envelope: starts at the offset and settles to the true
        // note. Curve < 0 scoops quickly then eases; > 0 accelerates into
        // the note. This is the "pitch acceleration" control.
        const float envDepth = pitch_ != nullptr
                                   ? pitch_->pitchEnvDepth.load()
                                   : pitchEnvDepth_;
        const float envCurve = pitch_ != nullptr
                                   ? pitch_->pitchEnvCurve.load()
                                   : pitchEnvCurve_;
        if (pitch_ != nullptr)
            pitchEnvInc_ = 1.0
                           / ((double) juce::jmax(0.005f,
                                                  pitch_->pitchEnvTime.load())
                              * sampleRate_);
        double envSemis = 0.0;
        if (pitchEnvPhase_ < 1.0 && std::abs(envDepth) > 0.0001f)
        {
            const double curveExp = std::exp2((double) envCurve * 2.0);
            const double settled = 1.0 - std::pow(pitchEnvPhase_, curveExp);
            envSemis = (double) envDepth * settled;
        }

        // Glide: interpolate between the previous note and the target.
        if (pitch_ != nullptr)
            glideInc_ = 1.0
                        / ((double) juce::jmax(0.001f, pitch_->glide.load())
                           * sampleRate_);
        if (glideProgress_ < 1.0)
        {
            const float curve = pitch_ != nullptr
                                    ? pitch_->glideCurve.load()
                                    : 0.f;
            const double curved =
                std::pow(glideProgress_, std::exp2((double) curve * 2.0));
            glideCurrent_ =
                glideStart_ + (glideTarget_ - glideStart_) * curved;
        }
        else
            glideCurrent_ = glideTarget_;

        // Vibrato: delayed fade-in, scaled by mod wheel and pressure.
        double vibSemis = 0.0;
        if (pitch_ != nullptr)
        {
            const float depthCents = pitch_->vibratoDepth.load();
            if (depthCents > 0.001f)
            {
                const double delay =
                    juce::jmax(0.f, pitch_->vibratoDelay.load());
                const double fade =
                    juce::jmax(0.001f, pitch_->vibratoFade.load());
                const double fadeIn = juce::jlimit(
                    0.0, 1.0, (vibratoAge_ - delay) / fade);
                const double expressive =
                    1.0 + 1.5 * pitch_->modWheel.load() + 0.5 * aftertouch_;
                vibSemis = (double) depthCents / 100.0 * fadeIn
                           * expressive
                           * std::sin(juce::MathConstants<double>::twoPi
                                      * vibratoPhase_);
            }
        }

        const double bend = pitch_ != nullptr
                                ? pitch_->pitchBend.load()
                                      * pitch_->bendRange.load()
                                : 0.0;
        const double velPitch = pitch_ != nullptr
                                    ? (velocity_ * 2.f - 1.f)
                                          * pitch_->velocityPitch.load()
                                          / 100.0
                                    : 0.0;
        pitchMul_ = std::exp2((bend + envSemis + vibSemis + velPitch) / 12.0);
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
                rr_ = (rr_ + 1) % (int) same.size();
                best = same[(size_t) rr_];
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
              const std::array<std::atomic<float>, 4>* adsr = nullptr,
              PitchParams* pitch = nullptr)
    {
        tables_ = tables;
        level_ = level;
        mask_ = mask;
        adsr_ = adsr;
        pitch_ = pitch;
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
    int loopLen_ = 0, loopEnd_ = 0;
    float env_ = 1.0f, releaseCoef_ = 0.999f;
    float atkRate_ = 0.f, decCoef_ = 0.999f, susTarget_ = 1.f;
    float shortCoef_ = 1.f;
    int envPhase_ = 2; // 0 attack, 1 decay/sustain, 2 plain
    const std::array<std::atomic<float>, 4>* adsr_ = nullptr;
    float stacDecay_ = 1.0f;
    TableRef* tables_ = nullptr;
    const std::atomic<float>* level_ = nullptr;
    std::atomic<std::uint64_t>* mask_ = nullptr;
    PitchParams* pitch_ = nullptr;

    // Portamento / pitch state.
    double glideStart_ = 1.0, glideTarget_ = 1.0, glideCurrent_ = 1.0;
    double glideProgress_ = 1.0, glideInc_ = 1.0;
    double pitchEnvPhase_ = 1.0, pitchEnvInc_ = 0.0;
    float pitchEnvDepth_ = 0.f, pitchEnvTime_ = 0.2f, pitchEnvCurve_ = 0.f;
    double vibratoPhase_ = 0.0, vibratoAge_ = 0.0;
    float vibratoRate_ = 5.f, vibratoDepth_ = 0.f;
    float vibratoDelay_ = 0.15f, vibratoFade_ = 0.25f;
    float aftertouch_ = 0.f, velocity_ = 0.8f;
    double pitchMul_ = 1.0;
    int pitchCounter_ = 0;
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
        dec_ = new juce::AudioParameterFloat(
            juce::ParameterID{"dec", 1}, u8("Decay"),
            juce::NormalisableRange<float>(0.01f, 3.f, 0.01f, 0.4f), 0.35f);
        addParameter(dec_);
        sus_ = new juce::AudioParameterFloat(
            juce::ParameterID{"sus", 1}, u8("Sustain"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.01f), 0.85f);
        addParameter(sus_);
        mono_ = new juce::AudioParameterBool(
            juce::ParameterID{"mono", 1}, u8("Mono / glide"), false);
        addParameter(mono_);

        // ---- Pitch Lab: every control is an automatable parameter, so a
        // DAW can map it to hardware, draw envelopes, or record gestures. ----
        bendRange_ = new juce::AudioParameterFloat(
            juce::ParameterID{"bend", 1}, u8("Rango de bend"),
            juce::NormalisableRange<float>(0.f, 24.f, 0.1f), 2.f);
        addParameter(bendRange_);
        glide_ = new juce::AudioParameterFloat(
            juce::ParameterID{"glide", 1}, u8("Portamento"),
            juce::NormalisableRange<float>(0.f, 2.f, 0.001f, 0.45f), 0.f);
        addParameter(glide_);
        glideCurve_ = new juce::AudioParameterFloat(
            juce::ParameterID{"gcurve", 1}, u8("Curva de glide"),
            juce::NormalisableRange<float>(-1.f, 1.f, 0.01f), 0.f);
        addParameter(glideCurve_);
        pitchEnv_ = new juce::AudioParameterFloat(
            juce::ParameterID{"penv", 1}, u8("Profundidad pitch"),
            juce::NormalisableRange<float>(-24.f, 24.f, 0.1f), 0.f);
        addParameter(pitchEnv_);
        pitchTime_ = new juce::AudioParameterFloat(
            juce::ParameterID{"ptime", 1}, u8("Tiempo pitch"),
            juce::NormalisableRange<float>(0.005f, 3.f, 0.001f, 0.4f),
            0.2f);
        addParameter(pitchTime_);
        pitchCurve_ = new juce::AudioParameterFloat(
            juce::ParameterID{"pcurve", 1}, u8("Aceleración pitch"),
            juce::NormalisableRange<float>(-1.f, 1.f, 0.01f), 0.f);
        addParameter(pitchCurve_);
        vibratoRate_ = new juce::AudioParameterFloat(
            juce::ParameterID{"vrate", 1}, u8("Velocidad vibrato"),
            juce::NormalisableRange<float>(0.1f, 12.f, 0.01f, 0.5f), 5.f);
        addParameter(vibratoRate_);
        vibratoDepth_ = new juce::AudioParameterFloat(
            juce::ParameterID{"vdepth", 1}, u8("Profundidad vibrato"),
            juce::NormalisableRange<float>(0.f, 100.f, 0.1f), 0.f);
        addParameter(vibratoDepth_);
        vibratoDelay_ = new juce::AudioParameterFloat(
            juce::ParameterID{"vdelay", 1}, u8("Retardo vibrato"),
            juce::NormalisableRange<float>(0.f, 2.f, 0.001f, 0.5f), 0.15f);
        addParameter(vibratoDelay_);
        vibratoFade_ = new juce::AudioParameterFloat(
            juce::ParameterID{"vfade", 1}, u8("Entrada vibrato"),
            juce::NormalisableRange<float>(0.005f, 2.f, 0.001f, 0.5f),
            0.25f);
        addParameter(vibratoFade_);
        velocityPitch_ = new juce::AudioParameterFloat(
            juce::ParameterID{"v2p", 1}, u8("Velocidad → pitch"),
            juce::NormalisableRange<float>(-50.f, 50.f, 0.1f), 0.f);
        addParameter(velocityPitch_);
        expression_ = new juce::AudioParameterFloat(
            juce::ParameterID{"expr", 1}, u8("Expresión"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.001f), 1.f);
        addParameter(expression_);

        synth_.addSound(new AnySound());
        for (int v = 0; v < 16; ++v)
        {
            auto* voice = new OrqVoice();
            voice->bind(&tableRef_, &voiceLevel_, &activeMask_, &adsr_,
                        &pitch_);
            synth_.addVoice(voice);
        }
        {
            juce::SpinLock::ScopedLockType lk(liveLock());
            liveList().push_back(this);
        }
        loader_ = std::thread([this] { loaderLoop(); });

        // Default to the verified flute program — set on the PARAM too, or
        // the first mismatch would load whatever sorts first. Tests can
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
    juce::AudioParameterFloat* decParam() { return dec_; }
    juce::AudioParameterFloat* susParam() { return sus_; }
    juce::AudioParameterFloat* bendRangeParam() { return bendRange_; }
    juce::AudioParameterFloat* glideParam() { return glide_; }
    juce::AudioParameterFloat* glideCurveParam() { return glideCurve_; }
    juce::AudioParameterFloat* pitchEnvParam() { return pitchEnv_; }
    juce::AudioParameterFloat* pitchTimeParam() { return pitchTime_; }
    juce::AudioParameterFloat* pitchCurveParam() { return pitchCurve_; }
    juce::AudioParameterFloat* vibratoRateParam() { return vibratoRate_; }
    juce::AudioParameterFloat* vibratoDepthParam() { return vibratoDepth_; }
    juce::AudioParameterFloat* vibratoDelayParam() { return vibratoDelay_; }
    juce::AudioParameterFloat* vibratoFadeParam() { return vibratoFade_; }
    juce::AudioParameterFloat* velocityPitchParam() { return velocityPitch_; }
    juce::AudioParameterFloat* expressionParam() { return expression_; }
    juce::AudioParameterBool* monoParam() { return mono_; }
    juce::File programsFolder() const
    {
        const auto dirs = programsDirs();
        return dirs.empty() ? juce::File{} : dirs.front();
    }
    float midiBend() const { return pitch_.pitchBend.load(); }
    float midiMod() const { return pitch_.modWheel.load(); }
    float midiExpression() const
    {
        return pitch_.expression.load();
    }

private:

    const juce::String getName() const override { return {"EZOrquestra"}; }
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
        // Decoding must NEVER run on the UI/audio threads (a program is
        // tens of MB of WAV): the loader thread does it.
        requestLoad(pendingProgram_.load());
    }
    void releaseResources() override {}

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

        // MIDI performance controllers. CC1 = mod wheel (vibrato), CC11 =
        // expression (level). Pitch-bend range stays a host parameter.
        for (const auto metadata : midi)
        {
            const auto m = metadata.getMessage();
            if (m.isController())
            {
                const float norm = (float) m.getControllerValue() / 127.f;
                if (m.getControllerNumber() == 1)
                    pitch_.modWheel.store(norm, std::memory_order_relaxed);
                else if (m.getControllerNumber() == 11)
                    pitch_.expression.store(norm,
                                            std::memory_order_relaxed);
            }
            else if (m.isPitchWheel())
                pitch_.pitchBend.store(
                    juce::jlimit(-1.f, 1.f,
                                 (float) (m.getPitchWheelValue() - 8192)
                                     / 8192.f),
                    std::memory_order_relaxed);
        }

        pitch_.bendRange.store(bendRange_->get(), std::memory_order_relaxed);
        pitch_.glide.store(glide_->get(), std::memory_order_relaxed);
        pitch_.glideCurve.store(glideCurve_->get(),
                                std::memory_order_relaxed);
        pitch_.pitchEnvDepth.store(pitchEnv_->get(),
                                   std::memory_order_relaxed);
        pitch_.pitchEnvTime.store(pitchTime_->get(),
                                  std::memory_order_relaxed);
        pitch_.pitchEnvCurve.store(pitchCurve_->get(),
                                   std::memory_order_relaxed);
        pitch_.vibratoRate.store(vibratoRate_->get(),
                                 std::memory_order_relaxed);
        pitch_.vibratoDepth.store(vibratoDepth_->get(),
                                  std::memory_order_relaxed);
        pitch_.vibratoDelay.store(vibratoDelay_->get(),
                                  std::memory_order_relaxed);
        pitch_.vibratoFade.store(vibratoFade_->get(),
                                 std::memory_order_relaxed);
        pitch_.velocityPitch.store(velocityPitch_->get(),
                                   std::memory_order_relaxed);
        pitch_.mono.store(mono_->get(), std::memory_order_relaxed);
        synth_.setMono(mono_->get());

        const float expr = juce::jlimit(
            0.f, 1.f, expression_->get()
                          * pitch_.expression.load(std::memory_order_relaxed));
        voiceLevel_.store(juce::jmax(0.f, lvl_->get()) * expr,
                          std::memory_order_relaxed);
        adsr_[0].store(atk_->get(), std::memory_order_relaxed);
        adsr_[1].store(dec_->get(), std::memory_order_relaxed);
        adsr_[2].store(sus_->get(), std::memory_order_relaxed);
        adsr_[3].store(rel_->get(), std::memory_order_relaxed);
        synth_.renderNextBlock(buffer, midi, 0, buffer.getNumSamples());
    }

    // ---- state: program index + level (ADSR live per block) ----
    void getStateInformation(juce::MemoryBlock& dest) override
    {
        juce::XmlElement x("EZORQ");
        x.setAttribute("prog", program_->getIndex());
        x.setAttribute("progname", program_->getCurrentChoiceName());
        x.setAttribute("lvl", lvl_->get());
        x.setAttribute("atk", atk_->get());
        x.setAttribute("rel", rel_->get());
        x.setAttribute("dec", dec_->get());
        x.setAttribute("sus", sus_->get());
        x.setAttribute("mono", (int) (mono_->get() ? 1 : 0));
        x.setAttribute("bend", bendRange_->get());
        x.setAttribute("glide", glide_->get());
        x.setAttribute("gcurve", glideCurve_->get());
        x.setAttribute("penv", pitchEnv_->get());
        x.setAttribute("ptime", pitchTime_->get());
        x.setAttribute("pcurve", pitchCurve_->get());
        x.setAttribute("vrate", vibratoRate_->get());
        x.setAttribute("vdepth", vibratoDepth_->get());
        x.setAttribute("vdelay", vibratoDelay_->get());
        x.setAttribute("vfade", vibratoFade_->get());
        x.setAttribute("v2p", velocityPitch_->get());
        x.setAttribute("expr", expression_->get());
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
        program_->setValueNotifyingHost(program_->convertTo0to1(
            (float) juce::jlimit(
                0, juce::jmax(0, (int) program_->choices.size() - 1),
                x->getIntAttribute("prog", 0))));
        set(lvl_, x->getDoubleAttribute("lvl", 1.0));
        set(atk_, x->getDoubleAttribute("atk", 0.0));
        set(rel_, x->getDoubleAttribute("rel", 0.15));
        set(dec_, x->getDoubleAttribute("dec", 0.35));
        set(sus_, x->getDoubleAttribute("sus", 0.85));
        mono_->setValueNotifyingHost(mono_->convertTo0to1(
            (float) x->getIntAttribute("mono", 0)));
        set(bendRange_, x->getDoubleAttribute("bend", 2.0));
        set(glide_, x->getDoubleAttribute("glide", 0.0));
        set(glideCurve_, x->getDoubleAttribute("gcurve", 0.0));
        set(pitchEnv_, x->getDoubleAttribute("penv", 0.0));
        set(pitchTime_, x->getDoubleAttribute("ptime", 0.2));
        set(pitchCurve_, x->getDoubleAttribute("pcurve", 0.0));
        set(vibratoRate_, x->getDoubleAttribute("vrate", 5.0));
        set(vibratoDepth_, x->getDoubleAttribute("vdepth", 0.0));
        set(vibratoDelay_, x->getDoubleAttribute("vdelay", 0.15));
        set(vibratoFade_, x->getDoubleAttribute("vfade", 0.25));
        set(velocityPitch_, x->getDoubleAttribute("v2p", 0.0));
        set(expression_, x->getDoubleAttribute("expr", 1.0));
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
        const bool shortProgram = x->getBoolAttribute("short", false);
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
                snd->velLo = e->getIntAttribute("v", 100) - 16;
                snd->velHi = e->getIntAttribute("v", 100) + 16;
                snd->shortMode = shortProgram;
                // AudioBuffer::read does NOT resize the destination —
                // an unsized buffer reads 0 samples (silent instrument).
                snd->data = std::make_unique<juce::AudioBuffer<float>>(
                    juce::jmin(2, (int) reader->numChannels),
                    (int) reader->lengthInSamples);
                reader->read(snd->data.get(), 0,
                             (int) reader->lengthInSamples, 0, true, true);
                snd->sampleRate = reader->sampleRate;
                delete reader;
                // Trim head noise: field-recording samples start with room
                // tone of varying length — without this every note fires
                // late by a different amount and the rhythm falls apart.
                {
                    auto* d = snd->data.get();
                    float peak = 0.f;
                    for (int c = 0; c < d->getNumChannels(); ++c)
                        for (int i = 0; i < d->getNumSamples(); ++i)
                            peak = juce::jmax(peak,
                                              std::abs(d->getSample(c, i)));
                    const float thr = peak * 0.05f;
                    int onset = 0;
                    while (onset < d->getNumSamples())
                    {
                        bool hot = false;
                        for (int c = 0; c < d->getNumChannels(); ++c)
                            if (std::abs(d->getSample(c, onset)) > thr)
                            {
                                hot = true;
                                break;
                            }
                        if (hot)
                            break;
                        ++onset;
                    }
                    // Cap: never start so late the note has no body left.
                    snd->onset = juce::jlimit(
                        0, juce::jmax(0, d->getNumSamples() - 240),
                        onset - (int) (0.005 * snd->sampleRate));
                }
                entries.push_back({ snd->rootNote, snd->velLo, snd.get() });
                fresh.push_back(std::move(snd));
            }

        // Measured roots: verify every decoded sample's ACTUAL pitch and
        // correct its rootNote — this is the ONLY guarantee that pressing
        // note N produces note N. The FFT+HPS detector is accurate to
        // ~±0.1 semitone on monophonic sources.
        //
        // OCTAVE POLICY: HPS locks an octave UP on rich string/brass timbres
        // (isolated +12/+24 deltas = artefact, ignored). But packs labelled
        // an octave off (the freesound strings) show the SAME +12 on every
        // sample — a systematic octave delta is real and must apply.
        {
            struct RootMeasure
            {
                OrqSound* snd;
                int measured, delta;
                double hz;
                double measuredCont; // continuous note (e.g. 73.56)
                double covRatio;     // measured coverage / label coverage
            };
            const auto hzOfNote = [](int n) {
                return 440.0 * std::pow(2.0, (n - 69) / 12.0);
            };
            std::vector<RootMeasure> measures;
            for (const auto& snd : fresh)
            {
                const int nSmp = snd->data->getNumSamples();
                if (snd->data->getNumChannels() < 1)
                    continue;
                if (nSmp < 4096)
                    continue;
                const double labelHz =
                    hzOfNote(snd->rootNote);
                double covM = 0.0, covL = 0.0;
                const double hz = detectPitchHzEx(
                    snd->data->getReadPointer(0), nSmp, snd->sampleRate,
                    labelHz, &covM, &covL);
                const double covRatio =
                    covL > 1e-9 ? covM / covL : (covM > 1e-9 ? 99.0 : 1.0);
                if (hz <= 0)
                    continue;
                const double cont =
                    69.0 + 12.0 * std::log2(hz / 440.0);
                const int measured =
                    juce::jlimit(24, 108, (int) std::lround(cont));
                measures.push_back({ snd.get(), measured,
                                     measured - snd->rootNote, hz, cont,
                                     covRatio });
            }
            // CORRECTION POLICY v3:
            //  - within 3/4 tone of the label: keep the integer root, tune
            //    the residual in cents (always safe).
            //  - an OCTAVE delta shared by a RUN of >= 4 consecutive
            //    samples (root order) = a series labelled an octave off:
            //    real, apply. Scattered octaves are HPS up-locks or
            //    sub-harmonic reads on pedal-register material: artefacts.
            //  - |delta| <= 3 non-octave: nearest-ladder tweak, apply.
            //  - anything else (scattered ±5..±11, ±19…): the label wins —
            //    packs with precise names (BASS_TROMBONE_SOFT_C1) are right
            //    and the detector is guessing below its 55 Hz floor.
            std::sort(measures.begin(), measures.end(),
                      [](const RootMeasure& a, const RootMeasure& b) {
                          return a.snd->rootNote < b.snd->rootNote;
                      });
            std::map<int, int> octaveRuns;
            {
                int i = 0;
                while (i < (int) measures.size())
                {
                    int j = i;
                    while (j < (int) measures.size()
                           && measures[j].delta == measures[i].delta)
                        ++j;
                    if (measures[i].delta != 0
                        && measures[i].delta % 12 == 0)
                        octaveRuns[measures[i].delta]
                            = std::max(octaveRuns[measures[i].delta], j - i);
                    i = j;
                }
            }
            for (const auto& m : measures)
            {
                const double fine = m.snd->rootNote - m.measuredCont;
                if (std::abs(fine) <= 0.75)
                {
                    m.snd->tuneCents = (float) (fine * 100.0);
                    continue;
                }
                // Octave deltas (either direction) are real when a RUN of
                // >= 4 consecutive samples shares them (whole mislabelled
                // series) OR the measured series explains far more peak
                // power than the label's (covRatio: the piccolo's top
                // sample is a true mislabel; the flute's FF 034 sub-octave
                // detector lock scores ratio ≈ 1 and keeps its label).
                const bool octaveReal =
                    m.delta % 12 == 0
                    && (octaveRuns[m.delta] >= 4
                        || m.covRatio >= 1.3);
                const bool ladderTweak = m.delta != 0
                                         && std::abs(m.delta) <= 3;
                if (! octaveReal && ! ladderTweak)
                    continue; // label wins; detector untrustworthy here
                std::fprintf(stderr,
                             "[ezorq] raiz medida %d -> %d (%.1f Hz) %s\n",
                             m.snd->rootNote, m.measured, m.hz,
                             m.snd->name.toRawUTF8());
                m.snd->rootNote = m.measured;
                m.snd->tuneCents =
                    (float) juce::jlimit(-100.0, 100.0,
                                         (m.snd->rootNote - m.measuredCont)
                                             * 100.0);
            }
        }

        // Key ranges and velocity tiles are built from the LABEL note
        // (entries were captured pre-correction): the trigger zone stays
        // where the pack put the sample, while rootNote+tuneCents tune it
        // to its true measured pitch. Correcting the root moved the zones
        // and left whole key regions with NO sample (silent notes).

        std::fprintf(stderr, "[ezorq] loadProgram(%d): %zu sounds, keys %d-%d\n",
                     index, fresh.size(),
                     fresh.empty() ? -1 : fresh.front()->rootNote,
                     fresh.empty() ? -1 : fresh.back()->rootNote);
        {
            int lo = 127, hi = 0;
            for (const auto& snd : fresh)
            {
                lo = juce::jmin(lo, snd->rootNote);
                hi = juce::jmax(hi, snd->rootNote);
            }
            rangeLo_.store(fresh.empty() ? -1 : lo, std::memory_order_relaxed);
            rangeHi_.store(fresh.empty() ? -1 : hi, std::memory_order_relaxed);
        }

        // Key ranges: per UNIQUE root note — every velocity layer of a note
        // shares its span. Ranges per SAMPLE gave the 2nd..Nth layers an
        // inverted (empty) span, so the exact-match pick never saw them and
        // every loud note fell back to the quiet pp layer.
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
        {
            size_t i = 0;
            while (i < entries.size())
            {
                size_t j = i;
                while (j < entries.size() && entries[j].note == entries[i].note)
                    ++j;
                const size_t layers = j - i;
                for (size_t k = 0; k < layers; ++k)
                {
                    const int vlo = (int) ((k * 128) / layers);
                    const int vhi = (int) (((k + 1) * 128) / layers) - 1;
                    auto* snd = entries[i + k].sound;
                    snd->velLo = vlo;
                    snd->velHi = vhi;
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
    juce::AudioParameterFloat* dec_ = nullptr;
    juce::AudioParameterFloat* sus_ = nullptr;
    std::array<std::atomic<float>, 4> adsr_ { { 0.f, 0.35f, 0.85f, 0.15f } };

    PitchParams pitch_;
    OrqSynthesiser synth_;
    TableRef tableRef_;
    juce::AudioParameterBool* mono_ = nullptr;
    juce::AudioParameterFloat* bendRange_ = nullptr;
    juce::AudioParameterFloat* glide_ = nullptr;
    juce::AudioParameterFloat* glideCurve_ = nullptr;
    juce::AudioParameterFloat* pitchEnv_ = nullptr;
    juce::AudioParameterFloat* pitchTime_ = nullptr;
    juce::AudioParameterFloat* pitchCurve_ = nullptr;
    juce::AudioParameterFloat* vibratoRate_ = nullptr;
    juce::AudioParameterFloat* vibratoDepth_ = nullptr;
    juce::AudioParameterFloat* vibratoDelay_ = nullptr;
    juce::AudioParameterFloat* vibratoFade_ = nullptr;
    juce::AudioParameterFloat* velocityPitch_ = nullptr;
    juce::AudioParameterFloat* expression_ = nullptr;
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
    friend class PitchLab;
    friend class EnvelopeCanvas;
};

// Interactive pitch gesture. Drag in the plot to set depth (vertical) and
// duration (horizontal). The result is written to host parameters, so it
// can be automated or mapped exactly like the knobs.
class PitchLab : public juce::Component
{
public:
    explicit PitchLab(ezorq::EzOrqProcessor& proc) : proc_(proc)
    {
        setMouseCursor(juce::MouseCursor::CrosshairCursor);
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(ui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(ui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto plot = getPlot();
        const float x0 = plot.getX();
        const float x1 = plot.getRight();
        const float y0 = plot.getY();
        const float y1 = plot.getBottom();

        // Grid.
        g.setColour(ui::line.withAlpha(0.55f));
        for (int semi = -24; semi <= 24; semi += 12)
        {
            const float y = yForDepth((float) semi);
            g.drawHorizontalLine((int) std::round(y), x0, x1);
            g.setFont(juce::FontOptions(8.5f));
            g.setColour(ui::muted.withAlpha(0.65f));
            g.drawText(juce::String(semi > 0 ? "+" : "") + juce::String(semi),
                       (int) x0 - 23, (int) y - 7, 20, 14,
                       juce::Justification::centredRight);
            g.setColour(ui::line.withAlpha(0.55f));
        }
        const float zeroY = yForDepth(0.f);
        g.setColour(ui::muted.withAlpha(0.55f));
        g.drawHorizontalLine((int) std::round(zeroY), x0, x1);
        for (float t : { 0.005f, 0.02f, 0.05f, 0.1f, 0.2f, 0.5f, 1.f, 2.f, 3.f })
        {
            const float x = xForTime(t);
            if (x > x1)
                continue;
            g.setColour(ui::line.withAlpha(0.30f));
            g.drawVerticalLine((int) std::round(x), y0, y1);
        }

        const auto depth = proc_.pitchEnvParam()->get();
        const auto time = proc_.pitchTimeParam()->get();
        const auto curve = proc_.pitchCurveParam()->get();
        const auto glide = proc_.glideParam()->get();
        const auto gcurve = proc_.glideCurveParam()->get();
        const auto vibDepth = proc_.vibratoDepthParam()->get();
        const auto vibRate = proc_.vibratoRateParam()->get();

        // Pitch envelope path.
        juce::Path env;
        env.startNewSubPath(x0, yForDepth(depth));
        for (int i = 1; i <= 80; ++i)
        {
            const float t = (float) i / 80.f;
            const float phase = juce::jlimit(0.f, 1.f, t * time / 3.f);
            const float settled = 1.f - std::pow(
                juce::jmax(0.0001f, phase), std::exp2(curve * 2.f));
            const float semis = depth * settled;
            const float x = x0 + (xForTime(juce::jmax(0.005f, time)) - x0) * t;
            env.lineTo(x, yForDepth(semis));
        }
        juce::Path fill(env);
        fill.lineTo(x1, zeroY);
        fill.lineTo(x0, zeroY);
        fill.closeSubPath();
        g.setColour(ui::gold.withAlpha(0.10f));
        g.fillPath(fill);
        g.setColour(ui::gold);
        g.strokePath(env, juce::PathStrokeType(
                             2.2f, juce::PathStrokeType::curved,
                             juce::PathStrokeType::rounded));

        // Portamento preview (represented as a musical 7-semitone slide).
        juce::Path glidePath;
        if (glide > 0.001f)
        {
            glidePath.startNewSubPath(x0, yForDepth(7.f));
            for (int i = 1; i <= 64; ++i)
            {
                const float t = (float) i / 64.f;
                const float curved = std::pow(t, std::exp2(gcurve * 2.f));
                const float x = x0 + (xForTime(glide) - x0) * t;
                glidePath.lineTo(x, yForDepth(7.f - 7.f * curved));
            }
            g.setColour(ui::mint.withAlpha(0.9f));
            g.strokePath(glidePath, juce::PathStrokeType(
                                      1.7f, juce::PathStrokeType::curved,
                                      juce::PathStrokeType::rounded));
        }
        else
        {
            g.setColour(ui::mint.withAlpha(0.35f));
            g.drawHorizontalLine((int) std::round(zeroY), x0, x1);
        }

        // Vibrato waveform in the lower strip.
        auto vib = getVibratoStrip();
        g.setColour(ui::blue.withAlpha(0.12f));
        g.fillRoundedRectangle(vib, 4.f);
        juce::Path wave;
        const float amp = vib.getHeight() * 0.30f
                          * juce::jlimit(0.f, 1.f, vibDepth / 100.f);
        wave.startNewSubPath(vib.getX(), vib.getCentreY());
        for (int i = 0; i <= 160; ++i)
        {
            const float t = (float) i / 160.f;
            wave.lineTo(vib.getX() + t * vib.getWidth(),
                        vib.getCentreY()
                            + std::sin(t * juce::MathConstants<float>::twoPi
                                       * juce::jmax(1.f, vibRate) * 0.55f)
                                  * amp);
        }
        g.setColour(ui::blue.withAlpha(0.9f));
        g.strokePath(wave, juce::PathStrokeType(
                               1.2f, juce::PathStrokeType::curved,
                               juce::PathStrokeType::rounded));
        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(8.5f));
        g.drawText("VIBRATO", vib.getX() + 6, vib.getY(),
                   vib.getWidth() - 12, (int) vib.getHeight(),
                   juce::Justification::centredLeft);

        // Handle.
        const auto handle = juce::Point<float>(
            xForTime(juce::jmax(0.005f, time)), yForDepth(depth));
        g.setColour(ui::gold.withAlpha(0.25f));
        g.fillEllipse(handle.x - 8.f, handle.y - 8.f, 16.f, 16.f);
        g.setColour(ui::gold);
        g.fillEllipse(handle.x - 3.5f, handle.y - 3.5f, 7.f, 7.f);

        // Readout. Keep it compact when the card is narrow so it never
        // collides with the "drag to draw" hint.
        g.setColour(ui::text);
        g.setFont(juce::FontOptions(9.0f).withStyle("Bold"));
        const bool roomy = getWidth() > 380;
        const auto readout = roomy
            ? "DEPTH " + juce::String(depth, 1) + " st   TIME "
                  + formatTime(time) + "   CURVE " + juce::String(curve, 2)
            : "D " + juce::String(depth, 1) + "  T " + formatTime(time)
                  + "  C " + juce::String(curve, 2);
        g.drawText(readout, 12, 8, getWidth() - 24, 14,
                   juce::Justification::centredRight);
        g.setColour(ui::muted);
        g.setFont(juce::FontOptions(8.0f));
        g.drawText(roomy ? "ARRASTRA PARA DIBUJAR EL GESTO"
                         : "ARRASTRA",
                   12, 8, getWidth() - 24, 14,
                   juce::Justification::centredLeft);
    }

    void mouseDown(const juce::MouseEvent& e) override
    {
        if (! getPlot().contains(e.position))
            return;
        dragging_ = true;
        proc_.pitchEnvParam()->beginChangeGesture();
        proc_.pitchTimeParam()->beginChangeGesture();
        updateFromMouse(e.position);
    }

    void mouseDrag(const juce::MouseEvent& e) override
    {
        if (dragging_)
            updateFromMouse(e.position);
    }

    void mouseUp(const juce::MouseEvent&) override
    {
        if (! dragging_)
            return;
        dragging_ = false;
        proc_.pitchEnvParam()->endChangeGesture();
        proc_.pitchTimeParam()->endChangeGesture();
    }

private:
    juce::Rectangle<float> getPlot() const
    {
        auto r = getLocalBounds().toFloat().reduced(12.f);
        r.removeFromTop(18.f);
        r.removeFromBottom(38.f);
        r.reduce(22.f, 0.f);
        return r;
    }
    juce::Rectangle<float> getVibratoStrip() const
    {
        auto r = getLocalBounds().toFloat().reduced(12.f);
        return r.removeFromBottom(28.f);
    }
    float xForTime(float time) const
    {
        const auto plot = getPlot();
        const float lo = 0.005f, hi = 3.f;
        const float norm = std::log(juce::jmax(lo, time) / lo)
                           / std::log(hi / lo);
        return plot.getX() + norm * plot.getWidth();
    }
    float yForDepth(float semis) const
    {
        const auto plot = getPlot();
        return plot.getCentreY()
               - juce::jlimit(-24.f, 24.f, semis) / 24.f
                     * plot.getHeight() * 0.5f;
    }
    void updateFromMouse(juce::Point<float> point)
    {
        const auto plot = getPlot();
        const float xNorm = juce::jlimit(0.f, 1.f,
            (point.x - plot.getX()) / juce::jmax(1.f, plot.getWidth()));
        const float yNorm = juce::jlimit(0.f, 1.f,
            (point.y - plot.getY()) / juce::jmax(1.f, plot.getHeight()));
        const float time = 0.005f * std::pow(3.f / 0.005f, xNorm);
        const float depth = (0.5f - yNorm) * 48.f;
        proc_.pitchTimeParam()->setValueNotifyingHost(
            proc_.pitchTimeParam()->convertTo0to1(time));
        proc_.pitchEnvParam()->setValueNotifyingHost(
            proc_.pitchEnvParam()->convertTo0to1(depth));
        repaint();
    }
    static juce::String formatTime(float seconds)
    {
        return seconds < 1.f ? juce::String(juce::roundToInt(seconds * 1000.f))
                                 + " ms"
                             : juce::String(seconds, 2) + " s";
    }

    ezorq::EzOrqProcessor& proc_;
    bool dragging_ = false;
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
        const float a = proc_.atkParam()->get();
        const float d = proc_.decParam()->get();
        const float s = proc_.susParam()->get();
        const float rel = proc_.relParam()->get();
        const float total = a + d + rel + 0.05f;
        const float aw = a / total * plot.getWidth();
        const float dw = d / total * plot.getWidth();
        const float rw = rel / total * plot.getWidth();

        g.setColour(ui::line.withAlpha(0.45f));
        for (int i = 1; i < 4; ++i)
            g.drawVerticalLine((int) (plot.getX() + plot.getWidth() * i / 4.f),
                               plot.getY(), plot.getBottom());
        g.setColour(ui::muted.withAlpha(0.45f));
        g.drawHorizontalLine((int) plot.getBottom(), plot.getX(),
                             plot.getRight());

        const float susY = plot.getBottom() - s * (plot.getHeight() - 5.f) - 3.f;
        juce::Path path;
        path.startNewSubPath(plot.getX(), plot.getBottom());
        path.lineTo(plot.getX() + aw, plot.getY() + 3.f);
        path.quadraticTo(plot.getX() + aw + dw * 0.22f,
                         plot.getY() + 3.f + (susY - plot.getY()) * 0.60f,
                         plot.getX() + aw + dw, susY);
        path.lineTo(plot.getRight() - rw, susY);
        path.quadraticTo(plot.getRight() - rw * 0.36f,
                         plot.getBottom() - (plot.getBottom() - susY) * 0.20f,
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
        g.drawText("A", (int) plot.getX(), (int) plot.getBottom() + 2, 20, 12,
                   juce::Justification::centredLeft);
        g.drawText("D", (int) (plot.getX() + aw + 2), (int) plot.getBottom() + 2,
                   20, 12, juce::Justification::centredLeft);
        g.drawText("S", (int) (plot.getX() + aw + dw + 2),
                   (int) plot.getBottom() + 2, 20, 12,
                   juce::Justification::centredLeft);
        g.drawText("R", (int) (plot.getRight() - rw + 2),
                   (int) plot.getBottom() + 2, 20, 12,
                   juce::Justification::centredLeft);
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
          browserCard_(u8("BIBLIOTECA"), ui::blue),
          pitchCard_(u8("PITCH LAB"), ui::gold),
          motionCard_(u8("MODULACIÓN"), ui::mint),
          voiceCard_(u8("VOZ · AMPLITUD"), ui::coral),
          pitchLab_(proc), envCanvas_(proc), keys_(proc)
    {
        setLookAndFeel(&lookAndFeel_);
        setOpaque(true);
        setResizable(true, true);
        setResizeLimits(1000, 640, 1800, 1200);

        params_ = {
            proc_.programParam(), proc_.lvlParam(), proc_.atkParam(),
            proc_.relParam(), proc_.decParam(), proc_.susParam(),
            proc_.bendRangeParam(), proc_.glideParam(),
            proc_.glideCurveParam(), proc_.pitchEnvParam(),
            proc_.pitchTimeParam(), proc_.pitchCurveParam(),
            proc_.vibratoRateParam(), proc_.vibratoDepthParam(),
            proc_.vibratoDelayParam(), proc_.vibratoFadeParam(),
            proc_.velocityPitchParam(), proc_.expressionParam(),
            proc_.monoParam()
        };
        for (auto* p : params_)
            p->addListener(this);

        // Header.
        brand_.setText(u8("EZORQUESTRA"), juce::dontSendNotification);
        brand_.setFont(juce::FontOptions(23.0f).withStyle("Bold"));
        brand_.setColour(juce::Label::textColourId, ui::text);
        addAndMakeVisible(brand_);
        subtitle_.setText(u8("ORCHESTRAL SAMPLER · PITCH LAB"),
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
        for (auto* c : { &browserCard_, &pitchCard_, &motionCard_, &voiceCard_ })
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

        // Pitch card.
        addAndMakeVisible(pitchLab_);
        setupKnob(bendKnob_, u8("BEND"), ui::gold,
                  proc_.bendRangeParam(), 1, " st");
        setupKnob(glideKnob_, u8("GLIDE"), ui::mint,
                  proc_.glideParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(glideCurveKnob_, u8("CURVA"), ui::mint,
                  proc_.glideCurveParam(), 2, "");
        setupKnob(pitchDepthKnob_, u8("DEPTH"), ui::gold,
                  proc_.pitchEnvParam(), 1, " st");
        setupKnob(pitchTimeKnob_, u8("TIEMPO"), ui::gold,
                  proc_.pitchTimeParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(pitchCurveKnob_, u8("ACEL."), ui::gold,
                  proc_.pitchCurveParam(), 2, "");

        // Motion card.
        setupKnob(vibRateKnob_, u8("VIB RATE"), ui::blue,
                  proc_.vibratoRateParam(), 2, " Hz");
        setupKnob(vibDepthKnob_, u8("VIB DEPTH"), ui::blue,
                  proc_.vibratoDepthParam(), 0, " ct");
        setupKnob(vibDelayKnob_, u8("VIB DELAY"), ui::blue,
                  proc_.vibratoDelayParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(vibFadeKnob_, u8("VIB FADE"), ui::blue,
                  proc_.vibratoFadeParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(velPitchKnob_, u8("VEL → PITCH"), ui::mint,
                  proc_.velocityPitchParam(), 0, " ct");

        // Voice card.
        addAndMakeVisible(envCanvas_);
        setupKnob(levelKnob_, u8("NIVEL"), ui::coral,
                  proc_.lvlParam(), 2, "");
        setupKnob(exprKnob_, u8("EXPRESIÓN"), ui::coral,
                  proc_.expressionParam(), 2, "");
        setupKnob(atkKnob_, u8("ATAQUE"), ui::coral,
                  proc_.atkParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(decKnob_, u8("DECAY"), ui::coral,
                  proc_.decParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        setupKnob(susKnob_, u8("SUSTAIN"), ui::coral,
                  proc_.susParam(), 2, "");
        setupKnob(relKnob_, u8("RELEASE"), ui::coral,
                  proc_.relParam(), 0, " s",
                  [](double v) { return formatTime((float) v); });
        monoButton_.setButtonText(u8("MONO / GLIDE"));
        monoButton_.setClickingTogglesState(true);
        monoButton_.onClick = [this] {
            auto* p = proc_.monoParam();
            p->setValueNotifyingHost(p->convertTo0to1(
                monoButton_.getToggleState() ? 1.f : 0.f));
        };
        addAndMakeVisible(monoButton_);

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
        hints_.setText(u8("BEND 0.0 st   ·   MOD 0%   ·   EXPR 100%"
                          "      CC1 vibrato · CC11 expresión · "
                          "todos los controles son automatizables"),
                       juce::dontSendNotification);
        startTimerHz(30);
        setSize(1120, 720);
    }

    ~EzOrqEditor() override
    {
        stopTimer();
        for (auto* p : params_)
            p->removeListener(this);
        setLookAndFeel(nullptr);
    }

    void parameterValueChanged(int, float) override
    {
        juce::Component::SafePointer<EzOrqEditor> safe(this);
        juce::MessageManager::callAsync([safe] {
            if (safe != nullptr)
                safe->updateFromParam();
        });
    }
    void parameterGestureChanged(int, bool) override {}

    void timerCallback() override
    {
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
        const float bend = proc_.midiBend() * proc_.bendRangeParam()->get();
        const int mod = juce::roundToInt(proc_.midiMod() * 100.f);
        const int expr = juce::roundToInt(proc_.midiExpression() * 100.f);
        hints_.setText(u8("BEND ") + juce::String(bend, 1)
                           + u8(" st   ·   MOD ") + juce::String(mod)
                           + u8("%   ·   EXPR ") + juce::String(expr)
                           + u8("%      CC1 vibrato · CC11 expresión · "
                                "todos los controles son automatizables"),
                       juce::dontSendNotification);
        pitchLab_.repaint();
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
        pitchCard_.setBounds(center.removeFromTop(topH));
        center.removeFromTop(10);
        motionCard_.setBounds(center);
        voiceCard_.setBounds(right);

        layoutBrowser();
        layoutPitch();
        layoutMotion();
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

    void layoutPitch()
    {
        auto inner = pitchCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        const int knobW = juce::jlimit(154, 194,
                                       (int) (inner.getWidth() * 0.33f));
        auto knobArea = inner.removeFromRight(knobW);
        inner.removeFromRight(8);
        pitchLab_.setBounds(inner);
        layoutGrid(knobArea,
                   { &bendKnob_, &glideKnob_, &glideCurveKnob_,
                     &pitchDepthKnob_, &pitchTimeKnob_, &pitchCurveKnob_ },
                   3);
    }

    void layoutMotion()
    {
        auto inner = motionCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        layoutGrid(inner,
                   { &vibRateKnob_, &vibDepthKnob_, &vibDelayKnob_,
                     &vibFadeKnob_, &velPitchKnob_ },
                   3);
    }

    void layoutVoice()
    {
        auto inner = voiceCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        auto monoArea = inner.removeFromBottom(25);
        monoButton_.setBounds(monoArea);
        inner.removeFromBottom(8);
        envCanvas_.setBounds(inner.removeFromTop(
            juce::jlimit(104, 160, (int) (inner.getHeight() * 0.30f))));
        inner.removeFromTop(8);
        layoutGrid(inner,
                   { &levelKnob_, &exprKnob_, &atkKnob_, &decKnob_,
                     &susKnob_, &relKnob_ },
                   2);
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
        if (updating_)
            return;
        juce::ScopedValueSetter<bool> guard(updating_, true);

        knobValue(levelKnob_, proc_.lvlParam());
        knobValue(exprKnob_, proc_.expressionParam());
        knobValue(atkKnob_, proc_.atkParam());
        knobValue(decKnob_, proc_.decParam());
        knobValue(susKnob_, proc_.susParam());
        knobValue(relKnob_, proc_.relParam());
        knobValue(bendKnob_, proc_.bendRangeParam());
        knobValue(glideKnob_, proc_.glideParam());
        knobValue(glideCurveKnob_, proc_.glideCurveParam());
        knobValue(pitchDepthKnob_, proc_.pitchEnvParam());
        knobValue(pitchTimeKnob_, proc_.pitchTimeParam());
        knobValue(pitchCurveKnob_, proc_.pitchCurveParam());
        knobValue(vibRateKnob_, proc_.vibratoRateParam());
        knobValue(vibDepthKnob_, proc_.vibratoDepthParam());
        knobValue(vibDelayKnob_, proc_.vibratoDelayParam());
        knobValue(vibFadeKnob_, proc_.vibratoFadeParam());
        knobValue(velPitchKnob_, proc_.velocityPitchParam());
        monoButton_.setToggleState(proc_.monoParam()->get(),
                                   juce::dontSendNotification);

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
        pitchLab_.repaint();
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
    OrqLookAndFeel lookAndFeel_;
    juce::Label brand_, subtitle_, programLabel_, status_, hints_;
    juce::Label sectionLabels_[3], libraryInfo_;
    juce::TextEditor search_;
    juce::TextButton reloadButton_, folderButton_;
    juce::ToggleButton monoButton_;
    Card browserCard_, pitchCard_, motionCard_, voiceCard_;
    PitchLab pitchLab_;
    EnvelopeCanvas envCanvas_;
    PianoKeys keys_;

    Knob bendKnob_, glideKnob_, glideCurveKnob_;
    Knob pitchDepthKnob_, pitchTimeKnob_, pitchCurveKnob_;
    Knob vibRateKnob_, vibDepthKnob_, vibDelayKnob_, vibFadeKnob_;
    Knob velPitchKnob_;
    Knob levelKnob_, exprKnob_, atkKnob_, decKnob_, susKnob_, relKnob_;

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

juce::AudioProcessor* create() { return new EzOrqProcessor(); }

juce::AudioProcessorEditor* EzOrqProcessor::createEditor()
{
    return new EzOrqEditor(*this);
}
} // namespace ezorq
