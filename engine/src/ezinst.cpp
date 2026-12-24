// EZInstruments — implementation. FluidSynth-backed General MIDI module.
// MIDI in (notes/CC/pitch bend) → fluid_synth → stereo out. Everything on
// channel 0 when melodic; with the kit enabled everything moves to channel
// 9 (GM drums, bank 128) — one instrument track plays either melodic OR
// kit, mirroring how GM modules behave.
//
// Editor: instrument-first catalogue with a family browser, on-screen
// audition keyboard and live velocity feedback. The four SoundFont controls
// (level, brightness, attack, release) map to generator offsets, so every
// instrument can be shaped without leaving the DAW.
#include "ezinst.h"

#include <fluidsynth.h>

// True mientras el Engine se destruye al salir del proceso. FluidSynth
// 2.x con synth.dynamic-sample-loading puede crashear dentro de
// fluid_defsfont_sfont_delete al liberar el sinte (SEGV observado en cada
// cierre de la app). En ese momento la fuga es intencionada: el SO
// recupera toda la memoria de todos modos.
std::atomic<bool> g_ezinstSkipFluidTeardown{false};

#include <array>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <functional>
#include <memory>
#include <vector>

namespace ezinst {
namespace {

// General MIDI Level 1 program names, index = preset number.
const char* kProgramNames[128] = {
    // Piano
    "Acoustic Grand Piano", "Bright Acoustic Piano", "Electric Grand Piano",
    "Honky-tonk Piano", "Electric Piano 1", "Electric Piano 2",
    "Harpsichord", "Clavinet",
    // Chromatic percussion
    "Celesta", "Glockenspiel", "Music Box", "Vibraphone", "Marimba",
    "Xylophone", "Tubular Bells", "Dulcimer",
    // Organ
    "Drawbar Organ", "Percussive Organ", "Rock Organ", "Church Organ",
    "Reed Organ", "Accordion", "Harmonica", "Tango Accordion",
    // Guitar
    "Nylon Guitar", "Steel Guitar", "Jazz Guitar", "Clean Guitar",
    "Muted Guitar", "Overdrive Guitar", "Distortion Guitar",
    "Guitar Harmonics",
    // Bass
    "Acoustic Bass", "Finger Bass", "Pick Bass", "Fretless Bass",
    "Slap Bass 1", "Slap Bass 2", "Synth Bass 1", "Synth Bass 2",
    // Strings
    "Violin", "Viola", "Cello", "Contrabass", "Tremolo Strings",
    "Pizzicato Strings", "Orchestral Harp", "Timpani",
    // Ensemble
    "String Ensemble 1", "String Ensemble 2", "Synth Strings 1",
    "Synth Strings 2", "Choir Aahs", "Voice Oohs", "Synth Voice",
    "Orchestra Hit",
    // Brass
    "Trumpet", "Trombone", "Tuba", "Muted Trumpet", "French Horn",
    "Brass Section", "Synth Brass 1", "Synth Brass 2",
    // Reed
    "Soprano Sax", "Alto Sax", "Tenor Sax", "Baritone Sax", "Oboe",
    "English Horn", "Bassoon", "Clarinet",
    // Pipe
    "Piccolo", "Flute", "Recorder", "Pan Flute", "Blown Bottle",
    "Shakuhachi", "Whistle", "Ocarina",
    // Synth lead
    "Square Lead", "Saw Lead", "Calliope Lead", "Chiff Lead",
    "Charang Lead", "Voice Lead", "Fifths Lead", "Bass Lead",
    // Synth pad
    "New Age Pad", "Warm Pad", "Polysynth Pad", "Choir Pad", "Bowed Pad",
    "Metallic Pad", "Halo Pad", "Sweep Pad",
    // Synth effects
    "Rain", "Soundtrack", "Crystal", "Atmosphere", "Brightness",
    "Goblins", "Echoes", "Sci-Fi",
    // Ethnic
    "Sitar", "Banjo", "Shamisen", "Koto", "Kalimba", "Bagpipe", "Fiddle",
    "Shanai",
    // Percussive
    "Tinkle Bell", "Agogo", "Steel Drums", "Woodblock", "Taiko Drum",
    "Melodic Tom", "Synth Drum", "Reverse Cymbal",
    // Sound effects
    "Guitar Fret Noise", "Breath Noise", "Seashore", "Bird Tweet",
    "Telephone Ring", "Helicopter", "Applause", "Gunshot",
};

struct GmCategory { const char* name; int start; };
constexpr GmCategory kCategories[16] = {
    {"Piano", 0}, {"Perc. cromática", 8}, {"Órgano", 16}, {"Guitarras", 24},
    {"Bajos", 32}, {"Cuerdas", 40}, {"Ensemble", 48}, {"Metales", 56},
    {"Viento madera", 64}, {"Viento", 72}, {"Synth lead", 80},
    {"Synth pad", 88}, {"Efectos synth", 96}, {"Étnicos", 104},
    {"Perc. melódica", 112}, {"Efectos", 120},
};

juce::StringArray programChoices()
{
    juce::StringArray a;
    for (const char* n : kProgramNames)
        a.add(juce::String(n));
    return a;
}

// JUCE's String(const char*) assumes ASCII — accented literals must go
// through fromUTF8 or they render as mojibake.
juce::String u8(const char* s) { return juce::String::fromUTF8(s); }

// Where soundfonts live, in priority order: user data first, then the
// copy bundled inside the app (Contents/Resources/soundfonts) so shipped
// SF2 files work even without the user installing anything.
juce::StringArray supportSoundFontDirs()
{
    juce::StringArray dirs;
    const juce::File home =
        juce::File::getSpecialLocation(juce::File::userHomeDirectory);
    dirs.add(home
                 .getChildFile(
                     "Library/Application Support/EZMusicProduction/soundfonts")
                 .getFullPathName());
    dirs.add(juce::File::getSpecialLocation(
                 juce::File::userApplicationDataDirectory)
                 .getChildFile("EZMusicProduction")
                 .getChildFile("soundfonts")
                 .getFullPathName());
    if (const char* env = std::getenv("EZ_SOUNDFONT_DIR"); env != nullptr
        && *env != '\0')
        dirs.add(juce::String::fromUTF8(env));
    const juce::File app =
        juce::File::getSpecialLocation(juce::File::currentApplicationFile);
    dirs.add(app.getChildFile("Contents/Resources/soundfonts")
                 .getFullPathName());
    dirs.add(app.getChildFile("Resources/soundfonts").getFullPathName());
    dirs.add(app
                 .getChildFile("Contents/Frameworks/App.framework/Resources/"
                               "flutter_assets/assets/soundfonts")
                 .getFullPathName());
    return dirs;
}

// Truthful names for the files found in the soundfonts folder. Several
// legacy filenames do not match their content: MSBasic.sf3 is really
// MuseScore_General_HQ v0.2 and FluidR3Mono_GM.sf3 is MS_General v0.1
// (mono), not FluidR3. The filenames stay for compatibility; the editor
// and the logs tell what is actually loaded.
juce::String soundFontLabelForFile(const juce::String& fileName)
{
    const auto l = fileName.toLowerCase();
    if (l == "msbasic.sf3")
        return u8("MuseScore General HQ (archivo MSBasic.sf3)");
    if (l == "fluidr3mono_gm.sf3")
        return u8("MuseScore General mono (archivo FluidR3Mono_GM.sf3)");
    if (l == "timgm6mb.sf2")
        return u8("TimGM6mb (GM antiguo, 22 kHz)");
    if (l == "generaluser gs.sf2" || l == "generaluser-gs.sf2")
        return "GeneralUser GS v2.x";
    if (l == "musescore_general.sf3")
        return "MuseScore General (SF3)";
    if (l == "musescore_general.sf2")
        return "MuseScore General (SF2)";
    if (l == "fluidr3_gm.sf2")
        return "FluidR3 GM";
    if (l.contains("uprightpiano"))
        return "Upright Piano KW (CC0)";
    if (l.contains("salamander"))
        return "Salamander Grand Piano (CC BY 3.0)";
    return fileName;
}

// Main General MIDI banks, quality-ordered. SF3 needs libsndfile in the
// static/universal build, so SF2 candidates stay high in the list: the
// release app (CADENCE_SF3=OFF) falls back to general MIDI SF2 instead of
// the 6 MB TimGM6mb toy piano.
juce::StringArray soundFontCandidates()
{
    juce::StringArray out;
    for (const auto& dirName : supportSoundFontDirs())
    {
        const juce::File support(dirName);
        if (! support.isDirectory())
            continue;
        for (const char* n : { "MuseScore_General.sf3",
                               "MSBasic.sf3",
                               "MuseScore_General.sf2",
                               "GeneralUser GS.sf2",
                               "GeneralUser-GS.sf2",
                               "FluidR3_GM.sf2",
                               "FluidR3Mono_GM.sf3",
                               "MSBasic.sf2",
                               "TimGM6mb.sf2" })
        {
            const auto f = support.getChildFile(n);
            if (f.existsAsFile() && ! out.contains(f.getFullPathName()))
                out.add(f.getFullPathName());
        }
    }
    for (const char* d : { "/usr/local/share/soundfonts",
                           "/usr/share/soundfonts", "/Library/Sounds" })
    {
        const juce::File dir(d);
        if (! dir.isDirectory())
            continue;
        for (const auto& f : dir.findChildFiles(
                 juce::File::findFiles, false, "*.sf2;*.sf3"))
            if (! out.contains(f.getFullPathName()))
                out.add(f.getFullPathName());
    }
    return out;
}

// Dedicated acoustic piano banks loaded as a SECOND FluidSynth sfont. The
// GM bank stays responsible for the rest of the 128 programs; acoustic
// piano programs select from this one when the SF has those presets.
juce::StringArray pianoSoundFontCandidates()
{
    juce::StringArray out;
    const juce::StringArray names = {
        "SalamanderGrandPiano.sf2", "UprightPianoKW.sf2",
        "UprightPianoKW-20220221.sf2", "Piano.sf2"};
    for (const auto& dirName : supportSoundFontDirs())
    {
        const juce::File support(dirName);
        if (! support.isDirectory())
            continue;
        for (const auto& n : names)
        {
            const auto f = support.getChildFile(n);
            if (f.existsAsFile() && ! out.contains(f.getFullPathName()))
                out.add(f.getFullPathName());
        }
        for (const auto& f : support.findChildFiles(
                 juce::File::findFiles, false, "*.sf2"))
        {
            const auto l = f.getFileName().toLowerCase();
            if ((l.contains("uprightpiano") || l.contains("salamander"))
                && ! out.contains(f.getFullPathName()))
                out.add(f.getFullPathName());
        }
    }
    return out;
}

class EzInstEditor;

class EzInstProcessor : public juce::AudioProcessor
{
public:
    EzInstProcessor()
        : AudioProcessor(BusesProperties().withOutput(
              "Output", juce::AudioChannelSet::stereo(), true))
    {
        program_ = new juce::AudioParameterChoice(
            juce::ParameterID{"prog", 1}, "Instrumento", programChoices(), 0);
        addParameter(program_);
        kit_ = new juce::AudioParameterBool(
            juce::ParameterID{"kit", 1}, u8("Kit percusión"), false);
        addParameter(kit_);
        gainP_ = new juce::AudioParameterFloat(
            juce::ParameterID{"gain", 1}, "Nivel",
            juce::NormalisableRange<float>(0.f, 2.f, 0.01f), 0.9f);
        addParameter(gainP_);
        brightP_ = new juce::AudioParameterFloat(
            juce::ParameterID{"bright", 1}, "Brillo",
            juce::NormalisableRange<float>(-4800.f, 4800.f, 1.f, 0.5f), 0.f);
        addParameter(brightP_);
        attackP_ = new juce::AudioParameterFloat(
            juce::ParameterID{"atk", 1}, "Ataque",
            juce::NormalisableRange<float>(0.f, 1.f, 0.01f), 0.f);
        addParameter(attackP_);
        releaseP_ = new juce::AudioParameterFloat(
            juce::ParameterID{"rel", 1}, "Release",
            juce::NormalisableRange<float>(-0.5f, 2.f, 0.01f), 0.f);
        addParameter(releaseP_);
    }

