#include <cadence/cadence_engine.h>
#include <cadence/engine.hpp>
#include <cadence/model.hpp>
#include "../src/ezinst.h"
#include "../src/ezsynth.h"
#include "../src/ezsynth2.h"
#include "../src/ezorq.h"
#include "../src/ezdrums.h"
#include "../src/ezq4.h"
#include "../src/ezreverb.h"
#include "../src/ezdelay.h"
#include "../src/ezautofilter.h"
#include "../src/ezchorus.h"
#include "../src/ezdrive.h"
#include "../src/ezutility.h"
#include "../src/magenta_vae.h"
#include "../src/ai_generation.h"
#include <fstream>

#include <juce_audio_formats/juce_audio_formats.h>

#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

void printUsage()
{
    std::fprintf(stderr,
        "cadence-cli - Cadence engine test harness\n"
        "\n"
        "usage:\n"
        "  cadence-cli devices\n"
        "  cadence-cli fx-test\n"
        "      renders an impulse + noise through every built-in effect and\n"
        "      verifies finite, non-silent output. Also dumps their parameters.\n"
        "  cadence-cli midi-monitor\n"
        "      injects note/CC/pitch-bend messages and verifies the controller\n"
        "      monitor used by the MiniLab 3 performance panel, including\n"
        "      pads reserved for transport/performance actions.\n"
        "  cadence-cli tone <out.wav> [seconds=3] [freq=440]\n"
        "  cadence-cli play <file> [seconds=9999]\n"
        "  cadence-cli selftest <file>\n"
        "  cadence-cli proj-demo <out.wav> [--play]\n"
        "      builds a 3-track project from generated tones, verifies mixing\n"
        "      (clip placement, solo, mute) via offline renders, writes <out.wav>,\n"
        "      and with --play also plays the project live.\n"
        "  cadence-cli doc-test <workdir>\n"
        "      verifies undo/redo and project save/load round-trip.\n"
        "  cadence-cli rectest\n"
        "      verifies the record pipeline end-to-end with a synthesized tone.\n"
        "  cadence-cli mastertest\n"
        "      verifies the master bus fader and master insert chain.\n"
        "  cadence-cli devrestart\n"
        "      restarts the UR22 while playing and checks device/position.\n"
        "  cadence-cli devswitchin <input> <buffer>\n"
        "      opens UR22 input+output at 48 kHz (device diagnostic).\n"
        "  cadence-cli churntest\n"
        "      swaps instrument/fx snapshots while the audio thread renders.\n"
        "  cadence-cli ezsynthbench\n"
        "      16-voice EZSynth realtime benchmark at 48 and 96 kHz.\n"
        "  cadence-cli midi-live [seconds=20] [input-index]\n"
        "      prints real events from the selected hardware MIDI input.\n"
        "  cadence-cli editortest\n"
        "      replaces the plugin behind an open editor window.\n"
        "  cadence-cli ezinstshot [program]\n"
        "      renders the EZInstruments editor at 1120x720 and 1000x640.\n"
        "  cadence-cli editorloadtest <project.ezmpp>\n"
        "      opens Analog Lab V editors, replaces one, then tears down.\n"
        "  cadence-cli renderproject <project.ezmpp> <out.wav> [seconds] [bits]\n"
        "      renders a real project offline (export regression).\n"
        "  cadence-cli vae-test <models-dir>\n"
        "      loads the Magenta MusicVAE checkpoints and runs sample/encode/decode.\n"
        "  cadence-cli ai-test [models-dir]\n"
        "      end-to-end AI generation test (analysis, model, apply, undo).\n"
        "  cadence-cli mix-test\n"
        "      offline mix analysis, JSON report, one-entry apply and undo.\n"
        "  cadence-cli arranger-test\n"
        "      AI song plan: context JSON, multi-track apply and one-step undo.\n"
        "  cadence-cli eqclicktest\n"
        "      checks the EQ does not reset its state at block boundaries.\n");
}

int cmdDevices()
{
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: could not open audio device: %s\n", engine.lastErrorUtf8());
        return 1;
    }

    std::printf("output device : %s\n", engine.currentOutputDeviceName().toRawUTF8());
    std::printf("sample rate   : %.0f Hz\n", engine.sampleRate());
    std::printf("buffer size   : %d samples\n", engine.currentBufferSizeSamples());
    std::printf("known outputs : ");
    for (const auto& name : engine.outputDeviceNames())
        std::printf("%s; ", name.toRawUTF8());
    std::printf("\n");
    const int midiCount = engine.midiInputNames().size();
    std::printf("MIDI inputs   : ");
    for (int i = 0; i < midiCount; ++i)
        std::printf("[%d] %s; ", i, engine.midiInputNameAtUtf8(i));
    std::printf("\nselected MIDI : %d\n", engine.selectedMidiInputIndex());
    return 0;
}

int cmdPlugins()
{
    cadence::Engine engine;
    const auto t0 = std::chrono::steady_clock::now();
    engine.scanPluginsNow();
    const double secs = std::chrono::duration<double>(
                            std::chrono::steady_clock::now() - t0).count();
    const int n = engine.pluginCount();
    std::printf("plugins found: %d (%.1f s)\n", n, secs);
    for (int i = 0; i < n; ++i)
        std::printf("  [%s%s] %s\n",
                    engine.pluginFormatAt(i),
                    engine.pluginIsInstrumentAt(i) ? ",inst" : "",
                    engine.pluginNameAt(i));
    return n > 0 ? 0 : 1;
}

int writeToneWav(const juce::File& outFile, double seconds, double freq)
{
    if (seconds <= 0.0 || freq <= 0.0)
    {
        std::fprintf(stderr, "error: seconds and freq must be positive\n");
        return 1;
    }

    constexpr double sampleRate = 44100.0;
    const int numSamples = static_cast<int>(sampleRate * seconds);
    const double fadeSamples = 0.02 * sampleRate;

    std::vector<float> left(static_cast<size_t>(numSamples));
    std::vector<float> right(static_cast<size_t>(numSamples));
    for (int i = 0; i < numSamples; ++i)
    {
        const double t = i / sampleRate;
        const double fade = juce::jlimit(0.0, 1.0,
            juce::jmin(i / fadeSamples, (numSamples - i) / fadeSamples));
        left[i]  = static_cast<float>(0.4 * fade
            * std::sin(juce::MathConstants<double>::twoPi * freq * t));
        right[i] = static_cast<float>(0.4 * fade
            * std::sin(juce::MathConstants<double>::twoPi * (freq + 1.0) * t));
    }

    const float* channels[2] = { left.data(), right.data() };

    // FileOutputStream appends to existing files; regenerate from scratch.
    outFile.deleteFile();

    auto fileStream = outFile.createOutputStream();
    if (fileStream == nullptr)
    {
        std::fprintf(stderr, "error: cannot open %s for writing\n",
                     outFile.getFullPathName().toRawUTF8());
        return 1;
    }

    juce::AudioFormatWriterOptions options;
    options = options.withSampleRate(sampleRate)
                     .withNumChannels(2)
                     .withBitsPerSample(16);

    juce::WavAudioFormat wavFormat;
    std::unique_ptr<juce::OutputStream> stream = std::move(fileStream);
    auto writer = wavFormat.createWriterFor(stream, options);
    if (writer == nullptr)
    {
        std::fprintf(stderr, "error: cannot create wav writer\n");
        return 1;
    }

    writer->writeFromFloatArrays(channels, 2, numSamples);
    writer.reset();
    if (stream != nullptr)
        stream->flush();

    std::printf("wrote %s (%.1f s, %.0f Hz, stereo 44.1 kHz)\n",
                outFile.getFullPathName().toRawUTF8(), seconds, freq);
    return 0;
}

int writeChordWav(const juce::File& outFile, double seconds,
                  const std::vector<int>& midiPitches)
{
    if (seconds <= 0.0 || midiPitches.empty())
        return 1;

    constexpr double sampleRate = 44100.0;
    const int numSamples = static_cast<int>(sampleRate * seconds);
    const double fadeSamples = 0.03 * sampleRate;
    std::vector<float> left(static_cast<size_t>(numSamples), 0.0f);
    std::vector<float> right(static_cast<size_t>(numSamples), 0.0f);

    for (int i = 0; i < numSamples; ++i)
    {
        const double t = i / sampleRate;
        const double fade = juce::jlimit(
            0.0, 1.0, juce::jmin(i / fadeSamples,
                                 (numSamples - i) / fadeSamples));
        double sum = 0.0;
        for (int pitch : midiPitches)
        {
            const double freq = 440.0 * std::pow(2.0, (pitch - 69) / 12.0);
            // A few harmonics make the chroma less pure-sine and closer to a
            // real instrument without needing a sample library.
            sum += std::sin(juce::MathConstants<double>::twoPi * freq * t)
                 + 0.35 * std::sin(juce::MathConstants<double>::twoPi * freq * 2.0 * t);
        }
        const float value = static_cast<float>(
            0.16 * fade * sum / std::sqrt((double) midiPitches.size()));
        left[(size_t) i] = value;
        right[(size_t) i] = value;
    }

    const float* channels[2] = { left.data(), right.data() };
    outFile.deleteFile();
    auto fileStream = outFile.createOutputStream();
    if (fileStream == nullptr)
        return 1;

    juce::AudioFormatWriterOptions options;
    options = options.withSampleRate(sampleRate)
                     .withNumChannels(2)
                     .withBitsPerSample(16);
    juce::WavAudioFormat wavFormat;
    std::unique_ptr<juce::OutputStream> stream = std::move(fileStream);
    auto writer = wavFormat.createWriterFor(stream, options);
    if (writer == nullptr)
        return 1;
    writer->writeFromFloatArrays(channels, 2, numSamples);
    writer.reset();
    if (stream != nullptr)
        stream->flush();
    return 0;
}

int cmdTone(const char* path, double seconds, double freq)
{
    return writeToneWav(juce::File(juce::String::fromUTF8(path)), seconds, freq);
}

int cmdPlay(const char* path, double maxSeconds)
{
    CadenceEngine* engine = cadence_engine_create();
    if (cadence_engine_initialise(engine) != kCadenceOk)
    {
        std::fprintf(stderr, "error: could not open audio device: %s\n",
                     cadence_engine_last_error(engine));
        cadence_engine_destroy(engine);
        return 1;
    }

    if (cadence_engine_load_file(engine, path) != kCadenceOk)
    {
        std::fprintf(stderr, "error: %s\n", cadence_engine_last_error(engine));
        cadence_engine_destroy(engine);
        return 1;
    }

    std::printf("loaded %s - %.2f s @ %.0f Hz (%d track)\n", path,
                cadence_engine_duration_seconds(engine),
                cadence_engine_sample_rate(engine),
                cadence_engine_track_count(engine));

    cadence_engine_play(engine);
    const auto startClock = std::chrono::steady_clock::now();

    while (cadence_engine_is_playing(engine))
    {
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
        std::printf("\r  %6.2f / %.2f s", cadence_engine_position_seconds(engine),
                    cadence_engine_duration_seconds(engine));
        std::fflush(stdout);

        const double elapsed = std::chrono::duration<double>(
            std::chrono::steady_clock::now() - startClock).count();
        if (elapsed >= maxSeconds)
        {
            cadence_engine_stop(engine);
            break;
        }
    }

    std::printf("\nstopped\n");
    cadence_engine_destroy(engine);
    return 0;
}

int cmdSelfTest(const char* path)
{
    CadenceEngine* engine = cadence_engine_create();
    if (cadence_engine_initialise(engine) != kCadenceOk
        || cadence_engine_load_file(engine, path) != kCadenceOk)
    {
        std::fprintf(stderr, "error: %s\n", cadence_engine_last_error(engine));
        cadence_engine_destroy(engine);
        return 1;
    }

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-28s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };

    cadence_engine_play(engine);
    std::this_thread::sleep_for(std::chrono::milliseconds(400));
    check("is playing", cadence_engine_is_playing(engine) == 1);

    cadence_engine_pause(engine);
    const double pausedPos = cadence_engine_position_seconds(engine);
    check("pause keeps position", cadence_engine_is_playing(engine) == 0 && pausedPos > 0.2);

    cadence_engine_seek(engine, 1.5);
    check("seek", std::abs(cadence_engine_position_seconds(engine) - 1.5) < 0.01);

    cadence_engine_play(engine);
    std::this_thread::sleep_for(std::chrono::milliseconds(250));
    check("resume from seek", [&]{
        const int playing = cadence_engine_is_playing(engine);
        const double pos = cadence_engine_position_seconds(engine);
        if (playing != 1 || pos <= 1.5)
            std::printf("    [dbg] playing=%d pos=%.3f\n", playing, pos);
        return playing == 1 && pos > 1.5;
    }());

    cadence_engine_stop(engine);
    check("stop rewinds", !cadence_engine_is_playing(engine)
        && cadence_engine_position_seconds(engine) == 0.0);

    cadence_engine_set_gain(engine, 0.0f);
    check("set gain", cadence_engine_last_error(engine)[0] == '\0');

    std::printf(failures == 0 ? "selftest: all ok\n" : "selftest: %d FAILURES\n", failures);
    cadence_engine_destroy(engine);
    return failures == 0 ? 0 : 1;
}

// Builds the demo project: 3 tracks, one 3 s clip each at 0 / 2 / 4 s,
// tone sources generated on the fly. The 44.1 kHz sources land in a 48 kHz
// project on purpose, to exercise the load-time resample.
juce::Result buildDemoProject(cadence::Engine& engine, const juce::File& dir)
{
    dir.createDirectory();

    struct Part { const char* file; double freq; const char* track; int color; double start; float gain; float pan; };
    const Part parts[] = {
        { "demo_tone_440.wav", 440.0, "Drums", 0, 0.0, 1.0f,  0.0f },
        { "demo_tone_660.wav", 660.0, "Bass",  3, 2.0, 0.8f, -0.6f },
        { "demo_tone_330.wav", 330.0, "Keys",  6, 4.0, 0.9f,  0.6f },
    };

    if (engine.newProject(48000.0).failed())
        return juce::Result::fail(engine.lastErrorUtf8());

    for (const auto& part : parts)
    {
        const juce::File toneFile = dir.getChildFile(part.file);
        if (writeToneWav(toneFile, 3.0, part.freq) != 0)
            return juce::Result::fail("could not generate " + toneFile.getFullPathName());

        const auto trackId = engine.addTrack(part.track, part.color);
        if (trackId < 0)
            return juce::Result::fail(engine.lastErrorUtf8());

        if (engine.setTrackPan(trackId, part.pan).failed())
            return juce::Result::fail(engine.lastErrorUtf8());

        if (engine.addClip(trackId, toneFile, part.start, part.gain) < 0)
            return juce::Result::fail(engine.lastErrorUtf8());
    }

    return juce::Result::ok();
}

// RMS of both channels in [t0, t1) of a wav file; -1 if unreadable.
double rmsInRange(juce::AudioFormatManager& formats, const juce::File& file, double t0, double t1)
{
    std::unique_ptr<juce::AudioFormatReader> reader(formats.createReaderFor(file));
    if (reader == nullptr)
        return -1.0;

    const int sr = (int) reader->sampleRate;
    const int total = (int) reader->lengthInSamples;
    const int start = juce::jlimit(0, total, (int) (t0 * sr));
    const int len = juce::jlimit(0, total - start, (int) ((t1 - t0) * sr));
    if (len <= 0)
        return 0.0;

    juce::AudioBuffer<float> buffer((int) reader->numChannels, len);
    reader->read(&buffer, 0, len, start, true, true);

    double sum = 0.0;
    for (int ch = 0; ch < buffer.getNumChannels(); ++ch)
    {
        const float* data = buffer.getReadPointer(ch);
        for (int i = 0; i < len; ++i)
            sum += (double) data[i] * data[i];
    }
    return std::sqrt(sum / ((double) len * buffer.getNumChannels()));
}

// Helpers shared by the EZSynth 2.0 feature tests. They address parameters by
// their stable ABI id, exactly like a host or the Studio does.
juce::AudioProcessorParameter* findProcParam(juce::AudioProcessor* proc,
                                             const juce::String& id)
{
    for (auto* p : proc->getParameters())
        if (auto* withId =
                dynamic_cast<juce::AudioProcessorParameterWithID*>(p);
            withId != nullptr && withId->paramID == id)
            return p;
    return nullptr;
}

bool setProcParam(juce::AudioProcessor* proc, const juce::String& id,
                  float raw)
{
    auto* p = findProcParam(proc, id);
    if (p == nullptr)
        return false;
    if (auto* c = dynamic_cast<juce::AudioParameterChoice*>(p))
        c->setValueNotifyingHost(c->convertTo0to1(raw));
    else if (auto* f = dynamic_cast<juce::AudioParameterFloat*>(p))
        f->setValueNotifyingHost(f->convertTo0to1(raw));
    else if (auto* i = dynamic_cast<juce::AudioParameterInt*>(p))
        i->setValueNotifyingHost(i->convertTo0to1((int) std::lround(raw)));
    else if (auto* b = dynamic_cast<juce::AudioParameterBool*>(p))
        b->setValueNotifyingHost(raw > 0.5f ? 1.f : 0.f);
    else
        return false;
    return true;
}

bool getProcParam(juce::AudioProcessor* proc, const juce::String& id,
                  float& raw)
{
    auto* p = findProcParam(proc, id);
    if (p == nullptr)
        return false;
    if (auto* c = dynamic_cast<juce::AudioParameterChoice*>(p))
        raw = (float) c->getIndex();
    else if (auto* f = dynamic_cast<juce::AudioParameterFloat*>(p))
        raw = f->get();
    else if (auto* i = dynamic_cast<juce::AudioParameterInt*>(p))
        raw = (float) i->get();
    else if (auto* b = dynamic_cast<juce::AudioParameterBool*>(p))
        raw = b->get() ? 1.f : 0.f;
    else
        return false;
    return true;
}

