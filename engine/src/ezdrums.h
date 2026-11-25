// EZDrums — built-in hybrid drum machine instrument. Eight synthesized
// character kits plus user sample kits (stereo, velocity layers and
// round-robin variants), 16 performance lanes, a bank of preset patterns
// across styles, project-tempo-locked looping with swing, accents and
// humanisation. The generated MIDI is exposed to the host: with the track
// armed (R), recording writes the pattern into a REAL DAW MIDI clip, while
// the editor can also render the current groove to a WAV loop.
#pragma once

#include <juce_audio_processors/juce_audio_processors.h>

namespace ezdrums {

juce::AudioProcessor* create();

// Factory and user sample-kit names offered by the instrument, for menus and
// the AI arranger's instrument catalog.
juce::StringArray availableKitNames();

// Test hooks used by the CLI/editor smoke tests. Safe to ignore in
// production code.
void setEditorPageForTest(juce::AudioProcessorEditor* editor, int page);
bool renderLoopForTest(juce::AudioProcessor* processor, const juce::File& file,
                       int loops, double bpm, juce::String& error);
juce::StringArray laneSourcesForTest(juce::AudioProcessor* processor);
bool loadLaneSampleForTest(juce::AudioProcessor* processor, int lane,
                           const juce::File& file, juce::String& error);
juce::File sampleLibraryFolderForTest(juce::AudioProcessor* processor);

// A processor that COMPOSES its own MIDI (drum patterns) exposes it here:
// the host drains what the plugin "performed" this block and, while the
// transport records an armed track, writes it into the track's MIDI take.
class MidiGenerator
{
public:
    virtual ~MidiGenerator() = default;
    // Called once per processBlock ON THE SAME AUDIO THREAD, right after
    // processBlock: hand over the events this plugin generated.
    virtual void drainGeneratedMidi(juce::MidiBuffer& out) = 0;
};

} // namespace ezdrums