    ~EzInstProcessor() override { teardown(); }

    const juce::String getName() const override { return {"EZInstruments"}; }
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
        sampleRate_ = sr;
        setupSynth();
    }
    void releaseResources() override { teardown(); }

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
        if (synth_ == nullptr)
            return;
        syncProgram();
        applyControls();

        const int ch = kit_->get() ? 9 : 0;
        auto handleEvents = [&](const juce::MidiBuffer& events) {
            for (const auto md : events)
            {
                const auto msg = md.getMessage();
                if (msg.isNoteOn())
                {
                    lastNote_.store(msg.getNoteNumber(),
                                    std::memory_order_relaxed);
                    lastVelocity_.store(msg.getVelocity(),
                                        std::memory_order_relaxed);
                    fluid_synth_noteon(synth_, ch, msg.getNoteNumber(),
                                       msg.getVelocity());
                }
                else if (msg.isNoteOff(/*returnTrueForNoteOnVelocity0*/ true))
                    // Note-on vel 0 is the running-status note-off
                    // convention — without this, sustained-loop patches
                    // (strings, winds) ring forever while decaying patches
                    // hide the bug.
                    fluid_synth_noteoff(synth_, ch, msg.getNoteNumber());
                else if (msg.isAllNotesOff() || msg.isAllSoundOff())
                    fluid_synth_all_notes_off(synth_, ch);
                else if (msg.isController())
                    fluid_synth_cc(synth_, ch, msg.getControllerNumber(),
                                   msg.getControllerValue());
                else if (msg.isPitchWheel())
                    fluid_synth_pitch_bend(synth_, ch,
                                           msg.getPitchWheelValue());
            }
        };
        handleEvents(midi);
        {
            juce::MidiBuffer preview;
            {
                const juce::ScopedLock sl(previewLock_);
                preview.swapWith(previewMidi_);
            }
            handleEvents(preview);
        }

        const int n = buffer.getNumSamples();
        float* l = buffer.getWritePointer(0);
        float* r = buffer.getNumChannels() > 1 ? buffer.getWritePointer(1)
                                               : nullptr;
        if (r != nullptr)
            fluid_synth_write_float(synth_, n, l, 0, 1, r, 0, 1);
        else
        {
            float mono[512];
            for (int pos = 0; pos < n; pos += 512)
            {
                const int chunk = juce::jmin(512, n - pos);
                fluid_synth_write_float(synth_, chunk, mono, 0, 1, mono, 0, 1);
                juce::FloatVectorOperations::copy(l + pos, mono, chunk);
            }
        }
    }

    // Editor keyboard preview: queue the note for the audio thread instead
    // of touching FluidSynth from the message thread.
    void previewNote(int note, bool on)
    {
        const juce::ScopedLock sl(previewLock_);
        previewMidi_.addEvent(
            on ? juce::MidiMessage::noteOn(1, note, 0.8f)
               : juce::MidiMessage::noteOff(1, note, 0.8f),
            0);
    }

    int lastNote() const { return lastNote_.load(std::memory_order_relaxed); }
    int lastVelocity() const
    {
        return lastVelocity_.load(std::memory_order_relaxed);
    }

    juce::AudioParameterFloat* attackParam() { return attackP_; }
    juce::AudioParameterFloat* releaseParam() { return releaseP_; }

    // Immutable snapshot for the editor (written from setupSynth/syncProgram).
    // The audio thread never takes a mutex the editor timer can hold: readers
    // atomically load a shared_ptr to a const snapshot and copy its strings.
    struct SoundFontInfo
    {
        juce::String file, label, preset;
    };
    juce::String loadedSoundFontLabel() const
    {
        const auto info = std::atomic_load(&infoSnapshot_);
        return info != nullptr ? info->label : juce::String();
    }
    juce::String loadedPresetName() const
    {
        const auto info = std::atomic_load(&infoSnapshot_);
        return info != nullptr ? info->preset : juce::String();
    }

    void publishInfo(const juce::String& file, const juce::String& label,
                     const juce::String& preset)
    {
        auto next = std::make_shared<SoundFontInfo>();
        next->file = file;
        next->label = label;
        next->preset = preset;
        std::atomic_store(&infoSnapshot_,
                          std::shared_ptr<const SoundFontInfo>(std::move(next)));
    }