int cmdProjDemo(const char* outPath, bool playLive)
{
    const juce::File outFile(juce::String::fromUTF8(outPath));
    const juce::File dir = outFile.getParentDirectory().isDirectory()
        ? outFile.getParentDirectory()
        : juce::File::getCurrentWorkingDirectory();

    cadence::Engine engine;
    if (buildDemoProject(engine, dir).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::printf("project: %d tracks, duration %.3f s @ %.0f Hz\n",
                engine.trackCount(), engine.durationSeconds(), engine.sampleRate());

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-42s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };

    // Full render: three 3 s clips at 0 / 2 / 4 -> duration ~7 s.
    const juce::File full = dir.getChildFile("proj_demo_verify_full.wav");
    if (engine.renderToFile(full, 9999.0).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    const double expected = 4.0 + 3.0; // clips: 3 s sources at 0 / 2 / 4 s (resampling keeps duration)
    std::unique_ptr<juce::AudioFormatReader> r(formats.createReaderFor(full));
    const double actual = r != nullptr ? (double) r->lengthInSamples / r->sampleRate : -1.0;
    check("render length ~ 7.00 s", std::abs(actual - expected) < 0.02);
    check("  seg 0.0-0.5 audible (Drums)", rmsInRange(formats, full, 0.0, 0.5) > 0.02);
    check("  seg 3.1-3.6 audible (Bass only)", rmsInRange(formats, full, 3.1, 3.6) > 0.02);
    check("  seg 5.2-5.7 audible (Keys)", rmsInRange(formats, full, 5.2, 5.7) > 0.02);

    // Solo Drums: everything else must go silent. Track ids start at 1 and
    // Drums is the first track added by buildDemoProject.
    const auto drums = 1;
    if (engine.setTrackSolo(drums, true).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    const juce::File soloed = dir.getChildFile("proj_demo_verify_solo.wav");
    if (engine.renderToFile(soloed, 4.0).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    check("solo Drums: seg 0.0-0.5 audible", rmsInRange(formats, soloed, 0.0, 0.5) > 0.02);
    check("solo Drums: seg 3.1-3.6 silent", rmsInRange(formats, soloed, 3.1, 3.6) < 0.000001);
    check("solo Drums: seg 5.2-5.7 silent", rmsInRange(formats, soloed, 5.2, 5.7) < 0.000001);
    engine.setTrackSolo(drums, false);

    // Mute Drums: 0-2 s region goes silent (Bass starts at 2 s).
    if (engine.setTrackMute(drums, true).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    const juce::File muted = dir.getChildFile("proj_demo_verify_mute.wav");
    if (engine.renderToFile(muted, 2.0).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    check("mute Drums: seg 0.0-0.5 silent", rmsInRange(formats, muted, 0.0, 0.5) < 0.000001);
    engine.setTrackMute(drums, false);

    // Final render of the unmuted project.
    if (engine.renderToFile(outFile, 9999.0).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::printf("wrote %s (%.2f s)\n", outPath, engine.durationSeconds());

    if (playLive)
    {
        if (engine.initialise().failed())
        {
            std::printf("audio device unavailable (%s); skipping live playback\n",
                        engine.lastErrorUtf8());
        }
        else
        {
            std::printf("playing project live...\n");
            engine.play();
            std::this_thread::sleep_for(std::chrono::milliseconds(
                (int) ((engine.durationSeconds() + 0.3) * 1000.0)));
            engine.stop();
        }
    }

    std::printf(failures == 0 ? "proj-demo: all ok\n" : "proj-demo: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}

int cmdDocTest(const char* dirPath)
{
    const juce::File dir(juce::String::fromUTF8(dirPath));
    dir.createDirectory();

    cadence::Engine engine;
    if (buildDemoProject(engine, dir).failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-42s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };
    auto durationNear = [&](double expected) {
        return std::abs(engine.durationSeconds() - expected) < 0.02;
    };

    const double fullDur = 4.0 + 144002.0 / 48000.0;  // 3 clips of 3 s (resampled) at 0/2/4
    const double shortDur = 2.0 + 144002.0 / 48000.0; // after removing/moving the last clip

    check("build: 3 tracks", engine.trackCount() == 3);
    check("build: duration ~ 7.00 s", durationNear(fullDur));
    check("build: undo stack non-empty", engine.canUndo());

    check("save", ! engine.saveProject(dir.getChildFile("doc_test.cadence")).failed());

    check("removeTrack -> 2 tracks", engine.removeTrack(1).wasOk() && engine.trackCount() == 2);
    check("undo restores track", engine.undo() && engine.trackCount() == 3);
    check("redo removes track", engine.redo() && engine.trackCount() == 2);
    check("undo again", engine.undo() && engine.trackCount() == 3);

    check("removeClip(3) -> ~5.00 s", engine.removeClip(3).wasOk() && durationNear(shortDur));
    check("undo restores clip", engine.undo() && durationNear(fullDur));
    check("redo removes clip", engine.redo() && durationNear(shortDur));
    engine.undo();
    check("undo again -> ~7.00 s", durationNear(fullDur));

    engine.setClipGain(1, 0.0f);
    const juce::File gainFile = dir.getChildFile("doc_test_gain.wav");
    engine.renderToFile(gainFile, 2.0);
    check("clip gain 0 renders silent", rmsInRange(formats, gainFile, 0.0, 0.5) < 0.000001);
    engine.undo();
    engine.renderToFile(gainFile, 2.0);
    check("undo restores clip gain", rmsInRange(formats, gainFile, 0.0, 0.5) > 0.02);

    // Mono material keeps the constant-power pan law (3 dB down at centre,
    // Cubase's default for mono); stereo material pans as a balance, so a
    // centred stereo clip renders at unity. The generated tone is stereo and
    // 0.4 peak -> body RMS 0.4/sqrt(2) = 0.283 at unity.
    engine.setClipFades(1, 0.2, 0.0);
    engine.renderToFile(gainFile, 2.0);
    const double fadedHead = rmsInRange(formats, gainFile, 0.0, 0.05);
    const double body = rmsInRange(formats, gainFile, 0.6, 0.9);
    check("centred stereo clip renders at unity",
          body > 0.25 && body < 0.31);
    check("fade-in ducks clip head",
          fadedHead < body * 0.25 && fadedHead > 0.001 && body > 0.15);
    engine.undo();
    engine.renderToFile(gainFile, 2.0);
    check("undo restores fades",
          rmsInRange(formats, gainFile, 0.0, 0.05) > body * 0.6);

    check("setClipStart(3, 1.0) -> ~5.00 s",
          engine.setClipStart(3, 1.0).wasOk() && durationNear(shortDur));
    check("undo restores position", engine.undo() && durationNear(fullDur));

    // Trim via setClipBounds: clip3 (id 3) to 5.0..6.0 s, offset 0.5.
    check("clip max length ~3.00 s",
          std::abs(engine.clipLengthMax(3) - 3.0000417) < 0.01);
    check("setClipBounds trims -> ~6.00 s",
          engine.setClipBounds(3, 5.0, 0.5, 1.0).wasOk() && durationNear(6.0));
    check("undo restores bounds", engine.undo() && durationNear(fullDur));

    engine.saveProject(dir.getChildFile("doc_test.cadence"));
    const auto saved = dir.getChildFile("doc_test.cadence").loadFileAsString();
    check("saved JSON uses relative paths",
          saved.contains("demo_tone_440.wav") && ! saved.contains(dir.getFullPathName()));

    check("newProject: empty", ! engine.newProject(48000.0).failed()
        && engine.trackCount() == 0 && ! engine.canUndo());

    check("loadProject: 3 tracks, ~7.00 s", ! engine.loadProject(dir.getChildFile("doc_test.cadence")).failed()
        && engine.trackCount() == 3 && durationNear(fullDur) && ! engine.canUndo());

    const juce::File loaded = dir.getChildFile("doc_test_loaded.wav");
    engine.renderToFile(loaded, 9999.0);
    check("loaded project renders audio", rmsInRange(formats, loaded, 0.0, 0.5) > 0.02);

    std::printf(failures == 0 ? "doc-test: all ok\n" : "doc-test: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}


int cmdTestDeviceSwitch(int bufferSize, const char* inputName = "")
{
    cadence::Engine engine;
    engine.initialise();
    std::printf("BEFORE: output=%s buffer=%d inputs=%d\n",
                engine.currentOutputDeviceName().toRawUTF8(),
                engine.currentBufferSizeSamples(),
                engine.deviceInputChannelCount());

    const auto r = engine.setDeviceConfig(
        "Steinberg UR22", inputName, 48000, bufferSize);
    std::printf("setDeviceConfig: %s\n",
                r.failed() ? r.getErrorMessage().toRawUTF8() : "ok");
    std::printf("AFTER: output=%s buffer=%d inputs=%d\n",
                engine.currentOutputDeviceName().toRawUTF8(),
                engine.currentBufferSizeSamples(),
                engine.deviceInputChannelCount());
    return 0;
}



// Master bus regression: the master fader must scale the final mix (after
// master inserts), not each track. The old code applied masterGain per track
// and never processed masterFxChain_ at all.
int cmdMasterTest()
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Tone", 0);
    writeToneWav(juce::File("/tmp/cadence_master_tone.wav"), 1.0, 440.0);
    engine.addClip(track, juce::File("/tmp/cadence_master_tone.wav"), 0.0, 1.0);

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    engine.setMasterGain(1.0f);
    const auto fullResult = engine.renderToFileEx(
        juce::File("/tmp/cadence_master_full.wav"), 999, 16);
    engine.setMasterGain(0.5f);
    const auto halfResult = engine.renderToFileEx(
        juce::File("/tmp/cadence_master_half.wav"), 999, 16);

    const double rmsFull = rmsInRange(formats,
                                      juce::File("/tmp/cadence_master_full.wav"),
                                      0.1, 0.9);
    const double rmsHalf = rmsInRange(formats,
                                      juce::File("/tmp/cadence_master_half.wav"),
                                      0.1, 0.9);
    const double ratio = rmsFull > 0.0 ? rmsHalf / rmsFull : 0.0;
    const bool gainOk = fullResult.wasOk() && halfResult.wasOk()
        && ratio > 0.45 && ratio < 0.55;

    // Master insert chain: add the built-in EQ, render, then bypass it.
    int eqIndex = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZ EQ Pro")
        {
            eqIndex = i;
            break;
        }
    bool fxOk = true;
    if (eqIndex >= 0)
    {
        fxOk = engine.addMasterFx(eqIndex).wasOk()
            && engine.masterFxCount() == 1
            && juce::String(engine.masterFxNameAt(0)) == "EZ EQ Pro";
        const auto fxResult = engine.renderToFileEx(
            juce::File("/tmp/cadence_master_fx.wav"), 999, 16);
        const double rmsFx = rmsInRange(formats,
                                        juce::File("/tmp/cadence_master_fx.wav"),
                                        0.1, 0.9);
        fxOk = fxOk && fxResult.wasOk() && rmsFx > 0.001;
        fxOk = fxOk && engine.setMasterFxBypass(0, true).wasOk()
            && engine.masterFxBypassAt(0);
        const auto bypassResult = engine.renderToFileEx(
            juce::File("/tmp/cadence_master_bypass.wav"), 999, 16);
        const double rmsBypass = rmsInRange(
            formats, juce::File("/tmp/cadence_master_bypass.wav"), 0.1, 0.9);
        fxOk = fxOk && bypassResult.wasOk() && rmsBypass > 0.001;

        // Master inserts used to disappear on reload: projectFromVar parsed
        // masterGain but silently ignored masterFx. The saved chain must
        // survive a save/load round-trip.
        const auto roundTrip = juce::File("/tmp/cadence_master_roundtrip.ezmpp");
        bool persistOk = engine.saveProject(roundTrip).wasOk();
        if (persistOk)
        {
            persistOk = engine.newProject(44100).wasOk()
                && engine.loadProject(roundTrip).wasOk()
                && engine.masterFxCount() == 1
                && juce::String(engine.masterFxNameAt(0)) == "EZ EQ Pro"
                && engine.masterFxBypassAt(0);
        }
        fxOk = fxOk && persistOk;
    }

    std::printf("mastertest: full=%.5f half=%.5f ratio=%.2f gain=%s "
                "fx=%s\n",
                rmsFull, rmsHalf, ratio,
                gainOk ? "ok" : "FAIL", fxOk ? "ok" : "FAIL");
    return gainOk && fxOk ? 0 : 1;
}

// Device lifecycle regression: restartAudio() must reopen the SAME device and
// keep playing from the same position. The old implementation silently
// reopened the default device and lost the UR22 selection.
int cmdDeviceRestart()
{
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::printf("devrestart: skipped — no audio device\n");
        return 0;
    }
    engine.newProject(48000);
    const auto track = engine.addTrack("Tone", 0);
    writeToneWav(juce::File("/tmp/cadence_devrestart.wav"), 5.0, 440.0);
    engine.addClip(track, juce::File("/tmp/cadence_devrestart.wav"), 0.0, 1.0);

    const auto switchResult = engine.setDeviceConfig("Steinberg UR22", "",
                                                     48000, 512);
    if (switchResult.failed())
    {
        std::printf("devrestart: skipped — UR22 unavailable (%s)\n",
                    switchResult.getErrorMessage().toRawUTF8());
        return 0;
    }

    engine.play();
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    const auto beforeName = engine.currentOutputDeviceName();
    const int beforeBuffer = engine.currentBufferSizeSamples();
    const double beforePos = engine.positionSeconds();
    const bool beforePlaying = engine.isPlaying();

    const auto restart = engine.restartAudio();
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    const auto afterName = engine.currentOutputDeviceName();
    const int afterBuffer = engine.currentBufferSizeSamples();
    const double afterPos = engine.positionSeconds();
    const bool afterPlaying = engine.isPlaying();
    const bool running = engine.audioDeviceRunning();
    const int recoveries = engine.audioRecoveryCount();

    std::printf("devrestart: %s -> %s, buffer %d -> %d, playing %d -> %d, "
                "pos %.2f -> %.2f, running=%d recoveries=%d\n",
                beforeName.toRawUTF8(), afterName.toRawUTF8(),
                beforeBuffer, afterBuffer, beforePlaying ? 1 : 0,
                afterPlaying ? 1 : 0, beforePos, afterPos,
                running ? 1 : 0, recoveries);

    engine.stop();
    const bool ok = restart.wasOk()
        && beforeName == afterName
        && beforeBuffer == afterBuffer
        && afterPlaying
        && afterPos + 0.01 >= beforePos
        && running
        && recoveries == 0;
    std::printf("devrestart: %s\n", ok ? "ok" : "FAIL");
    return ok ? 0 : 1;
}

// Lifetime regression: swap instrument/fx snapshots while the audio thread
// renders. The old code read node->instrument/node->fx without synchronisation
// and destroyed the old plugin instance immediately; this test would crash or
// use freed memory. With immutable snapshots it must stay finite and silent
// of NaNs.
int cmdChurnTest()
{
    // The plugin format manager constructs JUCE MessageListeners. Headless
    // CLI runs have no event system, so initialise it for this test only.
    juce::ScopedJuceInitialiser_GUI init;

    cadence::PluginHost host;
    host.setup();

    juce::String synthUid, eqUid;
    for (int i = 0; i < host.pluginCount(); ++i)
    {
        auto desc = host.descriptionAt(i);
        if (desc == nullptr)
            continue;
        if (desc->name == "EZSynth")
            synthUid = desc->createIdentifierString();
        else if (desc->name == "EZ EQ Pro")
            eqUid = desc->createIdentifierString();
    }
    if (synthUid.isEmpty())
    {
        std::printf("churntest: skipped — EZSynth not registered\n");
        return 0;
    }

    auto project = std::make_shared<cadence::Project>();
    project->sampleRate = 48000.0;
    project->tempoBpm = 120.0;
    cadence::Track track;
    track.id = 1;
    track.type = cadence::Track::Type::Instrument;
    track.name = "Churn";
    track.instrument.pluginUid = synthUid;
    track.instrument.name = "EZSynth";
    auto midi = std::make_shared<cadence::MidiClipData>();
    for (int i = 0; i < 8; ++i)
        midi->notes.push_back({ i * 0.25, 0.2, 60 + i, 0.8f, 0.0 });
    cadence::Clip clip;
    clip.id = 1;
    clip.startSeconds = 0.0;
    clip.lengthSeconds = 60.0;
    clip.midi = midi;
    track.clips.push_back(clip);
    project->tracks.push_back(track);
    project->nextTrackId = 2;
    project->nextClipId = 2;

    cadence::ProjectAudioSource source;
    source.setProject(project);
    source.prepareToPlay(512, 48000.0);
    source.reconcileNodes(*project, host, 512, false);
    source.play();

    std::atomic<bool> stop { false };
    std::atomic<bool> bad { false };
    std::thread render([&] {
        juce::AudioBuffer<float> block(2, 512);
        while (! stop.load(std::memory_order_relaxed))
        {
            block.clear();
            juce::AudioSourceChannelInfo info { &block, 0, 512 };
            source.getNextAudioBlock(info);
            for (int ch = 0; ch < 2; ++ch)
                for (int i = 0; i < 512; ++i)
                    if (! std::isfinite(block.getSample(ch, i)))
                    {
                        bad.store(true, std::memory_order_relaxed);
                        stop.store(true, std::memory_order_relaxed);
                        return;
                    }
        }
    });

    for (int iter = 0; iter < 80 && ! stop.load(); ++iter)
    {
        auto next = std::make_shared<cadence::Project>(*project);
        auto& t = next->tracks[0];
        if ((iter % 2) == 0 && eqUid.isNotEmpty())
        {
            cadence::FxSlot slot;
            slot.pluginUid = eqUid;
            slot.name = "EZ EQ Pro";
            t.fx.push_back(slot);
        }
        else
        {
            t.fx.clear();
        }
        // Alternate the instrument instance too: empty -> internal synth,
        // EZSynth -> hosted instrument. This is the exact replacement that
        // used to free a live plugin under the audio thread.
        if ((iter % 4) == 3)
            t.instrument = {};
        else
        {
            t.instrument.pluginUid = synthUid;
            t.instrument.name = "EZSynth";
        }
        source.setProject(next);
        source.reconcileNodes(*next, host, 512, false);
        std::this_thread::sleep_for(std::chrono::milliseconds(3));
    }

    stop.store(true, std::memory_order_relaxed);
    render.join();
    source.releaseResources();

    std::printf("churntest: 80 snapshot swaps while rendering — %s\n",
                bad.load() ? "NaN/FAIL" : "ok");
    return bad.load() ? 1 : 0;
}

// Regression: replacing the plugin behind an open editor must not destroy
// the live VST3 editor inside openInstrumentEditor()'s own callback. Analog
// Lab V crashed in VST3PluginWindow::componentVisibilityChanged when the old
// window was erased synchronously.
int cmdEditorTest()
{
    juce::ScopedJuceInitialiser_GUI init;

    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Editor", 0,
                                       cadence::Track::Type::Instrument);

    int synthIndex = -1;
    int drumsIndex = -1;
    int orchestraIndex = -1;
    int instrumentsIndex = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
    {
        const juce::String name(engine.pluginNameAt(i));
        if (name == "EZSynth")
            synthIndex = i;
        else if (name == "EZDrums")
            drumsIndex = i;
        else if (name == "EZOrchestra")
            orchestraIndex = i;
        else if (name == "EZInstruments")
            instrumentsIndex = i;
    }
    if (synthIndex < 0 || drumsIndex < 0 || orchestraIndex < 0
        || instrumentsIndex < 0)
    {
        std::printf("editortest: skipped — built-in instruments not found\n");
        return 0;
    }

    auto open = [&](int pluginIndex) {
        if (engine.setTrackInstrumentPlugin(track, pluginIndex).failed())
            return false;
        return engine.openInstrumentEditor(track).wasOk();
    };

    bool ok = open(synthIndex);
    ok = open(orchestraIndex) && ok;
    ok = open(instrumentsIndex) && ok; // replaces the live EZOrchestra editor
    ok = open(drumsIndex) && ok;       // replaces the live EZInstruments editor
    ok = open(synthIndex) && ok;       // replaces the live EZDrums editor

    // Let queued retirement, timer and state-release work run. Before the
    // editor was owned by its window, replacing EZOrchestra left its 30 Hz
    // timer alive against a freed processor and this pump crashed.
    juce::Timer::callAfterDelay(700, [] {
        juce::MessageManager::getInstance()->stopDispatchLoop();
    });
    juce::MessageManager::getInstance()->runDispatchLoop();

    std::printf("editortest: instrument editor replacement — %s\n",
                ok ? "ok" : "FAIL");
    return ok ? 0 : 1;
}

// Stress the editor lifetime with a real project: open Analog Lab V editors,
// then replace the plugin behind one of them and tear the Engine down with
// the windows still open. This is the exact path that produced the
// PluginEditorWindow/VST3PluginWindow crash reports.
int cmdEditorLoadTest(const char* path)
{
    juce::ScopedJuceInitialiser_GUI init;

    cadence::Engine engine;
    if (engine.initialise().failed())
        std::fprintf(stderr, "warn: device: %s\n", engine.lastErrorUtf8());
    const auto loaded = engine.loadProject(juce::File(juce::String::fromUTF8(path)));
    if (loaded.failed())
    {
        std::printf("editorloadtest: load failed: %s\n",
                    loaded.getErrorMessage().toRawUTF8());
        return 1;
    }
    while (engine.hasPendingPluginJobs())
        engine.pumpOnePluginJob();

    int synthIndex = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZSynth")
            synthIndex = i;

    int opened = 0;
    int replaced = 0;
    for (int i = 0; i < engine.trackCount(); ++i)
    {
        const auto id = engine.trackIdAt(i);
        if (engine.trackType(id) != 1)
            continue;
        const juce::String name(engine.trackInstrumentName(id));
        if (! name.containsIgnoreCase("Analog Lab"))
            continue;
        if (engine.openInstrumentEditor(id).wasOk())
            ++opened;
        if (synthIndex >= 0
            && engine.setTrackInstrumentPlugin(id, synthIndex).wasOk())
        {
            // Replaces the live Analog Lab V instance while its editor is
            // open; the old window must be retired, not destroyed inline.
            if (engine.openInstrumentEditor(id).wasOk())
                ++replaced;
        }
        break;
    }

    std::printf("editorloadtest: opened=%d replaced=%d — %s\n",
                opened, replaced,
                opened > 0 && replaced > 0 ? "ok" : "FAIL");
    return opened > 0 && replaced > 0 ? 0 : 1;
}

// Load a real project and render it offline. Used to reproduce export
// crashes/hangs with heavy VST3 instruments (Analog Lab V, ZENOLOGY...).
int cmdRenderProject(const char* path, const char* outPath,
                     double maxSeconds, int bits)
{
    cadence::Engine engine;
    if (const char* settings = std::getenv("CADENCE_RENDER_DEVICE_SETTINGS"))
    {
        const auto loadedSettings = engine.loadDeviceSettings(
            juce::File(juce::String::fromUTF8(settings)));
        if (loadedSettings.failed())
            std::fprintf(stderr, "warn: device settings: %s\n",
                         loadedSettings.getErrorMessage().toRawUTF8());
    }
    if (std::getenv("CADENCE_RENDER_NO_DEVICE") == nullptr
        && engine.initialise().failed())
    {
        std::fprintf(stderr, "warn: device: %s\n", engine.lastErrorUtf8());
    }
    std::fprintf(stderr, "device: output=%s buffer=%d inputs=%d\n",
                 engine.currentOutputDeviceName().toRawUTF8(),
                 engine.currentBufferSizeSamples(),
                 engine.deviceInputChannelCount());
    const auto loaded = engine.loadProject(juce::File(juce::String::fromUTF8(path)));
    if (loaded.failed())
    {
        std::printf("renderproject: load failed: %s\n",
                    loaded.getErrorMessage().toRawUTF8());
        return 1;
    }
    while (engine.hasPendingPluginJobs())
        engine.pumpOnePluginJob();

    // Diagnostic switches for the app export path: open the Analog Lab V
    // editor and/or start live playback before the offline render.
    if (std::getenv("CADENCE_RENDER_OPEN_EDITOR") != nullptr)
    {
        for (int i = 0; i < engine.trackCount(); ++i)
        {
            const auto id = engine.trackIdAt(i);
            if (engine.trackType(id) == 1
                && juce::String(engine.trackInstrumentName(id))
                       .containsIgnoreCase("Analog Lab"))
            {
                engine.openInstrumentEditor(id);
                break;
            }
        }
    }
    if (std::getenv("CADENCE_RENDER_PLAY") != nullptr)
        engine.play();

    const auto t0 = std::chrono::steady_clock::now();
    const auto result = engine.renderToFileEx(
        juce::File(juce::String::fromUTF8(outPath)), maxSeconds, bits);
    const double secs = std::chrono::duration<double>(
                            std::chrono::steady_clock::now() - t0).count();
    if (result.failed())
    {
        std::printf("renderproject: FAILED after %.1f s: %s\n", secs,
                    result.getErrorMessage().toRawUTF8());
        return 1;
    }
    std::printf("renderproject: ok in %.1f s -> %s\n", secs, outPath);

    // Keep the AppKit/JUCE loop alive after the render. A VST3 that leaves a
    // dangling run-loop timer behind crashes here, after the WAV is written —
    // exactly what the app showed after a successful export.
    if (std::getenv("CADENCE_RENDER_PUMP") != nullptr)
    {
        juce::Timer::callAfterDelay(3000, [] {
            juce::MessageManager::getInstance()->stopDispatchLoop();
        });
        juce::MessageManager::getInstance()->runDispatchLoop();
        std::printf("renderproject: message loop pump survived\n");
    }
    return 0;
}

// Regression test for the truncated-note bug: a noteOff clamped into every
// block cut each MIDI note to ~one audio block (~10 ms). A 1 s note must
// stay audible for close to its full written length.
int cmdNoteTest()
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Synth", 0,
                                       cadence::Track::Type::Instrument);
    engine.addMidiClip(track, 0.0, 3.0);
    const auto clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0); // 1 s note

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    engine.renderToFileEx(juce::File("/tmp/cadence_note1s.wav"), 999, 16);

    // Find the last sample offset whose 10 ms window RMS is still audible.
    const double threshold = 0.005;
    double lastAudible = 0.0;
    for (double t = 0.0; t < 2.5; t += 0.01)
    {
        if (rmsInRange(formats, juce::File("/tmp/cadence_note1s.wav"),
                       t, t + 0.01) > threshold)
            lastAudible = t + 0.01;
    }
    std::printf("notetest: note length 1.00 s, audible until %.2f s\n",
                lastAudible);
    const bool ok = lastAudible > 0.7; // generous: release tail may fade early
    std::printf("notetest: %s\n", ok ? "FULL LENGTH ok" : "TRUNCATED?!");
    return ok ? 0 : 1;
}

namespace {

using cadence::Clip;
using cadence::MidiClipData;
using cadence::Project;
using cadence::ProjectAudioSource;
using cadence::Track;

std::shared_ptr<const Project> makeStuckProject(const juce::String& instrumentUid,
                                                bool withNote,
                                                double clipLength)
{
    auto project = std::make_shared<Project>();
    project->sampleRate = 44100.0;
    project->nextClipId = 2;
    Track t;
    t.id = 1;
    t.name = "Stuck";
    t.type = Track::Type::Instrument;
    t.instrument.pluginUid = instrumentUid;
    t.instrument.name = "EZSynth";
    Clip c;
    c.id = 1;
    c.startSeconds = 0.0;
    c.lengthSeconds = clipLength;
    auto midi = std::make_shared<MidiClipData>();
    if (withNote)
        midi->notes.push_back({ 0.0, 3.0, 48, 0.9f, 0.0 });
    c.midi = midi;
    t.clips.push_back(c);
    project->tracks.push_back(t);
    return project;
}

// Regression: stop (and the implicit stop at the project end) must silence
// plugin voices on EVERY instrument track, including tracks that are not
// armed. Before the panic pass, a note held on an unarmed plugin track was
// never released while stopped, and sounded again on the next play even
// though it was not part of the new clip.
void renderSourceToFile(ProjectAudioSource& source, const juce::File& out,
                        double seconds, int block);

int cmdStuckTest()
{
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    constexpr int block = 512;

    cadence::PluginHost host;
    host.setup();
    juce::String synthUid;
    for (int i = 0; i < host.pluginCount(); ++i)
        if (auto desc = host.descriptionAt(i);
            desc != nullptr && desc->name == "EZSynth")
        {
            synthUid = desc->createIdentifierString();
            break;
        }
    if (synthUid.isEmpty())
    {
        std::printf("stucktest: FAIL — EZSynth not registered\n");
        return 1;
    }

    auto configure = [&](ProjectAudioSource& source,
                         const std::shared_ptr<const Project>& project)
    {
        source.setPluginHost(&host);
        source.prepareToPlay(block, 44100.0);
        source.setProject(project);
        source.reconcileNodes(*project, host, block, false);
        // Pad Etéreo: long release and sustain, exactly the kind of voice
        // that stays audible after a missed note-off.
        if (auto proc = source.instrumentProcessorFor(1))
            ezsynth::applyPresetForTest(proc.get(), 5);
    };

    auto render = [&](ProjectAudioSource& source, int blocks,
                      juce::AudioBuffer<float>& sink)
    {
        for (int i = 0; i < blocks; ++i)
        {
            sink.clear();
            const juce::AudioSourceChannelInfo info { &sink, 0, block };
            source.getNextAudioBlock(info);
        }
    };

    juce::AudioBuffer<float> sink(2, block);

    // 1) Explicit stop while a long note is still held.
    ProjectAudioSource source;
    configure(source, makeStuckProject(synthUid, true, 3.0));
    source.play();
    render(source, 30, sink); // ~0.35 s: the note is still on
    source.stop();
    source.allNotesOff();
    source.requestPanic();
    render(source, 4, sink); // deliver the stopped panic pass

    const auto silentProject = makeStuckProject(synthUid, false, 3.0);
    source.setProject(silentProject);
    source.reconcileNodes(*silentProject, host, block, false);
    source.seek(0.0);
    source.play();
    const juce::File stopOut(juce::File::createTempFile("ez_stuck_stop.wav"));
    renderSourceToFile(source, stopOut, 1.0, block);
    const float stopRms = (float) rmsInRange(formats, stopOut, 0.0, 1.0);
    stopOut.deleteFile();

    // 2) Implicit stop at the project end: the note outlives the clip.
    ProjectAudioSource ended;
    configure(ended, makeStuckProject(synthUid, true, 0.4));
    ended.play();
    render(ended, 40, sink); // past the 0.4 s project end
    const auto endedProject = makeStuckProject(synthUid, false, 3.0);
    ended.setProject(endedProject);
    ended.reconcileNodes(*endedProject, host, block, false);
    ended.seek(0.0);
    ended.play();
    const juce::File endOut(juce::File::createTempFile("ez_stuck_end.wav"));
    renderSourceToFile(ended, endOut, 1.0, block);
    const float endRms = (float) rmsInRange(formats, endOut, 0.0, 1.0);
    endOut.deleteFile();

    const float threshold = 0.01f;
    const bool ok = stopRms < threshold && endRms < threshold;
    std::printf("stucktest: stop residual=%.5f end residual=%.5f (%s)\n",
                stopRms, endRms,
                ok ? "no stuck notes" : "STUCK NOTES!");
    return ok ? 0 : 1;
}

std::shared_ptr<const Project> makeChordProject(bool armed, bool withClip,
                                                int basePitch)
{
    auto project = std::make_shared<Project>();
    project->sampleRate = 44100.0;
    project->nextClipId = 2;
    Track t;
    t.id = 1;
    t.name = "Synth";
    t.type = Track::Type::Instrument;
    t.armed = armed;
    if (withClip)
    {
        Clip c;
        c.id = 1;
        c.startSeconds = 0.0;
        c.lengthSeconds = 3.0;
        auto midi = std::make_shared<MidiClipData>();
        // Humanized chord: ons spread across blocks (a real player never
        // hits all keys in the same sample), offs in a DIFFERENT order —
        // finalize pairs by event order, so the stored array is NOT sorted
        // by start. The playback loop must survive that (regression: a
        // `break` on unsorted notes made only one chord note sound).
        midi->notes.push_back({ 0.226, 0.800, basePitch + 7, 0.8f, 0.226 });
        midi->notes.push_back({ 0.200, 0.900, basePitch + 0, 0.8f, 0.200 });
        midi->notes.push_back({ 0.213, 1.000, basePitch + 4, 0.8f, 0.213 });
        c.midi = midi;
        t.clips.push_back(c);
    }
    project->tracks.push_back(t);
    return project;
}

// Renders `seconds` of a playing source into a wav file.
void renderSourceToFile(ProjectAudioSource& source, const juce::File& out,
                        double seconds, int block)
{
    juce::AudioBuffer<float> blockBuf(2, block);
    juce::AudioBuffer<float> mix(2, (int) (44100.0 * seconds));
    int pos = 0;
    while (pos + block <= mix.getNumSamples())
    {
        blockBuf.clear();
        const juce::AudioSourceChannelInfo info { &blockBuf, 0, block };
        source.getNextAudioBlock(info);
        for (int ch = 0; ch < 2; ++ch)
            mix.copyFrom(ch, pos, blockBuf, ch, 0, block);
        pos += block;
    }
    out.deleteFile();
    std::unique_ptr<juce::OutputStream> stream = out.createOutputStream();
    juce::AudioFormatWriterOptions opts;
    opts = opts.withSampleRate(44100.0).withNumChannels(2)
               .withBitsPerSample(16);
    juce::WavAudioFormat wav;
    auto writer = wav.createWriterFor(stream, opts);
    if (writer != nullptr)
        writer->writeFromAudioSampleBuffer(mix, 0, mix.getNumSamples());
}

// Regression: a note must stop when its MIDI ends (note-off) and when the
// project auto-stops (panic). EZOrchestra's samples LOOP while a key is held,
// so a missed note-off rings forever instead of decaying like a synth patch.
// Three paths: note-off before the project end, a note that outlives the
// project (panic only), and a note whose note-off lands exactly on the
// project-end block boundary (the stop check runs before note scheduling).
int cmdEzorqStuckTest()
{
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    constexpr int block = 512;

    cadence::PluginHost host;
    host.setup();
    juce::String orqUid;
    for (int i = 0; i < host.pluginCount(); ++i)
        if (auto desc = host.descriptionAt(i);
            desc != nullptr && desc->name == "EZOrchestra")
        {
            orqUid = desc->createIdentifierString();
            break;
        }
    if (orqUid.isEmpty())
    {
        std::printf("ezorqstuck: FAIL — EZOrchestra not registered\n");
        return 1;
    }

    auto makeProject = [&](double clipLength, double noteStart,
                           double noteLength) {
        auto project = std::make_shared<Project>();
        project->sampleRate = 44100.0;
        project->nextClipId = 2;
        Track t;
        t.id = 1;
        t.name = "Orq";
        t.type = Track::Type::Instrument;
        t.instrument.pluginUid = orqUid;
        t.instrument.name = "EZOrchestra";
        Clip c;
        c.id = 1;
        c.startSeconds = 0.0;
        c.lengthSeconds = clipLength;
        auto midi = std::make_shared<MidiClipData>();
        midi->notes.push_back({ noteStart, noteLength, 60, 0.9f, noteStart });
        c.midi = std::move(midi);
        t.clips.push_back(c);
        project->tracks.push_back(t);
        return project;
    };

    auto configure = [&](ProjectAudioSource& source,
                         const std::shared_ptr<const Project>& project) {
        source.setPluginHost(&host);
        source.prepareToPlay(block, 44100.0);
        source.setProject(project);
        source.reconcileNodes(*project, host, block, false);
        // The program decodes on a loader thread — wait or the render is
        // silent and both checks below would "pass" vacuously.
        ezorq::waitProgramsLoaded();
    };

    int failures = 0;
    auto check = [&](const char* what, const juce::File& wav, double hold0,
                     double hold1, double late0, double late1) {
        const float hold = (float) rmsInRange(formats, wav, hold0, hold1);
        const float late = (float) rmsInRange(formats, wav, late0, late1);
        const bool ok = hold > 0.01f && late < 0.01f;
        std::printf(
            "ezorqstuck: %-44s hold=%.4f late=%.5f %s\n", what, hold, late,
            ok ? "ok" : (hold <= 0.01f ? "SILENT?!" : "STUCK!"));
        if (! ok)
            ++failures;
        wav.deleteFile();
    };

    // 1) Note-off at 1.1 s while the project runs to 4 s (mid-song release).
    {
        ProjectAudioSource source;
        configure(source, makeProject(4.0, 0.1, 1.0));
        source.play();
        const juce::File out(juce::File::createTempFile("ez_orq_off.wav"));
        renderSourceToFile(source, out, 4.0, block);
        check("note-off 1.1s / project 4s", out, 0.5, 0.9, 3.0, 3.9);
    }

    // 2) Note outlives the project (0.4 s clip, 3 s note): only the panic
    //    pass at the implicit stop can release it.
    {
        ProjectAudioSource source;
        configure(source, makeProject(0.4, 0.0, 3.0));
        source.play();
        const juce::File out(juce::File::createTempFile("ez_orq_end.wav"));
        renderSourceToFile(source, out, 4.0, block);
        check("note 3s / project 0.4s (panic)", out, 0.1, 0.4, 2.5, 3.5);
    }

    // 3) note-off lands exactly on the project-end block boundary: the
    //    blockStart >= endSamples check returns BEFORE the note-off is
    //    scheduled, so the panic pass is the only thing that can release it.
    {
        ProjectAudioSource source;
        configure(source, makeProject(2.0, 0.0, 2.0));
        source.play();
        const juce::File out(juce::File::createTempFile("ez_orq_bnd.wav"));
        renderSourceToFile(source, out, 4.0, block);
        check("note-off == project end (boundary)", out, 0.5, 1.9, 2.5, 3.5);
    }

    auto bufferRms = [](const juce::AudioBuffer<float>& buf, double t0,
                        double t1) {
        const int i0 = (int) (t0 * 44100.0);
        const int i1 = juce::jmin(buf.getNumSamples(), (int) (t1 * 44100.0));
        double sum = 0.0;
        int n = 0;
        for (int i = i0; i < i1; ++i)
            for (int ch = 0; ch < buf.getNumChannels(); ++ch)
            {
                const double v = buf.getSample(ch, i);
                sum += v * v;
                ++n;
            }
        return n > 0 ? std::sqrt(sum / n) : 0.0;
    };

    // 4) The mute window COVERS the note-off (0.5 s – 3.5 s around a note
    //    that ends at 3.1 s): the skipped block used to assume "its noteOff
    //    went out earlier" and stranded the voice — unmute then rings the
    //    sustain loop forever. The owed note-off must be flushed on unmute.
    {
        ProjectAudioSource source;
        auto project = makeProject(6.0, 0.1, 3.0);
        configure(source, project);
        source.play();
        juce::AudioBuffer<float> mix(2, (int) (44100.0 * 6.0));
        mix.clear();
        juce::AudioBuffer<float> blk(2, block);
        const int muteAt = (int) (0.5 * 44100.0);
        const int unmuteAt = (int) (3.5 * 44100.0);
        int pos = 0;
        bool muted = false, unmuted = false;
        while (pos + block <= mix.getNumSamples())
        {
            if (! muted && pos >= muteAt)
            {
                project->tracks[0].mute = true;
                source.setProject(project);
                muted = true;
            }
            if (! unmuted && pos >= unmuteAt)
            {
                project->tracks[0].mute = false;
                source.setProject(project);
                unmuted = true;
            }
            blk.clear();
            const juce::AudioSourceChannelInfo info { &blk, 0, block };
            source.getNextAudioBlock(info);
            for (int ch = 0; ch < 2; ++ch)
                mix.copyFrom(ch, pos, blk, ch, 0, block);
            pos += block;
        }
        const double hold = bufferRms(mix, 0.2, 0.4);
        const double late = bufferRms(mix, 5.0, 5.9);
        const bool ok = hold > 0.01 && late < 0.01;
        std::printf("ezorqstuck: %-44s hold=%.4f late=%.5f %s\n",
                    "mute covers note-off (owed flush)", hold, late,
                    ok ? "ok" : (hold <= 0.01 ? "SILENT?!" : "STUCK!"));
        if (! ok)
            ++failures;
    }

    // 5) EZArpeggio in front of the instrument: it consumed the incoming
    //    note-off and dropped its own gate note-offs when the source
    //    released the last held note, so the arp note rang forever.
    {
        juce::String arpUid;
        for (int i = 0; i < host.pluginCount(); ++i)
            if (auto desc = host.descriptionAt(i);
                desc != nullptr && desc->name == "EZArpeggio")
            {
                arpUid = desc->createIdentifierString();
                break;
            }
        if (arpUid.isEmpty())
        {
            std::printf("ezorqstuck: FAIL — EZArpeggio not registered\n");
            ++failures;
        }
        else
        {
            auto project = makeProject(4.0, 0.1, 0.7); // note-off at 0.8 s
            cadence::FxSlot slot;
            slot.pluginUid = arpUid;
            slot.name = "EZArpeggio";
            project->tracks[0].fx.push_back(std::move(slot));
            ProjectAudioSource source;
            configure(source, project);
            // Three octaves: releasing the source pitch kills only the base
            // octave — the octave notes can only stop through the arp's own
            // gate note-off flush.
            if (auto arp = source.midiFxProcessorFor(1))
                for (auto* p : arp->getParameters())
                    if (auto* withId =
                            dynamic_cast<juce::AudioProcessorParameterWithID*>(
                                p);
                        withId != nullptr && withId->paramID == "oct")
                        if (auto* octaves =
                                dynamic_cast<juce::AudioParameterInt*>(p))
                            octaves->setValueNotifyingHost(
                                octaves->convertTo0to1(3.0f));
            source.play();
            const juce::File out(
                juce::File::createTempFile("ez_orq_arp.wav"));
            renderSourceToFile(source, out, 4.0, block);
            // The release at 0.8 s lands while the octave note started at
            // 0.75 s still has its gate pending: only the flush can stop it.
            check("ezarp gate off at 0.8s", out, 0.4, 0.7, 3.0, 3.9);
        }
    }

    // 6) A LIVE (armed) note held while a seek-panic fires with the track
    //    muted: the playing-branch panic used to skip muted tracks, so the
    //    plugin kept the voice and rang on unmute. Live notes have no known
    //    note-off (the panic clears pendingExternal_), so only the panic
    //    itself can release them.
    {
        ProjectAudioSource source;
        auto project = makeProject(6.0, 5.0, 0.5); // clip note far away
        project->tracks[0].armed = true;
        configure(source, project);
        source.play();
        juce::AudioBuffer<float> mix(2, (int) (44100.0 * 6.0));
        mix.clear();
        juce::AudioBuffer<float> blk(2, block);
        int pos = 0;
        bool pushed = false, muted = false, sought = false, unmuted = false;
        while (pos + block <= mix.getNumSamples())
        {
            if (! pushed && pos >= (int) (0.1 * 44100.0))
            {
                source.pushExternalMidi(
                    juce::MidiMessage::noteOn(1, 60, 0.9f));
                pushed = true;
            }
            if (! muted && pos >= (int) (0.3 * 44100.0))
            {
                project->tracks[0].mute = true;
                source.setProject(project);
                muted = true;
            }
            if (! sought && pos >= (int) (1.0 * 44100.0))
            {
                source.seek(pos / 44100.0);
                source.requestPanic();
                sought = true;
            }
            if (! unmuted && pos >= (int) (1.5 * 44100.0))
            {
                project->tracks[0].mute = false;
                source.setProject(project);
                unmuted = true;
            }
            blk.clear();
            const juce::AudioSourceChannelInfo info { &blk, 0, block };
            source.getNextAudioBlock(info);
            for (int ch = 0; ch < 2; ++ch)
                mix.copyFrom(ch, pos, blk, ch, 0, block);
            pos += block;
        }
        const double hold = bufferRms(mix, 0.15, 0.28);
        const double late = bufferRms(mix, 3.0, 4.5);
        const bool ok = hold > 0.01 && late < 0.01;
        std::printf("ezorqstuck: %-44s hold=%.4f late=%.5f %s\n",
                    "live note + seek panic while muted", hold, late,
                    ok ? "ok" : (hold <= 0.01 ? "SILENT?!" : "STUCK!"));
        if (! ok)
            ++failures;
    }

    std::printf("ezorqstuck: %s\n",
                failures == 0 ? "no stuck notes"
                              : "STUCK NOTES DETECTED!");
    return failures == 0 ? 0 : 1;
}

} // namespace

// Reproduces the app's live polyphony flow: a PERSISTENT ProjectAudioSource
// (the offline render builds a fresh one each time, hiding this state)
// goes through monitor-chord → stop mid-tail (voices frozen, claims held)
// → replay the clip. Also with a chord on pitches different from the
// frozen ones. Pass = replay as loud as a fresh render of the same chord.
int cmdPolyTest()
{
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    constexpr int block = 512;

    cadence::PluginHost host;
    ProjectAudioSource source;
    source.setPluginHost(&host);
    source.prepareToPlay(block, 44100.0);

    // Pass 1 — "record": live chord monitored, stopped mid-note, no tail
    // render. Voices freeze active with their note claims held.
    source.setProject(makeChordProject(true, false, 60));
    source.play();
    for (const int p : { 60, 64, 67 })
        source.pushExternalMidi(juce::MidiMessage::noteOn(1, p, 0.8f));
    juce::AudioBuffer<float> sink(2, block);
    for (int i = 0; i < 40; ++i) // ~0.46 s of monitoring
    {
        sink.clear();
        const juce::AudioSourceChannelInfo info { &sink, 0, block };
        source.getNextAudioBlock(info);
    }
    source.allNotesOff();
    source.pause();

    float worst = 1.0f;
    bool ok = true;
    for (const bool sameChord : { true, false })
    {
        const int replayPitch = sameChord ? 60 : 72;
        source.setProject(makeChordProject(false, true, replayPitch));
        source.seek(0.0);
        source.play();
        const juce::File liveOut(juce::File::createTempFile("ez_poly_live.wav"));
        renderSourceToFile(source, liveOut, 3.0, block);

        ProjectAudioSource fresh;
        fresh.setPluginHost(&host);
        fresh.setProject(makeChordProject(false, true, replayPitch));
        fresh.prepareToPlay(block, 44100.0);
        fresh.play();
        const juce::File freshOut(juce::File::createTempFile("ez_poly_fresh.wav"));
        renderSourceToFile(fresh, freshOut, 3.0, block);

        const float liveRms = rmsInRange(formats, liveOut, 0.3, 0.9);
        const float freshRms = rmsInRange(formats, freshOut, 0.3, 0.9);
        const float ratio = freshRms > 0 ? liveRms / freshRms : 0.0f;
        worst = std::min(worst, ratio);
        std::printf("polytest: %s chord live=%.4f fresh=%.4f ratio=%.2f\n",
                    sameChord ? "same  " : "shifted", liveRms, freshRms, ratio);
        ok = ok && ratio > 0.75f;
        liveOut.deleteFile();
        freshOut.deleteFile();
    }
    std::printf("polytest: %s\n", ok ? "POLYPHONIC through live flow ok"
                                     : "VOICES LOST in live flow!");
    return ok ? 0 : 1;
}

// Records a 3-note chord through the REAL capture pipeline (debug loopback
// MIDI → TrackCapture → finalize pairing), verifies the take holds 3
// full-length notes, and renders it polyphonically (ratio vs a single
// synthetic note in the same session).
int cmdChordRecTest()
{
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    if (engine.midiInputNames().isEmpty())
    {
        std::printf("chordrectest: skipped — no CoreMIDI devices present\n");
        return 2;
    }
    engine.selectMidiInput(0); // real capture path, no loopback generator

    engine.newProject(48000);
    const auto track = engine.addTrack("Synth", 0,
                                       cadence::Track::Type::Instrument);
    engine.setTrackArmed(track, true);
    if (engine.startRecord().failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    engine.debugPushLiveMidi(60, true);
    engine.debugPushLiveMidi(64, true);
    engine.debugPushLiveMidi(67, true);
    std::this_thread::sleep_for(std::chrono::milliseconds(800));
    engine.debugPushLiveMidi(60, false);
    engine.debugPushLiveMidi(64, false);
    engine.debugPushLiveMidi(67, false);
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    engine.stopRecord();

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-36s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };

    check("chord take = one clip", engine.trackClipCount(track) == 1);
    const auto clip = engine.clipIdAt(track, 0);
    const int count = engine.clipNoteCount(clip);
    check("3 notes captured", count == 3);
    int pitchesSeen = 0;
    for (int n = 0; n < count; ++n)
    {
        int pitch = 0; float vel = 0; double start = 0, len = 0;
        engine.clipNoteAt(clip, n, &pitch, &vel, &start, &len);
        std::printf("  [dbg] note pitch=%d vel=%.2f start=%.3f len=%.3f\n",
                    pitch, vel, start, len);
        if (pitch == 60 || pitch == 64 || pitch == 67) ++pitchesSeen;
        check("note length ~0.8 s", len > 0.6 && len < 1.0);
        check("note start ~0.3 s", std::abs(start - 0.3) < 0.15);
    }
    check("chord pitches present", pitchesSeen == 3);

    // Polyphonic render of the RECORDED take vs one synthetic note.
    engine.renderToFile(juce::File("/tmp/cadence_chordrec.wav"), 999);
    const float chordRms = rmsInRange(formats,
        juce::File("/tmp/cadence_chordrec.wav"), 0.4, 1.0);
    engine.removeClip(clip);
    engine.addMidiClip(track, 0.0, 3.0);
    const auto clip2 = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip2, 60, 0.3, 0.8, 0.8);
    engine.renderToFile(juce::File("/tmp/cadence_chordsingle.wav"), 999);
    const float singleRms = rmsInRange(formats,
        juce::File("/tmp/cadence_chordsingle.wav"), 0.4, 1.0);
    const float ratio = singleRms > 0 ? chordRms / singleRms : 0.0f;
    std::printf("chordrectest: chordRms=%.4f singleRms=%.4f ratio=%.2f\n",
                chordRms, singleRms, ratio);
    check("recorded chord is polyphonic", ratio > 1.4f);

    std::printf(failures == 0 ? "chordrectest: all ok\n"
                              : "chordrectest: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}

// Verifies the recorded-take fixes: (1) fast legato same-pitch repeats
// (note-on before the previous note-off) must yield TWO notes, not one —
// the old single-slot pairing dropped the first; (2) MIDI input latency
// compensation shifts the take earlier by the configured ms.
int cmdMidiFixTest()
{
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    if (engine.midiInputNames().isEmpty())
    {
        std::printf("midifixtest: skipped — no CoreMIDI devices present\n");
        return 2;
    }
    engine.selectMidiInput(0);

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-36s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };

    // ---- 1) legato same-pitch repeat keeps both notes ----
    engine.newProject(48000);
    const auto track = engine.addTrack("Synth", 0,
                                       cadence::Track::Type::Instrument);
    engine.setTrackArmed(track, true);
    if (engine.startRecord().failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    engine.debugPushLiveMidi(60, true);
    std::this_thread::sleep_for(std::chrono::milliseconds(120));
    // Live take (§7.11): the note must be visible WHILE it is still held, not
    // only after the take is finalized — this is what the timeline draws.
    {
        const int live = engine.recordingNoteCount(track);
        int lp = 0; float lv = 0; double ls = 0, ll = 0;
        if (live > 0)
            engine.recordingNoteAt(track, live - 1, &lp, &lv, &ls, &ll);
        std::printf("  [dbg] live while held: notes=%d pitch=%d len=%.3f\n",
                    live, lp, ll);
        check("live take: held note visible", live == 1 && lp == 60);
        check("live take: held length grows", ll > 0.05);
    }
    engine.debugPushLiveMidi(60, true); // re-press before any note-off
    std::this_thread::sleep_for(std::chrono::milliseconds(120));
    engine.debugPushLiveMidi(60, false);
    std::this_thread::sleep_for(std::chrono::milliseconds(120));
    engine.debugPushLiveMidi(60, false);
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    engine.stopRecord();

    check("legato repeat = one clip", engine.trackClipCount(track) == 1);
    check("live take cleared after stop", engine.recordingNoteCount(track) == 0);
    const auto clip = engine.clipIdAt(track, 0);
    check("legato repeat = TWO notes",
          engine.clipNoteCount(clip) == 2);

    // ---- 2) latency compensation shifts the take earlier ----
    engine.setMidiInputLatencyMs(30.0);
    engine.undo(); // drop take 1
    engine.setTrackArmed(track, true);
    engine.seek(0.0);
    if (engine.startRecord().failed())
    {
        std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    engine.debugPushLiveMidi(64, true);
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    engine.debugPushLiveMidi(64, false);
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    engine.stopRecord();
    engine.setMidiInputLatencyMs(0.0);

    const auto clip2 = engine.clipIdAt(track, 0);
    if (engine.clipNoteCount(clip2) == 1)
    {
        int pitch = 0; float vel = 0; double start = 0, len = 0;
        engine.clipNoteAt(clip2, 0, &pitch, &vel, &start, &len);
        std::printf("  [dbg] compensated start=%.3f s\n", start);
        // The raw press lands ~0.3 s in; with 30 ms taken off it must sit
        // measurably below 0.3.
        check("latency 30 ms shifts earlier", start < 0.295);
    }
    else
    {
        check("latency take captured one note", false);
    }

    std::printf(failures == 0 ? "midifixtest: all ok\n"
                              : "midifixtest: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}

// Loads a project and reports, per instrument track, whether a plugin
// instance actually came up (false = playback falls back to the internal
// synth) plus whether the scan cache knows the stored uid.
int cmdLoadDiag(const char* path)
{
    cadence::Engine engine;
    if (engine.initialise().failed())
        std::fprintf(stderr, "warn: device: %s\n", engine.lastErrorUtf8());

    const auto r = engine.loadProject(juce::File(path));
    std::printf("load: %s\n",
                r.failed() ? r.getErrorMessage().toRawUTF8() : "ok");
    // Deferred plugin jobs never pump without a dispatch loop — drain them.
    while (engine.hasPendingPluginJobs())
        engine.pumpOnePluginJob();

    std::printf("scan cache: %d plugins\n", engine.pluginCount());
    for (int i = 0; i < engine.pluginCount(); ++i)
    {
        const juce::String uid = juce::String(engine.pluginUidAt(i));
        if (uid.contains("SINE") || uid.contains("ZENOLOGY"))
            std::printf("  cache: %s\n", uid.toRawUTF8());
    }

    const int n = engine.trackCount();
    for (int i = 0; i < n; ++i)
    {
        const auto id = engine.trackIdAt(i);
        if (engine.trackType(id) != 1) continue;
        std::printf("track %d id=%lld: instrument %s\n", i, (long long) id,
                    engine.trackInstrumentLive(id) ? "LIVE"
                                                   : "NOT INSTANTIATED (piano fallback)");
    }
    return 0;
}

// EZ EQ Pro built-in: (1) a 440 Hz tone with a LowCut at 2 kHz must be
// heavily attenuated; (2) a +24 dB bell at 440 must BOOST the tone; (3)
// state round-trips through getState/setStateInformation.
float peakInRange(juce::AudioFormatManager& fm, const juce::File& f,
                  double from, double to)
{
    juce::AudioFormatReader* r = fm.createReaderFor(f);
    if (r == nullptr) return 0.f;
    const int sr = (int) r->sampleRate;
    const int start = (int) (from * sr);
    const int len = (int) ((to - from) * sr);
    juce::AudioBuffer<float> b((int) r->numChannels, len);
    r->read(&b, 0, len, start, true, true);
    float m = 0.f;
    for (int ch = 0; ch < b.getNumChannels(); ++ch)
        for (int j = 0; j < len; ++j)
            m = juce::jmax(m, std::abs(b.getSample(ch, j)));
    delete r;
    return m;
}

// Behavioral capture: hosts a target plugin, renders 40 log-spaced sine
// tones, measures the magnitude response (with a no-plugin baseline for
// de-embedding) and dumps JSON. Works for ANY hosted plugin: this is the
// black-box half of matching a reference EQ's measured behavior.
int cmdQCapture(const char* spec, const char* jsonPath)
{
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    engine.newProject(48000);
    const auto track = engine.addTrack("Capture", 0, cadence::Track::Type::Audio);

    engine.scanPluginsNow();
    int pluginIndex = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)).containsIgnoreCase(
                juce::String::fromUTF8(spec)))
        { pluginIndex = i; break; }
    if (pluginIndex < 0)
    {
        std::fprintf(stderr, "error: no plugin matching '%s'\n", spec);
        return 1;
    }
    std::printf("capturing: %s\n", engine.pluginNameAt(pluginIndex));

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    // 40 log-spaced tones, 0.25 s each (20 Hz -> 20 kHz).
    constexpr int kNumTones = 40;
    double f = 20.0;
    for (int i = 0; i < kNumTones; ++i)
    {
        juce::File tone("/tmp/cadence_qcap_tone.wav");
        writeToneWav(tone, 0.25, f);
        engine.addClip(track, tone, i * 0.25, 1.0f);
        f *= std::pow(1000.0, 1.0 / (kNumTones - 1));
    }

    // Pass A: baseline render WITHOUT fx.
    const juce::File render("/tmp/cadence_qcap_render.wav");
    render.deleteFile();
    engine.renderToFileEx(render, 999, 24);
    double baseline[kNumTones] = {};
    for (int i = 0; i < kNumTones; ++i)
    {
        const double from = i * 0.25 + 0.02, to = (i + 1) * 0.25 - 0.02;
        baseline[i] = peakInRange(formats, render, from, to);
    }

    // Insert fx and capture again.
    engine.addTrackFx(track, pluginIndex);
    engine.seek(0.0);
    render.deleteFile();
    engine.renderToFileEx(render, 999, 24);
    double captured[kNumTones] = {};
    for (int i = 0; i < kNumTones; ++i)
    {
        const double from = i * 0.25 + 0.02, to = (i + 1) * 0.25 - 0.02;
        captured[i] = peakInRange(formats, render, from, to);
    }

    // JSON: de-embedded response (captured / baseline per band).
    std::string json = "{\n  \"plugin\": \"" +
        std::string(engine.pluginNameAt(pluginIndex)) + "\",\n  \"points\": [\n";
    f = 20.0;
    for (int i = 0; i < kNumTones; ++i)
    {
        const double rel = baseline[i] > 1e-6 ? captured[i] / baseline[i] : 0.0;
        char buf[128];
        std::snprintf(buf, sizeof buf,
                      "    {\"f\": %.1f, \"rel\": %.4f}%s", f, rel,
                      i + 1 < kNumTones ? "," : "");
        json += buf;
        if (i + 1 < kNumTones) json += "\n";
        f *= std::pow(1000.0, 1.0 / (kNumTones - 1));
    }
    json += "\n  ]\n}\n";
    std::ofstream out(jsonPath);
    out << json;
    std::printf("wrote %s (%d points, de-embedded by baseline)\n", jsonPath,
                kNumTones);
    return 0;
}
int cmdEzQTest()
{
    cadence::Engine::setDebugLoopback(true);
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    engine.newProject(48000);
    const auto track = engine.addTrack("Fx", 0, cadence::Track::Type::Audio);

    juce::File toneFile("/tmp/cadence_ezq_tone.wav");
    writeToneWav(toneFile, 3.0, 440.0);
    engine.addClip(track, toneFile, 0.0, 1.0f);

    engine.scanPluginsNow();
    int pluginIndex = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)).containsIgnoreCase("EZ EQ Pro"))
        { pluginIndex = i; break; }
    if (pluginIndex < 0)
    {
        std::fprintf(stderr, "error: EZ EQ Pro builtin not found\n");
        return 1;
    }
    engine.addTrackFx(track, pluginIndex);

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    const juce::File flat("/tmp/cadence_ezq_flat.wav");
    flat.deleteFile();
    engine.renderToFileEx(flat, 999, 16);
    const float flatPeak = peakInRange(formats, flat, 0.2, 2.8);

    // LowCut at max freq (normalized 1.0 = 20 kHz): kills the 440 Hz tone.
    std::vector<cadence::AutomationPoint> ptsEn {{0.0, 1.0}};
    std::vector<cadence::AutomationPoint> ptsTy {{0.0, 0.2}};
    std::vector<cadence::AutomationPoint> ptsF  {{0.0, 1.0}};
    engine.setTrackParamAutomation(track, 0, 0, 10, "b3en", ptsEn);
    engine.setTrackParamAutomation(track, 0, 0, 11, "b3ty", ptsTy);
    engine.setTrackParamAutomation(track, 0, 0, 12, "b3f", ptsF);

    const juce::File cut("/tmp/cadence_ezq_cut.wav");
    cut.deleteFile();
    engine.renderToFileEx(cut, 999, 16);
    const float cutPeak = peakInRange(formats, cut, 0.2, 2.8);

    const bool pass = flatPeak > 0.1f && cutPeak < flatPeak * 0.25f;
    std::printf("ezqtest: flatPeak=%.4f cutPeak=%.4f -> %s\n",
                flatPeak, cutPeak, pass ? "LOWCUT WORKS" : "NO CUT?!");
    cadence::Engine::setDebugLoopback(false);
    flat.deleteFile();
    cut.deleteFile();
    toneFile.deleteFile();
    return pass ? 0 : 1;
}

int cmdEqClickTest()
{
    // Regression: EZ EQ Pro used to reset every biquad's state on every
    // processBlock. With bass-heavy material that produces a click at the
    // block rate (48 kHz / 512 = 93.75 Hz) and a bright, buzzy texture.
    // A continuous 60 Hz tone makes the state-reset discontinuity obvious.
    std::unique_ptr<juce::AudioProcessor> proc(ezq4::create());
    if (proc == nullptr)
    {
        std::fprintf(stderr, "eqclicktest: could not create EZ EQ Pro\n");
        return 1;
    }

    constexpr int blockSize = 512;
    constexpr int blocks = 100;
    proc->prepareToPlay(48000.0, blockSize);

    juce::AudioBuffer<float> buffer(2, blockSize);
    juce::MidiBuffer midi;
    std::vector<float> out;
    out.reserve((size_t) blockSize * blocks);

    const double inc = 2.0 * juce::MathConstants<double>::pi * 60.0 / 48000.0;
    double phase = 0.0;
    for (int b = 0; b < blocks; ++b)
    {
        for (int i = 0; i < blockSize; ++i)
        {
            const auto s = (float) (0.5 * std::sin(phase));
            phase += inc;
            buffer.setSample(0, i, s);
            buffer.setSample(1, i, s);
        }
        proc->processBlock(buffer, midi);
        for (int i = 0; i < blockSize; ++i)
            out.push_back(buffer.getSample(0, i));
    }

    double boundaryJump = 0.0;
    double interiorJump = 0.0;
    for (size_t i = blockSize; i < out.size(); ++i)
    {
        const double jump = std::abs((double) out[i] - (double) out[i - 1]);
        if (i % (size_t) blockSize == 0)
            boundaryJump = juce::jmax(boundaryJump, jump);
        else
            interiorJump = juce::jmax(interiorJump, jump);
    }

    const double ratio = boundaryJump / (interiorJump + 1.0e-9);
    const bool pass = ratio < 3.0;
    std::printf("eqclicktest: boundary=%.6f interior=%.6f ratio=%.2f -> %s\n",
                boundaryJump, interiorJump, ratio,
                pass ? "CONTINUOUS" : "BLOCK CLICKS");
    return pass ? 0 : 1;
}

int cmdChordTest()
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Synth", 0,
                                       cadence::Track::Type::Instrument);
    engine.addMidiClip(track, 0.0, 2.0);
    const auto clip = engine.clipIdAt(track, 0);
    // Chord: three simultaneous notes.
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 64, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 67, 0.8, 0.1, 1.0);

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    engine.renderToFileEx(juce::File("/tmp/cadence_chord3.wav"), 999, 16);
    const float chordRms = rmsInRange(formats,
        juce::File("/tmp/cadence_chord3.wav"), 0.2, 0.9);

    // Single-note reference.
    engine.removeClip(clip);
    engine.addMidiClip(track, 0.0, 2.0);
    const auto clip2 = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip2, 60, 0.8, 0.1, 1.0);
    engine.renderToFileEx(juce::File("/tmp/cadence_single.wav"), 999, 16);
    const float singleRms = rmsInRange(formats,
        juce::File("/tmp/cadence_single.wav"), 0.2, 0.9);

    std::printf("chordtest: chordRms=%.4f singleRms=%.4f ratio=%.2f\n",
                chordRms, singleRms, singleRms > 0 ? chordRms / singleRms : 0);
    const float ratio = singleRms > 0 ? chordRms / singleRms : 0;
    std::printf("chordtest: %s\n", ratio > 1.5f ? "POLYPHONIC ok"
                                                : "MONOPHONIC?!");
    return ratio > 1.5f ? 0 : 1;
}

int cmdEzInstTest()
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("GM", 0,
                                       cadence::Track::Type::Instrument);

    // Locate EZInstruments in the merged plugin list (builtins + scanned).
    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZInstruments")
        {
            idx = i;
            break;
        }
    if (idx < 0)
    {
        std::printf("ezinsttest: EZInstruments not registered\n");
        return 1;
    }
    if (engine.setTrackInstrumentPlugin(track, idx).failed())
    {
        std::printf("ezinsttest: setTrackInstrumentPlugin failed\n");
        return 1;
    }

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    // Single note: piano program (default).
    engine.addMidiClip(track, 0.0, 2.5);
    auto clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0);
    engine.renderToFileEx(juce::File("/tmp/cadence_ezinst_single.wav"), 999, 16);
    const float singleRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezinst_single.wav"), 0.2, 0.9);
    const float tailRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezinst_single.wav"), 1.4, 1.9);

    // Chord: three simultaneous notes through fluidsynth.
    engine.removeClip(clip);
    engine.addMidiClip(track, 0.0, 2.5);
    clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 64, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 67, 0.8, 0.1, 1.0);
    engine.renderToFileEx(juce::File("/tmp/cadence_ezinst_chord.wav"), 999, 16);
    const float chordRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezinst_chord.wav"), 0.2, 0.9);

    // Sustained-loop patch + running-status note-off: strings (program 40)
    // must stop after a note-on-velocity-0 "off" — keyboards send releases
    // that way, and decaying patches hide a missing release, looping
    // strings drone forever (the violin bug).
    bool vel0Ok = false;
    {
        std::unique_ptr<juce::AudioProcessor> proc(ezinst::create());
        proc->prepareToPlay(44100, 512);
        auto* prog = dynamic_cast<juce::AudioParameterChoice*>(
            proc->getParameters()[0]);
        if (prog != nullptr)
            prog->setValueNotifyingHost(prog->convertTo0to1(40.f / 127.f));

        juce::AudioBuffer<float> buf(2, 512);
        juce::MidiBuffer midi;
        auto runBlocks = [&](double secs) {
            const int n = (int) (secs * 44100.0 / 512.0 + 0.5);
            float peak = 0.f;
            for (int i = 0; i < n; ++i)
            {
                buf.clear();
                proc->processBlock(buf, midi);
                if (midi.getNumEvents() > 0)
                    midi.clear(); // events fire exactly once
                peak = juce::jmax(peak, buf.getMagnitude(0, 512));
            }
            return peak;
        };

        midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
        const float ringPeak = runBlocks(0.5);
        midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.0f), 0); // vel-0 off
        runBlocks(0.05);
        const float tailPeak = runBlocks(1.5);
        vel0Ok = ringPeak > 0.01f && tailPeak < ringPeak * 0.15f;
        std::printf("ezinsttest: vel0off ring=%.4f tail=%.4f -> %s\n",
                    ringPeak, tailPeak, vel0Ok ? "RELEASES ok" : "STUCK!");
    }

    const float polyRatio = singleRms > 0 ? chordRms / singleRms : 0;
    const float envRatio = singleRms > 0 ? tailRms / singleRms : 1;
    // The normalized field-recording material is gentler than a 0.01 RMS.
    const bool pass = singleRms > 0.003f && polyRatio > 1.5f && envRatio < 0.6f
                      && vel0Ok;
    std::printf("ezinsttest: singleRms=%.4f tailRms=%.4f chordRms=%.4f "
                "poly=%.2f env=%.2f -> %s\n",
                singleRms, tailRms, chordRms, polyRatio, envRatio,
                pass ? "EZINSTRUMENTS WORKS" : "NO SOUND / BROKEN");
    return pass ? 0 : 1;
}

int cmdEzSynthUiTest()
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezsynth::create());
    proc->prepareToPlay(48000.0, 512);
    std::unique_ptr<juce::AudioProcessorEditor> ed(proc->createEditor());
    if (ed == nullptr)
    {
        std::printf("ezsynthuitest: no editor\n");
        return 1;
    }
    bool ok = true;
    const std::pair<int, int> sizes[] = { { 1020, 700 }, { 600, 420 },
                                          { 1400, 900 } };
    for (const auto& sz : sizes)
    {
        ed->setSize(sz.first, sz.second);
        ok = ok && ed->getWidth() == sz.first && ed->getHeight() == sz.second;
    }
    // Exercise the clip/LINES page layout too.
    ezsynth::setEditorPageForTest(ed.get(), 1);
    ed->setSize(1020, 700);
    ezsynth::setEditorPageForTest(ed.get(), 0);
    ed->setSize(1020, 700);
    const int nparams = (int) proc->getParameters().size();
    ok = ok && nparams == 50;

    // State round-trip: a non-default patch must survive save + load.
    auto byId = [](juce::AudioProcessor& p, const char* id)
        -> juce::AudioProcessorParameterWithID* {
        for (auto* q : p.getParameters())
            if (auto* w = dynamic_cast<juce::AudioProcessorParameterWithID*>(q))
                if (w->paramID == juce::String(id))
                    return w;
        return nullptr;
    };
    auto setC = [&](const char* id, float v) {
        if (auto* c = dynamic_cast<juce::AudioParameterChoice*>(byId(*proc, id)))
            c->setValueNotifyingHost(c->convertTo0to1(v));
    };
    auto setF = [&](const char* id, float v) {
        if (auto* f = dynamic_cast<juce::AudioParameterFloat*>(byId(*proc, id)))
            f->setValueNotifyingHost(f->convertTo0to1(v));
    };
    setC("o1wave", 1.f);
    setF("o1det", 22.f);
    setF("fltcut", 3000.f);
    juce::MemoryBlock mb;
    proc->getStateInformation(mb);
    std::unique_ptr<juce::AudioProcessor> p2(ezsynth::create());
    p2->prepareToPlay(48000.0, 512);
    p2->setStateInformation(mb.getData(), (int) mb.getSize());
    auto val = [&](juce::AudioProcessor& p, const char* id) -> float {
        if (auto* c = dynamic_cast<juce::AudioParameterChoice*>(byId(p, id)))
            return (float) c->getIndex();
        if (auto* f = dynamic_cast<juce::AudioParameterFloat*>(byId(p, id)))
            return f->get();
        return -999.f;
    };
    const bool stateOk = val(*p2, "o1wave") == 1.f
                         && std::abs(val(*p2, "o1det") - 22.f) < 0.01f
                         && std::abs(val(*p2, "fltcut") - 3000.f) < 1.f;
    ok = ok && stateOk;

    // Preset bank: every patch must sound (non-silent, not clipping).
    const int nPresets = ezsynth::presetCountForTest();
    int presetsOk = 0;
    for (int i = 0; i < nPresets; ++i)
    {
        ezsynth::applyPresetForTest(proc.get(), i);
        juce::AudioBuffer<float> buf(2, 512);
        juce::MidiBuffer midi;
        midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
        float peak = 0.f;
        // Long window: slow-attack patches (pads, risers) need time to bloom.
        for (int b = 0; b < 240; ++b)
        {
            buf.clear();
            proc->processBlock(buf, midi);
            midi.clear();
            peak = juce::jmax(peak, buf.getMagnitude(0, buf.getNumSamples()));
        }
        if (peak > 1e-3f && peak <= 1.001f)
            ++presetsOk;
        else
            std::printf("ezsynthuitest: preset %d peak=%.4f BAD\n", i, peak);
    }
    ok = ok && presetsOk == nPresets;

    std::printf("ezsynthuitest: editor %dx%d params=%d state=%s presets=%d/%d "
                "-> %s\n",
                ed->getWidth(), ed->getHeight(), nparams,
                stateOk ? "ok" : "LOST", presetsOk, nPresets,
                ok ? "UI OK" : "BROKEN");
    proc->editorBeingDeleted(ed.get());
    ed.reset();
    return ok ? 0 : 1;
}