    // ---- state ----
    void getStateInformation(juce::MemoryBlock& dest) override
    {
        juce::XmlElement x("EZINST");
        x.setAttribute("prog", program_->getIndex());
        x.setAttribute("kit", (int) (kit_->get() ? 1 : 0));
        x.setAttribute("g", gainP_->get());
        x.setAttribute("b", brightP_->get());
        x.setAttribute("a", attackP_->get());
        x.setAttribute("r", releaseP_->get());
        copyXmlToBinary(x, dest);
    }
    void setStateInformation(const void* data, int size) override
    {
        auto x = getXmlFromBinary(data, size);
        if (x == nullptr || x->getTagName() != "EZINST")
            return;
        program_->setValueNotifyingHost(program_->convertTo0to1(
            (float) juce::jlimit(0, 127, x->getIntAttribute("prog", 0))));
        kit_->setValueNotifyingHost(
            kit_->convertTo0to1(x->getBoolAttribute("kit", false) ? 1.f : 0.f));
        gainP_->setValueNotifyingHost(
            gainP_->convertTo0to1((float) x->getDoubleAttribute("g", 0.9)));
        brightP_->setValueNotifyingHost(
            brightP_->convertTo0to1((float) x->getDoubleAttribute("b", 0.0)));
        attackP_->setValueNotifyingHost(
            attackP_->convertTo0to1((float) x->getDoubleAttribute("a", 0.0)));
        releaseP_->setValueNotifyingHost(
            releaseP_->convertTo0to1((float) x->getDoubleAttribute("r", 0.0)));
    }

    juce::AudioProcessorEditor* createEditor() override;
    bool hasEditor() const override { return true; }

    friend class EzInstEditor;

private:
    void setupSynth()
    {
        teardown();
        fluid_settings_t* st = new_fluid_settings();
        fluid_settings_setnum(st, "synth.sample-rate", sampleRate_);
        // The FX chain owns space and modulation.
        fluid_settings_setint(st, "synth.reverb.active", 0);
        fluid_settings_setint(st, "synth.chorus.active", 0);
        fluid_settings_setint(st, "synth.polyphony", 256);
        // SF3 with libsndfile otherwise vorbis-decodes EVERY sample at
        // sfload (minutes per instance on Intel); decode on first use.
        fluid_settings_setint(st, "synth.dynamic-sample-loading", 1);
        synth_ = new_fluid_synth(st);
        settings_ = st;
        fluid_synth_set_gain(synth_, 0.9f);

        // Try candidates in order until one actually loads (an SF3 fails
        // without libsndfile; the SF2 fallback must then kick in).
        juce::String gmPath;
        sfid_ = -1;
        for (const auto& path : soundFontCandidates())
        {
            sfid_ = fluid_synth_sfload(synth_, path.toRawUTF8(), 1);
            juce::Logger::writeToLog(
                "[ezinst] sfload " + path + " -> " + juce::String(sfid_)
                + " (" + soundFontLabelForFile(
                       juce::File(path).getFileName()) + ")");
            if (sfid_ >= 0)
            {
                gmPath = path;
                break;
            }
        }

        // Second, dedicated acoustic-piano SoundFont. Only acoustic piano
        // programs (0-3) that the SF really contains are redirected; if it
        // is missing the GM bank keeps playing as before.
        pianoSfid_ = -1;
        pianoProgMask_ = 0;
        for (const auto& path : pianoSoundFontCandidates())
        {
            if (gmPath.isNotEmpty() && path == gmPath)
                continue;
            const int id = fluid_synth_sfload(synth_, path.toRawUTF8(), 1);
            juce::Logger::writeToLog(
                "[ezinst] piano sfload " + path + " -> " + juce::String(id));
            if (id < 0)
                continue;
            pianoSfid_ = id;
            if (auto* sf = fluid_synth_get_sfont_by_id(synth_, id))
                for (int prog = 0; prog <= 3; ++prog)
                    if (fluid_sfont_get_preset(sf, 0, prog) != nullptr)
                        pianoProgMask_ |= 1u << prog;
            if (pianoProgMask_ != 0)
                break;
            fluid_synth_sfunload(synth_, id, 0);
            pianoSfid_ = -1;
        }
        {
            const auto file = gmPath.isNotEmpty()
                                  ? juce::File(gmPath).getFileName()
                                  : juce::String();
            publishInfo(file,
                        gmPath.isNotEmpty() ? soundFontLabelForFile(file)
                                            : juce::String(),
                        {});
        }
        progDirty_ = true;
        ctrlDirty_ = true;
    }

    void teardown()
    {
        const bool skip =
            g_ezinstSkipFluidTeardown.load(std::memory_order_acquire);
        if (synth_ != nullptr)
        {
            if (! skip)
            {
                // Silencia TODAS las voces antes de liberar el soundfont:
                // con carga dinámica de samples, voces que aún referencian
                // samples revientan el destructor de fluid_defsfont.
                fluid_synth_system_reset(synth_);
                delete_fluid_synth(synth_);
            }
            synth_ = nullptr;
        }
        if (settings_ != nullptr)
        {
            if (! skip)
            {
                delete_fluid_settings(settings_);
            }
            settings_ = nullptr;
        }
        sfid_ = -1;
        pianoSfid_ = -1;
        pianoProgMask_ = 0;
        publishInfo({}, {}, {});
    }

    // Push program/kit parameter state into the synth (changed values only).
    void syncProgram()
    {
        const int prog = program_->getIndex();
        const bool kit = kit_->get();
        if (! progDirty_ && prog == lastProg_ && kit == lastKit_)
            return;
        if (synth_ == nullptr || sfid_ < 0)
            return;
        bool usedPiano = false;
        if (! kit && pianoSfid_ >= 0 && prog >= 0 && prog <= 3
            && (pianoProgMask_ & (1u << prog)) != 0)
            usedPiano =
                fluid_synth_program_select(synth_, 0, pianoSfid_, 0, prog)
                == FLUID_OK;
        if (usedPiano)
        {
            // Acoustic piano comes from the dedicated SF.
        }
        else if (kit)
            fluid_synth_program_select(synth_, 9, sfid_, 128, 0);
        else
            fluid_synth_program_select(synth_, 0, sfid_, 0, prog);
        if (auto* preset = fluid_synth_get_channel_preset(synth_,
                                                           kit ? 9 : 0))
        {
            const juce::String name =
                juce::String::fromUTF8(fluid_preset_get_name(preset));
            {
                const auto current = std::atomic_load(&infoSnapshot_);
                publishInfo(current != nullptr ? current->file : juce::String(),
                            current != nullptr ? current->label : juce::String(),
                            name);
            }
            juce::Logger::writeToLog(
                "[ezinst] program " + juce::String(prog)
                + (kit ? " (kit)" : "") + " -> " + name + " [sfont "
                + juce::String(usedPiano ? pianoSfid_ : sfid_) + "]");
        }
        lastProg_ = prog;
        lastKit_ = kit;
        progDirty_ = false;
    }

    // Per-instrument tweaks as SoundFont generator offsets (both channels,
    // so the kit honors them too). Offsets are additive to the preset.
    void applyControls()
    {
        const float g = gainP_->get();
        const float b = brightP_->get();
        const float a = attackP_->get();
        const float r = releaseP_->get();
        if (! ctrlDirty_ && g == lastGain_ && b == lastBright_ &&
            a == lastAtk_ && r == lastRel_)
            return;
        if (synth_ == nullptr)
            return;
        auto timecents = [](float extraSecs) {
            const float scale = juce::jmax(0.05f, 1.0f + extraSecs);
            return (int) (1200.0 * std::log2(scale));
        };
        fluid_synth_set_gain(synth_, juce::jmax(0.01f, g));
        for (const int ch : { 0, 9 })
        {
            fluid_synth_set_gen(synth_, ch, GEN_FILTERFC, b);
            fluid_synth_set_gen(synth_, ch, GEN_VOLENVATTACK,
                                (float) timecents(a));
            fluid_synth_set_gen(synth_, ch, GEN_VOLENVRELEASE,
                                (float) timecents(r));
        }
        lastGain_ = g;
        lastBright_ = b;
        lastAtk_ = a;
        lastRel_ = r;
        ctrlDirty_ = false;
    }

    juce::AudioParameterChoice* program_ = nullptr;
    juce::AudioParameterBool* kit_ = nullptr;
    juce::AudioParameterFloat* gainP_ = nullptr;
    juce::AudioParameterFloat* brightP_ = nullptr;
    juce::AudioParameterFloat* attackP_ = nullptr;
    juce::AudioParameterFloat* releaseP_ = nullptr;

    fluid_synth_t* synth_ = nullptr;
    fluid_settings_t* settings_ = nullptr;
    int sfid_ = -1;       // main GM bank
    int pianoSfid_ = -1;  // dedicated acoustic piano bank (optional)
    unsigned pianoProgMask_ = 0; // programs 0..3 present in pianoSfid_
    // Immutable info snapshot shared between the audio thread (writer) and
    // the editor timer (reader) without locks in the render path.
    std::shared_ptr<const SoundFontInfo> infoSnapshot_
        = std::make_shared<const SoundFontInfo>();
    double sampleRate_ = 48000.0;
    int lastProg_ = -1;
    bool lastKit_ = false;
    bool progDirty_ = true;
    float lastGain_ = -1.f, lastBright_ = 0.f, lastAtk_ = 0.f, lastRel_ = 0.f;
    bool ctrlDirty_ = true;