int cmdEzSynthTest()
{
    juce::ScopedJuceInitialiser_GUI init;

    // Bank integrity: enough sounds to compete, no duplicate names, and
    // every program must produce a finite, audible, non-clipping signal.
    {
        const auto names = ezsynth2::presetNamesForCatalog();
        auto unique = names;
        unique.removeDuplicates(false);
        const bool bankOk = names.size() >= 150 && unique.size() == names.size();
        std::printf("ezsynthtest: bank=%d unique=%d -> %s\n",
                    names.size(), unique.size(), bankOk ? "ok" : "FAIL");
        std::unique_ptr<juce::AudioProcessor> bankProc(ezsynth2::create());
        bankProc->prepareToPlay(44100.0, 512);
        int audible = 0;
        float firstBadPeak = 0.f;
        juce::String firstBad;
        for (int i = 0; i < names.size(); ++i)
        {
            ezsynth2::applyPresetForTest(bankProc.get(), i);
            juce::AudioBuffer<float> buf(2, 512);
            juce::MidiBuffer midi;
            midi.addEvent(juce::MidiMessage::allSoundOff(1), 0);
            midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
            float peak = 0.f;
            for (int b = 0; b < 180; ++b)
            {
                buf.clear();
                bankProc->processBlock(buf, midi);
                midi.clear();
                peak = juce::jmax(peak, buf.getMagnitude(0, buf.getNumSamples()));
            }
            if (peak > 1e-3f && peak <= 1.001f)
                ++audible;
            else if (firstBad.isEmpty())
            {
                firstBad = names[i];
                firstBadPeak = peak;
            }
        }
        std::printf("ezsynthtest: presets audible=%d/%d%s%s peak=%.4f\n",
                    audible, names.size(),
                    firstBad.isEmpty() ? "" : " firstBad=",
                    firstBad.isEmpty() ? "" : firstBad.toRawUTF8(),
                    firstBadPeak);
        if (! bankOk || audible != names.size())
            return 1;
    }

    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Keys", 0,
                                       cadence::Track::Type::Instrument);

    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZSynth")
        {
            idx = i;
            break;
        }
    if (idx < 0)
    {
        std::printf("ezsynthtest: EZSynth not registered\n");
        return 1;
    }
    if (engine.setTrackInstrumentPlugin(track, idx).failed())
    {
        std::printf("ezsynthtest: setTrackInstrumentPlugin failed\n");
        return 1;
    }

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    engine.addMidiClip(track, 0.0, 2.5);
    auto clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0);
    engine.renderToFileEx(juce::File("/tmp/cadence_ezsynth_single.wav"), 999, 16);
    const float singleRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezsynth_single.wav"), 0.2, 0.9);
    const float tailRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezsynth_single.wav"), 1.4, 1.9);

    engine.removeClip(clip);
    engine.addMidiClip(track, 0.0, 2.5);
    clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 64, 0.8, 0.1, 1.0);
    engine.midiClipAddNote(clip, 67, 0.8, 0.1, 1.0);
    engine.renderToFileEx(juce::File("/tmp/cadence_ezsynth_chord.wav"), 999, 16);
    const float chordRms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezsynth_chord.wav"), 0.2, 0.9);

    // Vel-0 note-off regression through the direct processor.
    bool vel0Ok = false;
    {
        std::unique_ptr<juce::AudioProcessor> proc(ezsynth::create());
        proc->prepareToPlay(44100, 512);
        juce::AudioBuffer<float> buf(2, 512);
        juce::MidiBuffer midi;
        auto runBlocks = [&](double secs) {
            const int n = (int) (secs * 44100.0 / 512.0 + 0.5);
            float peak = 0.f;
            for (int i = 0; i < n; ++i)
            {
                buf.clear();
                proc->processBlock(buf, midi);
                if (midi.getNumEvents() > 0)
                    midi.clear();
                peak = juce::jmax(peak, buf.getMagnitude(0, 512));
            }
            return peak;
        };
        // Default motor = Synth.
        midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
        const float sring = runBlocks(0.5);
        midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.0f), 0);
        runBlocks(0.8); // 0.3 s synth release + margin
        const float stail = runBlocks(1.0);
        const bool synthOk = sring > 0.01f && stail < sring * 0.15f;
        std::printf("ezsynthtest: vel0off(synth) ring=%.4f tail=%.4f -> %s\n",
                    sring, stail, synthOk ? "RELEASES ok" : "STUCK!");

        // Piano engine: switch motor, same release contract.
        auto* motor = dynamic_cast<juce::AudioParameterChoice*>(
            proc->getParameters()[0]);
        bool pianoOk = false;
        if (motor != nullptr)
        {
            motor->setValueNotifyingHost(motor->convertTo0to1(0.f));
            midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
            const float ring = runBlocks(0.5);
            midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.0f), 0);
            runBlocks(0.4); // ~150 ms damper release + margin
            const float tail = runBlocks(1.5);
            pianoOk = ring > 0.01f && tail < ring * 0.15f;
            std::printf("ezsynthtest: vel0off(piano) ring=%.4f tail=%.4f -> %s\n",
                        ring, tail, pianoOk ? "RELEASES ok" : "STUCK!");
        }
        vel0Ok = synthOk && pianoOk;
    }

    // ---- LINES: polyphonic warp (per-voice pitch pull) ----
    bool warpOk = false;
    {
        const std::vector<std::pair<float, float>> curve = { { 0.f, 72.f },
                                                             { 2.f, 72.f } };
        auto makeProc = [] {
            auto p = std::unique_ptr<juce::AudioProcessor>(ezsynth::create());
            p->prepareToPlay(48000.0, 512);
            auto set = [&](const char* id, float v) {
                for (auto* q : p->getParameters())
                {
                    auto* wid =
                        dynamic_cast<juce::AudioProcessorParameterWithID*>(q);
                    if (wid == nullptr || wid->paramID != juce::String(id))
                        continue;
                    if (auto* f = dynamic_cast<juce::AudioParameterFloat*>(q))
                        f->setValueNotifyingHost(f->convertTo0to1(v));
                    else if (auto* c =
                                 dynamic_cast<juce::AudioParameterChoice*>(q))
                        c->setValueNotifyingHost(c->convertTo0to1(v));
                    else if (auto* n =
                                 dynamic_cast<juce::AudioParameterInt*>(q))
                        n->setValueNotifyingHost(n->convertTo0to1(v));
                    return;
                }
            };
            set("motor", 1.f); set("o1wave", 0.f); set("o1lvl", 0.9f);
            set("o2lvl", 0.f); set("o3lvl", 0.f); set("sublvl", 0.f);
            set("noise", 0.f); set("uni", 1.f); set("flttype", 0.f);
            set("fltcut", 16000.f); set("fltres", 0.f); set("fltdrive", 1.f);
            set("aenvA", 0.001f); set("aenvD", 4.f); set("aenvS", 1.f);
            set("aenvR", 0.2f); set("vel", 0.f); set("level", 1.f);
            set("glide", 0.f); set("l1depth", 0.f); set("l2depth", 0.f);
            return p;
        };
        auto hzOf = [](juce::AudioProcessor& proc, int note) {
            const int blocks = 24; // ~0.256 s
            juce::AudioBuffer<float> buf(2, 512), acc(2, blocks * 512);
            acc.clear();
            juce::MidiBuffer midi;
            midi.addEvent(juce::MidiMessage::noteOn(1, note, 1.0f), 0);
            for (int b = 0; b < blocks; ++b)
            {
                buf.clear();
                proc.processBlock(buf, midi);
                midi.clear();
                for (int ch = 0; ch < 2; ++ch)
                    acc.copyFrom(ch, b * 512, buf, ch, 0, 512);
            }
            const float* d = acc.getReadPointer(0);
            const int n = acc.getNumSamples();
            int zc = 0;
            for (int i = n / 2 + 1; i < n; ++i)
                if (d[i - 1] <= 0.f && d[i] > 0.f)
                    ++zc;
            return zc / ((n - n / 2) / 48000.0);
        };
        auto near = [](double a, double b) {
            return std::abs(a - b) < b * 0.06;
        };

        auto p0 = makeProc();
        const double base = hzOf(*p0, 69);          // A4 = 440 Hz
        auto p1 = makeProc();
        ezsynth::setWarpForTest(p1.get(), curve, 1.0, 1.0f, 12.f);
        const double pulled = hzOf(*p1, 69);        // 69 -> toward 72
        auto p2 = makeProc();
        ezsynth::setWarpForTest(p2.get(), curve, 1.0, 1.0f, 12.f);
        const double onCurve = hzOf(*p2, 72);       // 72 sits on the curve

        // 69 (diff 3, R 12) shifts +2.25 st = 501.1 Hz; 72 stays 523.25 Hz —
        // two notes under the SAME area move by DIFFERENT amounts.
        const bool baseOk = near(base, 440.0);
        const bool pulledOk = near(pulled, 501.1);
        const bool curveOk = near(onCurve, 523.25);

        // Simultaneous polyphony: a chord of 69 + 72 under the SAME area
        // must keep BOTH warped pitches (501 & 523) and lose the raw 440 —
        // the distortion is per voice, not a global transposition.
        auto renderChord = [&]() {
            auto p = makeProc();
            ezsynth::setWarpForTest(p.get(), curve, 1.0, 1.0f, 12.f);
            const int blocks = 32;
            juce::AudioBuffer<float> buf(2, 512), acc(2, blocks * 512);
            acc.clear();
            juce::MidiBuffer midi;
            midi.addEvent(juce::MidiMessage::noteOn(1, 69, 1.0f), 0);
            midi.addEvent(juce::MidiMessage::noteOn(1, 72, 1.0f), 0);
            for (int b = 0; b < blocks; ++b)
            {
                buf.clear();
                p->processBlock(buf, midi);
                midi.clear();
                for (int ch = 0; ch < 2; ++ch)
                    acc.copyFrom(ch, b * 512, buf, ch, 0, 512);
            }
            std::vector<float> x((size_t)(blocks * 512));
            for (int i = 0; i < blocks * 512; ++i)
                x[(size_t) i] = acc.getSample(0, i);
            return x;
        };
        auto goertzel = [](const std::vector<float>& x, double f) {
            const double sr = 48000.0;
            const int n = (int) x.size();
            double re = 0.0, im = 0.0;
            for (int i = 0; i < n; ++i)
            {
                const double win =
                    0.5 - 0.5 * std::cos(2.0 * M_PI * i / (n - 1));
                const double w = 2.0 * M_PI * f * i / sr;
                re += x[(size_t) i] * win * std::cos(w);
                im += x[(size_t) i] * win * std::sin(w);
            }
            return std::sqrt(re * re + im * im) / n;
        };
        const auto chord = renderChord();
        const double m440 = goertzel(chord, 440.0);
        const double m501 = goertzel(chord, 501.1);
        const double m523 = goertzel(chord, 523.25);
        const bool chordOk = m501 > 3.0 * m440 && m523 > 3.0 * m440;

        warpOk = baseOk && pulledOk && curveOk && chordOk;
        std::printf("ezsynthtest: warp base=%.1fHz pulled=%.1fHz(exp 501) "
                    "onCurve=%.1fHz(exp 523) chord 501/440=%.1f 523/440=%.1f "
                    "-> %s\n",
                    base, pulled, onCurve, m501 / juce::jmax(1e-9, m440),
                    m523 / juce::jmax(1e-9, m440),
                    warpOk ? "POLYPHONIC OK" : "BROKEN");
    }

    // ---- 2.0 feature coverage: matrix, arp, FX, state, migration, MPE ----
    bool matrixOk = false, arpOk = false, fxOk = false;
    bool stateOk = false, legacyOk = false, mpeOk = false;

    // A deliberately plain sine patch so the checks measure one feature at a
    // time instead of relying on whatever a factory program happens to use.
    auto makeTestProc = [] {
        auto p = std::unique_ptr<juce::AudioProcessor>(ezsynth2::create());
        auto set = [&](const juce::String& id, float v) {
            setProcParam(p.get(), id, v);
        };
        set("motor", 1); set("quality", 1); set("level", 1.f);
        set("pan", 0.f); set("glide", 0.f); set("vel", 0.f);
        set("morph", 0.f); set("morphMode", 0.f); set("width", 0.5f);
        set("limiter", 1); set("mpe", 0);
        set("a_engine", 1); set("a_level", 1.f);
        set("b_engine", 0); set("b_level", 0.f);
        set("x_engine", 0); set("x_level", 0.f);
        set("o1wave", 0); set("o1oct", 0); set("o1semi", 0);
        set("o1det", 0.f); set("o1lvl", 1.f);
        set("o2lvl", 0.f); set("o3lvl", 0.f); set("sublvl", 0.f);
        set("noise", 0.f); set("uni", 1);
        set("b_o1lvl", 0.f); set("b_o2lvl", 0.f); set("b_o3lvl", 0.f);
        set("b_sublvl", 0.f); set("b_noise", 0.f); set("b_uni", 1);
        set("flttype", 0); set("fltcut", 20000.f); set("fltres", 0.f);
        set("fltkey", 0.f); set("fltenv", 0.f); set("fltdrive", 1.f);
        set("f2type", 0); set("f2cut", 20000.f); set("f2res", 0.f);
        set("f2key", 0.f); set("f2env", 0.f); set("f2drive", 1.f);
        set("froute", 0); set("fbalance", 0.5f);
        set("fenvA", 0.001f); set("fenvD", 4.f);
        set("fenvS", 1.f); set("fenvR", 0.2f);
        set("aenvA", 0.001f); set("aenvD", 4.f);
        set("aenvS", 1.f); set("aenvR", 0.2f);
        for (int l = 1; l <= 4; ++l)
            set("l" + juce::String(l) + "depth", 0.f);
        for (int i = 0; i < 2; ++i)
            set("rnd" + juce::String(i + 1) + "depth", 0.f);
        set("arpOn", 0);
        for (int slot = 1; slot <= 6; ++slot)
            set("fx" + juce::String(slot) + "type", 0.f);
        p->prepareToPlay(48000.0, 512);
        return p;
    };

    auto renderNote = [](juce::AudioProcessor& proc, int note, double seconds) {
        constexpr int block = 512;
        const int blocks = (int) std::lround(seconds * 48000.0 / block);
        juce::AudioBuffer<float> buf(2, block);
        juce::MidiBuffer midi;
        midi.addEvent(juce::MidiMessage::noteOn(1, note, 1.0f), 0);
        std::vector<float> out;
        out.reserve((size_t) blocks * block);
        for (int b = 0; b < blocks; ++b)
        {
            buf.clear();
            proc.processBlock(buf, midi);
            midi.clear();
            const auto* d = buf.getReadPointer(0);
            out.insert(out.end(), d, d + block);
        }
        return out;
    };

    auto hzOf = [](const std::vector<float>& x, double windowSeconds) {
        const int n = (int) x.size();
        const int start = juce::jmax(0, n - (int) std::lround(windowSeconds * 48000.0));
        int zc = 0;
        for (int i = start + 1; i < n; ++i)
            if (x[(size_t) i - 1] <= 0.f && x[(size_t) i] > 0.f)
                ++zc;
        const double dur = (n - start) / 48000.0;
        return dur > 0.0 ? zc / dur : 0.0;
    };

    auto rmsOf = [](const std::vector<float>& x) {
        double sum = 0.0;
        for (float v : x)
            sum += (double) v * v;
        return x.empty() ? 0.0 : std::sqrt(sum / (double) x.size());
    };

    auto closeTo = [](double a, double b, double tol = 0.06) {
        return std::abs(a - b) <= std::abs(b) * tol;
    };

    // Matrix sources reach their destinations (two different destinations,
    // one bipolar amount and one negative amount).
    {
        auto base = makeTestProc();
        const double baseHz = hzOf(renderNote(*base, 69, 1.0), 0.3);

        auto pitch = makeTestProc();
        setProcParam(pitch.get(), "m1src", 17.f); // Macro 1
        setProcParam(pitch.get(), "m1dst", 1.f);  // Pitch
        setProcParam(pitch.get(), "m1amt", 1.f);
        setProcParam(pitch.get(), "macro1", 1.f);
        const double pitchHz = hzOf(renderNote(*pitch, 69, 1.0), 0.3);

        auto amp = makeTestProc();
        setProcParam(amp.get(), "m1src", 18.f); // Macro 2
        setProcParam(amp.get(), "m1dst", 6.f);  // Amp
        setProcParam(amp.get(), "m1amt", -1.f);
        setProcParam(amp.get(), "macro2", 1.f);
        const double dry = rmsOf(renderNote(*makeTestProc(), 69, 0.6));
        const double wet = rmsOf(renderNote(*amp, 69, 0.6));

        // A full matrix amount to Pitch is +24 semitones = 4x frequency.
        const bool pitchOk = closeTo(pitchHz, baseHz * 4.0);
        const bool ampOk = wet < dry * 0.02;
        matrixOk = pitchOk && ampOk;
        std::printf("ezsynthtest: matrix pitch=%.1fHz/%.1fHz dry=%.4f "
                    "amp=%.4f -> %s\n",
                    pitchHz, baseHz * 4.0, dry, wet,
                    matrixOk ? "ROUTES ok" : "BROKEN");
    }

    // Arpeggiator clock: 2 s at 120 BPM must produce 16 sixteenths / 8 eighths.
    {
        auto makeArp = [&](int rate) {
            auto p = makeTestProc();
            setProcParam(p.get(), "arpOn", 1.f);
            setProcParam(p.get(), "arpMode", 0.f);
            setProcParam(p.get(), "arpRate", (float) rate);
            setProcParam(p.get(), "arpOct", 1.f);
            setProcParam(p.get(), "arpGate", 0.5f);
            setProcParam(p.get(), "arpSwing", 0.f);
            setProcParam(p.get(), "arpLatch", 0.f);
            setProcParam(p.get(), "arpSteps", 16.f);
            for (int s = 1; s <= 16; ++s)
                setProcParam(p.get(), "arpStep" + juce::String(s), 1.f);
            setProcParam(p.get(), "aenvA", 0.001f);
            setProcParam(p.get(), "aenvD", 0.015f);
            setProcParam(p.get(), "aenvS", 0.f);
            setProcParam(p.get(), "aenvR", 0.015f);
            return p;
        };
        auto countOnsets = [](juce::AudioProcessor& proc) {
            constexpr int block = 512;
            constexpr int blocks = 188; // ~2.005 s
            juce::AudioBuffer<float> buf(2, block);
            juce::MidiBuffer midi;
            midi.addEvent(juce::MidiMessage::noteOn(1, 60, 0.9f), 0);
            int count = 0;
            bool wasOn = false;
            for (int b = 0; b < blocks; ++b)
            {
                buf.clear();
                proc.processBlock(buf, midi);
                midi.clear();
                const bool on = buf.getMagnitude(0, block) > 0.05f;
                if (on && ! wasOn)
                    ++count;
                wasOn = on;
            }
            return count;
        };
        const int n16 = countOnsets(*makeArp(3));
        const int n8 = countOnsets(*makeArp(1));
        arpOk = n16 >= 14 && n16 <= 18 && n8 >= 7 && n8 <= 9;
        std::printf("ezsynthtest: arp 1/16=%d 1/8=%d -> %s\n",
                    n16, n8, arpOk ? "TIMING ok" : "BROKEN");
    }

    // Every one of the six FX slots processes, and the full chain is stable.
    {
        auto differs = [](const std::vector<float>& a,
                          const std::vector<float>& b) {
            const int n = (int) juce::jmin(a.size(), b.size());
            for (int i = 0; i < n; ++i)
                if (std::abs(a[(size_t) i] - b[(size_t) i]) > 1e-3f)
                    return true;
            return false;
        };
        auto stable = [](const std::vector<float>& x) {
            float peak = 0.f;
            for (float v : x)
            {
                if (! std::isfinite(v))
                    return false;
                peak = juce::jmax(peak, std::abs(v));
            }
            return peak > 1e-4f && peak < 4.f;
        };

        const auto dry = renderNote(*makeTestProc(), 57, 1.2);
        const char* names[] = { "Drive", "Chorus", "Phaser",
                                "Delay", "Reverb", "Comp" };
        bool allSlotsOk = true;
        for (int slot = 1; slot <= 6; ++slot)
        {
            auto p = makeTestProc();
            const auto prefix = "fx" + juce::String(slot);
            setProcParam(p.get(), prefix + "type", (float) slot);
            setProcParam(p.get(), prefix + "mix", 0.6f);
            for (int k = 1; k <= 4; ++k)
                setProcParam(p.get(), prefix + "p" + juce::String(k), 0.5f);
            const auto wet = renderNote(*p, 57, 1.2);
            const bool ok = stable(wet) && differs(dry, wet);
            allSlotsOk = allSlotsOk && ok;
            std::printf("ezsynthtest: fx slot %d %-6s -> %s\n",
                        slot, names[slot - 1], ok ? "ok" : "FAIL");
        }

        auto chain = makeTestProc();
        for (int slot = 1; slot <= 6; ++slot)
        {
            const auto prefix = "fx" + juce::String(slot);
            setProcParam(chain.get(), prefix + "type", (float) slot);
            setProcParam(chain.get(), prefix + "mix", 0.4f);
            for (int k = 1; k <= 4; ++k)
                setProcParam(chain.get(), prefix + "p" + juce::String(k), 0.5f);
        }
        const auto chained = renderNote(*chain, 57, 1.2);
        const bool chainOk = stable(chained) && differs(dry, chained);
        std::printf("ezsynthtest: fx 6-slot chain -> %s\n",
                    chainOk ? "ok" : "FAIL");
        fxOk = allSlotsOk && chainOk;
    }

    // State round-trip preserves the new 2.0 surface, not only legacy params.
    {
        struct Entry { const char* id; float value; };
        const Entry entries[] = {
            { "mpe", 1.f }, { "arpOn", 1.f }, { "arpMode", 2.f },
            { "arpRate", 4.f }, { "arpSteps", 7.f }, { "arpStep7", 0.f },
            { "fx6type", 7.f }, { "fx6mix", 0.73f },
            { "m16src", 24.f }, { "m16dst", 27.f }, { "m16amt", -0.42f },
            { "macro8", 0.83f }, { "b_engine", 3.f }, { "b_fmRatio", 7.5f },
            { "a_wtTable", 3.f }, { "x_engine", 4.f }, { "x_level", 0.61f },
            { "fltcut", 1234.f }, { "o1lvl", 0.42f },
        };
        auto p = makeTestProc();
        for (const auto& e : entries)
            setProcParam(p.get(), e.id, e.value);
        juce::MemoryBlock state;
        p->getStateInformation(state);
        auto q = std::unique_ptr<juce::AudioProcessor>(ezsynth2::create());
        q->setStateInformation(state.getData(), (int) state.getSize());
        bool ok = true;
        for (const auto& e : entries)
        {
            float got = 0.f;
            const bool found = getProcParam(q.get(), e.id, got);
            const float tol = juce::jmax(0.002f, std::abs(e.value) * 0.002f);
            if (! found || std::abs(got - e.value) > tol)
            {
                std::printf("ezsynthtest: state %s expected %.3f got %.3f\n",
                            e.id, e.value, got);
                ok = false;
            }
        }
        stateOk = ok;
        std::printf("ezsynthtest: state round-trip -> %s\n",
                    stateOk ? "ok" : "LOST");
    }

    // Legacy EZSYNTH2 XML: old core ids load and the 2.0 layer defaults are
    // inferred instead of muting the instrument.
    {
        juce::XmlElement old("EZSYNTH2");
        old.setAttribute("o1lvl", 0.42);
        old.setAttribute("a_level", 0.66);
        old.setAttribute("fltcut", 777.0);
        old.setAttribute("aenvA", 0.25);
        old.setAttribute("l1depth", 0.4);
        juce::MemoryBlock state;
        juce::AudioProcessor::copyXmlToBinary(old, state);
        auto p = std::unique_ptr<juce::AudioProcessor>(ezsynth2::create());
        p->setStateInformation(state.getData(), (int) state.getSize());
        float motor = 0.f, engine = 0.f, o1 = 0.f, aLvl = 0.f;
        float cut = 0.f, atk = 0.f, depth = 0.f;
        const bool found = getProcParam(p.get(), "motor", motor)
                           && getProcParam(p.get(), "a_engine", engine)
                           && getProcParam(p.get(), "o1lvl", o1)
                           && getProcParam(p.get(), "a_level", aLvl)
                           && getProcParam(p.get(), "fltcut", cut)
                           && getProcParam(p.get(), "aenvA", atk)
                           && getProcParam(p.get(), "l1depth", depth);
        legacyOk = found && closeTo(motor, 1.0, 0.01)
                   && closeTo(engine, 1.0, 0.01)
                   && closeTo(o1, 0.42) && closeTo(aLvl, 0.66)
                   && closeTo(cut, 777.0, 0.01) && closeTo(atk, 0.25)
                   && closeTo(depth, 0.4);
        std::printf("ezsynthtest: EZSYNTH2 migration motor=%.0f engine=%.0f "
                    "cut=%.0f -> %s\n",
                    motor, engine, cut, legacyOk ? "ok" : "BROKEN");
    }

    // MPE: a member-channel note bends within its own range. The layout must
    // be applied asynchronously on the message thread, like in the app.
    {
        auto p = makeTestProc();
        setProcParam(p.get(), "mpe", 1.f);
        setProcParam(p.get(), "mpeBend", 12.f);
        juce::AudioBuffer<float> idle(2, 512);
        juce::MidiBuffer none;
        // Offline processing happens on the message thread, so the layout is
        // applied synchronously here; the app defers it from the audio thread.
        p->processBlock(idle, none);

        auto run = [&](juce::MidiBuffer& midi, int blocks,
                       std::vector<float>& out) {
            juce::AudioBuffer<float> buf(2, 512);
            for (int b = 0; b < blocks; ++b)
            {
                buf.clear();
                p->processBlock(buf, midi);
                midi.clear();
                const auto* d = buf.getReadPointer(0);
                out.insert(out.end(), d, d + 512);
            }
        };
        auto tailHz = [](const std::vector<float>& x) {
            const int n = (int) x.size();
            const int start = juce::jmax(0, n - 12000); // last 0.25 s
            int zc = 0;
            for (int i = start + 1; i < n; ++i)
                if (x[(size_t) i - 1] <= 0.f && x[(size_t) i] > 0.f)
                    ++zc;
            const double dur = (n - start) / 48000.0;
            return dur > 0.0 ? zc / dur : 0.0;
        };

        std::vector<float> base, bent;
        juce::MidiBuffer on;
        on.addEvent(juce::MidiMessage::noteOn(2, 60, 1.0f), 0);
        run(on, 56, base);
        juce::MidiBuffer wheel;
        wheel.addEvent(juce::MidiMessage::pitchWheel(2, 12288), 0);
        run(wheel, 56, bent);
        const double baseHz = tailHz(base);
        const double bentHz = tailHz(bent);
        const double ratio = baseHz > 0.0 ? bentHz / baseHz : 0.0;
        const bool mpeNoteOk = closeTo(baseHz, 261.63, 0.04);
        const bool bendOk = closeTo(ratio, std::sqrt(2.0), 0.05);
        mpeOk = mpeNoteOk && bendOk;
        std::printf("ezsynthtest: MPE note=%.1fHz bend x%.3f(exp 1.414) "
                    "-> %s\n",
                    baseHz, ratio, mpeOk ? "ok" : "BROKEN");
    }

    const float polyRatio = singleRms > 0 ? chordRms / singleRms : 0;
    const float envRatio = singleRms > 0 ? tailRms / singleRms : 1;
    // The normalized field-recording material is gentler than a 0.01 RMS.
    const bool pass = singleRms > 0.003f && polyRatio > 1.5f && envRatio < 0.6f
                      && vel0Ok && warpOk && matrixOk && arpOk && fxOk
                      && stateOk && legacyOk && mpeOk;
    std::printf("ezsynthtest: singleRms=%.4f tailRms=%.4f chordRms=%.4f "
                "poly=%.2f env=%.2f matrix=%d arp=%d fx=%d state=%d "
                "legacy=%d mpe=%d -> %s\n",
                singleRms, tailRms, chordRms, polyRatio, envRatio,
                matrixOk ? 1 : 0, arpOk ? 1 : 0, fxOk ? 1 : 0,
                stateOk ? 1 : 0, legacyOk ? 1 : 0, mpeOk ? 1 : 0,
                pass ? "EZSYNTH WORKS" : "BROKEN");
    return pass ? 0 : 1;
}


// Realtime headroom for a dense 16-voice hybrid patch. This is a benchmark,
// not a correctness gate: a modern Mac should stay comfortably above 1x at
// both 48 and 96 kHz.
int cmdEzSynthBench()
{
    juce::ScopedJuceInitialiser_GUI init;

    const auto names = ezsynth2::presetNamesForCatalog();
    int preset = 0;
    for (int i = 0; i < names.size(); ++i)
        if (names[i] == "Hybrid · Morph Pad")
        {
            preset = i;
            break;
        }

    bool pass = true;
    for (double sr : { 48000.0, 96000.0 })
    {
        std::unique_ptr<juce::AudioProcessor> proc(ezsynth2::create());
        ezsynth2::applyPresetForTest(proc.get(), preset);
        proc->prepareToPlay(sr, 512);

        juce::AudioBuffer<float> buf(2, 512);
        juce::MidiBuffer midi;
        for (int i = 0; i < 16; ++i)
            midi.addEvent(juce::MidiMessage::noteOn(1, 48 + i, 0.8f), 0);

        // Warm up the voices, then measure four seconds of sustained audio.
        buf.clear();
        proc->processBlock(buf, midi);
        midi.clear();

        const int blocks = (int) std::lround(4.0 * sr / 512.0);
        float peak = 0.f;
        bool finite = true;
        const auto start = std::chrono::steady_clock::now();
        for (int b = 0; b < blocks; ++b)
        {
            buf.clear();
            proc->processBlock(buf, midi);
            midi.clear();
            for (int ch = 0; ch < buf.getNumChannels(); ++ch)
                for (int i = 0; i < buf.getNumSamples(); ++i)
                {
                    const float v = buf.getSample(ch, i);
                    if (! std::isfinite(v))
                        finite = false;
                    peak = juce::jmax(peak, std::abs(v));
                }
        }
        const auto end = std::chrono::steady_clock::now();
        const double elapsed =
            std::chrono::duration<double>(end - start).count();
        const double audio = blocks * 512.0 / sr;
        const double xrt = elapsed > 0.0 ? audio / elapsed : 0.0;
        const bool ok = finite && peak > 1e-3f && peak <= 1.001f
                        && xrt > 1.0;
        pass = pass && ok;
        std::printf("ezsynthbench: 16 voices @ %.0f Hz: %.0f ms for %.1f s "
                    "-> %.1fx realtime peak=%.3f -> %s\n",
                    sr, elapsed * 1000.0, audio, xrt, peak,
                    ok ? "ok" : "FAIL");
    }

    std::printf("ezsynthbench: %s\n", pass ? "ok" : "TOO SLOW/INVALID");
    return pass ? 0 : 1;
}

// EZOrchestra end-to-end: (1) synthesize an Alpine-style tree (brass names
// C4_f.wav… + freesound-style strings without note names), (2) scan it into
// the programs dir, (3) load EZOrchestra on a track, switch program, render
// a note and check the audio. Cleans its program JSONs afterwards.
int cmdEzorqTest()
{
    using juce::String;
    const auto root = juce::File("/tmp/ezorq_lib");
    root.deleteRecursively();
    root.createDirectory();

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    auto writeSine = [&](const juce::File& f, double hz) {
        f.getParentDirectory().createDirectory();
        constexpr double sr = 44100.0;
        const int n = (int) (sr * 1.2);
        std::vector<float> samples((size_t) n);
        for (int i = 0; i < n; ++i)
        {
            const double env = juce::jmin(1.0, (n - i) / (0.3 * sr));
            samples[(size_t) i] =
                (float) (0.5 * env
                         * std::sin(juce::MathConstants<double>::twoPi * hz
                                    * i / sr));
        }
        const float* chans[1] = { samples.data() };
        f.deleteFile();
        auto stream =
            std::unique_ptr<juce::OutputStream>(f.createOutputStream());
        juce::AudioFormatWriterOptions o;
        o = o.withSampleRate(sr).withNumChannels(1).withBitsPerSample(16);
        juce::WavAudioFormat wav;
        auto writer = wav.createWriterFor(stream, o);
        writer->writeFromFloatArrays(chans, 1, n);
        writer.reset();
        if (stream != nullptr)
            stream->flush();
    };

    // Brass-style: C4/E4/G4 with dynamics (parseable names).
    writeSine(root.getChildFile("Brass/Samples/ATestTrumpet/atesttrumpet C4 f.wav"),
              261.63);
    writeSine(root.getChildFile("Brass/Samples/ATestTrumpet/atesttrumpet C4 ff.wav"),
              261.63);
    writeSine(root.getChildFile("Brass/Samples/ATestTrumpet/atesttrumpet E4 f.wav"),
              329.63);
    writeSine(root.getChildFile("Brass/Samples/ATestTrumpet/atesttrumpet G4 ff.wav"),
              392.0);
    // Strings-style: freesound names, no note (pitch detection must nail it).
    writeSine(root.getChildFile("Strings/Samples/ATestViolin/atestviolin 1.wav"),
              293.66); // D4
    writeSine(root.getChildFile("Strings/Samples/ATestViolin/atestviolin 2.wav"),
              440.0);  // A4

    const auto outDir = juce::File::getSpecialLocation(
                            juce::File::userApplicationDataDirectory)
                            .getChildFile("EZMusicProduction/Orchestra");
    const int written = ezorq::scanLibrary(root, outDir);
    std::printf("ezorqtest: scan wrote %d programas\n", written);
    if (written < 2)
    {
        std::printf("ezorqtest: FAIL (expected >= 2 programs)\n");
        return 1;
    }

    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Orq", 0,
                                       cadence::Track::Type::Instrument);
    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZOrchestra")
        {
            idx = i;
            break;
        }
    if (idx < 0 || engine.setTrackInstrumentPlugin(track, idx).failed())
    {
        std::printf("ezorqtest: instrument setup failed\n");
        return 1;
    }
    // Program decode is asynchronous now — give the loader time.
    std::this_thread::sleep_for(std::chrono::seconds(3));
    // First generated program (sorted): expect a Brass trumpet program.
    engine.addMidiClip(track, 0.0, 2.0);
    const auto clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, 60, 0.8, 0.1, 1.0); // C4
    engine.renderToFileEx(juce::File("/tmp/cadence_ezorq.wav"), 999, 16);
    const float rms = rmsInRange(formats,
        juce::File("/tmp/cadence_ezorq.wav"), 0.15, 0.9);

    const bool pass = rms > 0.004f;
    std::printf("ezorqtest: rms=%.4f -> %s\n", rms,
                pass ? "EZORQ WORKS" : "BROKEN");
    // Editor paint smoke-test: the ADSR canvas bound a dangling member
    // reference once (declaration order) — crashing only on PAINT, which
    // no CLI test exercised until now.
    {
        juce::ScopedJuceInitialiser_GUI init;
        std::unique_ptr<juce::AudioProcessor> proc(ezorq::create());
        std::unique_ptr<juce::AudioProcessorEditor> ed(proc->createEditor());
        ed->setSize(1120, 720);
        auto snap = ed->createComponentSnapshot(ed->getLocalBounds(), false);
        float peak = 0.f;
        for (int y = 0; y < snap.getHeight(); y += 7)
            for (int x = 0; x < snap.getWidth(); x += 7)
                peak = juce::jmax(peak, std::abs(snap.getPixelAt(x, y)
                                                     .getFloatRed()));
        std::printf("ezorqtest: editor snapshot pico=%.2f %s\n", peak,
                    peak > 0.01f ? "(pinta OK)" : "(VACIO!)");
    }
    // Cleanup ONLY the synthetic programs (never the user's real ones).
    for (const auto& f : outDir.findChildFiles(juce::File::findFiles, false,
                                               "*ATestViolin*.json"))
        f.deleteFile();
    for (const auto& f : outDir.findChildFiles(juce::File::findFiles, false,
                                               "*ATestTrumpet*.json"))
        f.deleteFile();
    return pass ? 0 : 1;
}


int cmdEzOrqPitch()
{
    using juce::String;
    const auto root = juce::File("/tmp/ezorq_pitch_lib");
    root.deleteRecursively();
    root.createDirectory();

    // One clean sine at A4 (440 Hz), long enough to sustain through the
    // whole measurement window. Two dynamic layers let us verify that
    // velocity really changes loudness.
    const auto pitchDir = root.getChildFile("Brass/Samples/APitchTest");
    pitchDir.createDirectory();
    for (const char* layer : { "f", "ff" })
    {
        const auto sampleFile = pitchDir.getChildFile(
            juce::String("apitchtest A4 ") + layer + ".wav");
        constexpr double sr = 44100.0;
        const int n = (int) (sr * 2.0);
        std::vector<float> samples((size_t) n);
        for (int i = 0; i < n; ++i)
            samples[(size_t) i] = (float) (0.5 * std::sin(
                juce::MathConstants<double>::twoPi * 440.0 * i / sr));
        const float* chans[1] = { samples.data() };
        sampleFile.deleteFile();
        auto stream = std::unique_ptr<juce::OutputStream>(
            sampleFile.createOutputStream());
        juce::AudioFormatWriterOptions o;
        o = o.withSampleRate(sr).withNumChannels(1).withBitsPerSample(16);
        juce::WavAudioFormat wav;
        auto writer = wav.createWriterFor(stream, o);
        if (writer == nullptr)
        {
            std::printf("ezorqorc: FAIL — no se pudo crear el WAV\n");
            return 1;
        }
        writer->writeFromFloatArrays(chans, 1, n);
        writer.reset();
        if (stream != nullptr)
            stream->flush();
    }

    const auto outDir = juce::File::getSpecialLocation(
                            juce::File::userApplicationDataDirectory)
                            .getChildFile("EZMusicProduction/Orchestra");
    if (ezorq::scanLibrary(root, outDir) < 1)
    {
        std::printf("ezorqorc: FAIL — scan sin programas\n");
        return 1;
    }

    const auto names = ezorq::availablePrograms();
    int index = -1;
    for (int i = 0; i < names.size(); ++i)
        if (names[i].containsIgnoreCase("APitchTest")
            && ! names[i].endsWithIgnoreCase("_St"))
            index = i;
    if (index < 0)
    {
        std::printf("ezorqorc: FAIL — programa de prueba no encontrado\n");
        return 1;
    }
    ezorq::setProbeProgram(index);
    ezorq::clearProgramCache();

    auto findFloat = [](juce::AudioProcessor& proc, const char* id)
        -> juce::AudioParameterFloat* {
        for (auto* param : proc.getParameters())
            if (auto* ranged = dynamic_cast<juce::RangedAudioParameter*>(param);
                ranged != nullptr && ranged->getParameterID() == id)
                return dynamic_cast<juce::AudioParameterFloat*>(param);
        return nullptr;
    };

    // Every orchestral control must be a real host parameter and survive a
    // save/load round-trip. The old pitch-modulation parameters are gone:
    // EZOrchestra is a sampled instrument, not a synth.
    const std::pair<const char*, float> controls[] = {
        { "lvl", 0.72f }, { "atk", 0.05f }, { "rel", 0.30f },
        { "vel", 82.f }, { "expr", 0.80f }, { "rmix", 0.42f },
        { "rsize", 0.73f }, { "rdamp", 0.41f }
    };
    bool paramsOk = true;
    {
        std::unique_ptr<juce::AudioProcessor> a(ezorq::create());
        for (const auto& [id, value] : controls)
        {
            auto* p = findFloat(*a, id);
            if (p == nullptr || ! p->isAutomatable())
            {
                std::printf("ezorqorc: parámetro %s NO automatizable\n", id);
                paramsOk = false;
                continue;
            }
            p->setValueNotifyingHost(p->convertTo0to1(value));
        }
        juce::MemoryBlock state;
        a->getStateInformation(state);
        std::unique_ptr<juce::AudioProcessor> b(ezorq::create());
        b->setStateInformation(state.getData(), (int) state.getSize());
        for (const auto& [id, value] : controls)
        {
            auto* p = findFloat(*b, id);
            if (p == nullptr || std::abs(p->get() - value) > 0.001f)
            {
                std::printf("ezorqorc: estado perdió %s (%.3f)\n", id,
                            p != nullptr ? p->get() : -999.f);
                paramsOk = false;
            }
        }
    }
    std::printf("ezorqorc: %d controles orquestales %s\n",
                (int) std::size(controls),
                paramsOk ? "automatizables + estado OK" : "CON FALLOS");

    constexpr double sr = 44100.0;
    auto render = [&](int wheel, float velocity, float reverbMix,
                      bool releaseNote, double seconds) {
        std::unique_ptr<juce::AudioProcessor> proc(ezorq::create());
        proc->setPlayConfigDetails(0, 2, sr, 512);
        if (auto* p = findFloat(*proc, "rmix"))
            p->setValueNotifyingHost(p->convertTo0to1(reverbMix));
        proc->prepareToPlay(sr, 512);
        ezorq::waitProgramsLoaded();

        juce::AudioBuffer<float> buffer(2, (int) (sr * seconds));
        juce::MidiBuffer midi;
        midi.addEvent(juce::MidiMessage::pitchWheel(1, wheel), 0);
        midi.addEvent(juce::MidiMessage::noteOn(1, 69, velocity), 1);
        if (releaseNote)
            midi.addEvent(juce::MidiMessage::noteOff(1, 69, 0.0f),
                          (int) (sr * 0.30));
        proc->processBlock(buffer, midi);
        return buffer;
    };

    auto rms = [](const juce::AudioBuffer<float>& b, double start,
                  double len) {
        const int first = juce::jlimit(0, b.getNumSamples() - 1,
                                       (int) (start * sr));
        const int count = juce::jlimit(1, b.getNumSamples() - first,
                                       (int) (len * sr));
        double sum = 0.0;
        for (int c = 0; c < b.getNumChannels(); ++c)
            for (int i = 0; i < count; ++i)
            {
                const double v = b.getSample(c, first + i);
                sum += v * v;
            }
        return std::sqrt(sum / (double) (count * b.getNumChannels()));
    };

    auto pitchOf = [&](const juce::AudioBuffer<float>& b, double start,
                       double len) {
        const int first = juce::jlimit(0, b.getNumSamples() - 1,
                                       (int) (start * sr));
        const int count = juce::jlimit(1, b.getNumSamples() - first,
                                       (int) (len * sr));
        return ezorq::detectPitchHz(b.getReadPointer(0) + first, count, sr);
    };

    // Fixed ±2 semitone bend: 2^(2/12) = 1.1225 up, 0.8909 down.
    const auto dryBase = render(8192, 0.9f, 0.f, false, 1.2);
    const auto dryUp = render(16383, 0.9f, 0.f, false, 1.2);
    const auto dryDown = render(1, 0.9f, 0.f, false, 1.2);
    const double base = pitchOf(dryBase, 0.2, 0.5);
    const double up = pitchOf(dryUp, 0.2, 0.5);
    const double down = pitchOf(dryDown, 0.2, 0.5);
    const double upRatio = base > 1.0 ? up / base : 0.0;
    const double downRatio = base > 1.0 ? down / base : 0.0;
    const bool passBend = upRatio > 1.10 && upRatio < 1.15
                          && downRatio > 0.87 && downRatio < 0.91;

    // Velocity must change loudness, not only the sample layer.
    const auto soft = render(8192, 0.22f, 0.f, false, 1.0);
    const auto loud = render(8192, 1.0f, 0.f, false, 1.0);
    const double softRms = rms(soft, 0.15, 0.5);
    const double loudRms = rms(loud, 0.15, 0.5);
    const bool passVelocity = loudRms > softRms * 1.45;

    // Reverb must leave an audible tail after the dry note has released.
    const auto dryTail = render(8192, 0.9f, 0.f, true, 2.0);
    const auto wetTail = render(8192, 0.9f, 0.9f, true, 2.0);
    const double dryTailRms = rms(dryTail, 1.15, 0.6);
    const double wetTailRms = rms(wetTail, 1.15, 0.6);
    const bool passReverb = wetTailRms > 0.0002
                            && wetTailRms > dryTailRms * 2.0;

    std::printf("ezorqorc: base=%.1f Hz  bend +2=%.1f (x%.3f)  "
                "bend -2=%.1f (x%.3f) %s\n",
                base, up, upRatio, down, downRatio,
                passBend ? "OK" : "FAIL");
    std::printf("ezorqorc: vel 22%%=%.4f  vel 100%%=%.4f (x%.2f) %s\n",
                softRms, loudRms,
                softRms > 0.0 ? loudRms / softRms : 0.0,
                passVelocity ? "OK" : "FAIL");
    std::printf("ezorqorc: cola dry=%.5f  reverb=%.5f %s\n",
                dryTailRms, wetTailRms,
                passReverb ? "OK" : "FAIL");

    for (const auto& f : outDir.findChildFiles(juce::File::findFiles, false,
                                               "*APitchTest*.json"))
        f.deleteFile();
    ezorq::setProbeProgram(-1);
    return passBend && passVelocity && passReverb && paramsOk ? 0 : 1;
}


// EZOrchestra held notes must behave like real players:
//  * sustaining articulations (strings arco/longs/vibrato/tremolo, winds,
//    brass) keep a steady, natural level while the key is down — the sustain
//    loop lives inside the recorded plateau, so there is no "loud → fade →
//    loud → fade" pulse from the old tail loop;
//  * decaying articulations (pizzicato, spiccato, staccato/_St) fall silent
//    even if the key stays down — no loop, and no later take of a
//    multi-take file sneaking in.
// Without arguments it checks a synthetic library (deterministic); with
// `all` it also audits every installed program.
int cmdEzOrqSustainTest(bool all)
{
    const auto root = juce::File("/tmp/ezorq_hold_lib");
    root.deleteRecursively();
    root.createDirectory();

    auto writeWav = [](const juce::File& f,
                       const std::vector<float>& samples, double sr) {
        f.getParentDirectory().createDirectory();
        const float* chans[1] = { samples.data() };
        f.deleteFile();
        auto stream = std::unique_ptr<juce::OutputStream>(
            f.createOutputStream());
        juce::AudioFormatWriterOptions o;
        o = o.withSampleRate(sr).withNumChannels(1).withBitsPerSample(16);
        juce::WavAudioFormat wav;
        auto writer = wav.createWriterFor(stream, o);
        if (writer != nullptr)
        {
            writer->writeFromFloatArrays(chans, 1, (int) samples.size());
            writer.reset();
        }
        if (stream != nullptr)
            stream->flush();
    };

    constexpr double sr = 44100.0;
    const double twoPi = juce::MathConstants<double>::twoPi;
    // Sustaining string samples (3.0 s): flat plateau until 2.4 s, then the
    // recorded release tail. Holding longer than 3 s MUST loop in the
    // plateau at a constant level.
    for (const auto& [label, hz] : { std::pair { "C4", 261.626 },
                                     std::pair { "E4", 329.628 } })
    {
        const int n = (int) (sr * 3.0);
        std::vector<float> s((size_t) n);
        for (int i = 0; i < n; ++i)
        {
            const double t = i / sr;
            const double env = t < 2.4 ? 1.0
                                       : juce::jmax(0.0, (3.0 - t) / 0.6);
            s[(size_t) i] = (float) (0.5 * env
                                     * std::sin(twoPi * hz * t));
        }
        writeWav(root.getChildFile(
                     juce::String("Strings/Samples/ATestHoldLongs/atestholdlongs ")
                     + label + " f.wav"),
                 s, sr);
    }
    // Plucked samples (3.0 s): a fast-decaying pluck at 0 s plus a SECOND
    // take cut in at 2.5 s (like the real multi-take packs). Holding the key
    // must play the first pluck, let it die and stop — never loop the tail
    // and never reach the second take.
    for (const auto& [label, hz] : { std::pair { "C4", 261.626 },
                                     std::pair { "E4", 329.628 } })
    {
        const int n = (int) (sr * 3.0);
        std::vector<float> s((size_t) n);
        for (int i = 0; i < n; ++i)
        {
            const double t = i / sr;
            const double e1 = std::exp(-t / 0.25);
            const double e2 = t >= 2.5 ? std::exp(-(t - 2.5) / 0.25) : 0.0;
            s[(size_t) i] = (float) (0.5 * (e1 + e2)
                                     * std::sin(twoPi * hz * t));
        }
        writeWav(root.getChildFile(
                     juce::String("Strings/Samples/ATestHoldPizz/atestholdpizz ")
                     + label + " f.wav"),
                 s, sr);
    }

    // Velocity-layer tags (`_v1` soft, `_v3` loud) plus a second v1 take:
    // v1+v1 must share one layer as round-robins, v3 must be the second
    // layer (not a third "phantom" dynamic).
    {
        const int n = (int) (sr * 2.0);
        auto sine = [&](float amp, double hz = 261.626) {
            std::vector<float> s((size_t) n);
            for (int i = 0; i < n; ++i)
            {
                const double t = i / sr;
                s[(size_t) i] = (float) (amp * std::sin(twoPi * hz * t));
            }
            return s;
        };
        const auto dir = juce::String(
            "Strings/Samples/ATestHoldLayers/atestholdlayers ");
        writeWav(root.getChildFile(dir + "C4 _v1_rr1.wav"), sine(0.15f), sr);
        writeWav(root.getChildFile(dir + "C4 _v1_rr2.wav"), sine(0.17f), sr);
        writeWav(root.getChildFile(dir + "C4 _v3_rr1.wav"), sine(0.5f), sr);
        // Named dynamics (SOFT/LOUD): the trumpet/trombone packs use these
        // words instead of _vN/pp..ff tags.
        writeWav(root.getChildFile(dir + "E4 soft.wav"),
                 sine(0.15f, 329.628), sr);
        writeWav(root.getChildFile(dir + "E4 loud.wav"),
                 sine(0.5f, 329.628), sr);
        // Version marker without `_` must NOT be read as a velocity layer.
        writeWav(root.getChildFile(dir + "D4 v2.wav"),
                 sine(0.22f, 293.665), sr);
    }

    const auto outDir = juce::File::getSpecialLocation(
                            juce::File::userApplicationDataDirectory)
                            .getChildFile("EZMusicProduction/Orchestra");
    const auto homeDir
        = juce::File::getSpecialLocation(juce::File::userHomeDirectory)
              .getChildFile("Library/EZMusicProduction/Orchestra");
    auto cleanup = [&]() {
        for (const auto& dir : { outDir, homeDir })
            for (const auto& f : dir.findChildFiles(
                     juce::File::findFiles, false, "*.json"))
                if (f.getFileName().contains("ATestHold"))
                    f.deleteFile();
    };

    if (ezorq::scanLibrary(root, outDir) < 2)
    {
        std::printf("ezorqsustain: FAIL — scan sin programas\n");
        cleanup();
        return 1;
    }
    int sustIdx = -1, pluckIdx = -1, shortIdx = -1, layerIdx = -1;
    const auto names = ezorq::availablePrograms();
    for (int i = 0; i < names.size(); ++i)
    {
        if (names[i].containsIgnoreCase("ATestHoldLongs"))
        {
            if (names[i].endsWithIgnoreCase("_St"))
                shortIdx = i;
            else
                sustIdx = i;
        }
        if (names[i].containsIgnoreCase("ATestHoldPizz"))
            pluckIdx = i;
        if (names[i].containsIgnoreCase("ATestHoldLayers")
            && ! names[i].endsWithIgnoreCase("_St"))
            layerIdx = i;
    }
    if (sustIdx < 0 || pluckIdx < 0 || shortIdx < 0 || layerIdx < 0)
    {
        std::printf("ezorqsustain: FAIL — programas de prueba no encontrados "
                    "(sust=%d pluck=%d st=%d layers=%d)\n",
                    sustIdx, pluckIdx, shortIdx, layerIdx);
        cleanup();
        return 1;
    }

    auto findFloat = [](juce::AudioProcessor& proc, const char* id)
        -> juce::AudioParameterFloat* {
        for (auto* param : proc.getParameters())
            if (auto* ranged = dynamic_cast<juce::RangedAudioParameter*>(param);
                ranged != nullptr && ranged->getParameterID() == id)
                return dynamic_cast<juce::AudioParameterFloat*>(param);
        return nullptr;
    };
    auto renderHeld = [&](int programIndex, int midiNote, float velocity,
                          double seconds) {
        ezorq::setProbeProgram(programIndex);
        ezorq::clearProgramCache();
        std::unique_ptr<juce::AudioProcessor> proc(ezorq::create());
        proc->setPlayConfigDetails(0, 2, sr, 512);
        if (auto* p = findFloat(*proc, "rmix"))
            p->setValueNotifyingHost(p->convertTo0to1(0.f));
        proc->prepareToPlay(sr, 512);
        ezorq::waitProgramsLoaded();
        juce::AudioBuffer<float> buffer(2, (int) (sr * seconds));
        buffer.clear();
        juce::MidiBuffer midi;
        midi.addEvent(juce::MidiMessage::noteOn(1, midiNote, velocity), 1);
        proc->processBlock(buffer, midi);
        return buffer;
    };
    auto rms = [&](const juce::AudioBuffer<float>& b, double start,
                   double len) {
        const int first
            = juce::jlimit(0, b.getNumSamples() - 1, (int) (start * sr));
        const int count = juce::jlimit(1, b.getNumSamples() - first,
                                       (int) (len * sr));
        double sum = 0.0;
        for (int c = 0; c < b.getNumChannels(); ++c)
            for (int i = 0; i < count; ++i)
            {
                const double v = b.getSample(c, first + i);
                sum += v * v;
            }
        return std::sqrt(sum / (double) (count * b.getNumChannels()));
    };

    int failures = 0;

    // 1) Sustaining string held 5 s (sample is 3 s): steady level all the
    //    way through, no fade-out pulse, audible well past the sample end.
    {
        const auto buf = renderHeld(sustIdx, 60, 0.9f, 5.0);
        std::vector<double> bins;
        for (double t = 1.0; t + 0.1 <= 4.9; t += 0.1)
            bins.push_back(rms(buf, t, 0.1));
        std::sort(bins.begin(), bins.end());
        const double mn = bins.empty() ? 0.0 : bins.front();
        const double med = bins.empty() ? 0.0 : bins[bins.size() / 2];
        const double mx = bins.empty() ? 0.0 : bins.back();
        const double late = rms(buf, 4.0, 0.5);
        const bool ok = mn > 0.05 && late > 0.05 && mx / mn < 1.6;
        std::printf("ezorqsustain: sostenido sostenible  min=%.4f med=%.4f "
                    "max=%.4f late=%.4f -> %s\n",
                    mn, med, mx, late, ok ? "ok" : "FAIL");
        if (! ok)
            ++failures;
    }

    // 2) Plucked held 4.5 s: first pluck sounds, then it dies and stays
    //    silent (the second take at 2.5 s must never be reached).
    {
        const auto buf = renderHeld(pluckIdx, 60, 0.9f, 4.5);
        const double early = rms(buf, 0.02, 0.2);
        const double late = rms(buf, 2.0, 2.2);
        const bool ok = early > 0.05 && late < 0.004;
        std::printf("ezorqsustain: pizzicato se apaga  early=%.4f late=%.4f "
                    "-> %s\n",
                    early, late, ok ? "ok" : "FAIL");
        if (! ok)
            ++failures;
    }

    // 3) Synthetic staccato (`_St`) held 4.5 s: a brief stab, then silence.
    {
        const auto buf = renderHeld(shortIdx, 60, 0.9f, 4.5);
        const double early = rms(buf, 0.02, 0.2);
        const double late = rms(buf, 2.0, 2.2);
        const bool ok = early > 0.02 && late < 0.004;
        std::printf("ezorqsustain: staccato _St se apaga  early=%.4f "
                    "late=%.4f -> %s\n",
                    early, late, ok ? "ok" : "FAIL");
        if (! ok)
            ++failures;
    }

    // 4) Velocity layers: `_v1` (two takes) and `_v3` must be TWO layers,
    // both v1 takes sharing one range as round-robins; a soft velocity
    // picks the quiet layer and a hard velocity the loud one.
    {
        bool tagsOk = false;
        if (auto x = juce::parseXML(outDir.getChildFile(
                "Cuerdas_ATestHoldLayers_Longs.json")))
        {
            std::vector<int> tags;
            if (auto* ss = x->getChildByName("samples"))
                for (auto* e : ss->getChildWithTagNameIterator("s"))
                    tags.push_back(e->getIntAttribute("v", -1));
            std::sort(tags.begin(), tags.end());
            tagsOk = tags == std::vector<int>({ 24, 24, 48, 72, 100, 104 });
        }
        const auto soft = renderHeld(layerIdx, 60, 0.25f, 1.2);
        const auto hard = renderHeld(layerIdx, 60, 0.85f, 1.2);
        const double rSoft = rms(soft, 0.10, 0.5);
        const double rHard = rms(hard, 0.10, 0.5);
        const bool ok = tagsOk && rHard > rSoft * 2.0 && rSoft > 0.01;
        std::printf("ezorqsustain: capas _vN  tags=%s soft=%.4f hard=%.4f "
                    "-> %s\n",
                    tagsOk ? "[24,24,48,72,100,104]" : "mal", rSoft, rHard,
                    ok ? "ok" : "FAIL");
        if (! ok)
            ++failures;
    }

    // 5) Legacy/mixed JSON velocity grouping regression:
    //   L = pure legacy (no v/vel, no name marker) -> count tiling;
    //   M = mixed (one v=24 + one untagged) -> tag grouping {24,100};
    //   U = uniform v=100 -> one layer 0..127 (all takes round-robin);
    //   R = v=100 but names carry _v1/_v2 -> two layers recovered.
    {
        const auto wavDir
            = root.getChildFile("Strings/Samples/ATestHoldLegacy");
        auto makeSine = [&](float amp, double hz) {
            const int n = (int) (sr * 2.0);
            std::vector<float> s((size_t) n);
            for (int i = 0; i < n; ++i)
            {
                const double t = i / sr;
                s[(size_t) i] = (float) (amp * std::sin(twoPi * hz * t));
            }
            return s;
        };
        const auto fa = wavDir.getChildFile("legacy C4 a.wav");
        const auto fb = wavDir.getChildFile("legacy C4 b.wav");
        const auto fc = wavDir.getChildFile("legacy C4 c.wav");
        const auto fr1 = wavDir.getChildFile("legacyr C4 _v1.wav");
        const auto fr2 = wavDir.getChildFile("legacyr C4 _v2.wav");
        writeWav(fa, makeSine(0.20f, 261.626), sr);
        writeWav(fb, makeSine(0.30f, 261.626), sr);
        writeWav(fc, makeSine(0.40f, 261.626), sr);
        writeWav(fr1, makeSine(0.20f, 261.626), sr);
        writeWav(fr2, makeSine(0.30f, 261.626), sr);

        struct CaseSample
        {
            juce::File file;
            bool hasV = false;
            int v = 100;
        };
        auto writeJson = [&](const juce::String& stem,
                             const juce::String& instrument,
                             const std::vector<CaseSample>& entries) {
            juce::XmlElement x("program");
            x.setAttribute("family", "Cuerdas");
            x.setAttribute("instrument", instrument);
            x.setAttribute("artic", "Longs");
            auto* ss = new juce::XmlElement("samples");
            for (const auto& s : entries)
            {
                auto* e = new juce::XmlElement("s");
                e->setAttribute("f", s.file.getFullPathName());
                e->setAttribute("n", 60);
                if (s.hasV)
                    e->setAttribute("v", s.v);
                e->setAttribute("rr", s.file.getFileNameWithoutExtension());
                e->setAttribute("k", "n");
                ss->addChildElement(e);
            }
            x.addChildElement(ss);
            x.writeTo(outDir.getChildFile(stem + ".json"));
        };
        const juce::String sL = "Cuerdas_ATestHoldLegacyL_Longs";
        const juce::String sM = "Cuerdas_ATestHoldLegacyM_Longs";
        const juce::String sU = "Cuerdas_ATestHoldLegacyU_Longs";
        const juce::String sR = "Cuerdas_ATestHoldLegacyR_Longs";
        writeJson(sL, "ATestHoldLegacyL",
                  { { fa, false, 100 }, { fb, false, 100 } });
        writeJson(sM, "ATestHoldLegacyM",
                  { { fa, true, 24 }, { fb, false, 100 } });
        writeJson(sU, "ATestHoldLegacyU",
                  { { fa, true, 100 },
                    { fb, true, 100 },
                    { fc, true, 100 } });
        writeJson(sR, "ATestHoldLegacyR",
                  { { fr1, true, 100 }, { fr2, true, 100 } });

        using Ranges = std::vector<std::pair<int, int>>;
        struct ProbeInfo
        {
            std::vector<int> tags;
            Ranges ranges;
        };
        auto probe = [&](const juce::String& stem) {
            ProbeInfo out;
            const auto names = ezorq::availablePrograms();
            const int idx = names.indexOf(stem);
            if (idx < 0)
                return out;
            ezorq::setProbeProgram(idx);
            ezorq::clearProgramCache();
            std::unique_ptr<juce::AudioProcessor> proc(ezorq::create());
            proc->setPlayConfigDetails(0, 2, sr, 512);
            proc->prepareToPlay(sr, 512);
            ezorq::waitProgramsLoaded();
            out.tags = ezorq::probeVelocityTags();
            out.ranges = ezorq::probeVelocityRanges();
            std::sort(out.tags.begin(), out.tags.end());
            std::sort(out.ranges.begin(), out.ranges.end());
            return out;
        };
        const ProbeInfo pL = probe(sL);
        const ProbeInfo pM = probe(sM);
        const ProbeInfo pU = probe(sU);
        const ProbeInfo pR = probe(sR);
        const bool okL = pL.tags == std::vector<int> { 100, 100 }
                         && pL.ranges == Ranges { { 0, 63 }, { 64, 127 } };
        // Explicitly pin that the untagged mixed entry keeps velTag=100.
        const bool okM = pM.tags == std::vector<int> { 24, 100 }
                         && pM.ranges == Ranges { { 0, 63 }, { 64, 127 } };
        const bool okU = pU.tags == std::vector<int> { 100, 100, 100 }
                         && pU.ranges
                                == Ranges { { 0, 127 },
                                            { 0, 127 },
                                            { 0, 127 } };
        const bool okR = pR.tags == std::vector<int> { 24, 48 }
                         && pR.ranges == Ranges { { 0, 63 }, { 64, 127 } };
        const bool ok = okL && okM && okU && okR;
        std::printf("ezorqsustain: JSON legacy  L=%s M=%s M_tags=[%d,%d] "
                    "U=%s R=%s -> %s\n",
                    okL ? "ok" : "FAIL", okM ? "ok" : "FAIL",
                    pM.tags.size() > 0 ? pM.tags[0] : -1,
                    pM.tags.size() > 1 ? pM.tags[1] : -1,
                    okU ? "ok" : "FAIL", okR ? "ok" : "FAIL",
                    ok ? "ok" : "FAIL");
        if (! ok)
            ++failures;
    }

    ezorq::setProbeProgram(-1);
    cleanup();
    ezorq::clearProgramCache();

    // 4) Optional audit of every installed program.
    if (all)
    {
        const auto progNames = ezorq::availablePrograms();
        std::printf("ezorqsustain: auditando %d programas instalados...\n",
                    progNames.size());
        int bad = 0;
        for (int i = 0; i < progNames.size(); ++i)
        {
            const bool sustains = ezorq::programSustains(progNames[i]);
            // Find a playable note for this program.
            ezorq::setProbeProgram(i);
            ezorq::clearProgramCache();
            int note = 60;
            {
                std::unique_ptr<juce::AudioProcessor> probe(ezorq::create());
                probe->setPlayConfigDetails(0, 2, sr, 512);
                probe->prepareToPlay(sr, 512);
                ezorq::waitProgramsLoaded();
                int lo = -1, hi = -1;
                if (ezorq::probeRange(&lo, &hi))
                    note = juce::jlimit(lo, hi, (lo + hi) / 2);
            }
            const auto buf = renderHeld(i, note, 0.9f, 5.0);
            std::vector<double> lateBins, tailBins;
            for (double t = 1.5; t + 0.25 <= 4.9; t += 0.25)
                lateBins.push_back(rms(buf, t, 0.25));
            // One-shot articulations may ring for ~2.4 s when a low bass
            // spiccato root is transposed down; "must die" is checked from
            // 2.5 s (still covers the whole 2.5–5 s plateau, so a looping
            // decay would be caught immediately).
            for (double t = 2.5; t + 0.25 <= 4.9; t += 0.25)
                tailBins.push_back(rms(buf, t, 0.25));
            std::sort(lateBins.begin(), lateBins.end());
            const double lateMed = lateBins.empty() ? 0.0 : lateBins[lateBins.size() / 2];
            const double lateMin = lateBins.empty() ? 0.0 : lateBins.front();
            const double lateMax = lateBins.empty() ? 0.0 : lateBins.back();
            const double tailMax =
                tailBins.empty() ? 0.0 : *std::max_element(tailBins.begin(),
                                                           tailBins.end());
            const double early = rms(buf, 0.02, 0.3);
            if (sustains)
            {
                const bool ok = lateMed > 0.01 && lateMin > 0.25 * lateMed
                                && lateMax < 4.0 * lateMed;
                if (! ok)
                    ++bad;
                std::printf("ezorqsustain: %-44s sostenido med=%.4f "
                            "min=%.4f max=%.4f %s\n",
                            progNames[i].toRawUTF8(), lateMed, lateMin,
                            lateMax, ok ? "ok" : "FAIL");
            }
            else
            {
                const bool ok = early > 0.003 && tailMax < 0.004;
                if (! ok)
                    ++bad;
                std::printf("ezorqsustain: %-44s se apaga  early=%.4f "
                            "lateMax=%.4f %s\n",
                            progNames[i].toRawUTF8(), early, tailMax,
                            ok ? "ok" : "FAIL");
            }
        }
        std::printf("ezorqsustain all: %d programas con fallos\n", bad);
        failures += bad;
        ezorq::setProbeProgram(-1);
        ezorq::clearProgramCache();
    }

    std::printf("ezorqsustain: %s\n",
                failures == 0 ? "sostenido realista OK"
                              : "FALLOS DE SOSTENIDO");
    return failures == 0 ? 0 : 1;
}


int cmdEzInstShots(int program = 0)
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezinst::create());
    if (auto* choice = dynamic_cast<juce::AudioParameterChoice*>(
            proc->getParameters()[0]))
        choice->setValueNotifyingHost(choice->convertTo0to1(
            (float) juce::jlimit(0, 127, program)));
    std::unique_ptr<juce::AudioProcessorEditor> editor(proc->createEditor());
    if (editor == nullptr)
    {
        std::printf("ezinstshot: FAIL — sin editor\n");
        return 1;
    }
    editor->setVisible(true);

    int failures = 0;
    const std::array<std::pair<int, int>, 2> sizes {
        std::pair { 1120, 720 }, std::pair { 1000, 640 }
    };
    for (const auto& [width, height] : sizes)
    {
        editor->setSize(width, height);
        juce::Image image(juce::Image::ARGB, editor->getWidth(),
                          editor->getHeight(), true);
        juce::Graphics g(image);
        editor->paintEntireComponent(g, true);
        const auto path = juce::String("/tmp/ezinst_")
                          + juce::String(width) + "x"
                          + juce::String(height) + ".png";
        const juce::File out(path);
        out.deleteFile();
        auto stream = out.createOutputStream();
        juce::PNGImageFormat png;
        const bool ok = stream != nullptr
                        && png.writeImageToStream(image, *stream);
        std::printf("ezinstshot: %s (%dx%d) %s\n", path.toRawUTF8(),
                    image.getWidth(), image.getHeight(),
                    ok ? "OK" : "FAIL");
        if (! ok)
            failures++;
    }
    editor.reset();
    proc.reset();
    return failures == 0 ? 0 : 1;
}

int cmdEzOrqShots()
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezorq::create());
    std::unique_ptr<juce::AudioProcessorEditor> editor(proc->createEditor());
    if (editor == nullptr)
    {
        std::printf("ezorqshot: FAIL — sin editor\n");
        return 1;
    }
    editor->setVisible(true);

    int failures = 0;
    const std::array<std::pair<int, int>, 2> sizes {
        std::pair { 1120, 720 }, std::pair { 1000, 640 }
    };
    for (const auto& [width, height] : sizes)
    {
        editor->setSize(width, height);
        juce::Image image(juce::Image::ARGB, editor->getWidth(),
                          editor->getHeight(), true);
        juce::Graphics g(image);
        editor->paintEntireComponent(g, true);
        const auto path = juce::String("/tmp/ezorq_")
                          + juce::String(width) + "x"
                          + juce::String(height) + ".png";
        const juce::File out(path);
        out.deleteFile();
        auto stream = out.createOutputStream();
        juce::PNGImageFormat png;
        const bool ok = stream != nullptr
                        && png.writeImageToStream(image, *stream);
        std::printf("ezorqshot: %s (%dx%d) %s\n", path.toRawUTF8(),
                    image.getWidth(), image.getHeight(),
                    ok ? "OK" : "FAIL");
        if (! ok)
            failures++;
    }
    editor.reset();
    proc.reset();
    return failures == 0 ? 0 : 1;
}


// Reproduces the app flow on a real project: load, drain plugin jobs,
// inspect track 4's instrument, arm + live MIDI + meter.
int cmdOrqLive(const char* path)
{
    cadence::Engine engine;
    if (engine.initialise().failed())
        std::fprintf(stderr, "warn: device: %s\n", engine.lastErrorUtf8());
    const auto r = engine.loadProject(juce::File(path));
    std::printf("load: %s\n", r.failed() ? "FAIL" : "ok");
    while (engine.hasPendingPluginJobs())
        engine.pumpOnePluginJob();

    const int n = engine.trackCount();
    std::printf("pistas: %d\n", n);
    for (int i = 0; i < n; ++i)
    {
        const auto id = engine.trackIdAt(i);
        std::printf("  pista %d: %s tipo=%d inst=%s live=%d\n", i + 1,
                    engine.trackName(id), engine.trackType(id),
                    engine.trackInstrumentName(id),
                    (int) engine.trackInstrumentLive(id));
    }

    // Track 4: arm + live MIDI + meter.
    const auto t4 = engine.trackIdAt(3);
    engine.setTrackArmed(t4, true);
    engine.debugPushLiveMidi(60, true);
    std::this_thread::sleep_for(std::chrono::milliseconds(600));
    const float p1 = engine.meterTrackPeak(3);
    std::this_thread::sleep_for(std::chrono::milliseconds(400));
    const float p2 = engine.meterTrackPeak(3);
    engine.debugPushLiveMidi(60, false);
    std::printf("orqlive: track4 live peaks %.4f / %.4f %s\n", p1, p2,
                p1 > 0.001f ? "SUENA" : "SILENCIO");

    // Playback of the clip through the transport.
    engine.setTrackSolo(t4, true);
    engine.seek(0.0);
    engine.play();
    std::this_thread::sleep_for(std::chrono::milliseconds(1500));
    const float pb = engine.meterTrackPeak(3);
    engine.stop();
    std::printf("orqlive: track4 playback peak %.4f %s\n", pb,
                pb > 0.001f ? "SUENA" : "SILENCIO");
    return 0;
}