    juce::MidiBuffer previewMidi_;
    juce::CriticalSection previewLock_;
    std::atomic<int> lastNote_ { -1 };
    std::atomic<int> lastVelocity_ { 0 };
};

// ---- Editor: catalogue, timbre and performance ---------------------------
// Same visual language as EZOrchestra: charcoal panels, brass accent, mint
// for live performance. EZInstruments is a General MIDI catalogue, so the
// layout puts the instrument first and keeps the controls to the four things
// that actually shape a GM patch: level, brightness, attack and release.
namespace instui {
static const juce::Colour bg      { 0xff0a0f14 };
static const juce::Colour panel   { 0xff101820 };
static const juce::Colour panel2  { 0xff16222c };
static const juce::Colour panel3  { 0xff1b2a35 };
static const juce::Colour line    { 0xff253642 };
static const juce::Colour text    { 0xffe7eef4 };
static const juce::Colour muted   { 0xff8ba0af };
static const juce::Colour gold    { 0xffe9b872 };
static const juce::Colour mint    { 0xff75e0c2 };
static const juce::Colour blue    { 0xff78aaf7 };
static const juce::Colour coral   { 0xffe88973 };
} // namespace instui

static juce::String instText(const char* s)
{
    return juce::String::fromUTF8(s);
}

static juce::String instTime(float seconds)
{
    return std::abs(seconds) < 1.f
               ? juce::String(juce::roundToInt(seconds * 1000.f)) + " ms"
               : juce::String(seconds, 2) + " s";
}

static juce::Colour categoryColour(int category)
{
    switch (category)
    {
        case 0:  return instui::gold;
        case 1:  return instui::blue;
        case 2:  return instui::gold;
        case 3:  return instui::coral;
        case 4:  return instui::coral;
        case 5:  return instui::mint;
        case 6:  return instui::mint;
        case 7:  return instui::gold;
        case 8:  return instui::blue;
        case 9:  return instui::blue;
        case 10: return instui::coral;
        case 11: return instui::coral;
        case 12: return instui::coral;
        case 13: return instui::gold;
        case 14: return instui::coral;
        default: return instui::blue;
    }
}

class InstLookAndFeel : public juce::LookAndFeel_V4
{
public:
    InstLookAndFeel()
    {
        setColour(juce::Slider::rotarySliderFillColourId, instui::gold);
        setColour(juce::Slider::rotarySliderOutlineColourId, instui::line);
        setColour(juce::Slider::thumbColourId, instui::text);
        setColour(juce::TextButton::buttonColourId, instui::panel2);
        setColour(juce::TextButton::buttonOnColourId, instui::gold);
        setColour(juce::TextButton::textColourOffId, instui::muted);
        setColour(juce::TextButton::textColourOnId, instui::bg);
        setColour(juce::ComboBox::backgroundColourId, instui::panel2);
        setColour(juce::ComboBox::outlineColourId, instui::line);
        setColour(juce::ComboBox::textColourId, instui::text);
        setColour(juce::ComboBox::arrowColourId, instui::muted);
        setColour(juce::PopupMenu::backgroundColourId, instui::panel2);
        setColour(juce::PopupMenu::textColourId, instui::text);
        setColour(juce::PopupMenu::highlightedBackgroundColourId,
                  instui::blue.withAlpha(0.25f));
        setColour(juce::ScrollBar::thumbColourId,
                  instui::line.brighter(0.25f));
        setColour(juce::ScrollBar::backgroundColourId,
                  juce::Colours::transparentBlack);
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
        g.setColour(instui::line);
        g.strokePath(track, juce::PathStrokeType(
                               2.4f, juce::PathStrokeType::curved,
                               juce::PathStrokeType::rounded));

        juce::Path value;
        value.addCentredArc(centre.x, centre.y, radius, radius, 0.f,
                            startAngle, angle, true);
        g.setColour(accent);
        g.strokePath(value, juce::PathStrokeType(
                               2.6f, juce::PathStrokeType::curved,
                               juce::PathStrokeType::rounded));

        const auto body = juce::Rectangle<float>(
            centre.x - radius * 0.68f, centre.y - radius * 0.68f,
            radius * 1.36f, radius * 1.36f);
        juce::ColourGradient gradient(instui::panel3.brighter(0.10f),
                                      body.getTopLeft(),
                                      instui::panel2.darker(0.15f),
                                      body.getBottomRight(), false);
        g.setGradientFill(gradient);
        g.fillEllipse(body);
        g.setColour(instui::line.brighter(0.10f));
        g.drawEllipse(body, 1.f);

        juce::Path pointer;
        pointer.startNewSubPath(centre);
        pointer.lineTo(
            centre.x + std::cos(angle
                                - juce::MathConstants<float>::halfPi)
                           * radius * 0.54f,
            centre.y + std::sin(angle
                                - juce::MathConstants<float>::halfPi)
                           * radius * 0.54f);
        g.setColour(accent);
        g.strokePath(pointer,
                     juce::PathStrokeType(1.8f,
                                          juce::PathStrokeType::curved,
                                          juce::PathStrokeType::rounded));
        g.setColour(accent.brighter(0.65f));
        g.fillEllipse(centre.x - 2.f, centre.y - 2.f, 4.f, 4.f);
    }

    void drawButtonBackground(juce::Graphics& g, juce::Button& b,
                              const juce::Colour& background,
                              bool highlighted, bool down) override
    {
        auto area = b.getLocalBounds().toFloat().reduced(0.5f);
        const bool on = b.getToggleState();
        auto fill = on ? instui::gold : background;
        if (down)
            fill = fill.brighter(0.12f);
        else if (highlighted)
            fill = fill.brighter(0.07f);
        g.setColour(fill);
        g.fillRoundedRectangle(area, 5.f);
        g.setColour(on ? instui::gold.brighter(0.25f) : instui::line);
        g.drawRoundedRectangle(area, 5.f, 1.f);
    }

    void drawToggleButton(juce::Graphics& g, juce::ToggleButton& b,
                          bool, bool) override
    {
        auto area = b.getLocalBounds().toFloat().reduced(0.5f);
        const bool on = b.getToggleState();
        g.setColour(on ? instui::gold.withAlpha(0.18f) : instui::panel2);
        g.fillRoundedRectangle(area, 5.f);
        g.setColour(on ? instui::gold : instui::line);
        g.drawRoundedRectangle(area, 5.f, 1.f);
        auto dot = area.removeFromLeft(22.f).reduced(6.f);
        g.setColour(on ? instui::gold : instui::muted);
        g.fillEllipse(dot);
        g.setColour(on ? instui::bg : instui::muted);
        g.setFont(juce::FontOptions(10.f).withStyle("Bold"));
        g.drawText(b.getButtonText(), area.reduced(3.f, 0.f),
                   juce::Justification::centredLeft);
    }

    juce::Font getTextButtonFont(juce::TextButton&, int height) override
    {
        return juce::FontOptions(juce::jmin(12.f, (float) height * 0.52f))
            .withStyle("Bold");
    }
};

class InstCard : public juce::Component
{
public:
    InstCard(juce::String title, juce::Colour accent)
        : title_(std::move(title)), accent_(accent) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat().reduced(0.5f);
        g.setColour(instui::panel);
        g.fillRoundedRectangle(r, 9.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(r, 9.f, 1.f);
        g.setColour(accent_.withAlpha(0.85f));
        g.fillRoundedRectangle(r.getX() + 13.f, r.getY() + 12.f,
                               3.f, 13.f, 1.5f);
        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(10.5f).withStyle("Bold"));
        g.drawText(title_, getLocalBounds().reduced(24, 0)
                              .removeFromTop(34),
                   juce::Justification::centredLeft);
    }

private:
    juce::String title_;
    juce::Colour accent_;
};

class InstKnob : public juce::Component
{
public:
    InstKnob()
    {
        addAndMakeVisible(slider_);
        slider_.setSliderStyle(juce::Slider::RotaryHorizontalVerticalDrag);
        slider_.setTextBoxStyle(juce::Slider::NoTextBox, false, 0, 0);
        slider_.setMouseDragSensitivity(180);
        slider_.setColour(juce::Slider::rotarySliderFillColourId, accent_);
        slider_.setColour(juce::Slider::rotarySliderOutlineColourId,
                          instui::line);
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
    void setDecimals(int decimals)
    {
        decimals_ = decimals;
        refreshValueText();
    }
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
        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(9.f).withStyle("Bold"));
        g.drawText(title_.toUpperCase(), getLocalBounds().removeFromTop(12),
                   juce::Justification::centred);
        g.setColour(accent_);
        g.setFont(juce::FontOptions(10.f).withStyle("Bold"));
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
    juce::Colour accent_ { instui::gold };
    int decimals_ = 2;
    std::function<juce::String(double)> format_;
    std::function<void(float)> onChange_;
    std::function<void()> onDragStart_, onDragEnd_;
};

class InstrumentHero : public juce::Component
{
public:
    InstrumentHero() = default;

    void setProgram(int program)
    {
        if (program_ != program)
        {
            program_ = program;
            repaint();
        }
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(instui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        const int program = juce::jlimit(0, 127, program_);
        const int category = program / 8;
        const auto accent = categoryColour(category);

        auto inner = r.reduced(16.f);
        const float iconSize = juce::jmin(
            inner.getHeight(), juce::jlimit(104.f, 154.f,
                                            inner.getWidth() * 0.34f));
        auto iconArea = inner.removeFromLeft(iconSize)
                            .withSizeKeepingCentre(iconSize, iconSize);
        drawIcon(g, iconArea, category, accent);

        inner.removeFromLeft(18.f);
        auto textArea = inner;
        g.setColour(accent);
        g.setFont(juce::FontOptions(9.5f).withStyle("Bold"));
        g.drawText(instText(kCategories[category].name).toUpperCase(),
                   textArea.removeFromTop(18.f),
                   juce::Justification::centredLeft);

        g.setColour(instui::text);
        g.setFont(juce::FontOptions(27.f).withStyle("Bold"));
        g.drawFittedText(kProgramNames[program],
                         textArea.removeFromTop(42.f).toNearestInt(),
                         juce::Justification::centredLeft, 2, 0.8f);

        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(9.5f));
        g.drawText(instText("GENERAL MIDI  ·  PROGRAMA ")
                       + juce::String(program + 1).paddedLeft('0', 3),
                   textArea.removeFromTop(18.f),
                   juce::Justification::centredLeft);

        auto badge = textArea.removeFromTop(24.f).removeFromLeft(92.f);
        g.setColour(accent.withAlpha(0.16f));
        g.fillRoundedRectangle(badge, 4.f);
        g.setColour(accent);
        g.setFont(juce::FontOptions(9.f).withStyle("Bold"));
        g.drawText("LISTO PARA TOCAR", badge, juce::Justification::centred);
    }

private:
    void drawIcon(juce::Graphics& g, juce::Rectangle<float> r,
                  int category, juce::Colour accent)
    {
        g.setColour(instui::panel);
        g.fillRoundedRectangle(r, 13.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(r, 13.f, 1.f);

        auto a = r.reduced(21.f);
        g.setColour(accent.withAlpha(0.07f));
        g.fillEllipse(r.getCentreX() - r.getWidth() * 0.34f,
                      r.getCentreY() - r.getHeight() * 0.34f,
                      r.getWidth() * 0.68f, r.getHeight() * 0.68f);
        g.setColour(accent);

        switch (category)
        {
            case 0: // Piano
            {
                const int keys = 7;
                const float kw = a.getWidth() / (float) keys;
                for (int i = 0; i < keys; ++i)
                    g.fillRoundedRectangle(a.getX() + i * kw, a.getY(),
                                           kw - 1.5f, a.getHeight(), 1.5f);
                g.setColour(instui::bg);
                for (const int i : { 0, 1, 3, 4, 5 })
                    g.fillRect(a.getX() + (i + 1) * kw - 3.f, a.getY(),
                               6.f, a.getHeight() * 0.60f);
                break;
            }
            case 1: // Mallets
            {
                for (int i = 0; i < 5; ++i)
                {
                    const float h = a.getHeight()
                                    * (0.32f + 0.13f * (float) i);
                    g.fillRoundedRectangle(
                        a.getX() + i * a.getWidth() / 5.f + 1.f,
                        a.getBottom() - h, a.getWidth() / 5.f - 3.f,
                        h, 2.f);
                }
                break;
            }
            case 2: // Organ
            {
                for (int i = 0; i < 5; ++i)
                {
                    const float h = a.getHeight()
                                    * (0.42f + 0.10f * (float) i);
                    g.fillRoundedRectangle(
                        a.getX() + i * a.getWidth() / 5.f + 2.f,
                        a.getBottom() - h, a.getWidth() / 5.f - 5.f,
                        h, 3.f);
                }
                break;
            }
            case 3: // Guitar
            case 4: // Bass
            {
                const bool bass = category == 4;
                auto body = juce::Rectangle<float>(
                    a.getX() + a.getWidth() * (bass ? 0.05f : 0.12f),
                    a.getY() + a.getHeight() * 0.34f,
                    a.getWidth() * (bass ? 0.40f : 0.46f),
                    a.getHeight() * (bass ? 0.44f : 0.40f));
                g.fillEllipse(body);
                g.fillRoundedRectangle(
                    a.getX() + a.getWidth() * 0.47f, a.getY() + 4.f,
                    a.getWidth() * 0.055f, a.getHeight() * 0.54f, 2.f);
                g.fillEllipse(a.getX() + a.getWidth() * 0.50f,
                              a.getY() + 1.f, a.getWidth() * 0.16f,
                              a.getHeight() * 0.10f);
                break;
            }
            case 5: // Strings
            case 6: // Ensemble
            {
                for (int i = 0; i < 4; ++i)
                {
                    const float x = a.getX() + a.getWidth()
                                    * (0.18f + 0.21f * (float) i);
                    juce::Path p;
                    p.startNewSubPath(x, a.getBottom());
                    p.cubicTo(x - 5.f, a.getCentreY(),
                              x + 7.f, a.getY(),
                              x + 2.f, a.getY());
                    g.strokePath(p, juce::PathStrokeType(2.f));
                }
                g.fillRoundedRectangle(a.getX() + 5.f,
                                       a.getBottom() - 6.f,
                                       a.getWidth() - 10.f, 3.f, 1.5f);
                if (category == 6)
                    g.fillRoundedRectangle(a.getX() + 18.f,
                                           a.getBottom() - 12.f,
                                           a.getWidth() - 36.f, 2.f, 1.f);
                break;
            }
            case 7: // Brass
            {
                juce::Path p;
                p.startNewSubPath(a.getX(), a.getCentreY() - 4.f);
                p.lineTo(a.getCentreX(), a.getCentreY() - 4.f);
                p.lineTo(a.getCentreX(), a.getCentreY() + 4.f);
                p.lineTo(a.getX(), a.getCentreY() + 4.f);
                p.closeSubPath();
                g.fillPath(p);
                g.fillEllipse(a.getRight() - a.getWidth() * 0.34f,
                              a.getCentreY() - a.getHeight() * 0.20f,
                              a.getWidth() * 0.34f,
                              a.getHeight() * 0.40f);
                break;
            }
            case 8: // Reed
            case 9: // Pipe
            {
                g.fillRoundedRectangle(a.getX() + a.getWidth() * 0.10f,
                                       a.getCentreY() - 3.f,
                                       a.getWidth() * 0.70f, 6.f, 3.f);
                for (int i = 0; i < 4; ++i)
                    g.fillEllipse(a.getX() + a.getWidth()
                                      * (0.24f + 0.13f * (float) i),
                                  a.getCentreY() - 9.f, 5.f, 5.f);
                g.fillEllipse(a.getRight() - a.getWidth() * 0.27f,
                              a.getCentreY() - a.getHeight() * 0.15f,
                              a.getWidth() * 0.27f,
                              a.getHeight() * 0.30f);
                break;
            }
            case 10: // Synth lead
            case 11: // Synth pad
            case 12: // Synth effects
            {
                juce::Path p;
                p.startNewSubPath(a.getX(), a.getCentreY());
                for (int i = 1; i <= 6; ++i)
                    p.lineTo(a.getX() + a.getWidth() * (float) i / 6.f,
                             a.getCentreY()
                                 + (i % 2 == 0 ? -1.f : 1.f)
                                       * a.getHeight() * 0.23f);
                g.strokePath(p, juce::PathStrokeType(2.4f));
                break;
            }
            case 13: // Ethnic
            {
                juce::Path p;
                p.startNewSubPath(a.getX(), a.getBottom());
                p.lineTo(a.getCentreX(), a.getY());
                p.lineTo(a.getRight(), a.getBottom());
                g.strokePath(p, juce::PathStrokeType(2.f));
                g.drawLine(a.getCentreX(), a.getY(), a.getCentreX(),
                           a.getBottom(), 1.2f);
                break;
            }
            case 14: // Percussion
            {
                g.fillEllipse(a.getX() + a.getWidth() * 0.12f,
                              a.getCentreY() - a.getHeight() * 0.28f,
                              a.getWidth() * 0.66f,
                              a.getHeight() * 0.58f);
                g.setColour(instui::bg);
                g.drawEllipse(a.getX() + a.getWidth() * 0.12f,
                              a.getCentreY() - a.getHeight() * 0.28f,
                              a.getWidth() * 0.66f,
                              a.getHeight() * 0.58f, 1.2f);
                g.setColour(accent);
                g.drawLine(a.getCentreX(), a.getCentreY(),
                           a.getRight(), a.getY() + 3.f, 2.f);
                g.drawLine(a.getCentreX(), a.getCentreY(),
                           a.getX() + 6.f, a.getY() + 3.f, 2.f);
                break;
            }
            default: // Sound effects
            {
                for (int i = 1; i <= 3; ++i)
                    g.drawEllipse(a.withSizeKeepingCentre(
                                      a.getWidth() * (float) i / 3.f,
                                      a.getHeight() * (float) i / 3.f),
                                  1.4f);
                break;
            }
        }
    }

    int program_ = 0;
};

class EnvelopeView : public juce::Component
{
public:
    explicit EnvelopeView(EzInstProcessor& proc) : proc_(proc) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(instui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto plot = r.reduced(12.f, 22.f);
        g.setColour(instui::line.withAlpha(0.45f));
        for (int i = 1; i < 4; ++i)
        {
            const float x = plot.getX() + plot.getWidth() * (float) i / 4.f;
            g.drawVerticalLine((int) x, plot.getY(), plot.getBottom());
        }

        const float attack = proc_.attackParam()->get();
        const float release = proc_.releaseParam()->get();
        const float attackFrac = juce::jlimit(
            0.04f, 0.42f, 0.04f + attack * 0.36f);
        const float releaseFrac = juce::jlimit(
            0.04f, 0.46f, 0.10f + ((release + 0.5f) / 2.5f) * 0.34f);

        const float x0 = plot.getX();
        const float x1 = plot.getRight();
        const float y0 = plot.getBottom();
        const float y1 = plot.getY() + 7.f;
        const float xa = x0 + plot.getWidth() * attackFrac;
        const float xr = x1 - plot.getWidth() * releaseFrac;

        juce::Path p;
        p.startNewSubPath(x0, y0);
        p.lineTo(xa, y1);
        p.lineTo(xr, y1);
        p.cubicTo(xr + (x1 - xr) * 0.40f, y1,
                  x1 - (x1 - xr) * 0.20f, y0, x1, y0);

        juce::Path fill(p);
        fill.lineTo(x1, y0);
        fill.closeSubPath();
        g.setColour(instui::coral.withAlpha(0.10f));
        g.fillPath(fill);
        g.setColour(instui::coral);
        g.strokePath(p, juce::PathStrokeType(
                           1.7f, juce::PathStrokeType::curved,
                           juce::PathStrokeType::rounded));

        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(8.5f).withStyle("Bold"));
        g.drawText("ATAQUE " + instTime(attack),
                   getLocalBounds().reduced(12, 3).removeFromTop(12),
                   juce::Justification::centredLeft);
        g.drawText("RELEASE " + instTime(release),
                   getLocalBounds().reduced(12, 3).removeFromTop(12),
                   juce::Justification::centredRight);
    }

private:
    EzInstProcessor& proc_;
};