// Chromatic pitch audit: renders every semitone in the instrument range,
// measures the ACTUAL output frequency via autocorrelation, and reports
// any note that's off by >= 1 semitone from what was pressed.
// AUDIT MEASUREMENT — hypothesis test, not pitch estimation. Renders of
// real instruments have weak fundamentals (flutes: f0 at 17%, 2f0
// dominant) and formant bumps; generic pitch detectors lock onto 2f0 or
// the formant and report phantom octaves. But the audit KNOWS the
// expected pitch: test the three hypotheses k = -1,0,+1 (the render
// contains the harmonic series of expected×2^k) against the measured
// peak list, and require k=0 to win. Returns measured milli-Hz of the
// k=0 series, or 0/negative codes when a wrong octave wins.
static double auditMeasureHz(const float* d, int nSmp, double sr,
                             double expectedHz)
{
    // ADAPTIVE window on the NOTE'S RING: spiccato/staccato renders decay
    // in ~0.15 s while sustains run long — a fixed 0.4 s window lands on
    // silence+attack noise for short takes. Find the highest-energy 25 ms
    // hop, then extend while the ring lives (cap 0.5 s, floor 0.12 s).
    const int hop = (int) (0.025 * sr);
    const int scanEnd = juce::jmin(nSmp, (int) (1.4 * sr));
    int peakHop = -1;
    double peakR = 0.0;
    for (int s = 0; s + hop <= scanEnd; s += hop)
    {
        double r = 0.0;
        for (int i = s; i < s + hop; ++i)
            r += (double) d[i] * d[i];
        if (r > peakR)
        {
            peakR = r;
            peakHop = s;
        }
    }
    if (peakHop < 0 || peakR <= 0.0)
        return 0.0; // true silence
    int start = peakHop;
    int len = hop;
    {
        const double keep = peakR * 0.15;
        for (int s = peakHop + hop; s + hop <= scanEnd; s += hop)
        {
            double r = 0.0;
            for (int i = s; i < s + hop; ++i)
                r += (double) d[i] * d[i];
            if (r < keep)
                break;
            len += hop;
            if (len >= (int) (0.5 * sr))
                break;
        }
        const int minLen = (int) (0.12 * sr);
        if (len < minLen)
            len = juce::jmin(minLen, nSmp - start);
    }
    if (len < 2048)
        return 0.0;

    // Goertzel power scan, 2 Hz steps, 150..2600 Hz.
    constexpr int kFlo = 150, kFhi = 2600, kStep = 2;
    const int nFreq = (kFhi - kFlo) / kStep + 1;
    std::vector<double> pw((size_t) nFreq, 0.0);
    for (int fi = 0; fi < nFreq; ++fi)
    {
        const double f = (double) (kFlo + fi * kStep);
        const double coeff = 2.0 * std::cos(2.0 * 3.14159265358979 * f / sr);
        double s1 = 0.0, s2 = 0.0;
        for (int i = 0; i < len; ++i)
        {
            const double s0 = (double) d[start + i] + coeff * s1 - s2;
            s2 = s1;
            s1 = s0;
        }
        pw[(size_t) fi] = s1 * s1 + s2 * s2 - coeff * s1 * s2;
    }

    // Top-5 peaks, deduped ±50 Hz (vibrato spreads one partial over bins).
    std::vector<std::pair<double, double>> peaks; // (Hz, power)
    {
        std::vector<size_t> order((size_t) nFreq);
        for (size_t i = 0; i < order.size(); ++i)
            order[i] = i;
        std::sort(order.begin(), order.end(), [&](size_t a, size_t b) {
            return pw[a] > pw[b];
        });
        for (const size_t idx : order)
        {
            const double f = (double) (kFlo + (int) idx * kStep);
            bool dup = false;
            for (const auto& pk : peaks)
                if (std::abs(pk.first - f) < 50.0)
                {
                    dup = true;
                    break;
                }
            if (! dup)
                peaks.push_back({ f, pw[idx] });
            if (peaks.size() >= 5)
                break;
        }
    }
    if (peaks.empty())
        return 0.0;

    // Diagnostics: remember the dominant peak for the failure message.
    const double domHz = peaks[0].first;

    // Score the two FALSIFIABLE octave hypotheses. The sub-octave (k=-1)
    // is unfalsifiable by coverage — every harmonic of f0 is one of f0/2
    // — so it is not tested: a pure upper-series tie means the render is
    // an octave UP; any odd-harmonic energy keeps k=0 winning.
    double explained[2];
    for (int k = 0; k < 2; ++k)
    {
        const double f0 = expectedHz * std::pow(2.0, (double) k);
        const double tol = juce::jmax(10.0, f0 * 0.035);
        double cov = 0.0;
        for (const auto& pk : peaks)
        {
            const double h = juce::jmax(1.0, std::round(pk.first / f0));
            if (std::abs(pk.first - h * f0) <= tol)
                cov += pk.second;
        }
        explained[k] = cov;
    }
    if (explained[1] > explained[0] * 1.05)
        return -2.0; // the render's series is the UPPER octave: real error

    // Refine: power-weighted mean of peak/h over the k=0 series.
    const double f0 = expectedHz;
    const double tol = juce::jmax(10.0, f0 * 0.035);
    double num = 0.0, den = 0.0;
    for (const auto& pk : peaks)
    {
        const double h = juce::jmax(1.0, std::round(pk.first / f0));
        if (std::abs(pk.first - h * f0) <= tol)
        {
            num += (pk.first / h) * pk.second;
            den += pk.second;
        }
    }
    if (den <= 0.0)
    {
        // Vibrato can spread every partial so far that none lands inside
        // the window. If the DOMINANT peak is the expected note (within
        // 0.7 st), the render is right; otherwise report what was heard.
        const double domNote = 69.0 + 12.0 * std::log2(domHz / 440.0);
        const double expNote =
            69.0 + 12.0 * std::log2(expectedHz / 440.0);
        if (std::abs(domNote - expNote) < 0.7)
            return domHz;
        return -(3000.0 + domNote) / 1000.0; // e.g. -3.079 → note 79
    }
    return num / den;
}

static int auditNoteOnTrack(cadence::Engine& engine, int track,
                            juce::AudioFormatManager& formats, int note)
{
    engine.addMidiClip(track, 0.0, 1.5);
    const auto clip = engine.clipIdAt(track, 0);
    engine.midiClipAddNote(clip, note, 0.8, 0.05, 0.8);
    engine.renderToFileEx(juce::File("/tmp/cadence_audit_note.wav"), 999, 16);
    engine.removeClip(clip);

    juce::AudioFormatReader* r = formats.createReaderFor(
        juce::File("/tmp/cadence_audit_note.wav"));
    if (r == nullptr)
        return -1;
    const int sr = (int) r->sampleRate;
    const int nSmp = (int) juce::jmin((juce::int64) (sr * 1),
                                      r->lengthInSamples);
    juce::AudioBuffer<float> buf(1, nSmp);
    r->read(&buf, 0, nSmp, 0, true, true);
    delete r;

    const double expectedHz = 440.0 * std::pow(2.0, (note - 69) / 12.0);
    // Same harmonic-coverage detector the sampler tunes with: the old
    // top-5-peak octave test called every 2f0-dominant instrument (oboe,
    // cello, pizzicato) "an octave high" and broke on decaying plucks.
    double hz = ezorq::detectPitchHzEx(
        buf.getReadPointer(0), nSmp, (double) sr, expectedHz, nullptr,
        nullptr);
    // Below ~61 Hz the autocorrelation term can prefer a sub-harmonic
    // (roughly 50-58 Hz) over the real bass note on short pizzicato /
    // staccato renders. The squared-power comb resolves those low notes
    // without disturbing the missing-fundamental register above this band.
    if (hz > 0.0 && hz < 61.0)
    {
        const double hzPow = ezorq::detectPitchHzEx(
            buf.getReadPointer(0), nSmp, (double) sr, expectedHz, nullptr,
            nullptr, true);
        if (hzPow > hz * 1.4)
            hz = hzPow;
    }
    if (hz <= 0.0)
        return 0;
    const double semis = 12.0 * std::log2(hz / expectedHz);
    if (std::abs(semis) <= 0.6)
        return (int) std::lround(hz * 1000.0);
    if (std::abs(semis - 12.0) <= 0.6)
        return -2000; // upper octave
    const double gotNote = 69.0 + 12.0 * std::log2(hz / 440.0);
    return (int) std::lround(-(3000.0 + gotNote)); // "other pitch" code
}

static int auditRunProgram(cadence::Engine& engine, int track,
                           juce::AudioFormatManager& formats,
                           const int* notes, int nNotes)
{
    int wrong = 0;
    for (int ni = 0; ni < nNotes; ++ni)
    {
        const int note = notes[ni];
        const int mHz = auditNoteOnTrack(engine, track, formats, note);
        const double expectedHz = 440.0 * std::pow(2.0, (note - 69) / 12.0);
        if (mHz <= 0)
        {
            if (mHz == 0)
                std::printf("audit nota %d: SILENCIO (rms sin picos) ✗\n",
                            note);
            else if (mHz <= -3000)
                std::printf("audit nota %d: suena OTRO PITCH (~nota %.1f) "
                            "✗\n",
                            note, (double) (-(mHz) - 3000));
            else if (mHz == -2000)
                std::printf("audit nota %d: suena la OCTAVA SUPERIOR "
                            "(%.0f Hz) ✗\n",
                            note, expectedHz * 2.0);
            else
                std::printf("audit nota %d: serie no encontrada ✗\n", note);
            wrong++;
            continue;
        }
        const double measuredHz = mHz / 1000.0;
        const double cents = 1200.0 * std::log2(measuredHz / expectedHz);
        const bool ok = std::abs(cents) < 60;
        if (! ok)
        {
            std::printf("audit nota %d: expected %.1f Hz, got %.1f Hz "
                        "(%+.0f cents) ✗\n",
                        note, expectedHz, measuredHz, cents);
            wrong++;
        }
    }
    return wrong;
}

int cmdChromaticAudit(int argc = 0, char** argv = nullptr)
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Audit", 0,
                                       cadence::Track::Type::Instrument);
    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZOrchestra")
        {
            idx = i;
            break;
        }
    if (idx < 0)
    {
        std::printf("audit: EZOrchestra not found\n");
        return 1;
    }
    engine.setTrackInstrumentPlugin(track, idx);
    ezorq::waitProgramsLoaded();

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    int wrong = 0, total = 0;
    const int loNote = argc > 2 ? std::atoi(argv[2]) : 55;
    const int hiNote = argc > 3 ? std::atoi(argv[3]) : 84;
    for (int note = loNote; note <= hiNote; ++note)
    {
        if (auditRunProgram(engine, track, formats, &note, 1) > 0)
            wrong++;
        total++;
    }
    std::printf("audit: %d/%d notas correctas\n", total - wrong, total);
    return wrong > 0 ? 1 : 0;
}

// Full per-instrument validation: every program in the orchestra library,
// 5 notes spanning its range each. This is the guarantee that pressing a
// note produces that note on EVERY instrument, not just the flute.
int cmdChromaticAll(int from = 0, int to = -1)
{
    const auto dir = juce::File::getSpecialLocation(
                         juce::File::userApplicationDataDirectory)
                         .getChildFile("EZMusicProduction/Orchestra");
    juce::Array<juce::File> progFiles
        = dir.findChildFiles(juce::File::findFiles, false, "*.json");
    if (progFiles.isEmpty())
    {
        std::printf("chromaticall: sin programas en %s\n",
                    dir.getFullPathName().toRawUTF8());
        return 1;
    }
    juce::StringArray names;
    for (const auto& f : progFiles)
        names.add(f.getFileNameWithoutExtension());
    names.sort(true);

    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Audit", 0,
                                       cadence::Track::Type::Instrument);
    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZOrchestra")
        {
            idx = i;
            break;
        }
    if (idx < 0)
    {
        std::printf("chromaticall: EZOrchestra not found\n");
        return 1;
    }

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();

    int totalWrong = 0, programsOk = 0;
    if (to < 0 || to >= names.size())
        to = names.size() - 1;
    for (int p = from; p <= to && p < names.size(); ++p)
    {
        ezorq::setProbeProgram(p);
        ezorq::clearProgramCache(); // bound memory: one program at a time
        engine.clearTrackInstrument(track);
        engine.setTrackInstrumentPlugin(track, idx);
        ezorq::waitProgramsLoaded();
        // Test notes WITHIN the instrument's real root range — pressing a
        // bass two octaves above its top key says nothing about tuning.
        int notes[5];
        int lo = 48, hi = 84;
        if (! ezorq::probeRange(&lo, &hi))
        {
            std::printf("chromaticall [%2d/%2d] %s: SIN RANGO\n",
                        p + 1, names.size(), names[p].toRawUTF8());
            totalWrong += 5;
            continue;
        }
        // Below note 34 (<55 Hz) the FFT detector can't measure the
        // fundamental — auditing there measures harmonics, not the engine.
        lo = juce::jmax(lo, 34);
        for (int k = 0; k < 5; ++k)
            notes[k] = lo + (int) std::lround(
                k * (double) (hi - lo) / 4.0);
        const int wrong = auditRunProgram(engine, track, formats, notes, 5);
        if (wrong == 0)
            programsOk++;
        else
            totalWrong += wrong;
        std::printf("chromaticall [%2d/%2d] %s [%d-%d]: %d/%d notas %s\n",
                    p + 1, names.size(), names[p].toRawUTF8(), lo, hi,
                    5 - wrong, 5, wrong > 0 ? "✗ ← REVISAR" : "✓");
        std::fflush(stdout);
    }
    std::printf("chromaticall: %d/%d programas correctos "
                "(%d notas mal en total)\n",
                programsOk, names.size(), totalWrong);
    return totalWrong > 0 ? 1 : 0;
}

// General MIDI pitch audit: every preset of the loaded SoundFont is asked
// for A2/A3/A4/A5 and the rendered pitch compared against the key. A wrong
// root key or a failed program select (the channel would keep the previous
// preset) shows up here; pitch itself is FluidSynth's job.
int cmdGmChromatic(int argc, char** argv)
{
    const int from = argc > 2 ? std::atoi(argv[2]) : 0;
    const int to = argc > 3 ? std::atoi(argv[3]) : 127;
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> inst(ezinst::create());
    inst->setPlayConfigDetails(0, 2, 48000.0, 512);
    inst->prepareToPlay(48000.0, 512);

    juce::AudioParameterChoice* progParam = nullptr;
    for (auto* p : inst->getParameters())
    {
        auto* ch = dynamic_cast<juce::AudioParameterChoice*>(p);
        if (ch != nullptr && ch->paramID == "prog")
        {
            progParam = ch;
            break;
        }
    }
    if (progParam == nullptr)
    {
        std::printf("gmchromatic: sin parametro prog\n");
        return 1;
    }

    const int notes[] = { 45, 57, 69, 81 };
    const int nNotes = (int) (sizeof(notes) / sizeof(notes[0]));
    const auto names = ezinst::programNames();
    int total = 0, bad = 0, programsOk = 0;
    for (int prog = from; prog <= to && prog < names.size(); ++prog)
    {
        progParam->setValueNotifyingHost(
            progParam->convertTo0to1((float) prog));
        int wrong = 0;
        for (int ni = 0; ni < nNotes; ++ni)
        {
            const int note = notes[ni];
            const int nSmp = (int) (48000 * 1.2);
            juce::AudioBuffer<float> buf(2, nSmp);
            buf.clear();
            juce::MidiBuffer midi;
            midi.addEvent(juce::MidiMessage::noteOn(1, note,
                                                    (juce::uint8) 100),
                          0);
            midi.addEvent(juce::MidiMessage::noteOff(1, note,
                                                     (juce::uint8) 0),
                          (int) (48000 * 0.85));
            inst->processBlock(buf, midi);
            const double expected =
                440.0 * std::pow(2.0, (note - 69) / 12.0);
            const double hz = auditMeasureHz(buf.getReadPointer(0), nSmp,
                                             48000.0, expected);
            ++total;
            const double semis =
                hz > 0.0 ? 12.0 * std::log2(hz / expected) : -999.0;
            if (hz <= 0.0 || std::abs(semis) > 0.6)
            {
                ++wrong;
                ++bad;
                std::printf("  gm %3d (%s) nota %d -> %s\n", prog,
                            names[prog].toRawUTF8(), note,
                            hz <= 0.0
                                ? "SILENCIO"
                                : (juce::String(semis, 2) + " st").toRawUTF8());
            }
        }
        if (wrong == 0)
            ++programsOk;
        std::printf("gmchromatic [%3d/%3d] %-26s %d/%d %s\n", prog + 1,
                    names.size(), names[prog].toRawUTF8(), nNotes - wrong,
                    nNotes, wrong > 0 ? "✗ ← REVISAR" : "✓");
        std::fflush(stdout);
    }
    std::printf("gmchromatic: %d/%d programas correctos (%d notas mal)\n",
                programsOk, names.size(), bad);
    return bad > 0 ? 1 : 0;
}

int cmdEzDrumsShots()
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezdrums::create());
    std::unique_ptr<juce::AudioProcessorEditor> editor(proc->createEditor());
    if (editor == nullptr)
    {
        std::printf("ezdrmshot: FAIL — sin editor\n");
        return 1;
    }
    editor->setVisible(true);

    int failures = 0;
    const std::array<std::pair<int, int>, 2> sizes {
        std::pair { 1120, 720 }, std::pair { 980, 640 }
    };
    for (const auto& [width, height] : sizes)
    {
        editor->setSize(width, height);
        for (int page = 0; page < 3; ++page)
        {
            ezdrums::setEditorPageForTest(editor.get(), page);
            juce::Image image(juce::Image::ARGB, editor->getWidth(),
                              editor->getHeight(), true);
            juce::Graphics g(image);
            editor->paintEntireComponent(g, true);

            const auto path = juce::String("/tmp/ezdrums_page")
                              + juce::String(page) + "_"
                              + juce::String(width) + "x"
                              + juce::String(height) + ".png";
            const juce::File out(path);
            out.deleteFile();
            auto stream = out.createOutputStream();
            juce::PNGImageFormat png;
            const bool ok = stream != nullptr
                            && png.writeImageToStream(image, *stream);
            std::printf("ezdrmshot: page %d -> %s (%dx%d) %s\n", page,
                        path.toRawUTF8(), image.getWidth(), image.getHeight(),
                        ok ? "OK" : "FAIL");
            if (! ok)
                failures++;
        }
    }
    editor.reset();
    proc.reset();
    return failures == 0 ? 0 : 1;
}

int cmdEzDrumsExport()
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezdrums::create());
    auto* kit = dynamic_cast<juce::AudioParameterChoice*>(
        proc->getParameters()[0]);
    if (kit == nullptr)
    {
        std::printf("ezdrmexport: FAIL — sin parámetro de kit\n");
        return 1;
    }

    struct Case
    {
        const char* name;
        int kitIndex;
    };
    const Case cases[] = { { "synth", 0 }, { "samples", 8 } };
    int failures = 0;
    for (const auto& test : cases)
    {
        if (test.kitIndex >= kit->choices.size())
        {
            std::printf("ezdrmexport: %s omitido (sin sample kits)\n",
                        test.name);
            continue;
        }
        kit->setValueNotifyingHost(
            kit->convertTo0to1((float) test.kitIndex));
        proc->prepareToPlay(44100.0, 512);

        const juce::File out(
            juce::String("/tmp/ezdrums_export_") + test.name + ".wav");
        out.deleteFile();
        juce::String error;
        if (! ezdrums::renderLoopForTest(proc.get(), out, 2, 120.0, error))
        {
            std::printf("ezdrmexport: %s FAIL — %s\n", test.name,
                        error.toRawUTF8());
            failures++;
            continue;
        }

        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        std::unique_ptr<juce::AudioFormatReader> reader(
            formats.createReaderFor(out));
        if (reader == nullptr)
        {
            std::printf("ezdrmexport: %s FAIL — WAV ilegible\n", test.name);
            failures++;
            continue;
        }
        const int frames = (int) juce::jmin<std::int64_t>(
            reader->lengthInSamples, 44100 * 15);
        juce::AudioBuffer<float> buffer(2, frames);
        reader->read(&buffer, 0, frames, 0, true, true);
        float peak = 0.f;
        double sum = 0.0;
        for (int c = 0; c < 2; ++c)
            for (int i = 0; i < frames; ++i)
            {
                const float s = buffer.getSample(c, i);
                peak = juce::jmax(peak, std::abs(s));
                sum += (double) s * s;
            }
        const double seconds = (double) reader->lengthInSamples
                               / reader->sampleRate;
        const double rms = std::sqrt(sum / (double) (frames * 2));
        const bool ok = seconds > 4.0 && peak > 0.02f && peak <= 1.001f;
        std::printf("ezdrmexport: %-7s %.2fs %.1f kHz peak=%.3f rms=%.4f %s\n",
                    test.name, seconds, reader->sampleRate / 1000.0, peak, rms,
                    ok ? "OK" : "FAIL");
        if (! ok)
            failures++;
    }
    proc.reset();
    return failures == 0 ? 0 : 1;
}

int cmdEzDrumsLanes()
{
    juce::ScopedJuceInitialiser_GUI init;
    std::unique_ptr<juce::AudioProcessor> proc(ezdrums::create());
    auto* kit = dynamic_cast<juce::AudioParameterChoice*>(
        proc->getParameters()[0]);
    if (kit == nullptr)
    {
        std::printf("ezdrmlanes: FAIL — sin parámetro de kit\n");
        return 1;
    }

    const int sampleFirst = 8;
    if (kit->choices.size() > sampleFirst)
        kit->setValueNotifyingHost(
            kit->convertTo0to1((float) sampleFirst));
    proc->prepareToPlay(44100.0, 512);

    const auto sources = ezdrums::laneSourcesForTest(proc.get());
    int sampled = 0;
    std::printf("ezdrmlanes: %d lanes\n", sources.size());
    for (const auto& source : sources)
    {
        std::printf("  %s\n", source.toRawUTF8());
        if (! source.endsWith("|SYNTH"))
            sampled++;
    }
    if (sources.size() != 16 || sampled < 8)
    {
        std::printf("ezdrmlanes: FAIL — mapa de lanes incompleto (%d sample)\n",
                    sampled);
        return 1;
    }

    // Find a real sample in the library, load it on the kick pad and verify
    // that the per-lane override replaces the kit source.
    juce::Array<juce::File> roots;
    roots.add(ezdrums::sampleLibraryFolderForTest(proc.get()));
    const auto home = juce::File::getSpecialLocation(
        juce::File::userHomeDirectory);
    roots.add(home.getChildFile("Library/EZMusicProduction/Drums"));
    roots.add(juce::File::getSpecialLocation(
                  juce::File::userMusicDirectory)
                  .getChildFile("EZMusicProduction/Drums"));
    juce::File sample;
    for (const auto& root : roots)
        if (root.isDirectory())
        {
            const auto files = root.findChildFiles(
                juce::File::findFiles, true,
                "*.wav;*.aif;*.aiff;*.flac;*.ogg;*.mp3");
            if (! files.isEmpty())
            {
                sample = files.getFirst();
                break;
            }
        }
    if (sample == juce::File{})
    {
        std::printf("ezdrmlanes: FAIL — no hay samples en la librería\n");
        return 1;
    }

    juce::String error;
    if (! ezdrums::loadLaneSampleForTest(proc.get(), 0, sample, error))
    {
        std::printf("ezdrmlanes: FAIL — %s\n", error.toRawUTF8());
        return 1;
    }
    const auto after = ezdrums::laneSourcesForTest(proc.get());
    const auto expected = sample.getFileNameWithoutExtension();
    if (after.size() != 16 || ! after[0].endsWith("|" + expected))
    {
        std::printf("ezdrmlanes: FAIL — override no aplicado (%s)\n",
                    after.isEmpty() ? "" : after[0].toRawUTF8());
        return 1;
    }
    std::printf("ezdrmlanes: kick -> %s OK\n", expected.toRawUTF8());

    // State round-trip: kit choice, pattern, grid and per-lane sample paths
    // must survive a project reload.
    juce::MemoryBlock state;
    proc->getStateInformation(state);
    std::unique_ptr<juce::AudioProcessor> restored(ezdrums::create());
    restored->setStateInformation(state.getData(), (int) state.getSize());
    restored->prepareToPlay(44100.0, 512);
    const auto restoredSources = ezdrums::laneSourcesForTest(restored.get());
    if (restoredSources.size() != 16
        || ! restoredSources[0].endsWith("|" + expected))
    {
        std::printf("ezdrmlanes: FAIL — estado no restaura el sample (%s)\n",
                    restoredSources.isEmpty() ? ""
                                              : restoredSources[0].toRawUTF8());
        return 1;
    }
    std::printf("ezdrmlanes: state round-trip OK\n");
    return 0;
}

int cmdPlugTest(const char* spec, bool asInstrument, bool demoVariant,
                bool recVariant, bool monVariant = false)
{
    cadence::Engine::setDebugLoopback(true);

    cadence::Engine engine;
    if (demoVariant)
        engine.loadDeviceSettings(
            juce::File::getSpecialLocation(
                juce::File::userApplicationDataDirectory)
                .getChildFile("Cadence/settings.json")); // app-identical device
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }

    engine.newProject(48000);
    if (const char* iq = std::getenv("CADENCE_IQ"))
        engine.setInputQuantize(std::atof(iq));
    const auto track = engine.addTrack(
        asInstrument ? "Inst" : "Fx", 0,
        asInstrument ? cadence::Track::Type::Instrument
                     : cadence::Track::Type::Audio);

    // The transport auto-stops at the end of an empty project — give it a
    // clip so playback actually runs through the plugin. The "rec" variant
    // instead records loopback MIDI through the instrument plugin.
    juce::File toneFile("/tmp/cadence_plugtest_tone.wav");
    if (recVariant)
    {
        engine.setTrackArmed(track, true);
        if (engine.startRecord().failed())
        {
            std::fprintf(stderr, "error: record failed\n");
            cadence::Engine::setDebugLoopback(false);
            return 1;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(1500));
        engine.stopRecord();
        engine.seek(0.0); // replay the take from the top
        std::printf("plugtest: recorded %d note(s)\n",
                    engine.trackClipCount(track) > 0
                        ? engine.clipNoteCount(engine.clipIdAt(track, 0))
                        : 0);
        if (engine.trackClipCount(track) > 0)
        {
            const auto cid = engine.clipIdAt(track, 0);
            for (int n = 0; n < engine.clipNoteCount(cid) && n < 6; ++n)
            {
                int pitch = 0;
                float vel = 0;
                double start = 0, len = 0;
                engine.clipNoteAt(cid, n, &pitch, &vel, &start, &len);
                std::printf("plugtest: note %d start %.4f\n", n, start);
            }
        }
    }
    else if (monVariant)
    {
        // Live monitoring with the transport STOPPED: hold one note via the
        // debug injection and require SUSTAINED output across reads — the
        // old gating rendered only blocks that carried new MIDI events, so
        // notes died after one block (~10 ms).
        engine.setTrackArmed(track, true);
        std::printf("mon: instrument live=%d\n",
                    (int) engine.trackInstrumentLive(track));
        engine.debugPushLiveMidi(64, true);
        std::this_thread::sleep_for(std::chrono::milliseconds(400));
        const float p1 = engine.meterTrackPeak(0);
        std::this_thread::sleep_for(std::chrono::milliseconds(400));
        const float p2 = engine.meterTrackPeak(0);
        engine.debugPushLiveMidi(64, false);
        std::printf("plugtest: monitoring peaks %.4f / %.4f (sustained: %s)\n",
                    p1, p2, (p1 > 0.001f && p2 > 0.001f) ? "yes" : "NO");
        return (p1 > 0.001f && p2 > 0.001f) ? 0 : 1;
    }
    else if (writeToneWav(toneFile, 3.0, 440.0) != 0
             || engine.addClip(track, toneFile, 0.0, 1.0) < 0)
    {
        std::fprintf(stderr, "error: could not build test clip\n");
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }

    // Demo-like variant: two more audio tracks like the app's demo project.
    if (demoVariant)
    {
        const auto t2 = engine.addTrack("Extra1", 3);
        engine.addClip(t2, toneFile, 2.0, 0.8);
        const auto t3 = engine.addTrack("Extra2", 5);
        engine.addClip(t3, toneFile, 4.0, 0.9);
    }

    engine.scanPluginsNow();
    int pluginIndex;
    if (spec[0] == ':')
    {
        // ":Name" — list order shifts between processes; names are stable.
        const auto wanted = juce::String::fromUTF8(spec + 1);
        pluginIndex = -1;
        int fallback = -1;
        for (int i = 0; i < engine.pluginCount(); ++i)
        {
            if (juce::String(engine.pluginNameAt(i)).containsIgnoreCase(wanted))
            {
                // Prefer the VST3 flavour when a name exists in both formats.
                if (std::strcmp(engine.pluginFormatAt(i), "VST3") == 0)
                {
                    pluginIndex = i;
                    break;
                }
                if (fallback < 0)
                    fallback = i;
            }
        }
        if (pluginIndex < 0)
            pluginIndex = fallback;
        if (pluginIndex < 0)
        {
            std::fprintf(stderr, "error: no plugin matching '%s'\n", spec + 1);
            cadence::Engine::setDebugLoopback(false);
            return 1;
        }
    }
    else
    {
        pluginIndex = std::atoi(spec);
        if (pluginIndex < 0 || pluginIndex >= engine.pluginCount())
        {
            std::fprintf(stderr, "error: plugin index %d out of range (%d found)\n",
                         pluginIndex, engine.pluginCount());
            cadence::Engine::setDebugLoopback(false);
            return 1;
        }
    }
    const std::string pname = engine.pluginNameAt(pluginIndex);
    const std::string pformat = engine.pluginFormatAt(pluginIndex);
    std::printf("plugtest: [%d] %s (%s%s) as %s\n", pluginIndex,
                pname.c_str(), pformat.c_str(),
                engine.pluginIsInstrumentAt(pluginIndex) ? ",inst" : "",
                asInstrument ? "instrument" : "fx");

    const juce::Result r = asInstrument
        ? engine.setTrackInstrumentPlugin(track, pluginIndex)
        : engine.addTrackFx(track, pluginIndex);
    if (r.failed())
    {
        std::fprintf(stderr, "error: could not add plugin: %s\n",
                     r.getErrorMessage().toRawUTF8());
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }

    engine.play();
    std::this_thread::sleep_for(std::chrono::milliseconds(800));
    engine.pause();
    cadence::Engine::setDebugLoopback(false);

    const double pos = engine.positionSeconds();
    const float peak = engine.meterTrackPeak(0); // read-and-reset, post-fx
    std::printf("plugtest: %s — %.2f s rendered, track0 peak %.4f\n",
                pos > 0.1 ? "ok" : "NO PROGRESS", pos, peak);
    if (recVariant)
    {
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        engine.renderToFileEx(juce::File("/tmp/cadence_plugtest_16.wav"),
                              999, 16);
        engine.renderToFileEx(juce::File("/tmp/cadence_plugtest_24.wav"),
                              999, 24);
        std::printf("plugtest: export rms16=%.4f rms24=%.4f\n",
                    rmsInRange(formats, juce::File("/tmp/cadence_plugtest_16.wav"),
                               0.05, 1.0),
                    rmsInRange(formats, juce::File("/tmp/cadence_plugtest_24.wav"),
                               0.05, 1.0));
    }
    if (demoVariant)
        std::printf("plugtest: track1 peak %.4f, track2 peak %.4f\n",
                    engine.meterTrackPeak(1), engine.meterTrackPeak(2));
    return (pos > 0.1 && peak > 0.001f) ? 0 : 1;
}