class DynamicsView : public juce::Component
{
public:
    explicit DynamicsView(EzInstProcessor& proc) : proc_(proc) {}

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(instui::panel2);
        g.fillRoundedRectangle(r, 7.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(r, 7.f, 1.f);

        auto inner = r.reduced(14.f, 11.f);
        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(9.f).withStyle("Bold"));
        g.drawText(instText("DINÁMICA EN VIVO"),
                   inner.removeFromTop(16.f).toNearestInt(),
                   juce::Justification::centredLeft);

        const int note = proc_.lastNote();
        const int velocity = proc_.lastVelocity();
        auto noteLine = inner.removeFromTop(36.f);
        if (note >= 0)
        {
            g.setColour(instui::text);
            g.setFont(juce::FontOptions(25.f).withStyle("Bold"));
            g.drawText(juce::MidiMessage::getMidiNoteName(
                           note, true, true, 3),
                       noteLine.removeFromLeft(100.f).toNearestInt(),
                       juce::Justification::centredLeft);
            g.setColour(instui::mint);
            g.setFont(juce::FontOptions(12.f).withStyle("Bold"));
            g.drawText("VEL " + juce::String(velocity),
                       noteLine.toNearestInt(),
                       juce::Justification::centredRight);
        }
        else
        {
            g.setColour(instui::muted);
            g.setFont(juce::FontOptions(12.f));
            g.drawText(instText("Toca una nota para ver su dinámica"),
                       noteLine.toNearestInt(),
                       juce::Justification::centredLeft);
        }

        auto bar = inner.removeFromTop(18.f).reduced(0.f, 3.f);
        g.setColour(instui::panel3);
        g.fillRoundedRectangle(bar, 4.f);
        const float frac = juce::jlimit(0.f, 1.f, (float) velocity / 127.f);
        if (frac > 0.f)
        {
            auto fill = bar.withWidth(juce::jmax(4.f, bar.getWidth() * frac));
            juce::ColourGradient grad(instui::mint, bar.getX(), bar.getY(),
                                      instui::coral, bar.getRight(),
                                      bar.getY(), false);
            g.setGradientFill(grad);
            g.fillRoundedRectangle(fill, 4.f);
        }
        g.setColour(instui::line);
        for (int i = 1; i < 16; ++i)
            g.drawVerticalLine(
                (int) (bar.getX() + bar.getWidth() * (float) i / 16.f),
                bar.getY(), bar.getBottom());

        g.setColour(instui::muted);
        g.setFont(juce::FontOptions(8.5f));
        auto labels = inner.removeFromTop(14.f);
        g.drawText("0", labels.removeFromLeft(12.f).toNearestInt(),
                   juce::Justification::centredLeft);
        g.drawText("127", labels.toNearestInt(),
                   juce::Justification::centredRight);
    }

private:
    EzInstProcessor& proc_;
};

class PianoKeys : public juce::Component
{
public:
    explicit PianoKeys(EzInstProcessor& proc) : proc_(proc)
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
        constexpr int kLo = 36, kHi = 96;
        const int whiteCount = whiteKeysBelow(kHi + 1);
        const float ww = w / (float) whiteCount;
        const float bw = ww * 0.62f;

        g.setColour(instui::panel2);
        g.fillRoundedRectangle(getLocalBounds().toFloat(), 7.f);
        g.setColour(instui::line);
        g.drawRoundedRectangle(getLocalBounds().toFloat(), 7.f, 1.f);

        int wi = 0;
        for (int n = kLo; n <= kHi; ++n)
        {
            if (juce::MidiMessage::isMidiNoteBlack(n))
                continue;
            const auto base = n == previewing_ ? instui::gold
                                               : juce::Colour(0xffdfe6ec);
            const auto key = juce::Rectangle<float>(
                wi * ww + 0.5f, 8.f, ww - 1.f, h - 9.f);
            juce::ColourGradient grad(base.brighter(0.06f),
                                      key.getTopLeft(),
                                      base.darker(0.12f),
                                      key.getBottomLeft(), false);
            g.setGradientFill(grad);
            g.fillRoundedRectangle(key, 2.5f);
            g.setColour(instui::bg.withAlpha(0.55f));
            g.drawRoundedRectangle(key, 2.5f, 0.6f);
            if (n % 12 == 0)
            {
                g.setColour(instui::muted.darker(0.30f));
                g.setFont(juce::FontOptions(7.5f).withStyle("Bold"));
                g.drawText(juce::MidiMessage::getMidiNoteName(
                               n, true, true, 3),
                           (int) key.getX(), (int) key.getBottom() - 13,
                           (int) key.getWidth(), 11,
                           juce::Justification::centred);
            }
            ++wi;
        }