// EZDrums end-to-end: arm a track hosting the drum machine, record, and
// verify the plugin's OWN pattern landed as a normal (editable) MIDI clip
// — the "the machine records itself" contract.
int cmdEzDrumsTest()
{
    // NO debug loopback: the loopback synthesizes its own notes into every
    // armed MIDI capture — this test must measure ONLY what EZDrums
    // generated. The relaxed record gate lets an armed EZDrums track
    // record without any MIDI input.
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    engine.newProject(48000);
    const auto track = engine.addTrack("Drums", 0,
                                       cadence::Track::Type::Instrument);
    int idx = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
        if (juce::String(engine.pluginNameAt(i)) == "EZDrums")
        {
            idx = i;
            break;
        }
    if (idx < 0)
    {
        std::printf("ezdrmtest: EZDrums no encontrado\n");
        return 1;
    }
    engine.setTrackInstrumentPlugin(track, idx);
    engine.setTrackArmed(track, true);

    if (engine.startRecord().failed())
    {
        std::printf("ezdrmtest: startRecord FALLÓ (¿gate?): %s\n",
                    engine.lastErrorUtf8());
        return 1;
    }
    // 120 bpm: a bar = 2 s. Record 2.5 bars.
    std::this_thread::sleep_for(std::chrono::milliseconds(5000));
    engine.stopRecord();
    engine.seek(0.0);

    if (engine.trackClipCount(track) < 1)
    {
        std::printf("ezdrmtest: FAIL — ningún clip tras grabar\n");
        return 1;
    }
    const auto clip = engine.clipIdAt(track, 0);
    const int notes = engine.clipNoteCount(clip);
    std::printf("ezdrmtest: clip nuevo con %d notas\n", notes);
    if (notes < 20)
    {
        std::printf("ezdrmtest: FAIL — pocas notas (Rock 1 × 2.5 compases "
                    "≈ 37)\n");
        return 1;
    }

    // Notes must be GM drums and land ON the sixteenth grid (swing 0):
    // 120 bpm → sixteenth = 0.125 s. Tolerance 25 ms (block rounding).
    const std::array<int, 9> gm = { 36, 38, 39, 42, 46, 41, 48, 51, 49 };
    int badPitch = 0, offGrid = 0;
    for (int i = 0; i < notes; ++i)
    {
        int pitch = 0;
        float vel = 0.f;
        double startS = 0.0, lenS = 0.0;
        engine.clipNoteAt(clip, i, &pitch, &vel, &startS, &lenS);
        bool known = false;
        for (const int p : gm)
            if (p == pitch)
                known = true;
        if (! known)
            badPitch++;
        const double mod = std::fmod(startS, 0.125);
        const double dist = std::min(mod, 0.125 - mod);
        if (dist > 0.025)
            offGrid++;
    }
    if (badPitch > 0 || offGrid > 2)
    {
        std::printf("ezdrmtest: FAIL — %d notas fuera del mapa GM, %d fuera "
                    "de la rejilla\n",
                    badPitch, offGrid);
        for (int i = 0; i < juce::jmin(notes, 24); ++i)
        {
            int pitch = 0;
            float vel = 0.f;
            double startS = 0.0, lenS = 0.0;
            engine.clipNoteAt(clip, i, &pitch, &vel, &startS, &lenS);
            std::printf("  nota[%02d] pitch=%d vel=%.2f t=%.3f len=%.3f\n",
                        i, pitch, vel, startS, lenS);
        }
        return 1;
    }

    // Audible: offline render of the clip has real energy.
    engine.renderToFileEx(juce::File("/tmp/ezdrums_render.wav"), 20, 16);
    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    juce::AudioFormatReader* r = formats.createReaderFor(
        juce::File("/tmp/ezdrums_render.wav"));
    if (r == nullptr)
    {
        std::printf("ezdrmtest: FAIL — render ilegible\n");
        return 1;
    }
    const int n = (int) juce::jmin<std::int64_t>(r->lengthInSamples,
                                                 (std::int64_t) r->sampleRate * 3);
    juce::AudioBuffer<float> buf(2, n);
    r->read(&buf, 0, n, 0, true, true);
    delete r;
    float peak = 0.f;
    for (int c = 0; c < 2; ++c)
        for (int i = 0; i < n; ++i)
            peak = juce::jmax(peak, std::abs(buf.getSample(c, i)));
    std::printf("ezdrmtest: pico render %.3f\n", peak);
    if (peak < 0.05f)
    {
        std::printf("ezdrmtest: FAIL — el render está mudo\n");
        return 1;
    }
    std::printf("EZDRUMS OK\n");
    return 0;
}


// EZArpeggio end-to-end: a sustained chord clip arpeggiated at 1/16 by the
// MIDI insert — the offline render must contain ~32 onsets (vs the single
// chord attack without the insert).
int cmdEzArpTest()
{
    cadence::Engine engine;
    engine.newProject(44100);
    const auto track = engine.addTrack("Arp", 0,
                                       cadence::Track::Type::Instrument);
    int synth = -1, arp = -1;
    for (int i = 0; i < engine.pluginCount(); ++i)
    {
        const juce::String n = engine.pluginNameAt(i);
        if (n == juce::String("EZSynth"))
            synth = i;
        if (n == juce::String("EZArpeggio"))
            arp = i;
    }
    if (synth < 0 || arp < 0)
    {
        std::printf("ezarptest: plugins no encontrados\n");
        return 1;
    }
    engine.setTrackInstrumentPlugin(track, synth);
    engine.addMidiClip(track, 0.0, 4.0);
    const auto clip = engine.clipIdAt(track, 0);
    for (const int p : { 60, 64, 67 }) // C major, held the whole clip
        engine.midiClipAddNote(clip, p, 0.9, 0.0, 4.0);

    auto countOnsets = [&](const char* path) {
        engine.renderToFileEx(juce::File(path), 10, 16);
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        juce::AudioFormatReader* r = formats.createReaderFor(juce::File(path));
        if (r == nullptr)
            return -1;
        const int n = (int) r->lengthInSamples;
        juce::AudioBuffer<float> buf(1, n);
        r->read(&buf, 0, n, 0, true, false);
        delete r;
        // RMS over 25 ms hops; onset = hop rising above 4x the noise floor.
        const int hop = (int) (0.025 * 44100);
        std::vector<float> rms;
        for (int s = 0; s + hop <= n; s += hop)
        {
            double e = 0.0;
            for (int i = s; i < s + hop; ++i)
                e += (double) buf.getSample(0, i) * buf.getSample(0, i);
            rms.push_back((float) std::sqrt(e / hop));
        }
        float floor_ = 1e9f;
        for (const float v : rms)
            floor_ = juce::jmin(floor_, v);
        int onsets = 0;
        bool inOnset = false;
        for (const float v : rms)
        {
            const bool hot = v > juce::jmax(0.004f, floor_ * 4.f);
            if (hot && ! inOnset)
                ++onsets;
            inOnset = hot;
        }
        return onsets;
    };

    const int plain = countOnsets("/tmp/ezarp_plain.wav");

    if (engine.setTrackMidiFx(track, arp).failed())
    {
        std::printf("ezarptest: FAIL — setTrackMidiFx\n");
        return 1;
    }
    const int arpOnsets = countOnsets("/tmp/ezarp_on.wav");

    // THE REAL PROOF OF ARPEGGIATION: score each chord tone by its FULL
    // harmonic family (f, 2f, 3f) in consecutive 1/16-aligned windows —
    // the dominant note must CYCLE (C-E-G-C-E-G...) with the arp; a plain
    // sustained chord keeps one dominant.
    auto pitchTransitions = [&](const char* path) {
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        juce::AudioFormatReader* r = formats.createReaderFor(juce::File(path));
        if (r == nullptr)
            return -1;
        const int n = (int) r->lengthInSamples;
        juce::AudioBuffer<float> buf(1, n);
        r->read(&buf, 0, n, 0, true, false);
        delete r;
        constexpr double base[3] = { 261.63, 329.63, 392.0 }; // C4 E4 G4
        const int win = (int) (0.125 * 44100);
        int last = -1, transitions = 0;
        for (int s = (int) (0.125 * 44100); s + win < n; s += win)
        {
            int best = 0;
            double bestP = -1.0, total = 0.0;
            double scores[3] = { 0, 0, 0 };
            for (int k = 0; k < 3; ++k)
            {
                double fam = 0.0;
                for (int h = 1; h <= 3; ++h)
                {
                    const double f = base[k] * h;
                    const double coeff = 2.0 * std::cos(
                        2.0 * 3.14159265358979 * f / 44100.0);
                    double s1 = 0.0, s2 = 0.0;
                    for (int i = s; i < s + win; ++i)
                    {
                        const double x = (double) buf.getSample(0, i);
                        const double s0 = x + coeff * s1 - s2;
                        s2 = s1;
                        s1 = s0;
                    }
                    fam += s1 * s1 + s2 * s2 - coeff * s1 * s2;
                }
                scores[k] = fam;
                total += fam;
                if (fam > bestP)
                {
                    bestP = fam;
                    best = k;
                }
            }
            (void) total;
            // Confidence: the winner must own most of the family energy.
            if (bestP < total * 0.5)
                continue;
            if (last >= 0 && best != last)
                ++transitions;
            last = best;
        }
        return transitions;
    };
    const int transitions = pitchTransitions("/tmp/ezarp_on.wav");
    const int transitionsPlain = pitchTransitions("/tmp/ezarp_plain.wav");

    std::printf("ezarptest: onsets sin arp=%d con arp=%d · transiciones de "
                "pitch: sin arp=%d con arp=%d (se esperan muchas)\n",
                plain, arpOnsets, transitionsPlain, transitions);
    {
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        for (const char* path : { "/tmp/ezarp_plain.wav", "/tmp/ezarp_on.wav" })
            if (auto* r = formats.createReaderFor(juce::File(path)))
            {
                const int n = (int) r->lengthInSamples;
                juce::AudioBuffer<float> b(1, n);
                r->read(&b, 0, n, 0, true, false);
                delete r;
                float peak = 0.f;
                for (int i = 0; i < n; ++i)
                    peak = juce::jmax(peak, std::abs(b.getSample(0, i)));
                std::printf("  %s pico=%.4f\n", path, peak);
            }
    }
    const bool ok = transitions >= 20 && transitions > transitionsPlain * 2;
    std::printf("%s\n", ok ? "EZARP OK" : "EZARP FAIL");
    return ok ? 0 : 1;
}


// MIDI project import end-to-end: build a Type-1 SMF (tempo 90, 3/4, two
// note tracks, one on channel 10), import it, verify tracks/tempo/notes;
// then import a stems folder and verify the audio tracks appear.
int cmdMidImportTest()
{
    cadence::Engine engine;
    engine.newProject(44100);

    // 1) Write a test SMF.
    {
        juce::MidiFile mf;
        mf.setTicksPerQuarterNote(480);

        juce::MidiMessageSequence meta;
        meta.addEvent(juce::MidiMessage::tempoMetaEvent(60.0 / 90.0 * 1e6)); // 90 bpm
        meta.addEvent(juce::MidiMessage::timeSignatureMetaEvent(3, 4));
        meta.addEvent(juce::MidiMessage::textMetaEvent(3, "Conductor"));
        meta.updateMatchedPairs();
        mf.addTrack(meta);

        juce::MidiMessageSequence melody; // "Melodia": C-D-E, one per bar
        const int ppq = 480;
        for (int bar = 0; bar < 3; ++bar)
        {
            const int pitch = 60 + bar * 2;
            melody.addEvent(juce::MidiMessage::noteOn(1, pitch, 0.9f),
                            bar * 3 * ppq);
            melody.addEvent(juce::MidiMessage::noteOff(1, pitch),
                            bar * 3 * ppq + (int) (2.5 * ppq));
        }
        melody.addEvent(juce::MidiMessage::textMetaEvent(3, "Melodia"));
        melody.updateMatchedPairs();
        mf.addTrack(melody);

        juce::MidiMessageSequence drums; // ch 10: kick per bar
        for (int bar = 0; bar < 3; ++bar)
        {
            drums.addEvent(juce::MidiMessage::noteOn(10, 36, 1.0f),
                           bar * 3 * ppq);
            drums.addEvent(juce::MidiMessage::noteOff(10, 36),
                           bar * 3 * ppq + ppq / 2);
        }
        drums.updateMatchedPairs();
        mf.addTrack(drums);

        juce::File out("/tmp/midimport_test.mid");
        out.deleteFile();
        juce::FileOutputStream os(out);
        mf.writeTo(os, 1);
        os.flush();
    }

    if (engine.importMidiProject(juce::File("/tmp/midimport_test.mid")).failed())
    {
        std::printf("midimporttest: FAIL — importMidiProject: %s\n",
                    engine.lastErrorUtf8());
        return 1;
    }
    const int tracks = engine.trackCount();
    double bpm = engine.tempoBpm();
    const int num = engine.timeSigNumerator(), den = engine.timeSigDenominator();
    std::printf("midimporttest: %d pistas, %.0f bpm, %d/%d\n", tracks, bpm,
                num, den);
    if (tracks != 2 || std::abs(bpm - 90.0) > 1.0 || num != 3 || den != 4)
    {
        std::printf("midimporttest: FAIL — proyecto mal importado\n");
        return 1;
    }
    int totalNotes = 0, drumTracks = 0;
    for (int t = 0; t < tracks; ++t)
    {
        const auto id = engine.trackIdAt(t);
        const int clips = engine.trackClipCount(id);
        if (clips < 1)
        {
            std::printf("midimporttest: FAIL — pista sin clip\n");
            return 1;
        }
        totalNotes += engine.clipNoteCount(engine.clipIdAt(id, 0));
        if (juce::String(engine.trackName(id))
                .containsIgnoreCase("bater"))
            ++drumTracks;
    }
    std::printf("midimporttest: %d notas, %d pista(s) de batería\n",
                totalNotes, drumTracks);
    if (totalNotes != 6 || drumTracks != 1)
    {
        std::printf("midimporttest: FAIL — notas/batería\n");
        return 1;
    }

    // 2) Stems folder.
    {
        juce::File dir("/tmp/midimport_stems");
        dir.deleteRecursively();
        dir.createDirectory();
        juce::WavAudioFormat wav;
        for (const char* name : { "Bajo", "Pad" })
        {
            juce::File f(dir.getChildFile(juce::String(name) + ".wav"));
            f.deleteFile();
            // createWriterFor TAKES OWNERSHIP of the stream (deletes it
            // with the writer) — the stream must be heap-allocated.
            std::unique_ptr<juce::AudioFormatWriter> w(
                wav.createWriterFor(new juce::FileOutputStream(f), 44100.0,
                                    1, 16, {}, 0));
            juce::AudioBuffer<float> b(1, 44100);
            for (int i = 0; i < b.getNumSamples(); ++i)
                b.setSample(0, i, 0.2f * std::sin(2.0 * 3.14159265358979
                                                  * 220.0 * i / 44100.0));
            w->writeFromAudioSampleBuffer(b, 0, b.getNumSamples());
            w.reset();
        }
        if (engine.importStemsFolder(dir).failed())
        {
            std::printf("midimporttest: FAIL — importStemsFolder\n");
            return 1;
        }
        const int after = engine.trackCount();
        std::printf("midimporttest: %d pistas tras los stems\n", after);
        if (after != tracks + 2)
        {
            std::printf("midimporttest: FAIL — stems\n");
            return 1;
        }
    }
    std::printf("MIDIMPORT OK\n");
    return 0;
}

int cmdRecTest()
{
    cadence::Engine::setDebugLoopback(true);

    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "error: device: %s\n", engine.lastErrorUtf8());
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }

    engine.newProject(48000);
    const auto track = engine.addTrack("Rec", 0);
    engine.setTrackArmed(track, true);

    if (const auto rec = engine.startRecord(); rec.failed())
    {
        std::fprintf(stderr, "error: %s\n", rec.getErrorMessage().toRawUTF8());
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(1500));
    engine.stopRecord();
    cadence::Engine::setDebugLoopback(false);

    int failures = 0;
    auto check = [&](const char* what, bool ok) {
        std::printf("  %-36s %s\n", what, ok ? "ok" : "FAIL");
        if (! ok) ++failures;
    };

    check("take finalized as one clip", engine.trackClipCount(track) == 1);
    const auto clipId = engine.clipIdAt(track, 0);
    check("take length ~1.5 s",
          clipId > 0 && std::abs(engine.clipLength(clipId) - 1.5) < 0.25);
    check("undo removes the take", engine.undo() && engine.trackClipCount(track) == 0);
    check("redo restores the take", engine.redo() && engine.trackClipCount(track) == 1);

    juce::AudioFormatManager formats;
    formats.registerBasicFormats();
    const juce::File out("/tmp/cadence_rectest.wav");
    engine.renderToFile(out, 999);
    check("take renders with content",
          rmsInRange(formats, out, 0.3, 1.0) > 0.05);

    // ---- MIDI pass: loopback notes into an armed instrument track ----
    engine.setDebugLoopback(true);
    engine.setTrackArmed(1, false); // disarm the audio take from pass 1
    engine.seek(0.0);
    const auto midiTrack = engine.addTrack("Synth", 8, cadence::Track::Type::Instrument);
    engine.setTrackArmed(midiTrack, true);
    if (const auto rec = engine.startRecord(); rec.failed())
    {
        std::fprintf(stderr, "error: %s\n", rec.getErrorMessage().toRawUTF8());
        cadence::Engine::setDebugLoopback(false);
        return 1;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(1500));
    engine.stopRecord();
    cadence::Engine::setDebugLoopback(false);

    check("midi take finalized as one clip", engine.trackClipCount(midiTrack) == 1);
    const auto midiClip = engine.clipIdAt(midiTrack, 0);
    check("midi clip is midi kind", engine.clipIsMidi(midiClip));
    const int noteCount = engine.clipNoteCount(midiClip);
    check("midi clip captured notes (>=4)", noteCount >= 4);
    if (noteCount > 0)
    {
        int pitch = 0; float vel = 0; double start = 0, len = 0;
        engine.clipNoteAt(midiClip, 0, &pitch, &vel, &start, &len);
        check("first note within range", pitch >= 0 && pitch <= 127 && vel > 0);
    }
    check("midi undo removes notes", engine.undo()
        && engine.trackClipCount(midiTrack) == 0);
    check("midi redo restores", engine.redo() && engine.trackClipCount(midiTrack) == 1);

    // Synth renders the MIDI clip: mute the recorded audio take and the demo
    // tones cannot hide the synth output.
    std::printf("  [dbg] synthTrack type=%d armed=%d mute=%d clips=%d\n",
                engine.trackType(midiTrack), engine.trackArmed(midiTrack),
                engine.trackMute(midiTrack), engine.trackClipCount(midiTrack));
    {
        int pitch = 0; float vel = 0; double st = 0, ln = 0;
        for (int n = 0; n < engine.clipNoteCount(midiClip); ++n)
        {
            engine.clipNoteAt(midiClip, n, &pitch, &vel, &st, &ln);
            std::printf("  [dbg] note pitch=%d vel=%.2f start=%.3f len=%.3f\n",
                        pitch, vel, st, ln);
        }
    }
    check("mute audio take", engine.setTrackMute(1, true).wasOk());
    engine.renderToFile(out, 999);
    for (int seg = 0; seg < 6; ++seg)
        std::printf("  [dbg] seg %d-%d s rms=%.5f\n", seg * 25, seg * 25 + 25,
                    rmsInRange(formats, out, seg * 0.25, seg * 0.25 + 0.25));
    check("synth renders midi notes",
          rmsInRange(formats, out, 0.3, 1.0) > 0.01);
    engine.setTrackMute(1, false);

    std::printf(failures == 0 ? "rectest: all ok\n" : "rectest: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}

} // namespace

int cmdVaeTest(const juce::File& modelRoot)
{
    auto loadOne = [&] (const juce::File& dir, bool drums) -> int {
        cadence::magenta::MusicVAE model;
        juce::String error;
        const auto t0 = std::chrono::steady_clock::now();
        if (! model.load(dir, error))
        {
            std::fprintf(stderr, "load failed for %s: %s\n",
                         dir.getFullPathName().toRawUTF8(), error.toRawUTF8());
            return 1;
        }
        const double loadSeconds = std::chrono::duration<double>(
            std::chrono::steady_clock::now() - t0).count();
        std::printf("== %s (%s, %d steps, %.1f s)\n",
                    dir.getFileName().toRawUTF8(),
                    drums ? "drums" : "melody", model.numSteps(), loadSeconds);

        auto printSeq = [&] (const char* tag, const cadence::magenta::Sequence& seq) {
            std::printf("%s: %zu notes\n", tag, seq.notes.size());
            for (const auto& n : seq.notes)
                std::printf("  %.0f %.0f %.0f %.2f%s\n", (double) n.pitch,
                            n.startStep, n.lengthSteps, (double) n.velocity,
                            n.isDrum ? " drum" : "");
        };

        auto sampled = model.sample(0.9, 7);
        printSeq("sample(t=0.9,seed=7)", sampled);

        // Deterministic decode with z = 0: this is the reference check
        // against the TensorFlow.js implementation.
        std::vector<float> z((std::size_t) 256, 0.0f);
        auto zero = model.decode(z, 0.0, 0);
        printSeq("decode(z=0,t=0)", zero);

        std::vector<float> zconst((std::size_t) 256, 0.7f);
        auto constant = model.decode(zconst, 0.0, 0);
        printSeq("decode(z=0.7,t=0)", constant);

        // Encode a fixed melody/drum pattern, then reconstruct exactly.
        cadence::magenta::Sequence fixed;
        fixed.numSteps = model.numSteps();
        fixed.stepsPerQuarter = 4;
        if (drums)
        {
            const int pitches[] = { 36, 42, 38, 42, 36, 46, 38, 42 };
            for (int i = 0; i < 16; ++i)
            {
                cadence::magenta::Note n;
                n.pitch = pitches[i % 8];
                n.startStep = i * 4.0;
                n.lengthSteps = 1.0;
                n.velocity = 0.8f;
                n.isDrum = true;
                fixed.notes.push_back(n);
            }
        }
        else
        {
            const int pitches[] = { 60, 62, 63, 67, 65, 63, 62, 60 };
            for (int i = 0; i < 16; ++i)
            {
                cadence::magenta::Note n;
                n.pitch = pitches[i % 8];
                n.startStep = i * 4.0;
                n.lengthSteps = 3.0;
                n.velocity = 0.8f;
                fixed.notes.push_back(n);
            }
        }
        auto encoded = model.encode(fixed);
        std::printf("encode dims: %zu\n", encoded.size());
        std::printf("encode head:");
        for (std::size_t i = 0; i < juce::jmin<std::size_t>(8, encoded.size()); ++i)
            std::printf(" %.7f", (double) encoded[i]);
        std::printf("\n");
        printSeq("reconstruct", model.decode(encoded, 0.0, 0));
        std::printf("\n");
        return 0;
    };

    const auto mel = modelRoot.getChildFile("mel_4bar_med_lokl");
    const auto drums = modelRoot.getChildFile("drums_4bar_med_lokl");
    if (mel.isDirectory())
        loadOne(mel, false);
    if (drums.isDirectory())
        loadOne(drums, true);
    return (mel.isDirectory() || drums.isDirectory()) ? 0 : 1;
}

int cmdAiTest(const juce::File& modelDir)
{
    // Build a small C-minor arrangement: a pad track with a i-VI-III-VII
    // progression, so key/chord detection and generation have real context.
    cadence::Project project;
    project.sampleRate = 48000.0;
    project.tempoBpm = 96.0;
    project.nextTrackId = 2;
    project.nextClipId = 2;

    cadence::Track track;
    track.id = 1;
    track.type = cadence::Track::Type::Instrument;
    track.name = "Lead";
    track.instrument.name = "EZSynth";

    cadence::Clip clip;
    clip.id = 1;
    clip.startSeconds = 0.0;
    clip.lengthSeconds = 8.0;
    auto midi = std::make_shared<cadence::MidiClipData>();
    // i-VI-III-VII in C minor = Cm, Ab, Eb, Bb. The VI, III and VII are
    // major triads in the natural minor scale, so each chord needs its own
    // quality. Bars follow the project tempo (2.5 s at 96 BPM), not a guessed
    // duration.
    const int chordRoots[] = { 48, 56, 51, 58 }; // C, Ab, Eb, Bb
    const int chordThirds[] = { 3, 4, 4, 4 };    // minor, major, major, major
    const double barSeconds = (60.0 / project.tempoBpm) * 4.0;
    clip.lengthSeconds = 4.0 * barSeconds;
    for (int bar = 0; bar < 4; ++bar)
    {
        const int root = chordRoots[bar];
        for (int interval : { 0, chordThirds[bar], 7 })
        {
            cadence::MidiNote note;
            note.pitch = root + interval;
            note.startSeconds = bar * barSeconds;
            note.lengthSeconds = barSeconds;
            note.velocity = 0.7f;
            midi->notes.push_back(note);
        }
    }
    clip.midi = midi;
    track.clips.push_back(clip);
    project.tracks.push_back(track);

    cadence::ai::Service service;
    service.setModelDir(modelDir);
    std::printf("model dir: %s\n", modelDir.getFullPathName().toRawUTF8());
    std::printf("melody model: %s, drums model: %s\n",
                service.modelAvailable(cadence::ai::Mode::Melody) ? "yes" : "no",
                service.modelAvailable(cadence::ai::Mode::Drums) ? "yes" : "no");

    int failures = 0;
    auto check = [&failures] (bool ok, const char* what) {
        if (! ok)
        {
            std::fprintf(stderr, "ai-test: FAIL: %s\n", what);
            ++failures;
        }
    };

    cadence::ai::Result melodyResult;
    for (const auto mode : { cadence::ai::Mode::Melody,
                             cadence::ai::Mode::Bass,
                             cadence::ai::Mode::Harmony,
                             cadence::ai::Mode::Drums })
    {
        cadence::ai::Request request;
        request.trackId = 1;
        request.anchorSeconds = 0.0;
        request.bars = 4;
        request.mode = mode;
        request.variations = 3;
        request.seed = 12345;
        request.prompt = mode == cadence::ai::Mode::Melody
                             ? juce::String::fromUTF8("más oscuro, con arpegios")
                             : juce::String();
        const auto result = service.generate(project, request);
        if (mode == cadence::ai::Mode::Melody)
            melodyResult = result;
        check(result.ok, "generation returned an error");
        check(! result.notes.empty(), "generation produced no notes");
        check(result.seed != 0, "generation did not report a seed");
        std::printf("\n[%d] ok=%d provider=%s key=%s chords=%s start=%.2f notes=%zu seed=%d\n",
                    (int) mode, result.ok ? 1 : 0, result.provider.toRawUTF8(),
                    result.key.toRawUTF8(), result.chords.toRawUTF8(),
                    result.startSeconds, result.notes.size(), result.seed);
        if (result.error.isNotEmpty())
            std::printf("  error: %s\n", result.error.toRawUTF8());
        if (result.promptNote.isNotEmpty())
            std::printf("  prompt: %s\n", result.promptNote.toRawUTF8());
        if (result.contextNote.isNotEmpty())
            std::printf("  heard: %s\n", result.contextNote.toRawUTF8());
        int shown = 0;
        for (const auto& n : result.notes)
        {
            if (shown++ >= 12) break;
            std::printf("  %6.3f %5.3f pitch=%3d vel=%.2f%s\n",
                        n.startSeconds, n.lengthSeconds, n.pitch,
                        (double) n.velocity, n.isDrum ? " drum" : "");
        }
    }

    // The synthetic fixture is a C-minor i-VI-III-VII progression, so the
    // analysis must not drift to a relative key or enharmonic sharps.
    check(melodyResult.key == "C minor", "wrong detected key");
    check(melodyResult.chords == "Cm | Ab | Eb | Bb",
          "wrong detected chord progression");
    check(melodyResult.promptNote.containsIgnoreCase("minor")
              && melodyResult.promptNote.containsIgnoreCase("arpeggio"),
          "prompt interpretation lost the minor/arpeggio intent");

    // A prompt can retarget the mode: the request says melody but the text
    // asks for drums, so the result must switch to the drum path.
    cadence::ai::Request drumPrompt;
    drumPrompt.trackId = 1;
    drumPrompt.mode = cadence::ai::Mode::Melody;
    drumPrompt.bars = 4;
    drumPrompt.variations = 1;
    drumPrompt.seed = 999;
    drumPrompt.prompt = juce::String::fromUTF8("haz una batería con groove");
    const auto drumPromptResult = service.generate(project, drumPrompt);
    check(drumPromptResult.ok, "prompt mode override failed to generate");
    check(drumPromptResult.promptNote.containsIgnoreCase("mode drums"),
          "prompt mode override was not reported");
    bool promptAllDrums = ! drumPromptResult.notes.empty();
    for (const auto& n : drumPromptResult.notes)
        promptAllDrums = promptAllDrums && n.isDrum;
    check(promptAllDrums, "prompt mode override did not produce drum notes");

    // Long-form generation: 30 s at 96 BPM is 12 bars, i.e. three 4-bar model
    // windows that must continue from the previous phrase and cover the full
    // requested duration.
    cadence::ai::Request longRequest;
    longRequest.trackId = 1;
    longRequest.mode = cadence::ai::Mode::Melody;
    longRequest.bars = 4;             // legacy field; lengthSeconds wins
    longRequest.lengthSeconds = 30.0;
    longRequest.variations = 2;
    longRequest.seed = 777;
    longRequest.prompt = juce::String::fromUTF8("desarrolla una melodía larga");
    const auto longResult = service.generate(project, longRequest);
    check(longResult.ok, "long-form generation failed");
    check(longResult.clipLengthSeconds >= 29.9,
          "long-form clip is shorter than 30 s");
    check(longResult.notes.size() >= 16,
          "long-form generation produced too few notes");
    double lastStart = 0.0;
    int chunkNotes[3] = { 0, 0, 0 };
    for (const auto& n : longResult.notes)
    {
        lastStart = juce::jmax(lastStart, n.startSeconds);
        const int chunk = juce::jlimit(0, 2, (int) (n.startSeconds / 10.0));
        ++chunkNotes[chunk];
    }
    check(lastStart > 25.0, "long-form generation stopped early");
    check(chunkNotes[0] > 0 && chunkNotes[1] > 0 && chunkNotes[2] > 0,
          "long-form generation left one of the three phrases empty");
    check(longResult.contextNote.containsIgnoreCase("bars"),
          "long-form context was not reported");
    std::printf("\nlong form: ok=%d length=%.2fs bars=%s notes=%zu "
                "phrases=%d/%d/%d last=%.2fs\n",
                longResult.ok ? 1 : 0, longResult.clipLengthSeconds,
                longResult.contextNote.toRawUTF8(),
                longResult.notes.size(), chunkNotes[0], chunkNotes[1],
                chunkNotes[2], lastStart);

    // Audio "listening": a project with only a C-minor chord loop and an empty
    // target instrument track. Generation must hear the audio, take its key
    // and report the context instead of falling back to C major.
    const auto chordFile = juce::File::getSpecialLocation(
        juce::File::tempDirectory).getChildFile("cadence_ai_chord.wav");
    const std::vector<int> cMinorChord { 48, 60, 63, 67, 70 }; // C3 + Cm7
    check(writeChordWav(chordFile, 8.0, cMinorChord) == 0,
          "could not write the audio-listening fixture");

    juce::AudioFormatManager audioFormats;
    audioFormats.registerBasicFormats();
    cadence::AudioSourceData audioData;
    const auto loaded = cadence::loadAudioSourceData(
        audioFormats, chordFile, 48000.0, audioData);
    check(loaded.wasOk(), "could not decode the audio-listening fixture");

    cadence::Project audioProject;
    audioProject.sampleRate = 48000.0;
    audioProject.tempoBpm = 120.0;
    audioProject.nextTrackId = 3;
    audioProject.nextClipId = 2;
    const cadence::SourceId sourceId = 1;
    audioProject.sources[sourceId] =
        std::make_shared<const cadence::AudioSourceData>(std::move(audioData));
    audioProject.sourceFiles[sourceId] = chordFile.getFullPathName();

    cadence::Track audioTrack;
    audioTrack.id = 1;
    audioTrack.type = cadence::Track::Type::Audio;
    audioTrack.name = "Chord loop";
    cadence::Clip audioClip;
    audioClip.id = 1;
    audioClip.sourceId = sourceId;
    audioClip.startSeconds = 0.0;
    audioClip.lengthSeconds = 8.0;
    audioTrack.clips.push_back(audioClip);
    audioProject.tracks.push_back(audioTrack);

    cadence::Track targetTrack;
    targetTrack.id = 2;
    targetTrack.type = cadence::Track::Type::Instrument;
    targetTrack.name = "Lead";
    targetTrack.instrument.name = "EZSynth";
    audioProject.tracks.push_back(targetTrack);

    cadence::ai::Request listenRequest;
    listenRequest.trackId = 2;
    listenRequest.mode = cadence::ai::Mode::Melody;
    listenRequest.lengthSeconds = 8.0;
    listenRequest.variations = 1;
    listenRequest.seed = 321;
    listenRequest.useModel = false;
    const auto listenResult = service.generate(audioProject, listenRequest);
    check(listenResult.ok, "audio-context generation failed");
    check(listenResult.key == "C minor",
          "audio context did not drive key detection");
    check(listenResult.contextNote.containsIgnoreCase("heard"),
          "audio context was not reported");
    check(listenResult.contextNote.containsIgnoreCase("audio"),
          "audio context note is missing the audio mention");
    std::printf("audio listen: key=%s chords=%s heard=%s\n",
                listenResult.key.toRawUTF8(), listenResult.chords.toRawUTF8(),
                listenResult.contextNote.toRawUTF8());

    // End-to-end through the Engine: async job + apply + undo.
    cadence::Engine engine;
    engine.newProject(48000.0);
    const auto engineTrack = engine.addTrack("AI Lead", 0,
                                             cadence::Track::Type::Instrument);
    engine.addMidiClip(engineTrack, 0.0, 8.0);
    engine.setAiModelDir(modelDir);

    cadence::AiGenerationRequest req;
    req.trackId = engineTrack;
    req.anchorSeconds = 0.0;
    req.mode = cadence::AiMode::Melody;
    req.bars = 4;
    req.variations = 2;
    req.seed = 42;
    req.prompt = "menos notas, en Do menor";

    if (! engine.startAiGeneration(req))
    {
        std::fprintf(stderr, "could not start async generation\n");
        return 1;
    }

    const auto deadline = std::chrono::steady_clock::now()
                        + std::chrono::seconds(120);
    while (engine.aiGenerationState() == cadence::Engine::kAiRunning
           && std::chrono::steady_clock::now() < deadline)
        std::this_thread::sleep_for(std::chrono::milliseconds(25));

    const auto result = engine.aiGenerationResult();
    std::printf("\nengine state=%d ok=%d provider=%s key=%s notes=%zu\n",
                engine.aiGenerationState(), result.ok ? 1 : 0,
                result.provider.toRawUTF8(), result.key.toRawUTF8(),
                result.notes.size());
    if (! result.ok)
    {
        std::fprintf(stderr, "generation failed: %s\n", result.error.toRawUTF8());
        return 1;
    }

    cadence::ClipId applied = -1;
    if (engine.applyAiGeneration(&applied).failed())
    {
        std::fprintf(stderr, "apply failed: %s\n", engine.lastErrorUtf8());
        return 1;
    }
    std::printf("applied clip %lld with %d notes; undo=%d\n",
                (long long) applied, engine.clipNoteCount(applied),
                engine.canUndo() ? 1 : 0);
    if (! engine.undo())
    {
        std::fprintf(stderr, "undo failed\n");
        return 1;
    }
    std::printf("after undo clip exists=%d\n", engine.clipIsMidi(applied) ? 1 : 0);
    const bool asyncOk = result.ok && engine.clipNoteCount(applied) == 0;
    if (failures == 0 && asyncOk)
        std::printf("\nai-test: all checks passed\n");
    return failures == 0 && asyncOk ? 0 : 1;
}

int cmdMixTest()
{
    cadence::Engine engine;
    engine.newProject(44100);

    struct Fixture { const char* name; double freq; float gain; };
    const Fixture fixtures[] = {
        { "Bass", 82.0, 0.9f },
        { "Keys", 330.0, 0.55f },
        { "Vocal", 880.0, 0.7f },
        { "Perc", 2600.0, 0.35f }
    };

    int failures = 0;
    auto check = [&failures] (bool ok, const char* what) {
        if (! ok)
        {
            std::fprintf(stderr, "mix-test: FAIL: %s\n", what);
            ++failures;
        }
    };

    std::vector<cadence::TrackId> ids;
    for (int i = 0; i < 4; ++i)
    {
        const auto file = juce::File("/tmp/cadence_mix_")
                        .getSiblingFile(juce::String("cadence_mix_")
                                        + juce::String(i) + ".wav");
        writeToneWav(file, 2.0, fixtures[i].freq);
        const auto id = engine.addTrack(fixtures[i].name, i);
        engine.addClip(id, file, 0.0, 1.0);
        engine.setTrackVolume(id, fixtures[i].gain);
        ids.push_back(id);
    }
    // Deliberately hot master so the report has both a loudness and a
    // true-peak issue to fix.
    engine.setMasterGain(3.0f);

    cadence::Engine::MixAnalysisRequest request;
    request.prompt = "-14 LUFS, -1 dBTP, pop";
    request.targetLufs = -14.0f;
    request.truePeakDb = -1.0f;
    request.maxIssues = 20;
    check(engine.startMixAnalysis(request), "analysis did not start");

    const auto deadline = std::chrono::steady_clock::now()
                        + std::chrono::seconds(30);
    int state = 0;
    while (std::chrono::steady_clock::now() < deadline)
    {
        state = engine.mixAnalysisState();
        if (state != 1)
            break;
        std::this_thread::sleep_for(std::chrono::milliseconds(25));
    }
    check(state == 2, "analysis did not finish ready");

    const auto reportText = juce::String::fromUTF8(engine.mixAnalysisJson());
    const auto report = juce::JSON::parse(reportText);
    auto* root = report.getDynamicObject();
    check(root != nullptr, "report is not a JSON object");
    if (root != nullptr)
    {
        check((bool) root->getProperty("ok"), "report ok flag is false");
        auto* channels = root->getProperty("channels").getArray();
        check(channels != nullptr && channels->size() == 4,
              "report does not contain four channels");
        auto* master = root->getProperty("master").getDynamicObject();
        check(master != nullptr, "report has no master measurements");
        auto* targets = root->getProperty("targets").getDynamicObject();
        check(targets != nullptr
                  && std::abs((double) targets->getProperty("lufs") + 14.0) < 0.01,
              "prompt did not set the loudness target");
        auto* issues = root->getProperty("issues").getArray();
        check(issues != nullptr && issues->size() > 0,
              "a hot master produced no issues");
        auto* plan = root->getProperty("plan").getArray();
        check(plan != nullptr && plan->size() > 0, "report has no fix plan");

        if (master != nullptr)
        {
            auto* stats = master->getProperty("stats").getDynamicObject();
            if (stats != nullptr)
                std::printf("mix-test: master %.1f LUFS, %.1f dBTP, %d issues\n",
                            (double) stats->getProperty("lufs_integrated"),
                            (double) stats->getProperty("true_peak_db"),
                            issues != nullptr ? issues->size() : 0);
        }
    }

    const int beforeFx = engine.masterFxCount();
    const auto apply = engine.applyMixPlan();
    check(apply.wasOk(), "applyMixPlan failed");
    const auto appliedText = juce::String::fromUTF8(engine.mixApplyResultJson());
    const auto applied = juce::JSON::parse(appliedText);
    auto* appliedRoot = applied.getDynamicObject();
    check(appliedRoot != nullptr
              && (bool) appliedRoot->getProperty("ok"),
          "apply produced no JSON summary");
    std::printf("mix-test: applied %s (master inserts %d -> %d)\n",
                appliedText.toRawUTF8(), beforeFx, engine.masterFxCount());
    check(engine.masterFxCount() > beforeFx,
          "the master chain did not receive the proposed devices");

    check(engine.undo(), "undo failed");
    check(engine.masterFxCount() == beforeFx,
          "one undo did not remove the inserted devices");

    std::printf(failures == 0 ? "mix-test: all checks passed\n"
                              : "mix-test: %d FAILURES\n", failures);
    return failures == 0 ? 0 : 1;
}

int cmdArrangerTest()
{
    cadence::Engine engine;
    engine.initialise();
    engine.newProject(48000);
    engine.setTempo(96.0);

    const auto existing = engine.addTrack("Existing Keys", 5,
                                          cadence::Track::Type::Instrument);
    engine.addMidiClip(existing, 0.0, 8.0);

    const auto context = juce::String::fromUTF8(
        engine.aiContextJson(existing, 0.0, 8));
    if (! context.contains("\"key\"") || ! context.contains("\"tracks\"")
        || ! context.contains("\"chord_line\""))
    {
        std::fprintf(stderr, "arranger-test: context JSON is incomplete\n");
        return 1;
    }

    const auto plan = juce::String::formatted(R"({
      "title": "Arranger test",
      "summary": "drums, bass and a reused keys track",
      "tracks": [
        {
          "name": "Drums", "role": "drums", "instrument": "drums",
          "clips": [{
            "start_beat": 0, "length_beats": 16,
            "notes": [
              {"pitch": 36, "start_beat": 0, "length_beats": 0.25, "velocity": 0.95},
              {"pitch": 38, "start_beat": 1, "length_beats": 0.25, "velocity": 0.85},
              {"pitch": 42, "start_beat": 0.5, "length_beats": 0.1, "velocity": 0.5},
              {"pitch": 42, "start_beat": 1.5, "length_beats": 0.1, "velocity": 0.5}
            ]
          }]
        },
        {
          "name": "Bass", "role": "bass", "instrument": "bass",
          "clips": [{
            "start_beat": 0, "length_beats": 16,
            "notes": [
              {"pitch": 45, "start_beat": 0, "length_beats": 1.5, "velocity": 0.8},
              {"pitch": 45, "start_beat": 2, "length_beats": 1.5, "velocity": 0.75},
              {"pitch": 48, "start_beat": 4, "length_beats": 1.5, "velocity": 0.8}
            ]
          }]
        },
        {
          "track_id": %d, "name": "Existing Keys", "role": "chords",
          "clips": [{
            "start_beat": 0, "length_beats": 16,
            "notes": [
              {"pitch": 60, "start_beat": 0, "length_beats": 3.5, "velocity": 0.7},
              {"pitch": 64, "start_beat": 0, "length_beats": 3.5, "velocity": 0.7},
              {"pitch": 67, "start_beat": 0, "length_beats": 3.5, "velocity": 0.7}
            ]
          }]
        }
      ]
    })", (int) existing);

    const auto apply = engine.applyAiArrangement(plan);
    if (apply.failed())
    {
        std::fprintf(stderr, "arranger-test: apply failed: %s\n",
                     engine.lastErrorUtf8());
        return 1;
    }

    const auto summary = juce::String::fromUTF8(engine.aiArrangementResultJson());
    if (! summary.contains("\"created_tracks\": 2")
        || engine.trackCount() != 3)
    {
        std::fprintf(stderr, "arranger-test: bad apply summary: %s\n",
                     summary.toRawUTF8());
        return 1;
    }
    if (engine.trackClipCount(existing) != 2)
    {
        std::fprintf(stderr, "arranger-test: existing track was not reused\n");
        return 1;
    }

    // A second apply must not be able to duplicate the prepared result; the
    // plan is explicit, so applying the same JSON again is allowed, but one
    // undo must remove the whole batch.
    if (! engine.undo())
    {
        std::fprintf(stderr, "arranger-test: undo unavailable\n");
        return 1;
    }
    if (engine.trackCount() != 1 || engine.trackClipCount(existing) != 1)
    {
        std::fprintf(stderr, "arranger-test: undo did not restore the project "
                             "(tracks=%d clips=%d)\n",
                     engine.trackCount(), engine.trackClipCount(existing));
        return 1;
    }

    // Invalid plans leave the project untouched.
    const auto before = engine.trackCount();
    if (! engine.applyAiArrangement("{\"tracks\":[]}").failed())
    {
        std::fprintf(stderr, "arranger-test: empty plan was accepted\n");
        return 1;
    }
    if (engine.trackCount() != before)
    {
        std::fprintf(stderr, "arranger-test: invalid plan changed the project\n");
        return 1;
    }

    std::printf("arranger-test: context ok, 2 new tracks + 1 reused, "
                "%d notes, undo ok\n", 10);
    return 0;
}

static int cmdFxTest()
{
    juce::ScopedJuceInitialiser_GUI init;
    const auto run = [](const char* label, juce::AudioProcessor* raw) {
        if (raw == nullptr)
        {
            std::fprintf(stderr, "%s: create() returned null\n", label);
            return false;
        }
        std::unique_ptr<juce::AudioProcessor> proc(raw);
        proc->prepareToPlay(48000.0, 256);

        const auto& params = proc->getParameters();
        std::printf("%s: %d parameters\n", label, (int) params.size());
        for (int i = 0; i < juce::jmin(24, (int) params.size()); ++i)
            if (auto* p = params[(size_t) i])
                std::printf("  [%2d] %-18s %s\n", i,
                            p->getName(32).toRawUTF8(),
                            p->getCurrentValueAsText().toRawUTF8());

        juce::AudioBuffer<float> buffer(2, 256);
        juce::MidiBuffer midi;
        juce::Random random(0x5eed);
        double peak = 0.0;
        double sum = 0.0;
        std::int64_t samples = 0;
        for (int block = 0; block < 160; ++block)
        {
            for (int ch = 0; ch < 2; ++ch)
            {
                auto* data = buffer.getWritePointer(ch);
                for (int i = 0; i < buffer.getNumSamples(); ++i)
                {
                    const float noise = (random.nextFloat() * 2.0f - 1.0f) * 0.12f;
                    const float tone = std::sin((float) (samples + i) * 0.031f) * 0.08f;
                    data[i] = noise + tone;
                }
            }
            if (block == 0)
            {
                buffer.setSample(0, 0, 0.9f);
                buffer.setSample(1, 0, -0.9f);
            }

            proc->processBlock(buffer, midi);
            for (int ch = 0; ch < 2; ++ch)
            {
                const auto* data = buffer.getReadPointer(ch);
                for (int i = 0; i < buffer.getNumSamples(); ++i)
                {
                    const double v = (double) data[i];
                    if (! std::isfinite(v))
                    {
                        std::fprintf(stderr, "%s: non-finite output\n", label);
                        return false;
                    }
                    peak = std::max(peak, std::abs(v));
                    sum += v * v;
                    ++samples;
                }
            }
        }
        const double rms = samples > 0 ? std::sqrt(sum / (double) samples) : 0.0;
        std::printf("%s: peak %.4f  rms %.4f\n", label, peak, rms);

        juce::MemoryBlock state;
        proc->getStateInformation(state);
        if (state.getSize() == 0)
        {
            std::fprintf(stderr, "%s: empty state\n", label);
            return false;
        }
        proc->setStateInformation(state.getData(), (int) state.getSize());

        if (peak < 1.0e-6 || rms < 1.0e-9)
        {
            std::fprintf(stderr, "%s: output is silent\n", label);
            return false;
        }

        // Push every parameter to both extremes and render a short burst. This
        // catches unstable feedback/filter states and NaNs that the default
        // preset would hide. It deliberately does not assert on peak level:
        // some devices are meant to drive the bus hard.
        for (size_t pi = 0; pi < params.size(); ++pi)
        {
            auto* p = params[pi];
            if (p == nullptr)
                continue;
            for (float value : { 0.0f, 1.0f })
            {
                p->setValueNotifyingHost(value);
                for (int block = 0; block < 4; ++block)
                {
                    for (int ch = 0; ch < 2; ++ch)
                    {
                        auto* data = buffer.getWritePointer(ch);
                        for (int i = 0; i < buffer.getNumSamples(); ++i)
                        {
                            const float noise =
                                (random.nextFloat() * 2.0f - 1.0f) * 0.12f;
                            const float tone =
                                std::sin((float) (block * 256 + i) * 0.031f)
                                * 0.08f;
                            data[i] = noise + tone;
                        }
                    }
                    proc->processBlock(buffer, midi);
                    for (int ch = 0; ch < 2; ++ch)
                    {
                        const auto* data = buffer.getReadPointer(ch);
                        for (int i = 0; i < buffer.getNumSamples(); ++i)
                            if (! std::isfinite((double) data[i]))
                            {
                                std::fprintf(stderr,
                                             "%s: non-finite output while "
                                             "sweeping parameter %d\n",
                                             label, (int) pi);
                                return false;
                            }
                    }
                }
            }
        }
        return true;
    };

    bool ok = true;
    ok = run("EZ Reverb", ezreverb::create()) && ok;
    ok = run("EZ Delay", ezdelay::create()) && ok;
    ok = run("EZ AutoFilter", ezautofilter::create()) && ok;
    ok = run("EZ Chorus", ezchorus::create()) && ok;
    ok = run("EZ Drive", ezdrive::create()) && ok;
    ok = run("EZ Utility", ezutility::create()) && ok;
    if (ok)
        std::printf("fx-test: all built-in effects rendered a finite, non-silent tail\n");
    return ok ? 0 : 1;
}

int cmdMidiLive(double seconds, int inputIndex)
{
    cadence::Engine engine;
    if (engine.initialise().failed())
    {
        std::fprintf(stderr, "midi-live: could not open audio/MIDI: %s\n",
                     engine.lastErrorUtf8());
        return 1;
    }
    const auto names = engine.midiInputNames();
    if (names.isEmpty())
    {
        std::fprintf(stderr, "midi-live: no MIDI inputs detected\n");
        return 1;
    }
    if (inputIndex < 0)
    {
        inputIndex = 0;
        for (int i = 0; i < names.size(); ++i)
            if (names[i].containsIgnoreCase("minilab"))
            {
                inputIndex = i;
                break;
            }
    }
    if (inputIndex >= names.size())
        inputIndex = 0;
    engine.selectMidiInput(inputIndex);
    std::printf("midi-live: listening on [%d] %s for %.1f s\n",
                inputIndex, engine.midiInputNameAtUtf8(inputIndex),
                seconds);
    std::fflush(stdout);

    std::array<int, 5 * 128> events {};
    const auto end = std::chrono::steady_clock::now()
                     + std::chrono::duration_cast<std::chrono::steady_clock::duration>(
                           std::chrono::duration<double>(seconds));
    const char* typeNames[] = { "note-on", "note-off", "CC",
                                "pitch-bend", "program", "pressure" };
    while (std::chrono::steady_clock::now() < end)
    {
        const int count = engine.pollMidiEvents(events.data(), 128);
        for (int i = 0; i < count; ++i)
        {
            const int* e = events.data() + i * 5;
            const int type = e[0] >= 0 && e[0] <= 5 ? e[0] : 5;
            std::printf("%8d ms  %-10s ch=%2d data1=%3d data2=%3d\n",
                        e[4], typeNames[type], e[1], e[2], e[3]);
        }
        std::fflush(stdout);
        std::this_thread::sleep_for(std::chrono::milliseconds(4));
    }
    engine.selectMidiInput(-1);
    std::printf("midi-live: done\n");
    return 0;
}

int cmdMidiMonitor()
{
    cadence::Engine engine;
    engine.newProject(48000);

    const std::array<std::array<unsigned char, 3>, 4> messages {{
        {{ 0x90, 60, 100 }}, // note-on C4
        {{ 0xB0, 74, 64 }},  // CC 74 (MiniLab encoder 1)
        {{ 0xE0, 0x00, 0x40 }}, // pitch-bend centre
        {{ 0x80, 60, 0 }},   // note-off C4
    }};
    for (const auto& message : messages)
        engine.debugInjectMidi(message.data(), (int) message.size());

    std::array<int, 5 * 8> events {};
    const int count = engine.pollMidiEvents(events.data(), 8);
    if (count != 4)
    {
        std::fprintf(stderr, "midi-monitor: expected 4 events, got %d\n",
                     count);
        return 1;
    }

    struct Expected { int type, channel, data1, data2; };
    const std::array<Expected, 4> expected {{
        { 0, 1, 60, 100 },
        { 2, 1, 74, 64 },
        { 3, 1, 8192, 0 },
        { 1, 1, 60, 0 },
    }};
    for (int i = 0; i < count; ++i)
    {
        const int base = i * 5;
        const auto& want = expected[(size_t) i];
        if (events[(size_t) base] != want.type
            || events[(size_t) base + 1] != want.channel
            || events[(size_t) base + 2] != want.data1
            || events[(size_t) base + 3] != want.data2)
        {
            std::fprintf(stderr,
                         "midi-monitor: event %d mismatch "
                         "(got %d/%d/%d/%d, want %d/%d/%d/%d)\n",
                         i, events[(size_t) base],
                         events[(size_t) base + 1],
                         events[(size_t) base + 2],
                         events[(size_t) base + 3], want.type, want.channel,
                         want.data1, want.data2);
            return 1;
        }
    }

    // Draining is destructive: a second poll must be empty.
    if (engine.pollMidiEvents(events.data(), 8) != 0)
    {
        std::fprintf(stderr, "midi-monitor: second poll was not empty\n");
        return 1;
    }

    // A note reserved by a controller action still reaches the monitor (so
    // the UI can fire the action) while the engine keeps it away from
    // instruments and recording.
    engine.setControllerNoteConsumed(60, true);
    const std::array<unsigned char, 3> padOn {{ 0x90, 60, 100 }};
    const std::array<unsigned char, 3> padOff {{ 0x80, 60, 0 }};
    engine.debugInjectMidi(padOn.data(), (int) padOn.size());
    engine.debugInjectMidi(padOff.data(), (int) padOff.size());
    const int padCount = engine.pollMidiEvents(events.data(), 8);
    engine.setControllerNoteConsumed(60, false);
    if (padCount != 2
        || events[0] != 0 || events[1] != 1 || events[2] != 60
        || events[3] != 100
        || events[5] != 1 || events[7] != 60)
    {
        std::fprintf(stderr,
                     "midi-monitor: controller-owned note did not reach the "
                     "monitor\n");
        return 1;
    }

    std::printf("midi-monitor: note-on, CC, pitch-bend, note-off and "
                "controller-owned pad round-tripped\n");
    return 0;
}

int main(int argc, char** argv)
{
    if (argc < 2)
    {
        printUsage();
        return 1;
    }

    const std::string cmd = argv[1];

    if (cmd == "devices")
        return cmdDevices();

    if (cmd == "fx-test")
        return cmdFxTest();

    if (cmd == "midi-monitor")
        return cmdMidiMonitor();
    if (cmd == "midi-live")
    {
        const double secs = argc > 2 ? std::atof(argv[2]) : 20.0;
        const int input = argc > 3 ? std::atoi(argv[3]) : -1;
        return cmdMidiLive(secs, input);
    }

    if (cmd == "plugins")
        return cmdPlugins();

    if (cmd == "devplay")
    {
        // Switch to UR22 + play a tone in the SAME process to verify
        // the audio actually routes through the UR22.
        cadence::Engine engine;
        engine.initialise();
        engine.newProject(48000);
        const auto track = engine.addTrack("Tone", 0);
        writeToneWav(juce::File("/tmp/cadence_devplay.wav"), 3.0, 440.0);
        engine.addClip(track, juce::File("/tmp/cadence_devplay.wav"), 0.0, 1.0);

        engine.setDeviceConfig("Steinberg UR22", "", 48000, 256);
        std::printf("output: %s buffer: %d\n",
                    engine.currentOutputDeviceName().toRawUTF8(),
                    engine.currentBufferSizeSamples());

        engine.play();
        std::this_thread::sleep_for(std::chrono::milliseconds(3000));
        engine.stop();
        std::printf("devplay: done — did you hear the tone through the UR22?\n");
        return 0;
    }

    if (cmd == "devswitch")
        return cmdTestDeviceSwitch(argc > 2 ? std::atoi(argv[2]) : 256);

    if (cmd == "devswitchin" && argc >= 4)
        return cmdTestDeviceSwitch(std::atoi(argv[3]), argv[2]);

    if (cmd == "mastertest")
        return cmdMasterTest();

    if (cmd == "mix-test")
        return cmdMixTest();

    if (cmd == "arranger-test")
        return cmdArrangerTest();

    if (cmd == "devrestart")
        return cmdDeviceRestart();

    if (cmd == "churntest")
        return cmdChurnTest();

    if (cmd == "editortest")
        return cmdEditorTest();

    if (cmd == "editorloadtest")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        return cmdEditorLoadTest(argv[2]);
    }

    if (cmd == "renderproject")
    {
        if (argc < 4)
        {
            printUsage();
            return 1;
        }
        return cmdRenderProject(argv[2], argv[3],
                               argc > 4 ? std::atof(argv[4]) : 9999.0,
                               argc > 5 ? std::atoi(argv[5]) : 24);
    }

    if (cmd == "chordtest")
        return cmdChordTest();

    if (cmd == "notetest")
        return cmdNoteTest();

    if (cmd == "polytest")
        return cmdPolyTest();

    if (cmd == "stucktest")
        return cmdStuckTest();

    if (cmd == "ezorqstuck")
        return cmdEzorqStuckTest();

    if (cmd == "chordrectest")
        return cmdChordRecTest();

    if (cmd == "ezqtest")
        return cmdEzQTest();

    if (cmd == "eqclicktest")
        return cmdEqClickTest();

    if (cmd == "ezinsttest")
        return cmdEzInstTest();

    if (cmd == "ezinstshot")
        return cmdEzInstShots(argc > 2 ? std::atoi(argv[2]) : 0);

    if (cmd == "ezsynthtest")
        return cmdEzSynthTest();
    if (cmd == "ezsynthbench")
        return cmdEzSynthBench();
    if (cmd == "ezsynthuitest")
        return cmdEzSynthUiTest();

    if (cmd == "ezorqtest")
        return cmdEzorqTest();

    if (cmd == "ezorqshot")
        return cmdEzOrqShots();

    if (cmd == "ezorqpitch")
        return cmdEzOrqPitch();

    if (cmd == "ezorqsustain")
        return cmdEzOrqSustainTest(argc > 2
                                   && std::strcmp(argv[2], "all") == 0);

    if (cmd == "orqlive" && argc >= 3)
        return cmdOrqLive(argv[2]);

    if (cmd == "chromatic" && argc >= 2)
        return cmdChromaticAudit(argc, argv);

    if (cmd == "chromaticall")
        return cmdChromaticAll(argc > 2 ? std::atoi(argv[2]) : 0,
                               argc > 3 ? std::atoi(argv[3]) : -1);

    if (cmd == "gmchromatic")
        return cmdGmChromatic(argc, argv);

    if (cmd == "ezorqscan" && argc >= 3)
    {
        const auto out = juce::File::getSpecialLocation(
                             juce::File::userApplicationDataDirectory)
                             .getChildFile("EZMusicProduction/Orchestra");
        const int n = ezorq::scanLibrary(
            juce::File(juce::String::fromUTF8(argv[2])), out);
        std::printf("ezorqscan: %d programas en %s\n", n,
                    out.getFullPathName().toRawUTF8());
        return n > 0 ? 0 : 1;
    }

    if (cmd == "qcapture" && argc >= 4)
        return cmdQCapture(argv[2], argv[3]);

    if (cmd == "midifixtest")
        return cmdMidiFixTest();

    if (cmd == "loaddiag" && argc >= 3)
        return cmdLoadDiag(argv[2]);

    if (cmd == "plugtest")
    {
        const bool asInstrument = argc > 3 && std::strcmp(argv[3], "inst") == 0;
        const bool demo = argc > 4 && std::strcmp(argv[4], "demo") == 0;
        const bool rec = argc > 4 && std::strcmp(argv[4], "rec") == 0;
        const bool mon = argc > 5 && std::strcmp(argv[5], "mon") == 0;
        return cmdPlugTest(argc > 2 ? argv[2] : const_cast<char*>("0"),
                           asInstrument, demo, rec, mon);
    }

    if (cmd == "ai-test")
    {
        const auto dir = argc >= 3
            ? juce::File(juce::String::fromUTF8(argv[2]))
            : cadence::ai::defaultModelDir();
        return cmdAiTest(dir);
    }

    if (cmd == "vae-test")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        return cmdVaeTest(juce::File(juce::String::fromUTF8(argv[2])));
    }

    if (cmd == "tone")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        const double seconds = argc > 3 ? std::atof(argv[3]) : 3.0;
        const double freq = argc > 4 ? std::atof(argv[4]) : 440.0;
        return cmdTone(argv[2], seconds, freq);
    }

    if (cmd == "play")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        const double seconds = argc > 3 ? std::atof(argv[3]) : 9999.0;
        return cmdPlay(argv[2], seconds);
    }

    if (cmd == "selftest")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        return cmdSelfTest(argv[2]);
    }

    if (cmd == "proj-demo")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        bool playLive = false;
        for (int i = 3; i < argc; ++i)
            if (std::string(argv[i]) == "--play")
                playLive = true;
        return cmdProjDemo(argv[2], playLive);
    }

    if (cmd == "doc-test")
    {
        if (argc < 3)
        {
            printUsage();
            return 1;
        }
        return cmdDocTest(argv[2]);
    }

    if (cmd == "rectest")
        return cmdRecTest();

    if (cmd == "ezdrmtest")
        return cmdEzDrumsTest();

    if (cmd == "midimporttest")
        return cmdMidImportTest();

    if (cmd == "ezarptest")
        return cmdEzArpTest();

    if (cmd == "ezdrmshot")
        return cmdEzDrumsShots();

    if (cmd == "ezdrmexport")
        return cmdEzDrumsExport();

    if (cmd == "ezdrmlanes")
        return cmdEzDrumsLanes();

    if (cmd == "ezdrmkit")
    {
        // Sample-kit probe: instantiate EZDrums, pick the first sample kit
        // (index = synth kits + 0), prepare, hit the kick manually, render.
        auto* proc = ezdrums::create();
        juce::AudioParameterChoice* kit =
            dynamic_cast<juce::AudioParameterChoice*>(proc->getParameters()[0]);
        std::printf("kits: %d\n", kit->choices.size());
        const int sampleFirst = 8; // 8 synth kits precede the sample kits
        kit->setValueNotifyingHost(kit->convertTo0to1((float) sampleFirst));
        proc->prepareToPlay(44100.0, 512);
        juce::AudioBuffer<float> buf(2, 44100);
        juce::MidiBuffer midi;
        midi.addEvent(juce::MidiMessage::noteOn(1, 36, 1.0f), 0);
        midi.addEvent(juce::MidiMessage::noteOn(1, 38, 0.9f), 2205);
        proc->processBlock(buf, midi);
        float peak = 0.f;
        for (int c = 0; c < 2; ++c)
            for (int i = 0; i < buf.getNumSamples(); ++i)
                peak = juce::jmax(peak, std::abs(buf.getSample(c, i)));
        std::printf("ezdrmkit: pico con kit de samples = %.4f %s\n", peak,
                    peak > 0.05f ? "OK" : "FAIL (mudo)");

        // Kit character check: kick decay time to -24 dB across synth kits.
        auto kickDecayMs = [&](int kitIdx) {
            kit->setValueNotifyingHost(kit->convertTo0to1((float) kitIdx));
            proc->prepareToPlay(44100.0, 512);
            juce::AudioBuffer<float> b(2, 88200);
            juce::MidiBuffer m;
            m.addEvent(juce::MidiMessage::noteOn(1, 36, 1.0f), 0);
            proc->processBlock(b, m);
            // RMS over 10 ms hops; find where the envelope falls under
            // -24 dB of the loudest hop (raw-sample thresholds cross zero
            // every half period — useless for decay).
            float loudest = 0.f;
            int loudHop = 0;
            for (int h = 0; h < 88; ++h)
            {
                double r = 0.0;
                for (int i = h * 441; i < (h + 1) * 441; ++i)
                    r += (double) b.getSample(0, i) * b.getSample(0, i);
                r /= 441.0;
                if (r > loudest)
                {
                    loudest = r;
                    loudHop = h;
                }
            }
            const double thr = loudest * 0.063 * 0.063;
            for (int h = loudHop; h < 88; ++h)
            {
                double r = 0.0;
                for (int i = h * 441; i < (h + 1) * 441; ++i)
                    r += (double) b.getSample(0, i) * b.getSample(0, i);
                if (r / 441.0 < thr)
                    return (double) (h * 441) / 44100.0 * 1000.0;
            }
            return 2000.0;
        };
        const double d909 = kickDecayMs(1), dTrap = kickDecayMs(4);
        std::printf("ezdrmkit: kick -24dB 909=%.0f ms vs trap=%.0f ms "
                    "(%s)\n",
                    d909, dTrap,
                    dTrap > d909 * 1.4 ? "kits diferenciados OK"
                                       : "FAIL: suenan igual");
        delete proc;
        return (peak > 0.05f && dTrap > d909 * 1.4) ? 0 : 1;
    }

    if (cmd == "rectest2")
    {
        cadence::Engine engine;
        engine.initialise();
        engine.newProject(48000);
        cadence::Engine::setDebugLoopback(true);
        const auto track = engine.addTrack("Synth", 0, cadence::Track::Type::Instrument);
        engine.setTrackArmed(track, true);
        if (engine.startRecord().failed())
        {
            std::fprintf(stderr, "error: %s\n", engine.lastErrorUtf8());
            return 1;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(1500));
        engine.stopRecord();
        cadence::Engine::setDebugLoopback(false);

        std::printf("clip notes: %d\n", engine.clipNoteCount(engine.clipIdAt(track, 0)));
        const juce::File out("/tmp/cadence_rectest2.wav");
        engine.renderToFile(out, 999);
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        for (int seg = 0; seg < 6; ++seg)
            std::printf("  [dbg] seg %d rms=%.5f\n", seg,
                        rmsInRange(formats, out, seg * 0.25, seg * 0.25 + 0.25));
        return 0;
    }

    if (cmd == "synthtest")
    {
        cadence::Engine engine;
        engine.newProject(48000);
        const auto track = engine.addTrack("Synth", 0, cadence::Track::Type::Instrument);
        const auto clip = engine.addMidiClip(track, 0.0, 1.0);
        engine.midiClipAddNote(clip, 69, 0.8, 0.0, 1.0);
        const juce::File out("/tmp/cadence_synthtest.wav");
        engine.renderToFile(out, 999);
        juce::AudioFormatManager formats;
        formats.registerBasicFormats();
        for (int seg = 0; seg < 4; ++seg)
            std::printf("  [dbg] seg %d rms=%.5f\n", seg,
                        rmsInRange(formats, out, seg * 0.25, seg * 0.25 + 0.25));
        return 0;
    }

    printUsage();
    return 1;
}