        for (int n = kLo; n <= kHi; ++n)
        {
            if (! juce::MidiMessage::isMidiNoteBlack(n))
                continue;
            const float x = (float) whiteKeysBelow(n) * ww - bw * 0.5f;
            const auto base = n == previewing_ ? instui::gold.darker(0.35f)
                                               : juce::Colour(0xff1b252d);
            const auto key = juce::Rectangle<float>(
                x, 8.f, bw, h * 0.60f);
            juce::ColourGradient grad(base.brighter(0.22f),
                                      key.getTopLeft(),
                                      base.darker(0.35f),
                                      key.getBottomLeft(), false);
            g.setGradientFill(grad);
            g.fillRoundedRectangle(key, 2.f);
            g.setColour(instui::bg.withAlpha(0.65f));
            g.drawRoundedRectangle(key, 2.f, 0.7f);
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
        constexpr int kLo = 36, kHi = 96;
        if (point.y < 8.f || point.y >= (float) getHeight())
            return -1;
        const int whiteCount = whiteKeysBelow(kHi + 1);
        const float ww = (float) getWidth() / (float) whiteCount;
        const float bw = ww * 0.62f;
        if (point.y < 8.f + (getHeight() - 9.f) * 0.60f)
        {
            for (int n = kLo; n <= kHi; ++n)
            {
                if (! juce::MidiMessage::isMidiNoteBlack(n))
                    continue;
                const float x = (float) whiteKeysBelow(n) * ww
                                - bw * 0.5f;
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

    EzInstProcessor& proc_;
    int previewing_ = -1;
};

class EzInstEditor : public juce::AudioProcessorEditor,
                     private juce::AudioProcessorParameter::Listener,
                     private juce::Timer
{
public:
    explicit EzInstEditor(EzInstProcessor& proc)
        : juce::AudioProcessorEditor(&proc), proc_(proc),
          browserCard_(instText("BIBLIOTECA"), instui::blue),
          instrumentCard_(instText("INSTRUMENTO"), instui::mint),
          soundCard_(instText("SONIDO"), instui::gold),
          dynamicsCard_(instText("DINÁMICA"), instui::mint),
          hero_(), env_(proc), dynamics_(proc), keys_(proc)
    {
        setLookAndFeel(&lookAndFeel_);
        setOpaque(true);
        setResizable(true, true);
        setResizeLimits(1000, 640, 1800, 1200);

        params_ = { proc_.program_, proc_.kit_, proc_.gainP_,
                    proc_.brightP_, proc_.attackP_, proc_.releaseP_ };
        for (auto* p : params_)
            p->addListener(this);

        brand_.setText(instText("EZINSTRUMENTS"), juce::dontSendNotification);
        brand_.setFont(juce::FontOptions(23.f).withStyle("Bold"));
        brand_.setColour(juce::Label::textColourId, instui::text);
        addAndMakeVisible(brand_);
        subtitle_.setText(
            instText("GENERAL MIDI  ·  CATÁLOGO Y REALISMO"),
            juce::dontSendNotification);
        subtitle_.setFont(juce::FontOptions(9.5f).withStyle("Bold"));
        subtitle_.setColour(juce::Label::textColourId, instui::gold);
        addAndMakeVisible(subtitle_);
        status_.setFont(juce::FontOptions(10.f).withStyle("Bold"));
        status_.setColour(juce::Label::textColourId, instui::mint);
        status_.setJustificationType(juce::Justification::centredRight);
        status_.setText(instText("128 PROGRAMAS  ·  16 FAMILIAS"),
                        juce::dontSendNotification);
        addAndMakeVisible(status_);

        for (auto* c : { &browserCard_, &instrumentCard_, &soundCard_,
                         &dynamicsCard_ })
            addAndMakeVisible(*c);

        search_.setFont(juce::FontOptions(11.5f));
        search_.setColour(juce::TextEditor::backgroundColourId,
                          instui::panel2);
        search_.setColour(juce::TextEditor::outlineColourId, instui::line);
        search_.setColour(juce::TextEditor::focusedOutlineColourId,
                          instui::blue);
        search_.setColour(juce::TextEditor::textColourId, instui::text);
        search_.setColour(juce::TextEditor::highlightColourId,
                          instui::blue.withAlpha(0.30f));
        search_.setTextToShowWhenEmpty(instText("Buscar instrumento…"),
                                       instui::muted);
        search_.onTextChange = [this] { refreshProgramRows(); };
        addAndMakeVisible(search_);

        familyBox_.addItemList(
            [] {
                juce::StringArray names;
                for (const auto& category : kCategories)
                    names.add(instText(category.name));
                return names;
            }(),
            1);
        familyBox_.setSelectedItemIndex(0, juce::dontSendNotification);
        familyBox_.onChange = [this] {
            if (search_.getText().isNotEmpty())
                search_.clear();
            refreshProgramRows();
        };
        addAndMakeVisible(familyBox_);

        familyLabel_.setText(instText("FAMILIA"),
                             juce::dontSendNotification);
        programLabel_.setText(instText("PROGRAMAS"),
                              juce::dontSendNotification);
        for (auto* label : { &familyLabel_, &programLabel_ })
        {
            label->setFont(juce::FontOptions(8.5f).withStyle("Bold"));
            label->setColour(juce::Label::textColourId, instui::muted);
            addAndMakeVisible(*label);
        }
        infoLabel_.setFont(juce::FontOptions(8.5f));
        infoLabel_.setColour(juce::Label::textColourId, instui::muted);
        addAndMakeVisible(infoLabel_);

        programList_.setModel(&programModel_);
        programList_.setRowHeight(22);
        programList_.setColour(juce::ListBox::backgroundColourId,
                               juce::Colours::transparentBlack);
        programList_.setColour(juce::ListBox::outlineColourId, instui::line);
        programList_.setOutlineThickness(1);
        programModel_.editor = this;
        addAndMakeVisible(programList_);

        kit_.setButtonText(instText("KIT DE PERCUSIÓN"));
        kit_.onClick = [this] {
            auto* p = proc_.kit_;
            p->setValueNotifyingHost(
                p->convertTo0to1(kit_.getToggleState() ? 1.f : 0.f));
        };
        addAndMakeVisible(kit_);

        addAndMakeVisible(hero_);
        addAndMakeVisible(env_);
        addAndMakeVisible(dynamics_);
        addAndMakeVisible(keys_);

        setupKnob(levelKnob_, instText("NIVEL"), instui::mint,
                  proc_.gainP_, 0, "",
                  [](double v) {
                      return juce::String(juce::roundToInt(
                                 juce::jlimit(0.0, 2.0, v) / 2.0 * 100.0))
                             + " %";
                  });
        setupKnob(brightKnob_, instText("BRILLO"), instui::gold,
                  proc_.brightP_, 0, " st",
                  [](double v) { return juce::String(v / 100.0, 1) + " st"; });
        setupKnob(atkKnob_, instText("ATAQUE"), instui::coral,
                  proc_.attackP_, 0, "",
                  [](double v) { return instTime((float) v); });
        setupKnob(relKnob_, instText("RELEASE"), instui::coral,
                  proc_.releaseP_, 0, "",
                  [](double v) { return instTime((float) v); });

        hints_.setFont(juce::FontOptions(8.5f));
        hints_.setColour(juce::Label::textColourId, instui::muted);
        hints_.setText(instText(
                           "BEND ±2 st  ·  CC7/CC11  ·  LA DINÁMICA "
                           "DEPENDE DE LA VELOCIDAD"),
                       juce::dontSendNotification);
        addAndMakeVisible(hints_);

        refreshProgramRows();
        updateFromParam();
        startTimerHz(30);
        setSize(1120, 720);
    }

    ~EzInstEditor() override
    {
        stopTimer();
        for (auto* p : params_)
            p->removeListener(this);
        setLookAndFeel(nullptr);
    }

    void parameterValueChanged(int, float) override
    {
        juce::Component::SafePointer<EzInstEditor> safe(this);
        juce::MessageManager::callAsync([safe] {
            if (safe != nullptr)
                safe->updateFromParam();
        });
    }
    void parameterGestureChanged(int, bool) override {}

    void timerCallback() override
    {
        refreshSoundFontHint();
        dynamics_.repaint();
        env_.repaint();
        keys_.repaint();
    }

    // Footer line: which SoundFont and preset are actually sounding.
    void refreshSoundFontHint()
    {
        const auto sf = proc_.loadedSoundFontLabel();
        const auto preset = proc_.loadedPresetName();
        juce::String text = sf.isEmpty()
                                ? instText("SIN SOUNDFONT")
                                : instText("SOUNDFONT: ") + sf;
        if (preset.isNotEmpty())
            text += instText("  ·  PRESET: ") + preset;
        text += instText("  ·  BEND ±2 st  ·  CC7/CC11");
        if (hints_.getText() != text)
            hints_.setText(text, juce::dontSendNotification);
    }

    void paint(juce::Graphics& g) override
    {
        juce::ColourGradient gradient(instui::bg, 0.f, 0.f,
                                      instui::bg.brighter(0.22f),
                                      (float) getWidth(),
                                      (float) getHeight(), false);
        g.setGradientFill(gradient);
        g.fillAll();
        g.setColour(instui::gold.withAlpha(0.035f));
        g.fillEllipse((float) getWidth() * 0.62f, -150.f, 520.f, 300.f);

        auto header = getLocalBounds().removeFromTop(66);
        g.setColour(instui::line);
        g.drawHorizontalLine(header.getBottom() - 1,
                             (float) header.getX() + 14.f,
                             (float) header.getRight() - 14.f);
        g.setColour(instui::gold);
        g.fillRoundedRectangle(16.f, 62.f, 44.f, 2.f, 1.f);
    }

    void resized() override
    {
        auto area = getLocalBounds();
        auto header = area.removeFromTop(66);
        auto brandArea = header.removeFromLeft(340).reduced(16, 9);
        brand_.setBounds(brandArea.removeFromTop(27));
        subtitle_.setBounds(brandArea);
        status_.setBounds(header.removeFromRight(260).reduced(10, 10));

        auto footer = area.removeFromBottom(24);
        hints_.setBounds(footer.reduced(16, 0));
        auto keyboard = area.removeFromBottom(
            juce::jlimit(96, 124, (int) (getHeight() * 0.16f)));
        keys_.setBounds(keyboard.reduced(14, 7));

        auto main = area.reduced(14, 7);
        const int leftW = juce::jlimit(280, 344,
                                       (int) (getWidth() * 0.285f));
        const int rightW = juce::jlimit(250, 304,
                                        (int) (getWidth() * 0.255f));
        browserCard_.setBounds(main.removeFromLeft(leftW));
        main.removeFromLeft(10);
        soundCard_.setBounds(main.removeFromRight(rightW));
        main.removeFromRight(10);
        auto center = main;
        const int topH = juce::jlimit(
            238, 300, (int) (center.getHeight() * 0.57f));
        instrumentCard_.setBounds(center.removeFromTop(topH));
        center.removeFromTop(10);
        dynamicsCard_.setBounds(center);

        layoutBrowser();
        layoutSound();
        layoutInstrument();
        layoutDynamics();
    }

private:
    void setupKnob(InstKnob& knob, const juce::String& title,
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

    void layoutBrowser()
    {
        auto inner = browserCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        search_.setBounds(inner.removeFromTop(28));
        inner.removeFromTop(6);
        familyLabel_.setBounds(inner.removeFromTop(12));
        familyBox_.setBounds(inner.removeFromTop(27));
        inner.removeFromTop(6);
        programLabel_.setBounds(inner.removeFromTop(12));
        infoLabel_.setBounds(inner.removeFromBottom(14));
        kit_.setBounds(inner.removeFromBottom(25));
        inner.removeFromBottom(5);
        programList_.setBounds(inner);
    }

    void layoutSound()
    {
        auto inner = soundCard_.getBounds().reduced(13);
        inner.removeFromTop(24);
        env_.setBounds(inner.removeFromTop(
            juce::jlimit(94, 116, (int) (inner.getHeight() * 0.24f))));
        inner.removeFromTop(8);
        const int knobH = juce::jmax(64, inner.getHeight() / 4);
        for (auto* knob : { &levelKnob_, &brightKnob_, &atkKnob_, &relKnob_ })
        {
            knob->setBounds(inner.removeFromTop(knobH));
            inner.removeFromTop(2);
        }
    }

    void layoutInstrument()
    {
        hero_.setBounds(instrumentCard_.getBounds().reduced(13)
                            .withTrimmedTop(24));
    }

    void layoutDynamics()
    {
        dynamics_.setBounds(dynamicsCard_.getBounds().reduced(13)
                                .withTrimmedTop(24));
    }

    void refreshProgramRows()
    {
        rows_.clear();
        const auto query = search_.getText().trim();
        if (query.isNotEmpty())
        {
            for (int i = 0; i < 128; ++i)
                if (juce::String(kProgramNames[i]).containsIgnoreCase(query))
                    rows_.push_back(i);
            infoLabel_.setText(
                juce::String((int) rows_.size()) + instText(" RESULTADOS"),
                juce::dontSendNotification);
        }
        else
        {
            const int cat = juce::jlimit(0, 15,
                                          familyBox_.getSelectedItemIndex());
            for (int i = cat * 8; i < cat * 8 + 8; ++i)
                rows_.push_back(i);
            infoLabel_.setText(
                instText("8 PROGRAMAS  ·  ")
                    + instText(kCategories[cat].name),
                juce::dontSendNotification);
        }
        programList_.updateContent();
        syncProgramSelection();
    }

    void syncProgramSelection()
    {
        const int program = proc_.program_->getIndex();
        int row = -1;
        for (int i = 0; i < (int) rows_.size(); ++i)
            if (rows_[(size_t) i] == program)
            {
                row = i;
                break;
            }
        if (row >= 0)
        {
            if (programList_.getSelectedRow() != row)
                programList_.selectRow(row, true, true);
        }
        else
        {
            programList_.deselectAllRows();
        }
        programList_.repaint();
    }

    void chooseProgram(int programIndex)
    {
        auto* p = proc_.program_;
        p->setValueNotifyingHost(
            p->convertTo0to1((float) juce::jlimit(0, 127, programIndex)));
    }

    void updateFromParam()
    {
        const int program = proc_.program_->getIndex();
        hero_.setProgram(program);
        kit_.setToggleState(proc_.kit_->get(), juce::dontSendNotification);
        levelKnob_.setValue(proc_.gainP_->get(), false);
        brightKnob_.setValue(proc_.brightP_->get(), false);
        atkKnob_.setValue(proc_.attackP_->get(), false);
        relKnob_.setValue(proc_.releaseP_->get(), false);

        const int cat = juce::jlimit(0, 15, program / 8);
        const bool catChanged = familyBox_.getSelectedItemIndex() != cat;
        if (catChanged)
            familyBox_.setSelectedItemIndex(cat, juce::dontSendNotification);
        if (search_.getText().isEmpty() && catChanged)
            refreshProgramRows();
        else
            syncProgramSelection();
        programList_.repaint();
        env_.repaint();
        refreshSoundFontHint();
    }

    struct ProgramModel : juce::ListBoxModel
    {
        EzInstEditor* editor = nullptr;

        int getNumRows() override
        {
            return editor != nullptr ? (int) editor->rows_.size() : 0;
        }

        void paintListBoxItem(int row, juce::Graphics& g, int w, int h,
                              bool selected) override
        {
            if (editor == nullptr || row >= (int) editor->rows_.size())
                return;
            const int program = editor->rows_[(size_t) row];
            if (selected)
            {
                g.setColour(instui::blue.withAlpha(0.24f));
                g.fillRect(0, 0, w, h);
                g.setColour(instui::blue);
                g.fillRect(0, 0, 3, h);
            }
            g.setColour(selected ? instui::text : instui::muted);
            g.setFont(juce::FontOptions(11.f));
            g.drawText(juce::String(program + 1).paddedLeft('0', 3)
                           + "   " + kProgramNames[program],
                       10, 0, w - 12, h,
                       juce::Justification::centredLeft);
        }

        void selectedRowsChanged(int row) override
        {
            if (editor == nullptr || row < 0
                || row >= (int) editor->rows_.size())
                return;
            editor->chooseProgram(editor->rows_[(size_t) row]);
        }
    } programModel_;

    EzInstProcessor& proc_;
    InstLookAndFeel lookAndFeel_;
    InstCard browserCard_, instrumentCard_, soundCard_, dynamicsCard_;
    juce::Label brand_, subtitle_, status_, hints_;
    juce::Label familyLabel_, programLabel_, infoLabel_;
    juce::TextEditor search_;
    juce::ComboBox familyBox_;
    juce::ListBox programList_;
    juce::ToggleButton kit_;
    InstrumentHero hero_;
    EnvelopeView env_;
    DynamicsView dynamics_;
    PianoKeys keys_;
    InstKnob levelKnob_, brightKnob_, atkKnob_, relKnob_;
    std::vector<int> rows_;
    std::vector<juce::AudioProcessorParameter*> params_;
};

} // namespace

// Editor needs access to the internal rows machinery — defined out of line
// so the editor class can follow the processor.
juce::AudioProcessorEditor* EzInstProcessor::createEditor()
{
    return new EzInstEditor(*this);
}

juce::StringArray programNames() { return programChoices(); }

juce::AudioProcessor* create() { return new EzInstProcessor(); }

} // namespace ezinst
