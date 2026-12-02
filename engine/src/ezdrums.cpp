// EZDrums 2 — hybrid drum machine. See ezdrums.h for the mission brief.
//
// Design notes:
//  · 16 performance lanes: eight original GM lanes plus rim, pedal hat,
//    mid/high toms, splash, china, cowbell and shaker. Patterns keep the
//    original nine rows, so every old project still sounds identical.
//  · Sound sources: eight synthesized character kits AND user sample kits.
//    Sample kits may be as deep as the library: stereo files, five velocity
//    layers (Softest..Hardest) and any number of round-robin variants.
//  · Every lane can also load its own WAV/AIFF/FLAC/OGG, either from the
//    EZMusicProduction sound library or from any folder on disk. Samples
//    are decoded on the message thread and swapped into the audio thread
//    through shared ownership (no lock is held while a file is read).
//  · The sequencer is sample-locked to the host transport through the
//    standard AudioPlayHead (bpm, time signature, position), supports
//    swing, accents and humanisation, and loops 2-bar presets correctly.
//  · Every note the machine performs is handed to the host through
//    MidiGenerator::drainGeneratedMidi. An armed track records a normal,
//    piano-roll-editable MIDI clip. The editor can also render the current
//    groove to a WAV loop in the platform Exports folder.
#include "ezdrums.h"

#include <juce_audio_formats/juce_audio_formats.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <utility>
#include <vector>

namespace ezdrums {
namespace {

static juce::String u8(const char* s) { return juce::String::fromUTF8(s); }

// ---- Lanes -----------------------------------------------------------------
// The first nine lanes are the original pattern rows and GM notes. Do not
// reorder them: old projects, AI arrangements and recorded clips depend on it.
enum Lane
{
    kKick = 0,
    kSnare,
    kClap,
    kHatClosed,
    kHatOpen,
    kTomLow,
    kTomHigh,
    kRide,
    kCrash,
    kRim,
    kHatPedal,
    kTomMid,
    kSplash,
    kChina,
    kCowbell,
    kShaker,
    kLaneCount
};

struct LaneInfo
{
    const char* name;
    const char* shortName;
    std::uint8_t note;
};

constexpr LaneInfo kLanes[kLaneCount] = {
    { "Bombo",       "KICK",  36 },
    { "Caja",        "SNARE", 38 },
    { "Palmas",      "CLAP",  39 },
    { "HH cerrado",  "CH",    42 },
    { "HH abierto",  "OH",    46 },
    { "Tom grave",   "TOM L", 41 },
    { "Tom agudo",   "TOM H", 48 },
    { "Ride",        "RIDE",  51 },
    { "Crash",       "CRASH", 49 },
    { "Rimshot",     "RIM",   37 },
    { "HH pedal",    "PED",   44 },
    { "Tom medio",   "TOM M", 45 },
    { "Splash",      "SPL",   55 },
    { "China",       "CHINA", 52 },
    { "Cowbell",     "BELL",  56 },
    { "Shaker",      "SHAKE", 82 },
};

constexpr int kOriginalLaneCount = 9;

int laneForNote(const int note)
{
    for (int i = 0; i < kLaneCount; ++i)
        if (kLanes[i].note == note)
            return i;
    return -1;
}

juce::String laneName(const int lane)
{
    if (lane < 0 || lane >= kLaneCount)
        return {};
    return u8(kLanes[lane].name);
}

// ---- Synth kits -------------------------------------------------------------
// tune in semitones, decay scale (1 = natural), tone 0..1 (dark..bright),
// drive = saturation amount per kit (the kit CHARACTER, not a trim).
struct DrumTuning
{
    float tune, decay, tone;
};

struct Kit
{
    const char* name;
    DrumTuning d[kLaneCount];
    float drive;   // 1 = clean, up to ~4 = crushed
    float click;   // transient click amount on kick/snare
};

// The kits must sound WILDLY different, not like EQ presets of one kit.
constexpr Kit kKits[] = {
    { "808 Clásica",
      { { 0.f, 1.35f, 0.30f }, { 0.f, 1.0f, 0.35f }, { 0.f, 0.9f, 0.5f },
        { 0.f, 1.0f, 0.65f }, { 0.f, 1.1f, 0.65f }, { -1.f, 1.3f, 0.30f },
        { 0.f, 1.2f, 0.35f }, { 0.f, 1.0f, 0.5f }, { 0.f, 1.2f, 0.4f } },
      1.6f, 0.4f },
    { "909",
      { { +1.f, 0.55f, 0.95f }, { +1.f, 0.5f, 1.0f }, { 0.f, 0.7f, 0.85f },
        { +1.f, 0.6f, 1.0f }, { +1.f, 0.7f, 1.0f }, { 0.f, 0.6f, 0.7f },
        { +1.f, 0.6f, 0.75f }, { 0.f, 0.6f, 0.85f }, { 0.f, 0.7f, 0.8f } },
      2.4f, 1.0f },
    { "Acústica",
      { { -3.f, 1.8f, 0.18f }, { -1.f, 1.5f, 0.3f }, { 0.f, 1.2f, 0.35f },
        { -1.f, 1.5f, 0.4f }, { -1.f, 1.6f, 0.45f }, { -4.f, 1.9f, 0.25f },
        { -2.f, 1.7f, 0.3f }, { -1.f, 1.4f, 0.4f }, { -1.f, 1.8f, 0.35f } },
      1.2f, 0.15f },
    { "LoFi",
      { { +2.f, 0.7f, 0.08f }, { +1.f, 0.6f, 0.10f }, { +1.f, 0.55f, 0.15f },
        { +2.f, 0.45f, 0.12f }, { +2.f, 0.5f, 0.15f }, { 0.f, 0.7f, 0.1f },
        { +1.f, 0.7f, 0.12f }, { +1.f, 0.6f, 0.2f }, { +1.f, 0.7f, 0.15f } },
      3.5f, 0.2f },
    { "Trap 808",
      { { -5.f, 2.6f, 0.15f }, { -6.f, 0.45f, 0.15f }, { 0.f, 0.9f, 0.5f },
        { +2.f, 0.45f, 1.0f }, { +2.f, 0.5f, 0.95f }, { -7.f, 1.5f, 0.2f },
        { -5.f, 1.3f, 0.25f }, { 0.f, 0.6f, 0.85f }, { 0.f, 1.0f, 0.5f } },
      2.0f, 0.3f },
    { "SynthWave",
      { { 0.f, 1.0f, 0.6f }, { 0.f, 0.45f, 0.9f }, { 0.f, 0.55f, 0.9f },
        { 0.f, 0.7f, 0.8f }, { 0.f, 1.3f, 0.85f }, { -1.f, 0.7f, 0.5f },
        { 0.f, 0.7f, 0.55f }, { 0.f, 0.9f, 0.75f }, { 0.f, 1.6f, 0.7f } },
      2.2f, 0.8f },
    { "Jazz",
      { { -2.f, 0.6f, 0.15f }, { -1.f, 0.4f, 0.08f }, { -1.f, 0.5f, 0.25f },
        { -1.f, 0.5f, 0.35f }, { -1.f, 0.6f, 0.4f }, { -2.f, 0.6f, 0.2f },
        { -1.f, 0.6f, 0.25f }, { +2.f, 1.0f, 0.95f }, { 0.f, 1.4f, 0.45f } },
      1.1f, 0.05f },
    { "Latina",
      { { -4.f, 0.6f, 0.2f }, { +4.f, 0.22f, 0.1f }, { 0.f, 0.6f, 0.45f },
        { 0.f, 0.5f, 0.5f }, { 0.f, 0.7f, 0.55f }, { +5.f, 0.7f, 0.5f },
        { +6.f, 0.6f, 0.55f }, { 0.f, 0.8f, 0.6f }, { 0.f, 1.0f, 0.5f } },
      1.8f, 0.25f },
};
constexpr int kKitCount = (int) (sizeof(kKits) / sizeof(kKits[0]));

// The extra lanes reuse the character of their closest original voice.
constexpr int kExtraLaneTuning[kLaneCount] = {
    0, 1, 2, 3, 4, 5, 6, 7, 8, 1, 3, 5, 8, 8, 7, 3
};

const DrumTuning& tuningFor(const Kit& kit, const int lane)
{
    const int mapped = (lane < kOriginalLaneCount) ? lane
                                                   : kExtraLaneTuning[juce::jlimit(
                                                         0, kLaneCount - 1, lane)];
    return kit.d[juce::jlimit(0, kOriginalLaneCount - 1, mapped)];
}

// Default pan for each performance lane.
constexpr float kLanePan[kLaneCount] = {
    0.f, 0.00f, 0.12f, -0.28f, -0.24f, -0.12f, 0.12f, 0.30f, -0.42f,
    0.26f, -0.30f, -0.05f, 0.38f, -0.36f, 0.22f, -0.18f
};

// ---- Patterns ---------------------------------------------------------------
constexpr int kMaxSteps = 32;

struct Pattern
{
    const char* name;
    int num, den; // native time signature
    const char* rows[kOriginalLaneCount]; // K/S/C/H/O/L/T/R/X
    int kit = 0; // native synth palette (new patterns only)
    const char* category = nullptr; // nullptr = inferred from the name
};

// One solid bar per style; 'o' = ghost/quiet hit. The original patterns keep
// their exact rows and kit indices. New patterns are appended below, so old
// project indices stay compatible.
constexpr Pattern kPatterns[] = {
    { "Rock 1", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "x..............." } },
    { "Rock 2", 4, 4,
      { "x..x....x..x....", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Rock half", 4, 4,
      { "x.......x.......", "........x.......", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Pop 1", 4, 4,
      { "x...x...x...x...", "....x.......x...", "....x.......x...",
        "..x...x...x...x.", "", "", "", "", "" } },
    { "Pop 2", 4, 4,
      { "x.....x.x.......", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Metal 1", 4, 4,
      { "x.x.x.x.x.x.x.x.", "....x.......x...", "", "", "", "", "",
        "x.x.x.x.x.x.x.x.", "" } },
    { "Metal blast", 4, 4,
      { "x.x.x.x.x.x.x.x.", "..x...x...x...x.", "", "", "", "", "",
        "x.x.x.x.x.x.x.x.", "" } },
    { "Hip-Hop 1", 4, 4,
      { "x......x..x.....", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "" } },
    { "Boom Bap", 4, 4,
      { "x.......x..x....", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "House 1", 4, 4,
      { "x...x...x...x...", "", "....x.......x...", "x.x.x.x.x.x.x.x.",
        "....x.......x...", "", "", "", "" } },
    { "House 2", 4, 4,
      { "x...x...x...x...", "", "....x.......x...", "..x...x...x...x.",
        "", "", "", "", "" } },
    { "Funk 1", 4, 4,
      { "x..x..x...x.....", "....x..o....x..o", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Funk 2", 4, 4,
      { "x.....x...x..x..", "..x.x...x.x.....", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Bossa", 4, 4,
      { "x..x....x..x....", "", "...x..x.....x..x", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Son clave", 4, 4,
      { "x..x....x...x...", "", "x..x.....x..x...", "", "", "", "", "",
        "" } },
    { "Jazz ride", 4, 4,
      { "x.......x.......", "....o......x..o.", "", "",
        "....x.......x...", "", "", "x.x.x.x.x.x.x.x.", "" } },
    { "Valse 3/4", 3, 4,
      { "x...x...x...", "....x...x...", "", "x.x.x.x.x.x.", "", "",
        "", "", "" } },
    { "6/8 lento", 6, 8,
      { "x..x..x..x..", "....x.....x.", "", "x...x...x...", "", "",
        "", "", "" } },
    { "5/4 take five", 5, 4,
      { "x...x...x...x...x...", "....x.......x...x...",
        "", "x.x.x.x.x.x.x.x.x.x.", "", "", "", "", "" } },

    // ---- Bases para MONTAR canciones: verse/chorus/fill, sitio para bajo
    // y voz. Grooves simples, dos compases donde el fill cierra la frase.

    { "Balada verse", 4, 4,
      { "x.......x.......", "........x.......", "", "..x...x...x...x.",
        "", "", "", "", "" } },
    { "Balada chorus", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "x..............." } },
    { "Balada 2 comp", 4, 4,
      { "x.......x.......x.......x...x...", "........x...............x...x..o",
        "", "..x...x...x...x...x.x.x.x.x.x.x.", "", "", "", "",
        "" } },
    { "Pop verse", 4, 4,
      { "x.....x.x.......", "....x.......x...", "", "..x...x...x...x.",
        "", "", "", "", "" } },
    { "Pop chorus", 4, 4,
      { "x...x...x...x...", "....x.......x...", "....x.......x...",
        "..x...x...x...x.", "......x.........", "", "", "",
        "x..............." } },
    { "Pop fill", 4, 4,
      { "x...x...x...x...", "....x.......x.xo", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "..............x.", "" } },
    { "Dembow", 4, 4,
      { "x..x..x..x..x...", "..x..x....x..x..", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Dembow chorus", 4, 4,
      { "x..x..x..x..x...", "..x..x....x..x..", "....x.......x...",
        "x.x.x.x.x.x.x.x.", "......x.......x.", "", "", "",
        "x..............." } },
    { "Trap 1", 4, 4,
      { "x.....x...x.....", "........x.......", "", "xxxxxxxxxxxxxxxx",
        "......x.......x.", "", "", "", "" } },
    { "Trap 2 comp", 4, 4,
      { "x.....x...x.....x.......x.......", "........x..............x......o",
        "", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", "......x.......x.",
        "", "", "", "" } },
    { "Disco", 4, 4,
      { "x...x...x...x...", "", "....x.......x...", "o.o.o.o.o.o.o.o.",
        "..x...x...x...x.", "", "", "", "" } },
    { "Funk 3", 4, 4,
      { "x..x....x..x..o.", "....x..o..x.x..o", "", "x.xox.xox.xox.xo",
        "", "", "", "", "" } },
    { "Rock verse", 4, 4,
      { "x.....x.........", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Rock chorus 2comp", 4, 4,
      { "x...x...x...x...x...x...x...x...", "....x.......x.......x.....x.x.o",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "", "", "",
        "..............x.", "x..............." } },
    { "Tom fill", 4, 4,
      { "x...............", "x...............", "", "x.x.x.x.x.x.....",
        "", "............x.x.", "..............xx", "", "" } },
    { "Train beat", 4, 4,
      { "x...x...x...x...", "o..x.o...o.x.o..", "", "x...x...x...x...",
        "", "", "", "", "" } },
    { "Ska", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "",
        "..x...x...x...x.", "", "", "", "" } },
    { "SynthWave 1", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "x..............." } },
    { "SynthWave 2comp", 4, 4,
      { "x...x...x...x...x...x...x...x...", "....x.......x.......x.....x.x.o",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "", "", "",
        "", "x...........x..." } },
    { "Cumbia", 4, 4,
      { "x..x..x.....x...", "....x.......x...", "", "xxxxxxxxxxxxxxxx",
        "", "", "", "", "" } },
    { "Samba lite", 4, 4,
      { "..x...x...x...x.", "....x.......x...", "..x.x...x.x...x.",
        "xxxxxxxxxxxxxxxx", "", "", "", "", "" } },
    { "Bolero", 4, 4,
      { "x.......x.......", "....x.......x..o", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" } },
    { "Rumba", 4, 4,
      { "x..x....x..x....", "", "x..x....x..x..o.", "o.o.o.o.o.o.o.o.",
        "", "", "", "", "" } },
    { "Neo-soul 2comp", 4, 4,
      { "x.....x...x.....x.......x..x....", "....x......o.x..o..........o.x..",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "", "", "", "" } },
    { "Jazz 2comp", 4, 4,
      { "x.......x.......x.......x......x", "....o......x..o.............o...",
        "", "", "....x.......x...", "", "",
        "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "" } },
    { "House build 2comp", 4, 4,
      { "x...x...x...x...x...x...x...x...", "", "....x.......x...x...x.......x.xo",
        "x.x.x.x.x.x.x.x.x.x.x.x.xxxxxxxx", "....x.......x...x...x...x...x.x.",
        "", "", "", "" } },
    { "Half-time drop", 4, 4,
      { "x.....x.....x...", "........x.......", "", "xxxxxxxxxxxxxxxx",
        "", "", "", "", "x..............." } },
    { "Balada 6/8", 6, 8,
      { "x...x...x...", "....x.....x.", "", "x.x.x.x.x.x.", "", "",
        "", "", "" } },
    { "Downbeat solo", 4, 4,
      { "x...............", "", "", "x...............", "", "", "", "",
        "" } },

    // ---- Modern styles / 2-bar variations ---------------------------------
    { "Afrobeat 1", 4, 4,
      { "x..x..x...x..x..", "..x..x....x..x..", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "" }, 7, "Latin" },
    { "Afrobeat 2comp", 4, 4,
      { "x..x..x...x..x..x..x..x...x..x..", "..x..x....x..x....x..x....x..x..",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "......x.......x.",
        "", "", "", "" }, 7, "Latin" },
    { "Reggaeton", 4, 4,
      { "x..x..x...x.....", "..x..x....x..x..", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 7, "Latin" },
    { "Reggaeton 2comp", 4, 4,
      { "x..x..x...x......x..x..x...x....", "..x..x....x..x....x..x....x..x..",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "", "", "", "",
        "" }, 7, "Latin" },
    { "Dembow pop", 4, 4,
      { "x..x..x..x..x...", "..x..x....x..x..", "....x.......x...",
        "x.x.x.x.x.x.x.x.", "......x.......x.", "", "", "", "" }, 7, "Latin" },
    { "Drill", 4, 4,
      { "x.....x...x.....", "........x.......", "", "xxxxxxxxxxxxxxxx",
        "......x.......x.", "", "", "", "" }, 4, "Hip-Hop" },
    { "Drill 2comp", 4, 4,
      { "x.....x...x.....x.......x.......", "........x..............x......o",
        "", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", "......x.......x.",
        "", "", "", "" }, 4, "Hip-Hop" },
    { "Phonk", 4, 4,
      { "x.....x.....x...", "........x.......", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "x..............." }, 4, "Hip-Hop" },
    { "Jersey club", 4, 4,
      { "x...x...x...x...", "....x...x...x...", "....x...x...x...",
        "..x...x...x...x.", "", "", "", "", "" }, 1, "Electronic" },
    { "Breakbeat", 4, 4,
      { "x.....x...x.....", "....x..x..x.....", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 1, "Electronic" },
    { "Amen break", 4, 4,
      { "x.....x...x.....x.....x...x.....", "....x..x..x........x.x..x..x....",
        "", "x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.x.", "", "", "", "",
        "" }, 1, "Electronic" },
    { "Jungle", 4, 4,
      { "x.....x...x.....", "....x..x..x.....", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 1, "Electronic" },
    { "Drum & Bass", 4, 4,
      { "x.....x...x.....", "....x..x..x.....", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 1, "Electronic" },
    { "Techno 4/4", 4, 4,
      { "x...x...x...x...", "", "....x.......x...", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 1, "Electronic" },
    { "Hard techno", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "xxxxxxxxxxxxxxxx",
        "", "", "", "", "" }, 1, "Electronic" },
    { "Garage 2-step", 4, 4,
      { "x.....x...x.....", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "" }, 1, "Electronic" },
    { "Amapiano", 4, 4,
      { "x.....x...x.....", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "" }, 1, "Electronic" },
    { "Afro house", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "" }, 1, "Electronic" },
    { "Bachata", 4, 4,
      { "x..x..x...x.....", "..x..x....x..x..", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 7, "Latin" },
    { "Merengue", 4, 4,
      { "x..x..x...x.....", "..x..x....x..x..", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 7, "Latin" },
    { "Blues shuffle", 4, 4,
      { "x.......x.......", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 6, "Funk/Soul" },
    { "Motown", 4, 4,
      { "x.......x.......", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 6, "Funk/Soul" },
    { "Stadium rock", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "x..............." }, 2, "Rock" },
    { "Pop punk", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "......x.......x.", "", "", "", "x..............." }, 1, "Rock" },
    { "Half-time ballad", 4, 4,
      { "x.......x.......", "........x.......", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 2, "Rock" },
    { "Marcha", 4, 4,
      { "x...x...x...x...", "....x.......x...", "", "x.x.x.x.x.x.x.x.",
        "", "", "", "", "" }, 2, "Latin" },
};
constexpr int kPatternCount =
    (int) (sizeof(kPatterns) / sizeof(kPatterns[0]));

// The original patterns carry their palette in this hand-tuned table. New
// patterns carry it in the Pattern::kit field.
constexpr int kPatternKit[] = { 2, 2, 2, 1, 1, 2, 2, 0, 0, 1, 1, 0, 0, 7, 7, 6, 0, 0, 6, 0, 1, 0, 1, 1, 1, 7, 7, 4, 4, 1, 0, 2, 2, 2, 2, 2, 5, 5, 7, 7, 0, 7, 0, 6, 1, 4, 0, 0 };
constexpr int kLegacyPatternCount =
    (int) (sizeof(kPatternKit) / sizeof(kPatternKit[0]));

inline int stepsPerBar(const int num, const int den)
{
    return juce::jlimit(4, kMaxSteps, num * 16 / den);
}

inline int rowLength(const char* row)
{
    return row == nullptr ? 0 : (int) std::strlen(row);
}

inline int patternLength(const Pattern& p)
{
    int n = 0;
    for (const auto* row : p.rows)
        n = juce::jmax(n, rowLength(row));
    return juce::jlimit(1, kMaxSteps, n > 0 ? n : stepsPerBar(p.num, p.den));
}

inline int patternKitIndex(const int index)
{
    if (index < 0 || index >= kPatternCount)
        return 0;
    if (index < kLegacyPatternCount)
        return kPatternKit[index];
    return kPatterns[index].kit;
}

inline juce::String inferredCategory(const juce::String& rawName)
{
    const auto n = rawName.toLowerCase();
    if (n.contains("metal")) return "Metal";
    if (n.contains("rock")) return "Rock";
    if (n.contains("pop punk")) return "Rock";
    if (n.contains("pop")) return "Pop";
    if (n.contains("balada") || n.contains("ballad")) return "Ballad";
    if (n.contains("trap") || n.contains("hip-hop")
        || n.contains("boom bap") || n.contains("drill")
        || n.contains("phonk"))
        return "Hip-Hop";
    if (n.contains("house") || n.contains("techno") || n.contains("disco")
        || n.contains("synthwave") || n.contains("break")
        || n.contains("jungle") || n.contains("drum & bass")
        || n.contains("garage") || n.contains("amapiano")
        || n.contains("jersey"))
        return "Electronic";
    if (n.contains("funk") || n.contains("soul") || n.contains("motown")
        || n.contains("blues"))
        return "Funk/Soul";
    if (n.contains("bossa") || n.contains("son ") || n.contains("samba")
        || n.contains("bolero") || n.contains("rumba")
        || n.contains("cumbia") || n.contains("dembow")
        || n.contains("reggaeton") || n.contains("bachata")
        || n.contains("merengue") || n.contains("marcha")
        || n.contains("afrobeat"))
        return "Latin";
    if (n.contains("jazz") || n.contains("valse") || n.contains("6/8")
        || n.contains("5/4"))
        return "Jazz/World";
    return "Grooves";
}

inline juce::String patternCategory(const Pattern& p)
{
    if (p.category != nullptr)
        return u8(p.category);
    return inferredCategory(u8(p.name));
}

juce::StringArray allPatternCategories()
{
    juce::StringArray out;
    for (const auto& p : kPatterns)
        out.addIfNotAlreadyThere(patternCategory(p));
    out.sort(true);
    return out;
}

inline std::uint8_t patternVelocity(const Pattern& p, const int lane,
                                    const int step)
{
    if (lane < 0 || lane >= kOriginalLaneCount)
        return 0;
    const int n = rowLength(p.rows[lane]);
    if (step < 0 || step >= n)
        return 0;
    const char c = p.rows[lane][step];
    if (c == 'x')
        return 110;
    if (c == 'o')
        return 62;
    return 0;
}

// ---- Drum synthesis ---------------------------------------------------------
// One voice = one hit; a fixed pool with oldest-steal polyphony.
struct DrumVoice
{
    int lane = -1; // <0 = free
    float tune = 1.f, decay = 1.f, tone = 0.5f, vel = 1.f;
    float drive = 1.f, click = 0.f, pan = 0.f, gain = 1.f;
    double phase = 0.0, phase2 = 0.0;
    double mphase[6] = {}; // cymbal: SIX independent square oscillators
    float lp = 0.f, lp2 = 0.f, hpPrev = 0.f, hpState = 0.f, bp = 0.f;
    int age = 0; // samples since trigger
};

class DrumSynth
{
public:
    void setSampleRate(const double sr) { sr_ = sr > 1000.0 ? sr : 44100.0; }

    void setKit(const Kit* k) { kit_ = k; }

    const Kit& kitFor(const int) const { return kit_ != nullptr ? *kit_ : fallback_; }

    void trigger(const int lane, const float velocity,
                 const float tuneSemis = 0.f, const float decayScale = 1.f,
                 const float pan = 0.f, const float gain = 1.f)
    {
        DrumVoice* v = findFree();
        const Kit& kit = kitFor(lane);
        const DrumTuning& t = tuningFor(kit, lane);
        v->lane = lane;
        v->tune = std::pow(2.0f, (t.tune + tuneSemis) / 12.f);
        v->decay = juce::jmax(0.05f, t.decay * juce::jmax(0.05f, decayScale));
        v->tone = t.tone;
        v->drive = kit.drive;
        v->click = kit.click;
        v->vel = juce::jlimit(0.05f, 1.f, velocity);
        v->pan = juce::jlimit(-1.f, 1.f, pan);
        v->gain = juce::jmax(0.f, gain);
        v->phase = 0.0;
        v->phase2 = 0.0;
        for (auto& mp : v->mphase)
            mp = 0.0;
        v->lp = v->lp2 = v->hpPrev = v->hpState = v->bp = 0.f;
        v->age = 0;
    }

    void allOff()
    {
        for (auto& v : voices_)
            v.lane = -1;
    }

    // Render every active voice into a stereo scratch buffer.
    void render(juce::AudioBuffer<float>& out, const int startSample,
                const int numSamples, const float level)
    {
        float* L = out.getWritePointer(0);
        float* R = out.getNumChannels() > 1 ? out.getWritePointer(1)
                                            : nullptr;
        const double invSr = 1.0 / sr_;
        const int end = startSample + numSamples;
        for (auto& v : voices_)
        {
            if (v.lane < 0)
                continue;
            const float pan = v.pan;
            const float gl = level * v.vel * v.gain
                             * (pan < 0.f ? 1.f : 1.f - pan);
            const float gr = level * v.vel * v.gain
                             * (pan > 0.f ? 1.f : 1.f + pan);
            for (int i = startSample; i < end; ++i)
            {
                const float t = (float) ((double) v.age * invSr);
                float s = 0.f;
                switch (v.lane)
                {
                    case kKick: s = kickSample(v, t); break;
                    case kSnare: s = snareSample(v, t); break;
                    case kClap: s = clapSample(v, t); break;
                    case kHatClosed: s = hatSample(v, t, 0.045f); break;
                    case kHatOpen: s = hatSample(v, t, 0.32f); break;
                    case kTomLow: s = tomSample(v, t, 190.f); break;
                    case kTomHigh: s = tomSample(v, t, 300.f); break;
                    case kRide: s = metalSample(v, t, 0.45f); break;
                    case kCrash: s = metalSample(v, t, 1.1f); break;
                    case kRim: s = rimSample(v, t); break;
                    case kHatPedal: s = hatSample(v, t, 0.028f); break;
                    case kTomMid: s = tomSample(v, t, 245.f); break;
                    case kSplash: s = metalSample(v, t, 0.55f); break;
                    case kChina: s = metalSample(v, t, 0.9f); break;
                    case kCowbell: s = cowbellSample(v, t); break;
                    case kShaker: s = shakerSample(v, t); break;
                    default: v.lane = -1; break;
                }
                s = juce::jlimit(-1.5f, 1.5f, s);
                s = std::tanh(s * v.drive) / std::tanh(v.drive);
                L[i] += s * gl;
                if (R != nullptr)
                    R[i] += s * gr;
                ++v.age;
                if (v.age > (int) (4.0 * sr_))
                    v.lane = -1;
            }
        }
    }

private:
    DrumVoice* findFree()
    {
        for (auto& v : voices_)
            if (v.lane < 0)
                return &v;
        DrumVoice* oldest = &voices_[0];
        for (auto& v : voices_)
            if (v.age > oldest->age)
                oldest = &v;
        return oldest;
    }

    float noise()
    {
        // xorshift white noise, ±1
        std::uint32_t st = noiseState_;
        st ^= st << 13;
        st ^= st >> 17;
        st ^= st << 5;
        noiseState_ = st;
        return (float) ((double) st / 2147483648.0) - 1.f;
    }

    float kickSample(DrumVoice& v, const float t)
    {
        const float fStart = 160.f * v.tune, fEnd = 44.f * v.tune;
        const float f = fEnd
                        + (fStart - fEnd)
                              * std::exp(-t / (0.035f * v.decay));
        v.phase += (double) (f * (float) (1.0 / sr_));
        if (v.phase >= 1.0)
            v.phase -= 1.0;
        const float env = std::exp(-t / (0.30f * v.decay));
        const float click = (t < 0.004f)
                                ? noise() * (1.f - t / 0.004f) * 0.5f
                                      * (0.3f + 1.7f * v.click)
                                : 0.f;
        const float body = std::sin(v.phase * 2.0 * 3.14159265358979)
                           * env;
        return body + click * (0.4f + v.tone)
               + (body * body * v.tone * 0.4f);
    }

    float snareSample(DrumVoice& v, const float t)
    {
        const float f1 = 185.f * v.tune, f2 = 330.f * v.tune;
        v.phase += (double) (f1 * (float) (1.0 / sr_));
        v.phase2 += (double) (f2 * (float) (1.0 / sr_));
        const float env = std::exp(-t / (0.09f * v.decay));
        const float tone = (std::sin(v.phase * 2.0 * 3.14159265358979) * 0.6f
                            + std::sin(v.phase2 * 2.0 * 3.14159265358979)
                                  * 0.4f)
                           * env;
        const float n = noise();
        v.lp += (n - v.lp) * (0.35f + 0.3f * v.tone);
        v.hpPrev = v.lp - v.hpState;
        v.hpState = v.lp;
        const float nEnv = std::exp(-t / (0.18f * v.decay))
                           * (0.5f + 1.5f * v.click);
        return tone * 0.7f + v.hpPrev * nEnv * (0.7f + 0.6f * v.tone);
    }

    float rimSample(DrumVoice& v, const float t)
    {
        const float f = 460.f * v.tune;
        v.phase += (double) (f * (float) (1.0 / sr_));
        const float env = std::exp(-t / (0.055f * v.decay));
        const float n = noise();
        v.lp += (n - v.lp) * 0.55f;
        const float click = (v.lp - v.hpState) * std::exp(-t / 0.012f);
        v.hpState = v.lp;
        return std::sin(v.phase * 2.0 * 3.14159265358979) * env * 0.55f
               + click * 0.7f;
    }

    float clapSample(DrumVoice& v, const float t)
    {
        const float n = noise();
        v.lp += (n - v.lp) * 0.45f;
        v.hpPrev = v.lp - v.hpState;
        v.hpState = v.lp;
        float env = 0.f;
        for (int k = 0; k < 3; ++k)
        {
            const float tk = t - 0.012f * (float) k;
            if (tk >= 0.f)
                env += std::exp(-tk / 0.008f);
        }
        env += std::exp(-t / (0.14f * v.decay)) * 0.6f;
        return v.hpPrev * env * 0.8f;
    }

    float hatSample(DrumVoice& v, const float t, const float dur)
    {
        const float n = noise();
        v.lp += (n - v.lp) * 0.55f;
        v.hpPrev = n - v.lp;
        v.lp2 += (v.hpPrev - v.lp2) * 0.55f;
        const float hp = v.hpPrev - v.lp2;
        const float env = std::exp(-t / (dur * v.decay));
        return hp * env * (0.5f + 0.5f * v.tone);
    }

    float tomSample(DrumVoice& v, const float t, const float f0)
    {
        const float f = f0 * v.tune
                        * (0.7f + 0.3f * std::exp(-t / 0.12f));
        v.phase += (double) (f * (float) (1.0 / sr_));
        if (v.phase >= 1.0)
            v.phase -= 1.0;
        const float env = std::exp(-t / (0.28f * v.decay));
        return std::sin(v.phase * 2.0 * 3.14159265358979) * env;
    }

    float metalSample(DrumVoice& v, const float t, const float dur)
    {
        static constexpr double ratio[6] = { 1.0, 1.34, 1.62, 2.06, 2.5,
                                             3.01 };
        const double base = 320.0 * (double) v.tune;
        float s = 0.f;
        for (int k = 0; k < 6; ++k)
        {
            v.mphase[k] += base * ratio[k] / sr_;
            if (v.mphase[k] >= 1.0)
                v.mphase[k] -= 1.0;
            s += (v.mphase[k] < 0.5) ? 1.f : -1.f;
        }
        s *= 0.1667f;
        const float a = 0.55f;
        v.lp += (s - v.lp) * a;
        const float hp1 = s - v.lp;
        v.lp2 += (hp1 - v.lp2) * a;
        const float hp = hp1 - v.lp2;
        const float nz = noise();
        v.hpPrev += (nz - v.hpPrev) * a;
        v.hpState += (v.hpPrev - v.hpState) * a;
        const float nhp = v.hpPrev - v.hpState;
        const float env = std::exp(-t / (dur * v.decay));
        const float ping = 1.f + 1.5f * std::exp(-t / 0.004f);
        return (hp * 0.6f + nhp * 0.55f) * env
               * (0.5f + 0.5f * v.tone) * ping * 0.7f;
    }

    float cowbellSample(DrumVoice& v, const float t)
    {
        const float f1 = 540.f * v.tune, f2 = 800.f * v.tune;
        v.phase += (double) (f1 * (float) (1.0 / sr_));
        v.phase2 += (double) (f2 * (float) (1.0 / sr_));
        const float env = std::exp(-t / (0.16f * v.decay));
        const float a = std::sin(v.phase * 2.0 * 3.14159265358979);
        const float b = std::sin(v.phase2 * 2.0 * 3.14159265358979);
        return (a + b) * 0.35f * env;
    }

    float shakerSample(DrumVoice& v, const float t)
    {
        const float n = noise();
        v.lp += (n - v.lp) * 0.7f;
        v.hpPrev = n - v.lp;
        const float env = std::exp(-t / (0.07f * v.decay));
        return v.hpPrev * env * (0.45f + 0.35f * v.tone);
    }

    std::array<DrumVoice, 24> voices_ {};
    double sr_ = 44100.0;
    std::uint32_t noiseState_ = 0x9E3779B9u;
    Kit fallback_ { "x", {}, 1.f, 0.3f };
    const Kit* kit_ = nullptr;
};

// ---- Sample library ---------------------------------------------------------
// Search roots. The first two are the app-managed folders; the third is the
// old macOS location; the fourth is the shared EZMusicProduction library.
std::vector<juce::File> sampleKitRoots()
{
    std::vector<juce::File> roots;
    const auto home = juce::File::getSpecialLocation(
        juce::File::userHomeDirectory);
    const auto music = juce::File::getSpecialLocation(
        juce::File::userMusicDirectory);
    const auto appData = juce::File::getSpecialLocation(
        juce::File::userApplicationDataDirectory);

    auto add = [&roots](juce::File f)
    {
        if (f == juce::File{})
            return;
        f = f.getFullPathName().isNotEmpty() ? f : juce::File{};
        if (f == juce::File{})
            return;
        for (const auto& existing : roots)
            if (existing.getFullPathName()
                == f.getFullPathName())
                return;
        roots.push_back(f);
    };

    add(appData.getChildFile("Cadence/Drums"));
    add(music.getChildFile("EZMusicProduction/Drums"));
    add(appData.getChildFile("EZMusicProduction/Drums"));
#if JUCE_WINDOWS
    const auto local = juce::SystemStats::getEnvironmentVariable(
        "LOCALAPPDATA", {});
    if (local.isNotEmpty())
        add(juce::File(local).getChildFile("Cadence/Drums"));
#elif JUCE_LINUX
    add(home.getChildFile(".local/share/Cadence/Drums"));
#endif
    return roots;
}

juce::File primaryKitsRoot()
{
    const auto roots = sampleKitRoots();
    for (const auto& r : roots)
        if (r.isDirectory())
            return r;
    return roots.empty() ? juce::File{} : roots.front();
}

juce::File sampleLibraryRoot()
{
    const auto music = juce::File::getSpecialLocation(
        juce::File::userMusicDirectory);
    const std::array<juce::File, 4> candidates {
        music.getChildFile(u8("EZMusicProduction/Library/Batería")),
        music.getChildFile(u8("EZMusicProduction/Library/Percusión")),
        music.getChildFile("EZMusicProduction/Drums"),
        primaryKitsRoot()
    };
    for (const auto& c : candidates)
        if (c.isDirectory())
            return c;
    return primaryKitsRoot();
}

struct SampleKitInfo
{
    juce::String name;
    juce::File dir;
};

std::vector<SampleKitInfo> scanSampleKits()
{
    std::vector<SampleKitInfo> out;
    juce::StringArray seen;
    for (const auto& root : sampleKitRoots())
    {
        if (! root.isDirectory())
            continue;
        for (const auto& dir : root.findChildFiles(
                 juce::File::findDirectories, false))
        {
            const auto name = dir.getFileName();
            if (name.isEmpty() || seen.contains(name))
                continue;
            seen.add(name);
            out.push_back({ name, dir });
        }
    }
    std::sort(out.begin(), out.end(),
              [](const SampleKitInfo& a, const SampleKitInfo& b)
              { return a.name.compareIgnoreCase(b.name) < 0; });
    return out;
}

struct SampleVariant
{
    std::shared_ptr<juce::AudioBuffer<float>> buffer;
    double rate = 44100.0;
};

struct SampleLayer
{
    std::vector<SampleVariant> variants;
};

inline int layerIndexForVelocity(const float vel01)
{
    const float v = vel01 * 127.f;
    if (v < 26) return 0; // Softest
    if (v < 51) return 1; // Soft
    if (v < 76) return 2; // Med
    if (v < 101) return 3; // Hard
    return 4; // Hardest
}

inline int suffixLayer(const juce::String& stemLower)
{
    auto t = stemLower.toLowerCase();
    t = t.removeCharacters(" _-.");
    if (t.endsWith("softest")) return 0;
    if (t.endsWith("hardest")) return 4;
    if (t.endsWith("soft")) return 1;
    if (t.endsWith("hard")) return 3;
    if (t.endsWith("medium") || t.endsWith("med")) return 2;
    if (t.endsWith("v1") || t.endsWith("vl1")) return 0;
    if (t.endsWith("v2") || t.endsWith("vl2")) return 1;
    if (t.endsWith("v3") || t.endsWith("vl3")) return 2;
    if (t.endsWith("v4") || t.endsWith("vl4")) return 3;
    if (t.endsWith("v5") || t.endsWith("vl5")) return 4;
    return 2; // no suffix = medium
}

// Piece-name → grid lane; -1 = ignore. Aliases are intentionally generous:
// sample libraries come from many vendors and use different abbreviations.
inline int pieceToLane(juce::String f)
{
    auto t = f.toLowerCase();
    t = t.removeCharacters(" _-.");
    if (t.contains("kick") || t.contains("bassdrum") || t.startsWith("bd")
        || t.contains("bombo"))
        return kKick;
    if (t.contains("rim") || t.contains("sidestick") || t.contains("stick")
        || t.contains("clave") || t.contains("woodblock"))
        return kRim;
    if (t.contains("snare") || t.startsWith("sd") || t.contains("caja"))
        return kSnare;
    if (t.contains("clap") || t.contains("palmas"))
        return kClap;
    if (t.contains("closed") && t.contains("hat"))
        return kHatClosed;
    if (t.contains("open") && t.contains("hat"))
        return kHatOpen;
    if (t.contains("pedal") && t.contains("hat"))
        return kHatPedal;
    if (t.contains("chh") || t.contains("hhclosed"))
        return kHatClosed;
    if (t.contains("ohh") || t.contains("hhopen"))
        return kHatOpen;
    if (t.contains("phh") || t.contains("hhpedal"))
        return kHatPedal;
    if (t.contains("hat") || t.contains("hihat"))
        return kHatClosed;
    if (t.contains("tomfloor") || t.contains("lowtom")
        || t.contains("floor") || t.contains("tom1"))
        return kTomLow;
    if (t.contains("tommid") || t.contains("midtom") || t.contains("tom2"))
        return kTomMid;
    if (t.contains("tomhigh") || t.contains("hightom")
        || t.contains("tom3") || t.contains("tom"))
        return kTomHigh;
    if (t.contains("splash"))
        return kSplash;
    if (t.contains("china"))
        return kChina;
    if (t.contains("ride"))
        return kRide;
    if (t.contains("crash") || t.contains("cymbal"))
        return kCrash;
    if (t.contains("cowbell") || t.contains("agogo") || t.contains("bell"))
        return kCowbell;
    if (t.contains("shaker") || t.contains("maracas")
        || t.contains("tambourine") || t.contains("tamb")
        || t.contains("cabasa"))
        return kShaker;
    if (t.contains("conga") || t.contains("bongo") || t.contains("djembe")
        || t.contains("cajon"))
        return kTomMid;
    return -1;
}

juce::AudioFormatManager& drumFormats()
{
    static juce::AudioFormatManager m;
    static bool registered = false;
    if (! registered)
    {
        registered = true;
        m.registerBasicFormats();
    }
    return m;
}

std::shared_ptr<juce::AudioBuffer<float>> loadAudioBuffer(
    const juce::File& file, double& rate)
{
    std::unique_ptr<juce::AudioFormatReader> reader(
        drumFormats().createReaderFor(file));
    if (reader == nullptr || reader->lengthInSamples < 2)
        return {};
    // JUCE exposes lengthInSamples as juce::int64 (long long on Linux,
    // where std::int64_t is long). Keep both operands in JUCE's type so
    // jmin's template deduction works on every platform.
    const auto maxFrames = (juce::int64) (reader->sampleRate * 30.0);
    const int frames = (int) juce::jmin(reader->lengthInSamples, maxFrames);
    if (frames < 2)
        return {};
    const int channels = juce::jlimit(1, 2, (int) reader->numChannels);
    auto buffer = std::make_shared<juce::AudioBuffer<float>>(channels, frames);
    reader->read(buffer.get(), 0, frames, 0, true, channels > 1);
    rate = reader->sampleRate > 1000.0 ? reader->sampleRate : 44100.0;
    return buffer;
}

struct SampleRole
{
    std::array<SampleLayer, 5> layers;

    bool hasAny() const
    {
        for (const auto& layer : layers)
            if (! layer.variants.empty())
                return true;
        return false;
    }

    int nearestLayer(const int wanted) const
    {
        for (int distance = 0; distance < 5; ++distance)
        {
            const int below = wanted - distance;
            if (below >= 0 && below < 5
                && ! layers[(size_t) below].variants.empty())
                return below;
            const int above = wanted + distance;
            if (distance > 0 && above >= 0 && above < 5
                && ! layers[(size_t) above].variants.empty())
                return above;
        }
        return -1;
    }
};

struct SampleKitData
{
    juce::String name;
    std::array<std::shared_ptr<const SampleRole>, kLaneCount> roles;
    bool loaded = false;
};

std::shared_ptr<const SampleRole> loadSingleSample(const juce::File& file)
{
    double rate = 44100.0;
    auto buffer = loadAudioBuffer(file, rate);
    if (buffer == nullptr)
        return {};
    auto role = std::make_shared<SampleRole>();
    role->layers[2].variants.push_back({ std::move(buffer), rate });
    return role;
}

// Helper kept separate so loadSampleKit stays readable. The returned pointer
// is mutable until the kit is published to the audio thread.
std::shared_ptr<SampleRole> ensureRole(std::shared_ptr<SampleKitData>& data,
                                       const int lane)
{
    auto& slot = data->roles[(size_t) lane];
    if (slot == nullptr)
        slot = std::make_shared<SampleRole>();
    return std::const_pointer_cast<SampleRole>(slot);
}

std::shared_ptr<const SampleKitData> loadSampleKit(const juce::File& dir)
{
    auto data = std::make_shared<SampleKitData>();
    data->name = dir.getFileName();
    if (! dir.isDirectory())
    {
        data->loaded = true;
        return data;
    }

    for (const auto& file : dir.findChildFiles(
             juce::File::findFiles, false,
             "*.wav;*.aiff;*.aif;*.flac;*.ogg;*.mp3"))
    {
        const int lane = pieceToLane(file.getFileNameWithoutExtension());
        if (lane < 0)
            continue;
        double rate = 44100.0;
        auto buffer = loadAudioBuffer(file, rate);
        if (buffer == nullptr)
            continue;
        const int layer = juce::jlimit(
            0, 4, suffixLayer(file.getFileNameWithoutExtension()));
        auto role = ensureRole(data, lane);
        role->layers[(size_t) layer].variants.push_back(
            { std::move(buffer), rate });
        data->loaded = true;
    }
    return data;
}

struct SampleVoice
{
    bool active = false;
    int lane = -1;
    std::shared_ptr<const SampleRole> role;
    int layer = 0;
    int variant = 0;
    double pos = 0.0, ratio = 1.0;
    float gain = 0.f, pan = 0.f;
    float env = 1.f, envCoef = 1.f;
};

void renderSampleVoices(std::array<SampleVoice, 64>& voices,
                        juce::AudioBuffer<float>& out, const int start,
                        const int num)
{
    float* L = out.getWritePointer(0);
    float* R = out.getNumChannels() > 1 ? out.getWritePointer(1) : nullptr;
    for (auto& v : voices)
    {
        if (! v.active || v.role == nullptr)
            continue;
        if (v.layer < 0 || v.layer >= 5)
        {
            v.active = false;
            continue;
        }
        auto& layer = v.role->layers[(size_t) v.layer];
        if (v.variant < 0 || v.variant >= (int) layer.variants.size())
        {
            v.active = false;
            continue;
        }
        const auto& variant = layer.variants[(size_t) v.variant];
        const auto* buffer = variant.buffer.get();
        if (buffer == nullptr || buffer->getNumSamples() < 2)
        {
            v.active = false;
            continue;
        }
        const int frames = buffer->getNumSamples();
        const int channels = buffer->getNumChannels();
        const float gl = v.gain * (v.pan < 0.f ? 1.f : 1.f - v.pan);
        const float gr = v.gain * (v.pan > 0.f ? 1.f : 1.f + v.pan);
        for (int i = start; i < start + num; ++i)
        {
            const int ip = (int) v.pos;
            if (ip >= frames - 1)
            {
                v.active = false;
                break;
            }
            const float frac = (float) (v.pos - ip);
            const float sl = buffer->getSample(0, ip) * (1.f - frac)
                             + buffer->getSample(0, ip + 1) * frac;
            const float sr = channels > 1
                                 ? buffer->getSample(1, ip) * (1.f - frac)
                                       + buffer->getSample(1, ip + 1) * frac
                                 : sl;
            L[i] += sl * gl * v.env;
            if (R != nullptr)
                R[i] += sr * gr * v.env;
            v.env *= v.envCoef;
            v.pos += v.ratio;
        }
    }
}

bool triggerSampleVoice(std::array<SampleVoice, 64>& voices,
                        const int lane, const int velocity,
                        const float gain, const float pan, const float tune,
                        const float decay,
                        const std::shared_ptr<const SampleRole>& role,
                        const double sampleRate, juce::Random& random)
{
    if (role == nullptr || ! role->hasAny())
        return false;
    const int layer = role->nearestLayer(
        layerIndexForVelocity((float) velocity / 127.f));
    if (layer < 0)
        return false;
    const auto& variants = role->layers[(size_t) layer].variants;
    if (variants.empty())
        return false;
    const int variant = random.nextInt((int) variants.size());

    SampleVoice* voice = nullptr;
    for (auto& candidate : voices)
        if (! candidate.active)
        {
            voice = &candidate;
            break;
        }
    if (voice == nullptr)
        voice = &voices.front(); // steal the first

    const auto& source = variants[(size_t) variant];
    voice->active = true;
    voice->lane = lane;
    voice->role = role;
    voice->layer = layer;
    voice->variant = variant;
    voice->pos = 0.0;
    voice->ratio = (source.rate / sampleRate)
                   * std::pow(2.0, (double) tune / 12.0);
    voice->gain = juce::jlimit(0.f, 2.f, gain)
                  * juce::jlimit(0.01f, 1.f, (float) velocity / 127.f);
    voice->pan = juce::jlimit(-1.f, 1.f, pan);
    const float d = juce::jlimit(0.25f, 3.f, decay);
    voice->env = 1.f;
    // DECAY shortens a sample tail without destroying the transient. At 1.0
    // (the default) the file plays untouched; values below 1 apply a gentle
    // exponential envelope.
    voice->envCoef = d < 0.999f
                         ? (float) std::exp(
                               -1.0 / ((double) d * 2.5 * sampleRate))
                         : 1.f;
    return true;
}

struct LaneValues
{
    float gain = 1.f;
    float pan = 0.f;
    float tune = 0.f;
    float decay = 1.f;
};

} // namespace
} // namespace ezdrums

namespace ezdrums {

// ---- Processor --------------------------------------------------------------
class EzDrumsProcessor : public juce::AudioProcessor,
                         public MidiGenerator,
                         private juce::AudioProcessorParameter::Listener
{
public:
    EzDrumsProcessor()
        : AudioProcessor(BusesProperties().withOutput(
              "Output", juce::AudioChannelSet::stereo(), true))
    {
        sampleKits_ = scanSampleKits();
        sampleKitCache_.resize(sampleKits_.size());

        juce::StringArray kitNames;
        for (const auto& k : kKits)
            kitNames.add(u8(k.name));
        for (const auto& info : sampleKits_)
            kitNames.add(info.name);
        kit_ = new juce::AudioParameterChoice(
            juce::ParameterID { "kit", 1 }, u8("Kit"), kitNames, 0);
        addParameter(kit_);

        juce::StringArray patNames;
        for (const auto& p : kPatterns)
            patNames.add(u8(p.name));
        patNames.add(u8("Vacío"));
        pattern_ = new juce::AudioParameterChoice(
            juce::ParameterID { "pat", 1 }, u8("Patrón"), patNames, 0);
        addParameter(pattern_);

        swing_ = new juce::AudioParameterFloat(
            juce::ParameterID { "swing", 1 }, u8("Swing"),
            juce::NormalisableRange<float>(0.f, 0.6f, 0.01f), 0.f);
        addParameter(swing_);

        lvl_ = new juce::AudioParameterFloat(
            juce::ParameterID { "lvl", 1 }, u8("Nivel"),
            juce::NormalisableRange<float>(0.f, 2.f, 0.01f), 0.9f);
        addParameter(lvl_);

        juce::StringArray sigNames { u8("Auto (proyecto)"), "4/4", "3/4",
                                     "6/8", "5/4", "7/8" };
        sig_ = new juce::AudioParameterChoice(
            juce::ParameterID { "sig", 1 }, u8("Compás"), sigNames, 0);
        addParameter(sig_);

        humanize_ = new juce::AudioParameterFloat(
            juce::ParameterID { "hum", 1 }, u8("Humanizar"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.01f), 0.f);
        addParameter(humanize_);

        accent_ = new juce::AudioParameterFloat(
            juce::ParameterID { "acc", 1 }, u8("Acentos"),
            juce::NormalisableRange<float>(0.f, 1.f, 0.01f), 0.f);
        addParameter(accent_);

        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            laneGain_[(size_t) lane].store(1.f);
            lanePan_[(size_t) lane].store(kLanePan[(size_t) lane]);
            laneTune_[(size_t) lane].store(0.f);
            laneDecay_[(size_t) lane].store(1.f);
            laneMute_[(size_t) lane].store(false);
            laneSolo_[(size_t) lane].store(false);
        }

        for (auto* p : getParameters())
            p->addListener(this);
        clearGrid();
        loadWorkingGrid();
    }

    ~EzDrumsProcessor() override
    {
        for (auto* p : getParameters())
            p->removeListener(this);
    }

private:
    void parameterValueChanged(int, float) override
    {
        // Message-thread work only: pattern reload and sample-kit file IO.
        juce::MessageManager::callAsync([this] {
            const int pat = pattern_->getIndex();
            const bool patternChanged = pat != loadedPattern_;
            if (patternChanged)
                loadWorkingGrid();
            ensureSampleKitLoaded();

            // A synth palette follows a NEW pattern. Manual kit changes and
            // sample-kit choices are always respected.
            if (patternChanged && pat >= 0 && pat < kPatternCount)
            {
                const int cur = kit_->getIndex();
                const int want = patternKitIndex(pat);
                if (cur < kKitCount && cur != want)
                    kit_->setValueNotifyingHost(
                        kit_->convertTo0to1((float) want));
            }
        });
    }
    void parameterGestureChanged(int, bool) override {}

public:
    // ---- editor surface -----------------------------------------------------
    int laneCount() const { return kLaneCount; }
    juce::String laneDisplayName(const int lane) const
    {
        return ezdrums::laneName(lane);
    }
    juce::String laneShortName(const int lane) const
    {
        if (lane < 0 || lane >= kLaneCount)
            return {};
        return u8(kLanes[lane].shortName);
    }
    int laneNote(const int lane) const
    {
        return (lane >= 0 && lane < kLaneCount) ? (int) kLanes[lane].note : 36;
    }

    int stepCount() const { return stepCount_.load(std::memory_order_relaxed); }
    int uiStepCount() const
    {
        const int pat = pattern_->getIndex();
        if (pat >= 0 && pat < kPatternCount)
            return patternLength(kPatterns[pat]);
        return stepsPerBar(sigNum_.load(), sigDen_.load());
    }
    int barNum() const { return sigNum_.load(); }
    int barDen() const { return sigDen_.load(); }
    int stepsPerBeat() const
    {
        return juce::jmax(1, stepsPerBar(barNum(), barDen()) / 4);
    }
    std::uint8_t stepVel(const int lane, const int step) const
    {
        if (lane < 0 || lane >= kLaneCount || step < 0 || step >= kMaxSteps)
            return 0;
        return grid_[(size_t) lane][(size_t) step].load(
            std::memory_order_relaxed);
    }
    void setStepVel(const int lane, const int step, const std::uint8_t vel)
    {
        if (lane < 0 || lane >= kLaneCount || step < 0 || step >= kMaxSteps)
            return;
        grid_[(size_t) lane][(size_t) step].store(
            (std::uint8_t) juce::jlimit(0, 127, (int) vel),
            std::memory_order_relaxed);
        gridDirty_.store(true, std::memory_order_relaxed);
    }
    void clearGrid()
    {
        for (auto& row : grid_)
            for (auto& cell : row)
                cell.store(0, std::memory_order_relaxed);
        gridDirty_.store(true, std::memory_order_relaxed);
    }
    void applyFill()
    {
        const int steps = uiStepCount();
        if (steps < 8)
            return;
        const int start = juce::jmax(0, steps - 4);
        for (int i = 0; i < 4; ++i)
        {
            const int step = start + i;
            if (step >= kMaxSteps)
                break;
            const int lane = (i < 2) ? kTomHigh : kTomLow;
            const int vel = juce::jmin(127, 72 + i * 16);
            setStepVel(lane, step, (std::uint8_t) vel);
            if (i == 2)
                setStepVel(kSnare, step, 104);
        }
        setStepVel(kCrash, start, 96);
    }
    void applyAccent()
    {
        const int steps = uiStepCount();
        const int beat = juce::jmax(1, stepsPerBar(barNum(), barDen()) / 4);
        for (int lane = 0; lane < kLaneCount; ++lane)
            for (int step = 0; step < steps; ++step)
            {
                const auto vel = stepVel(lane, step);
                if (vel == 0)
                    continue;
                if (step % beat == 0)
                    setStepVel(lane, step,
                               (std::uint8_t) juce::jmin(127, (int) vel + 20));
            }
    }
    int currentStep() const
    {
        return currentStep_.load(std::memory_order_relaxed);
    }
    float swingValue() const { return swing_->get(); }
    float humanizeValue() const { return humanize_->get(); }
    float accentValue() const { return accent_->get(); }
    float masterLevel() const { return lvl_->get(); }
    double hostBpm() const { return hostBpm_.load(std::memory_order_relaxed); }
    bool hostPlaying() const
    {
        return hostPlaying_.load(std::memory_order_relaxed);
    }
    bool gridDirty() const { return gridDirty_.load(); }

    juce::AudioParameterChoice* kitParam() { return kit_; }
    juce::AudioParameterChoice* patternParam() { return pattern_; }
    juce::AudioParameterChoice* sigParam() { return sig_; }
    juce::AudioParameterFloat* swingParam() { return swing_; }
    juce::AudioParameterFloat* lvlParam() { return lvl_; }
    juce::AudioParameterFloat* humanizeParam() { return humanize_; }
    juce::AudioParameterFloat* accentParam() { return accent_; }

    juce::StringArray patternCategories() const { return allPatternCategories(); }
    juce::String patternCategoryForIndex(const int index) const
    {
        if (index < 0 || index >= kPatternCount)
            return u8("Grooves");
        return patternCategory(kPatterns[index]);
    }
    juce::String patternNameForIndex(const int index) const
    {
        if (index < 0 || index >= kPatternCount)
            return u8("Vacío");
        return u8(kPatterns[index].name);
    }
    int patternLengthForIndex(const int index) const
    {
        if (index < 0 || index >= kPatternCount)
            return stepsPerBar(barNum(), barDen());
        return patternLength(kPatterns[index]);
    }

    bool currentKitIsSample() const { return kit_->getIndex() >= kKitCount; }
    juce::String currentKitName() const
    {
        const int index = kit_->getIndex();
        if (index >= 0 && index < kKitCount)
            return u8(kKits[index].name);
        const int sampleIndex = index - kKitCount;
        if (sampleIndex >= 0 && sampleIndex < (int) sampleKits_.size())
            return sampleKits_[(size_t) sampleIndex].name;
        return u8("808 Clásica");
    }
    juce::String currentKitFolder() const
    {
        const int sampleIndex = kit_->getIndex() - kKitCount;
        if (sampleIndex >= 0 && sampleIndex < (int) sampleKits_.size())
            return sampleKits_[(size_t) sampleIndex].dir.getFullPathName();
        return {};
    }
    int sampleKitCount() const { return (int) sampleKits_.size(); }

    juce::File kitsFolder() const { return primaryKitsRoot(); }
    juce::File sampleLibraryFolder() const { return sampleLibraryRoot(); }
    void openKitsFolder()
    {
        auto root = primaryKitsRoot();
        if (root == juce::File{})
            return;
        root.createDirectory();
        root.revealToUser();
    }
    void openSampleLibraryFolder()
    {
        auto root = sampleLibraryRoot();
        if (root == juce::File{})
            return;
        root.createDirectory();
        root.revealToUser();
    }
    void reloadCurrentKit()
    {
        const int sampleIndex = kit_->getIndex() - kKitCount;
        if (sampleIndex < 0 || sampleIndex >= (int) sampleKits_.size())
            return;
        {
            const juce::ScopedLock lock(kitLoadLock_);
            sampleKitCache_[(size_t) sampleIndex].reset();
        }
        ensureSampleKitLoaded();
        if (auto* editor = getActiveEditor())
            editor->repaint();
    }

    // ---- per-lane settings --------------------------------------------------
    float laneGain(const int lane) const
    {
        return laneGain_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLaneGain(const int lane, const float value)
    {
        laneGain_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(
            juce::jlimit(0.f, 2.f, value));
    }
    float lanePan(const int lane) const
    {
        return lanePan_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLanePan(const int lane, const float value)
    {
        lanePan_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(
            juce::jlimit(-1.f, 1.f, value));
    }
    float laneTune(const int lane) const
    {
        return laneTune_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLaneTune(const int lane, const float value)
    {
        laneTune_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(
            juce::jlimit(-12.f, 12.f, value));
    }
    float laneDecay(const int lane) const
    {
        return laneDecay_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLaneDecay(const int lane, const float value)
    {
        laneDecay_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(
            juce::jlimit(0.25f, 3.f, value));
    }
    bool laneMute(const int lane) const
    {
        return laneMute_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLaneMute(const int lane, const bool value)
    {
        laneMute_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(value);
        if (auto* editor = getActiveEditor())
            editor->repaint();
    }
    bool laneSolo(const int lane) const
    {
        return laneSolo_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].load();
    }
    void setLaneSolo(const int lane, const bool value)
    {
        laneSolo_[(size_t) juce::jlimit(0, kLaneCount - 1, lane)].store(value);
        if (auto* editor = getActiveEditor())
            editor->repaint();
    }
    bool laneAudibleForDisplay(const int lane) const
    {
        bool anySolo = false;
        for (const auto& s : laneSolo_)
            anySolo = anySolo || s.load();
        if (anySolo && ! laneSolo_[(size_t) lane].load())
            return false;
        return ! laneMute_[(size_t) lane].load();
    }
    bool laneHasSample(const int lane) const
    {
        return sampleRoleForLane(lane) != nullptr;
    }
    juce::String laneSamplePath(const int lane) const
    {
        return juce::jlimit(0, kLaneCount - 1, lane) < (int) userSamplePaths_.size()
                   ? userSamplePaths_[(size_t) juce::jlimit(
                         0, kLaneCount - 1, lane)]
                   : juce::String();
    }
    juce::String laneSampleName(const int lane) const
    {
        const auto path = laneSamplePath(lane);
        return path.isEmpty() ? juce::String()
                              : juce::File(path).getFileNameWithoutExtension();
    }
    juce::String laneSourceName(const int lane) const
    {
        if (laneSamplePath(lane).isNotEmpty())
            return laneSampleName(lane);
        if (laneHasSample(lane))
            return "KIT";
        return "SYNTH";
    }
    bool loadLaneSample(const int lane, const juce::File& file,
                        juce::String& error)
    {
        if (lane < 0 || lane >= kLaneCount)
            return false;
        auto role = loadSingleSample(file);
        if (role == nullptr)
        {
            error = u8("No se pudo leer el audio. Formatos: WAV, AIFF, FLAC, OGG.");
            return false;
        }
        {
            const juce::SpinLock::ScopedLockType lock(sampleLock_);
            userRoles_[(size_t) lane] = role;
        }
        userSamplePaths_[(size_t) lane] = file.getFullPathName();
        if (auto* editor = getActiveEditor())
            editor->repaint();
        return true;
    }
    void clearLaneSample(const int lane)
    {
        if (lane < 0 || lane >= kLaneCount)
            return;
        {
            const juce::SpinLock::ScopedLockType lock(sampleLock_);
            userRoles_[(size_t) lane].reset();
        }
        userSamplePaths_[(size_t) lane].clear();
        if (auto* editor = getActiveEditor())
            editor->repaint();
    }

    void previewLane(const int lane, const int velocity)
    {
        if (lane < 0 || lane >= kLaneCount)
            return;
        const int write = previewWrite_.load(std::memory_order_relaxed);
        const int next = (write + 1) % kPreviewCapacity;
        if (next == previewRead_.load(std::memory_order_acquire))
            return; // queue full
        previewLane_[(size_t) write].store(lane, std::memory_order_relaxed);
        previewVelocity_[(size_t) write].store(
            juce::jlimit(1, 127, velocity), std::memory_order_relaxed);
        previewWrite_.store(next, std::memory_order_release);
    }

    void drainGeneratedMidi(juce::MidiBuffer& out) override
    {
        out = std::move(generated_);
        generated_.clear();
    }

    juce::AudioProcessorEditor* createEditor() override;
    bool hasEditor() const override { return true; }

    void prepareToPlay(const double sr, const int) override
    {
        sr_ = sr > 1000.0 ? sr : 44100.0;
        synth_.setSampleRate(sr_);
        ensureSampleKitLoaded();
    }

    void ensureSampleKitLoaded()
    {
        const int sampleIndex = kit_->getIndex() - kKitCount;
        if (sampleIndex < 0 || sampleIndex >= (int) sampleKits_.size())
        {
            const juce::SpinLock::ScopedLockType lock(sampleLock_);
            kitData_.reset();
            return;
        }

        std::shared_ptr<const SampleKitData> data;
        {
            const juce::ScopedLock lock(kitLoadLock_);
            if (sampleIndex >= (int) sampleKitCache_.size())
                sampleKitCache_.resize((size_t) sampleIndex + 1);
            if (sampleKitCache_[(size_t) sampleIndex] == nullptr)
                sampleKitCache_[(size_t) sampleIndex] =
                    loadSampleKit(sampleKits_[(size_t) sampleIndex].dir);
            data = sampleKitCache_[(size_t) sampleIndex];
        }
        {
            const juce::SpinLock::ScopedLockType lock(sampleLock_);
            kitData_ = data;
        }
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
        generated_.clear();

        const int numSamples = buffer.getNumSamples();
        const double sr = juce::jmax(8000.0, getSampleRate());
        const float level = juce::jmax(0.f, lvl_->get());

        // Manual pads / keyboard.
        drainPreview();
        for (const auto meta : midi)
        {
            const auto& m = meta.getMessage();
            if (m.isNoteOn())
                triggerNote(m.getNoteNumber(), m.getVelocity());
            else if (m.isAllNotesOff())
                allNotesOff();
        }

        // Host transport.
        bool playing = false;
        std::int64_t timeInSamples = 0;
        double bpm = 120.0;
        int projNum = 4, projDen = 4;
        if (auto* ph = getPlayHead())
            if (auto pos = ph->getPosition())
            {
                playing = pos->getIsPlaying();
                if (pos->getBpm().hasValue())
                    bpm = *pos->getBpm();
                if (pos->getTimeInSamples().hasValue())
                    timeInSamples = *pos->getTimeInSamples();
                if (pos->getTimeSignature().hasValue())
                {
                    projNum = juce::jmax(1, pos->getTimeSignature()->numerator);
                    projDen = juce::jmax(1, pos->getTimeSignature()->denominator);
                }
            }
        bpm = juce::jlimit(30.0, 300.0, bpm);
        hostBpm_.store(bpm, std::memory_order_relaxed);
        hostPlaying_.store(playing, std::memory_order_relaxed);

        const int sigChoice = sig_->getIndex();
        if (sigChoice == 0)
        {
            sigNum_.store(projNum, std::memory_order_relaxed);
            sigDen_.store(projDen, std::memory_order_relaxed);
        }
        else
        {
            static constexpr int nums[5] = { 4, 3, 6, 5, 7 };
            static constexpr int dens[5] = { 4, 4, 8, 4, 8 };
            sigNum_.store(nums[sigChoice - 1], std::memory_order_relaxed);
            sigDen_.store(dens[sigChoice - 1], std::memory_order_relaxed);
        }

        const int patIndex = pattern_->getIndex();
        const int activeSteps = patternLengthForIndex(patIndex);
        stepCount_.store(activeSteps, std::memory_order_relaxed);
        const int beatSteps = juce::jmax(
            1, stepsPerBar(sigNum_.load(), sigDen_.load()) / 4);

        const int kitIndex = juce::jlimit(0, kKitCount - 1, kit_->getIndex());
        synth_.setKit(&kKits[kitIndex]);

        const float swing = juce::jlimit(0.f, 0.6f, swing_->get());
        const float hum = juce::jlimit(0.f, 1.f, humanize_->get());
        const float accent = juce::jlimit(0.f, 1.f, accent_->get());

        // Sequencer: pattern locked to the host transport.
        if (playing)
        {
            const double sixteenthSec = 60.0 / bpm / 4.0;
            const std::int64_t sixteenthSmp =
                (std::int64_t) juce::jmax(1.0, sixteenthSec * sr);
            const std::int64_t blockStart = timeInSamples;
            const std::int64_t blockEnd = blockStart + numSamples;

            // Anchor on the step boundary at (or immediately after) the
            // current transport position. Starting exactly at zero must
            // include the downbeat instead of waiting one sixteenth.
            const auto anchor = [sixteenthSmp](const std::int64_t pos)
            {
                auto s = (pos / sixteenthSmp) * sixteenthSmp;
                if (s < pos)
                    s += sixteenthSmp;
                return s;
            };

            if (! playing_)
            {
                playing_ = true;
                nextStepAbs_ = anchor(blockStart);
            }
            else if (nextStepAbs_ < blockStart - sixteenthSmp * activeSteps * 2
                     || nextStepAbs_ > blockEnd + sixteenthSmp * activeSteps * 2)
            {
                nextStepAbs_ = anchor(blockStart);
            }

            while (nextStepAbs_ < blockEnd)
            {
                const std::int64_t absStep = nextStepAbs_ / sixteenthSmp;
                const int step = (int) (absStep % (std::int64_t) activeSteps);
                currentStep_.store(step, std::memory_order_relaxed);

                int at = (int) (nextStepAbs_ - blockStart);
                if ((step & 1) == 1)
                    at += (int) ((float) sixteenthSmp * swing);
                if (hum > 0.001f)
                {
                    const float jitter =
                        (rng_.nextFloat() * 2.f - 1.f) * 0.18f * hum;
                    at += (int) (jitter * (float) sixteenthSmp);
                }
                at = juce::jlimit(0, juce::jmax(0, numSamples - 1), at);

                for (int lane = 0; lane < kLaneCount; ++lane)
                {
                    int vel = stepVel(lane, step);
                    if (vel == 0)
                        continue;
                    if (accent > 0.001f && (step % beatSteps) == 0)
                        vel = juce::jmin(
                            127, (int) std::lround(
                                     (double) vel * (1.0 + 0.35 * accent)));
                    if (hum > 0.001f)
                        vel = juce::jlimit(
                            1, 127,
                            vel + (int) ((rng_.nextFloat() * 2.f - 1.f)
                                         * 8.f * hum));
                    triggerNote((int) kLanes[lane].note, vel);
                    const juce::MidiMessage on =
                        juce::MidiMessage::noteOn(1, kLanes[lane].note,
                                                  (float) vel / 127.f);
                    generated_.addEvent(on, at);
                    pendingOffs_.push_back(
                        { blockStart + at + (std::int64_t) (0.09 * sr),
                          kLanes[lane].note });
                }

                nextStepAbs_ += sixteenthSmp;
            }

            for (auto it = pendingOffs_.begin(); it != pendingOffs_.end();)
            {
                if (it->first < blockEnd)
                {
                    const int off = (int) juce::jlimit<std::int64_t>(
                        0, juce::jmax(0, numSamples - 1),
                        juce::jmax<std::int64_t>(0, it->first - blockStart));
                    generated_.addEvent(
                        juce::MidiMessage::noteOff(1, it->second), off);
                    it = pendingOffs_.erase(it);
                }
                else
                    ++it;
            }
        }
        else
        {
            playing_ = false;
            pendingOffs_.clear();
            currentStep_.store(-1, std::memory_order_relaxed);
        }

        synth_.render(buffer, 0, numSamples, level);
        renderSampleVoices(sampleVoices_, buffer, 0, numSamples);
    }

private:
    void drainPreview()
    {
        int read = previewRead_.load(std::memory_order_acquire);
        const int write = previewWrite_.load(std::memory_order_acquire);
        while (read != write)
        {
            const int lane = previewLane_[(size_t) read].load(
                std::memory_order_relaxed);
            const int vel = previewVelocity_[(size_t) read].load(
                std::memory_order_relaxed);
            read = (read + 1) % kPreviewCapacity;
            previewRead_.store(read, std::memory_order_release);
            triggerNote((int) kLanes[juce::jlimit(0, kLaneCount - 1, lane)].note,
                        vel);
        }
    }

    bool laneAudible(const int lane) const
    {
        bool anySolo = false;
        for (const auto& s : laneSolo_)
            anySolo = anySolo || s.load(std::memory_order_relaxed);
        if (anySolo
            && ! laneSolo_[(size_t) lane].load(std::memory_order_relaxed))
            return false;
        return ! laneMute_[(size_t) lane].load(std::memory_order_relaxed);
    }

    LaneValues laneValues(const int lane) const
    {
        LaneValues v;
        v.gain = laneGain_[(size_t) lane].load(std::memory_order_relaxed);
        v.pan = lanePan_[(size_t) lane].load(std::memory_order_relaxed);
        v.tune = laneTune_[(size_t) lane].load(std::memory_order_relaxed);
        v.decay = laneDecay_[(size_t) lane].load(std::memory_order_relaxed);
        return v;
    }

    std::shared_ptr<const SampleRole> sampleRoleForLane(const int lane) const
    {
        if (lane < 0 || lane >= kLaneCount)
            return {};
        const juce::SpinLock::ScopedLockType lock(sampleLock_);
        auto role = userRoles_[(size_t) lane];
        if (role == nullptr && kitData_ != nullptr)
            role = kitData_->roles[(size_t) lane];
        return role;
    }

    void triggerNote(const int note, const int velocity)
    {
        const int lane = laneForNote(note);
        if (lane < 0 || ! laneAudible(lane))
            return;
        const float vel = juce::jlimit(0.01f, 1.f, (float) velocity / 127.f);
        const auto values = laneValues(lane);
        auto role = sampleRoleForLane(lane);
        if (role != nullptr
            && triggerSampleVoice(sampleVoices_, lane, velocity, values.gain,
                                  values.pan, values.tune, values.decay, role,
                                  sr_, rng_))
            return;

        // A sample-kit lane without a sample (or an unreadable file) falls
        // back to a synth voice, so a hit is never silently dropped.
        int synthKit = kit_->getIndex();
        if (synthKit >= kKitCount)
            synthKit %= kKitCount;
        synth_.setKit(&kKits[juce::jlimit(0, kKitCount - 1, synthKit)]);
        synth_.trigger(lane, vel, values.tune, values.decay, values.pan,
                       values.gain);
    }

    void allNotesOff()
    {
        synth_.allOff();
        for (auto& v : sampleVoices_)
            v.active = false;
    }

    void loadWorkingGrid()
    {
        for (auto& row : grid_)
            for (auto& cell : row)
                cell.store(0, std::memory_order_relaxed);

        const int patIdx = pattern_->getIndex();
        if (patIdx >= 0 && patIdx < kPatternCount)
        {
            const auto& pattern = kPatterns[patIdx];
            for (int lane = 0; lane < kOriginalLaneCount; ++lane)
                for (int step = 0; step < kMaxSteps; ++step)
                    grid_[(size_t) lane][(size_t) step].store(
                        patternVelocity(pattern, lane, step),
                        std::memory_order_relaxed);
            stepCount_.store(patternLength(pattern), std::memory_order_relaxed);
        }
        else
        {
            stepCount_.store(
                stepsPerBar(sigNum_.load(), sigDen_.load()),
                std::memory_order_relaxed);
        }
        loadedPattern_ = patIdx;
        gridDirty_.store(false, std::memory_order_relaxed);
    }

    const juce::String getName() const override { return { "EZDrums" }; }
    bool acceptsMidi() const override { return true; }
    bool producesMidi() const override { return true; }
    double getTailLengthSeconds() const override { return 4.0; }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return { "Default" }; }
    void changeProgramName(int, const juce::String&) override {}

    void getStateInformation(juce::MemoryBlock& dest) override
    {
        juce::XmlElement x("EZDRUMS");
        x.setAttribute("version", 2);
        x.setAttribute("kit", kit_->getIndex());
        x.setAttribute("pat", pattern_->getIndex());
        x.setAttribute("swing", (double) swing_->get());
        x.setAttribute("lvl", (double) lvl_->get());
        x.setAttribute("sig", sig_->getIndex());
        x.setAttribute("hum", (double) humanize_->get());
        x.setAttribute("acc", (double) accent_->get());
        x.setAttribute("steps", stepCount_.load());
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            juce::String row;
            for (int s = 0; s < kMaxSteps; ++s)
                row += juce::String::toHexString((int) stepVel(lane, s)) + ",";
            x.setAttribute("lane" + juce::String(lane), row);
            x.setAttribute("lg" + juce::String(lane),
                          (double) laneGain(lane));
            x.setAttribute("lp" + juce::String(lane),
                          (double) lanePan(lane));
            x.setAttribute("lt" + juce::String(lane),
                          (double) laneTune(lane));
            x.setAttribute("ld" + juce::String(lane),
                          (double) laneDecay(lane));
            x.setAttribute("lm" + juce::String(lane),
                          laneMute(lane) ? 1 : 0);
            x.setAttribute("ls" + juce::String(lane),
                          laneSolo(lane) ? 1 : 0);
            x.setAttribute("sp" + juce::String(lane),
                          userSamplePaths_[(size_t) lane]);
        }
        copyXmlToBinary(x, dest);
    }

    void setStateInformation(const void* data, const int size) override
    {
        auto x = getXmlFromBinary(data, size);
        if (x == nullptr || ! x->hasTagName("EZDRUMS"))
            return;

        const auto setChoice = [](juce::AudioParameterChoice* param, int value)
        {
            if (param != nullptr)
                param->setValueNotifyingHost(
                    param->convertTo0to1((float) value));
        };
        setChoice(kit_, x->getIntAttribute("kit", 0));
        setChoice(pattern_, x->getIntAttribute("pat", 0));
        sig_->setValueNotifyingHost(
            sig_->convertTo0to1((float) x->getIntAttribute("sig", 0)));
        swing_->setValueNotifyingHost(
            swing_->convertTo0to1((float) x->getDoubleAttribute("swing", 0.0)));
        lvl_->setValueNotifyingHost(
            lvl_->convertTo0to1((float) x->getDoubleAttribute("lvl", 0.9)));
        humanize_->setValueNotifyingHost(
            humanize_->convertTo0to1((float) x->getDoubleAttribute("hum", 0.0)));
        accent_->setValueNotifyingHost(
            accent_->convertTo0to1((float) x->getDoubleAttribute("acc", 0.0)));

        loadWorkingGrid();
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            const auto parts = juce::StringArray::fromTokens(
                x->getStringAttribute("lane" + juce::String(lane)), ",", "");
            const int count = juce::jmin(kMaxSteps, parts.size());
            for (int s = 0; s < count; ++s)
                grid_[(size_t) lane][(size_t) s].store(
                    (std::uint8_t) juce::jlimit(0, 127,
                                                parts[s].getIntValue()),
                    std::memory_order_relaxed);
            setLaneGain(lane,
                        (float) x->getDoubleAttribute(
                            "lg" + juce::String(lane), 1.0));
            setLanePan(lane,
                       (float) x->getDoubleAttribute(
                           "lp" + juce::String(lane),
                           (double) kLanePan[(size_t) lane]));
            setLaneTune(lane,
                        (float) x->getDoubleAttribute(
                            "lt" + juce::String(lane), 0.0));
            setLaneDecay(lane,
                         (float) x->getDoubleAttribute(
                             "ld" + juce::String(lane), 1.0));
            setLaneMute(lane,
                        x->getIntAttribute("lm" + juce::String(lane), 0) != 0);
            setLaneSolo(lane,
                        x->getIntAttribute("ls" + juce::String(lane), 0) != 0);

            const auto samplePath = x->getStringAttribute(
                "sp" + juce::String(lane));
            if (samplePath.isNotEmpty())
            {
                juce::String error;
                loadLaneSample(lane, juce::File(samplePath), error);
            }
            else
                clearLaneSample(lane);
        }
        if (x->hasAttribute("steps"))
            stepCount_.store(
                juce::jlimit(1, kMaxSteps, x->getIntAttribute("steps", 16)),
                std::memory_order_relaxed);
        loadedPattern_ = pattern_->getIndex();
        gridDirty_.store(false, std::memory_order_relaxed);
        ensureSampleKitLoaded();
    }

public:
    // ---- audio export -------------------------------------------------------
    juce::File defaultExportFile(const double bpm) const
    {
        const auto dir = juce::File::getSpecialLocation(
                             juce::File::userMusicDirectory)
                             .getChildFile("EZMusicProduction")
                             .getChildFile("Exports");
        dir.createDirectory();
        auto safe = juce::File::createLegalFileName(currentKitName());
        safe = safe.replaceCharacter(' ', '_');
        const auto pattern = juce::File::createLegalFileName(
            patternNameForIndex(pattern_->getIndex()));
        const auto bpmText = juce::String(bpm, 0);
        return dir.getChildFile("EZDrums_" + pattern + "_" + safe + "_"
                                + bpmText + "bpm.wav")
            .getNonexistentSibling();
    }

    bool exportLoop(const juce::File& file, const int loops,
                    const double bpm, juce::String& error)
    {
        if (file == juce::File{})
        {
            error = u8("Ruta de exportación vacía.");
            return false;
        }
        const double sr = juce::jmax(8000.0, sr_);
        const int steps = juce::jlimit(1, kMaxSteps, uiStepCount());
        const int loopCount = juce::jlimit(1, 16, loops);
        const double sixteenth = 60.0 / juce::jlimit(30.0, 300.0, bpm) / 4.0;
        const std::int64_t stepSamples =
            (std::int64_t) juce::jmax(1.0, sixteenth * sr);
        const std::int64_t bodySamples =
            stepSamples * (std::int64_t) steps * (std::int64_t) loopCount;
        const std::int64_t tailSamples = (std::int64_t) (3.0 * sr);
        const int total = (int) juce::jmin<std::int64_t>(
            bodySamples + tailSamples, (std::int64_t) (sr * 60.0 * 10.0));
        if (total < 16)
        {
            error = u8("Patrón demasiado corto.");
            return false;
        }

        std::array<std::shared_ptr<const SampleRole>, kLaneCount> roles;
        std::array<LaneValues, kLaneCount> values;
        std::array<bool, kLaneCount> audible {};
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            roles[(size_t) lane] = sampleRoleForLane(lane);
            values[(size_t) lane] = laneValues(lane);
            audible[(size_t) lane] = laneAudible(lane);
        }

        juce::AudioBuffer<float> out(2, total);
        out.clear();
        DrumSynth localSynth;
        localSynth.setSampleRate(sr);
        int synthKit = kit_->getIndex();
        if (synthKit >= kKitCount)
            synthKit %= kKitCount;
        localSynth.setKit(&kKits[juce::jlimit(0, kKitCount - 1, synthKit)]);

        std::array<SampleVoice, 64> voices {};
        juce::Random random(0x5EED1234);

        struct Event
        {
            std::int64_t pos = 0;
            int lane = 0;
            int velocity = 0;
        };
        std::vector<Event> events;
        events.reserve((size_t) steps * (size_t) loopCount * 8);
        const float swing = juce::jlimit(0.f, 0.6f, swing_->get());
        const float hum = juce::jlimit(0.f, 1.f, humanize_->get());
        const float accent = juce::jlimit(0.f, 1.f, accent_->get());
        const int beatSteps = juce::jmax(
            1, stepsPerBar(barNum(), barDen()) / 4);
        for (int loop = 0; loop < loopCount; ++loop)
            for (int step = 0; step < steps; ++step)
            {
                std::int64_t pos =
                    ((std::int64_t) loop * steps + step) * stepSamples;
                if ((step & 1) == 1)
                    pos += (std::int64_t) (swing * (float) stepSamples);
                if (hum > 0.001f)
                    pos += (std::int64_t) (
                        ((random.nextFloat() * 2.f - 1.f) * 0.18f * hum)
                        * (float) stepSamples);
                pos = juce::jmax<std::int64_t>(0, pos);
                for (int lane = 0; lane < kLaneCount; ++lane)
                {
                    if (! audible[(size_t) lane])
                        continue;
                    int vel = stepVel(lane, step);
                    if (vel == 0)
                        continue;
                    if (accent > 0.001f && (step % beatSteps) == 0)
                        vel = juce::jmin(
                            127, (int) std::lround(
                                     (double) vel * (1.0 + 0.35 * accent)));
                    if (hum > 0.001f)
                        vel = juce::jlimit(
                            1, 127,
                            vel + (int) ((random.nextFloat() * 2.f - 1.f)
                                         * 8.f * hum));
                    events.push_back({ pos, lane, vel });
                }
            }
        std::sort(events.begin(), events.end(),
                  [](const Event& a, const Event& b)
                  { return a.pos < b.pos; });

        const int blockSize = 128;
        size_t nextEvent = 0;
        for (int blockStart = 0; blockStart < total; blockStart += blockSize)
        {
            const int blockLen = juce::jmin(blockSize, total - blockStart);
            const auto blockEnd = (std::int64_t) blockStart + blockLen;
            while (nextEvent < events.size()
                   && events[nextEvent].pos < blockEnd)
            {
                const auto& e = events[nextEvent++];
                if (e.pos >= (std::int64_t) blockStart)
                {
                    const auto& lv = values[(size_t) e.lane];
                    if (! triggerSampleVoice(
                            voices, e.lane, e.velocity, lv.gain, lv.pan,
                            lv.tune, lv.decay, roles[(size_t) e.lane], sr,
                            random))
                        localSynth.trigger(e.lane,
                                           (float) e.velocity / 127.f,
                                           lv.tune, lv.decay, lv.pan,
                                           lv.gain);
                }
            }
            localSynth.render(out, blockStart, blockLen,
                              juce::jmax(0.f, lvl_->get()));
            renderSampleVoices(voices, out, blockStart, blockLen);
        }

        float peak = 0.f;
        for (int c = 0; c < 2; ++c)
            for (int i = 0; i < total; ++i)
                peak = juce::jmax(peak, std::abs(out.getSample(c, i)));
        if (peak > 0.99f)
            out.applyGain(0.99f / peak);

        auto fileStream = file.createOutputStream();
        if (fileStream == nullptr || ! fileStream->openedOk())
        {
            error = u8("No se pudo crear el archivo WAV.");
            return false;
        }
        std::unique_ptr<juce::OutputStream> stream = std::move(fileStream);
        juce::WavAudioFormat wav;
        const auto options = juce::AudioFormatWriterOptions{}
                                 .withSampleRate(sr)
                                 .withNumChannels(2)
                                 .withBitsPerSample(24);
        auto writer = wav.createWriterFor(stream, options);
        if (writer == nullptr)
        {
            error = u8("No se pudo iniciar el escritor WAV.");
            return false;
        }
        if (! writer->writeFromAudioSampleBuffer(out, 0, total))
        {
            error = u8("Error escribiendo el WAV.");
            return false;
        }
        return true;
    }

    juce::AudioParameterChoice* kit_ = nullptr;
    juce::AudioParameterChoice* pattern_ = nullptr;
    juce::AudioParameterChoice* sig_ = nullptr;
    juce::AudioParameterFloat* swing_ = nullptr;
    juce::AudioParameterFloat* lvl_ = nullptr;
    juce::AudioParameterFloat* humanize_ = nullptr;
    juce::AudioParameterFloat* accent_ = nullptr;

    DrumSynth synth_;
    double sr_ = 44100.0;
    std::vector<SampleKitInfo> sampleKits_;
    std::vector<std::shared_ptr<const SampleKitData>> sampleKitCache_;
    std::shared_ptr<const SampleKitData> kitData_;
    std::array<std::shared_ptr<const SampleRole>, kLaneCount> userRoles_;
    std::array<juce::String, kLaneCount> userSamplePaths_;
    std::array<SampleVoice, 64> sampleVoices_ {};
    juce::Random rng_ { 0xC0FFEE };

    std::array<std::atomic<float>, kLaneCount> laneGain_ {};
    std::array<std::atomic<float>, kLaneCount> lanePan_ {};
    std::array<std::atomic<float>, kLaneCount> laneTune_ {};
    std::array<std::atomic<float>, kLaneCount> laneDecay_ {};
    std::array<std::atomic<bool>, kLaneCount> laneMute_ {};
    std::array<std::atomic<bool>, kLaneCount> laneSolo_ {};

    std::array<std::array<std::atomic<std::uint8_t>, kMaxSteps>,
               kLaneCount> grid_ {};
    std::atomic<int> stepCount_ { 16 };
    std::atomic<int> sigNum_ { 4 }, sigDen_ { 4 };
    std::atomic<int> currentStep_ { -1 };
    std::atomic<bool> gridDirty_ { false };
    std::atomic<bool> hostPlaying_ { false };
    std::atomic<double> hostBpm_ { 120.0 };
    bool playing_ = false;
    int loadedPattern_ = 0;
    std::int64_t nextStepAbs_ = 0;
    juce::MidiBuffer generated_;
    std::vector<std::pair<std::int64_t, int>> pendingOffs_;

    mutable juce::SpinLock sampleLock_;
    juce::CriticalSection kitLoadLock_;

    static constexpr int kPreviewCapacity = 16;
    std::array<std::atomic<int>, kPreviewCapacity> previewLane_ {};
    std::array<std::atomic<int>, kPreviewCapacity> previewVelocity_ {};
    std::atomic<int> previewWrite_ { 0 }, previewRead_ { 0 };
};

// =========================================================================
// Editor
// =========================================================================
namespace {

namespace ui {
const juce::Colour bg { 0xff0a0d13 };
const juce::Colour panel { 0xff121722 };
const juce::Colour panel2 { 0xff1a2030 };
const juce::Colour panel3 { 0xff232b3d };
const juce::Colour line { 0xff2d3649 };
const juce::Colour text { 0xffeef3fb };
const juce::Colour muted { 0xff8f9bb1 };
const juce::Colour faint { 0xff657086 };
const juce::Colour accent { 0xffffa24a };
const juce::Colour mint { 0xff4cd7c0 };
const juce::Colour danger { 0xffff5d6c };
const juce::Colour good { 0xff5ee08a };
} // namespace ui

juce::Font uiFont(const float height, const bool bold = false)
{
    juce::Font f { juce::FontOptions(height) };
    if (bold)
        f.setBold(true);
    return f;
}

juce::Colour laneColour(const int lane)
{
    static const juce::Colour colours[kLaneCount] = {
        juce::Colour(0xffff7a59), juce::Colour(0xff4fd1c5),
        juce::Colour(0xffffc857), juce::Colour(0xff63b3ed),
        juce::Colour(0xffb794f4), juce::Colour(0xfff6ad55),
        juce::Colour(0xffed64a6), juce::Colour(0xff68d391),
        juce::Colour(0xffff8a80), juce::Colour(0xffa3e635),
        juce::Colour(0xff38bdf8), juce::Colour(0xfffb923c),
        juce::Colour(0xffc084fc), juce::Colour(0xfff472b6),
        juce::Colour(0xfffacc15), juce::Colour(0xff2dd4bf)
    };
    return colours[juce::jlimit(0, kLaneCount - 1, lane)];
}

void drawPanel(juce::Graphics& g, const juce::Rectangle<float> r,
               const juce::Colour fill = ui::panel,
               const juce::Colour outline = ui::line,
               const float radius = 12.f)
{
    g.setColour(fill);
    g.fillRoundedRectangle(r, radius);
    g.setColour(outline);
    g.drawRoundedRectangle(r.reduced(0.5f), radius, 1.f);
}

void styleButton(juce::TextButton& button, const bool primary = false)
{
    button.setColour(juce::TextButton::buttonColourId,
                     primary ? ui::accent.withAlpha(0.18f) : ui::panel2);
    button.setColour(juce::TextButton::buttonOnColourId,
                     primary ? ui::accent : ui::mint);
    button.setColour(juce::TextButton::textColourOffId,
                     primary ? ui::accent : ui::text);
    button.setColour(juce::TextButton::textColourOnId, ui::bg);
}

void styleSlider(juce::Slider& slider, const double min, const double max,
                 const double step)
{
    slider.setSliderStyle(juce::Slider::LinearHorizontal);
    slider.setTextBoxStyle(juce::Slider::TextBoxRight, false, 48, 18);
    slider.setRange(min, max, step);
    slider.setColour(juce::Slider::trackColourId, ui::accent.withAlpha(0.7f));
    slider.setColour(juce::Slider::backgroundColourId, ui::panel3);
    slider.setColour(juce::Slider::thumbColourId, ui::accent);
    slider.setColour(juce::Slider::textBoxTextColourId, ui::text);
    slider.setColour(juce::Slider::textBoxBackgroundColourId, ui::panel2);
    slider.setColour(juce::Slider::textBoxOutlineColourId, ui::line);
    slider.setColour(juce::Slider::textBoxHighlightColourId,
                     ui::accent.withAlpha(0.4f));
}

class DrumsLookAndFeel : public juce::LookAndFeel_V4
{
public:
    DrumsLookAndFeel()
    {
        setColour(juce::ComboBox::backgroundColourId, ui::panel2);
        setColour(juce::ComboBox::outlineColourId, ui::line);
        setColour(juce::ComboBox::textColourId, ui::text);
        setColour(juce::ComboBox::arrowColourId, ui::accent);
        setColour(juce::PopupMenu::backgroundColourId, ui::panel2);
        setColour(juce::PopupMenu::textColourId, ui::text);
        setColour(juce::PopupMenu::highlightedBackgroundColourId,
                  ui::accent.withAlpha(0.25f));
        setColour(juce::PopupMenu::highlightedTextColourId, ui::text);
        setColour(juce::Label::textColourId, ui::text);
        setColour(juce::TextButton::buttonColourId, ui::panel2);
        setColour(juce::TextButton::textColourOffId, ui::text);
        setColour(juce::Slider::textBoxTextColourId, ui::text);
        setColour(juce::Slider::textBoxBackgroundColourId, ui::panel2);
        setColour(juce::Slider::textBoxOutlineColourId, ui::line);
        setColour(juce::TooltipWindow::backgroundColourId, ui::panel2);
        setColour(juce::TooltipWindow::textColourId, ui::text);
    }

    juce::Font getComboBoxFont(juce::ComboBox&) override
    {
        return uiFont(12.f, true);
    }
    juce::Font getPopupMenuFont() override { return uiFont(12.f); }
    juce::Font getLabelFont(juce::Label&) override { return uiFont(12.f); }
};

class NavButton : public juce::Button
{
public:
    explicit NavButton(const juce::String& label) : juce::Button(label)
    {
        setClickingTogglesState(true);
        setRadioGroupId(0x455A);
    }

    void paintButton(juce::Graphics& g, const bool over,
                     const bool down) override
    {
        auto r = getLocalBounds().toFloat().reduced(2.f);
        const bool active = getToggleState();
        g.setColour(active ? ui::accent.withAlpha(0.16f)
                           : (over || down ? ui::panel3 : ui::panel));
        g.fillRoundedRectangle(r, 8.f);
        if (active)
        {
            g.setColour(ui::accent);
            g.fillRoundedRectangle(r.removeFromBottom(2.f), 1.f);
        }
        g.setColour(active ? ui::text : ui::muted);
        g.setFont(uiFont(11.5f, true));
        g.drawText(getButtonText(), r, juce::Justification::centred);
    }
};

} // namespace

// ---- Pads -------------------------------------------------------------------
class PadComponent : public juce::Component
{
public:
    PadComponent(EzDrumsProcessor& processor, const int lane)
        : p(processor), lane_(lane)
    {
        setMouseCursor(juce::MouseCursor::PointingHandCursor);
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat().reduced(2.f);
        const auto colour = laneColour(lane_);
        const int current = p.currentStep();
        const bool hit = current >= 0
                         && p.stepVel(lane_, current) > 0;
        const bool audible = p.laneAudibleForDisplay(lane_);

        juce::ColourGradient gradient(
            colour.withAlpha(hit ? 0.58f : 0.16f),
            r.getTopLeft(),
            colour.withAlpha(hit ? 0.18f : 0.025f),
            r.getBottomRight(), false);
        g.setGradientFill(gradient);
        g.fillRoundedRectangle(r, 11.f);

        g.setColour(hit ? colour.withAlpha(0.9f) : ui::line);
        g.drawRoundedRectangle(r, 11.f, hit ? 2.f : 1.f);

        if (hit)
        {
            g.setColour(colour.withAlpha(0.16f));
            g.fillRoundedRectangle(r.reduced(4.f), 8.f);
        }

        auto content = r.reduced(13.f, 10.f);
        g.setColour(audible ? ui::text : ui::faint);
        g.setFont(uiFont(15.f, true));
        g.drawFittedText(p.laneDisplayName(lane_),
                         content.removeFromTop(20.f).toNearestInt(),
                         juce::Justification::centredLeft, 1);

        g.setColour(colour.withAlpha(0.9f));
        g.setFont(uiFont(11.f, true));
        g.drawText(p.laneShortName(lane_), content.removeFromTop(17.f),
                   juce::Justification::centredLeft);

        auto bottom = r.reduced(13.f, 10.f).removeFromBottom(18.f);
        g.setColour(ui::faint);
        g.setFont(uiFont(9.f, false));
        g.drawText("NOTE " + juce::String(p.laneNote(lane_)),
                   bottom.removeFromLeft(52.f),
                   juce::Justification::centredLeft);

        const auto source = p.laneSourceName(lane_);
        auto badge = bottom.removeFromRight(juce::jmin(98.f, bottom.getWidth()));
        g.setColour(colour.withAlpha(0.13f));
        g.fillRoundedRectangle(badge, 5.f);
        g.setColour(colour.withAlpha(0.95f));
        g.setFont(uiFont(8.5f, true));
        g.drawFittedText(source, badge.toNearestInt().reduced(4, 0),
                         juce::Justification::centred, 1);

        if (! audible)
        {
            g.setColour(juce::Colours::black.withAlpha(0.48f));
            g.fillRoundedRectangle(r, 11.f);
            g.setColour(ui::danger);
            g.setFont(uiFont(10.f, true));
            g.drawText("MUTE", r, juce::Justification::centred);
        }
    }

    void mouseDown(const juce::MouseEvent& e) override
    {
        if (e.mods.isLeftButtonDown())
            p.previewLane(lane_, 112);
    }

private:
    EzDrumsProcessor& p;
    int lane_;
};

// ---- Step cells -------------------------------------------------------------
class StepCell : public juce::Component
{
public:
    StepCell(EzDrumsProcessor& processor, int* sharedPaint, const int lane,
             const int step)
        : p(processor), paintFlag(sharedPaint), lane_(lane), step_(step)
    {
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat().reduced(1.f);
        const int vel = p.stepVel(lane_, step_);
        const auto colour = laneColour(lane_);
        const int beat = juce::jmax(1, p.stepsPerBeat());
        const bool onBeat = (step_ % beat) == 0;

        g.setColour(onBeat ? ui::panel3 : ui::panel2);
        g.fillRoundedRectangle(r, 3.f);

        if (vel > 0)
        {
            const float k = (float) vel / 127.f;
            const float height = 4.f + (r.getHeight() - 8.f) * k;
            auto bar = r.withTrimmedTop(r.getHeight() - height).reduced(2.f, 1.f);
            g.setColour(colour.withAlpha(0.35f + 0.65f * k));
            g.fillRoundedRectangle(bar, 2.f);
            g.setColour(colour.withAlpha(0.95f));
            g.fillRect(bar.getX(), bar.getY(), bar.getWidth(), 1.5f);
        }

        g.setColour(ui::line.withAlpha(onBeat ? 0.9f : 0.55f));
        g.drawRoundedRectangle(r, 3.f, 1.f);

        if (p.currentStep() == step_)
        {
            g.setColour(ui::text.withAlpha(0.95f));
            g.fillRect(r.getX() + 2.f, r.getY() + 1.f, r.getWidth() - 4.f,
                       2.f);
        }
    }

    void mouseDown(const juce::MouseEvent& e) override
    {
        if (e.mods.isRightButtonDown() || e.mods.isAltDown())
            *paintFlag = 0;
        else
            *paintFlag = p.stepVel(lane_, step_) > 0 ? 0 : 110;
        applyValue(*paintFlag);
    }

    void mouseDrag(const juce::MouseEvent& e) override
    {
        if (e.mods.isShiftDown())
        {
            const float unit = 1.f - (float) e.position.y
                                         / (float) juce::jmax(1, getHeight());
            const int vel = juce::jlimit(1, 127,
                                         (int) std::lround(unit * 127.f));
            *paintFlag = vel;
            applyValue(vel);
            return;
        }
        // Plain horizontal painting across cells is handled by mouseEnter;
        // make sure the starting cell follows the pointer too.
        applyValue(*paintFlag);
    }

    void mouseEnter(const juce::MouseEvent& e) override
    {
        if (*paintFlag >= 0 && e.mods.isAnyMouseButtonDown())
            applyValue(*paintFlag);
    }

    void mouseUp(const juce::MouseEvent&) override { *paintFlag = -1; }

private:
    void applyValue(const int value)
    {
        p.setStepVel(lane_, step_,
                     (std::uint8_t) juce::jlimit(0, 127, value));
        repaint();
    }

    EzDrumsProcessor& p;
    int* paintFlag;
    int lane_, step_;
};

// ---- Lane header ------------------------------------------------------------
class LaneLabel : public juce::Component
{
public:
    LaneLabel(EzDrumsProcessor& processor, const int lane)
        : p(processor), lane_(lane)
    {
        mute.setButtonText("M");
        mute.setClickingTogglesState(true);
        mute.setTooltip("Silenciar");
        styleButton(mute);
        mute.setColour(juce::TextButton::buttonOnColourId, ui::danger);
        mute.setColour(juce::TextButton::textColourOnId, ui::bg);
        mute.onClick = [this]
        { p.setLaneMute(lane_, mute.getToggleState()); };
        addAndMakeVisible(mute);

        solo.setButtonText("S");
        solo.setClickingTogglesState(true);
        solo.setTooltip("Solo");
        styleButton(solo);
        solo.setColour(juce::TextButton::buttonOnColourId, ui::mint);
        solo.setColour(juce::TextButton::textColourOnId, ui::bg);
        solo.onClick = [this]
        { p.setLaneSolo(lane_, solo.getToggleState()); };
        addAndMakeVisible(solo);
        refresh();
    }

    void refresh()
    {
        mute.setToggleState(p.laneMute(lane_), juce::dontSendNotification);
        solo.setToggleState(p.laneSolo(lane_), juce::dontSendNotification);
        source_ = p.laneSourceName(lane_);
        repaint();
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat();
        g.setColour(laneColour(lane_).withAlpha(0.13f));
        g.fillRoundedRectangle(r.reduced(1.f), 4.f);
        g.setColour(laneColour(lane_));
        g.fillRoundedRectangle(r.removeFromLeft(3.f).reduced(1.f, 5.f), 1.5f);

        auto textArea = getLocalBounds().reduced(8, 1);
        textArea.removeFromRight(48);
        g.setColour(p.laneAudibleForDisplay(lane_) ? ui::text : ui::faint);
        g.setFont(uiFont(10.5f, true));
        g.drawFittedText(p.laneDisplayName(lane_),
                         textArea.removeFromTop(11).toNearestInt(),
                         juce::Justification::centredLeft, 1);
        g.setColour(ui::faint);
        g.setFont(uiFont(8.f, false));
        g.drawFittedText("N" + juce::String(p.laneNote(lane_)) + "  " + source_,
                         textArea.removeFromTop(8).toNearestInt(),
                         juce::Justification::centredLeft, 1);
    }

    void mouseDown(const juce::MouseEvent& e) override
    {
        if (e.mods.isLeftButtonDown())
            p.previewLane(lane_, 100);
    }

    void resized() override
    {
        auto r = getLocalBounds().reduced(2, 2);
        auto buttons = r.removeFromRight(44);
        mute.setBounds(buttons.removeFromLeft(20));
        buttons.removeFromLeft(4);
        solo.setBounds(buttons.removeFromLeft(20));
    }

private:
    EzDrumsProcessor& p;
    int lane_;
    juce::TextButton mute, solo;
    juce::String source_;
};

// ---- Mixer strip ------------------------------------------------------------
class LaneStrip : public juce::Component
{
public:
    LaneStrip(EzDrumsProcessor& processor, const int lane,
              std::function<void(int)> loadSample,
              std::function<void(int)> clearSample)
        : p(processor), lane_(lane), loadCallback(std::move(loadSample)),
          clearCallback(std::move(clearSample))
    {
        sampleBtn.setButtonText("SAMPLE");
        styleButton(sampleBtn);
        sampleBtn.onClick = [this] { if (loadCallback) loadCallback(lane_); };
        addAndMakeVisible(sampleBtn);

        clearBtn.setButtonText("X");
        styleButton(clearBtn);
        clearBtn.setTooltip("Quitar sample del pad");
        clearBtn.onClick = [this] { if (clearCallback) clearCallback(lane_); };
        addAndMakeVisible(clearBtn);

        mute.setButtonText("M");
        mute.setClickingTogglesState(true);
        styleButton(mute);
        mute.setColour(juce::TextButton::buttonOnColourId, ui::danger);
        mute.setColour(juce::TextButton::textColourOnId, ui::bg);
        mute.onClick = [this]
        { p.setLaneMute(lane_, mute.getToggleState()); };
        addAndMakeVisible(mute);

        solo.setButtonText("S");
        solo.setClickingTogglesState(true);
        styleButton(solo);
        solo.setColour(juce::TextButton::buttonOnColourId, ui::mint);
        solo.setColour(juce::TextButton::textColourOnId, ui::bg);
        solo.onClick = [this]
        { p.setLaneSolo(lane_, solo.getToggleState()); };
        addAndMakeVisible(solo);

        setupSlider(gain, capGain, "GAN", 0.0, 2.0, 0.01,
                    [this](double v) { p.setLaneGain(lane_, (float) v); });
        setupSlider(pan, capPan, "PAN", -1.0, 1.0, 0.01,
                    [this](double v) { p.setLanePan(lane_, (float) v); });
        setupSlider(tune, capTune, "TUNE", -12.0, 12.0, 0.1,
                    [this](double v) { p.setLaneTune(lane_, (float) v); });
        setupSlider(decay, capDecay, "DECAY", 0.25, 3.0, 0.01,
                    [this](double v) { p.setLaneDecay(lane_, (float) v); });
        refresh();
    }

    void refresh()
    {
        gain.setValue(p.laneGain(lane_), juce::dontSendNotification);
        pan.setValue(p.lanePan(lane_), juce::dontSendNotification);
        tune.setValue(p.laneTune(lane_), juce::dontSendNotification);
        decay.setValue(p.laneDecay(lane_), juce::dontSendNotification);
        mute.setToggleState(p.laneMute(lane_), juce::dontSendNotification);
        solo.setToggleState(p.laneSolo(lane_), juce::dontSendNotification);
        source_ = p.laneSourceName(lane_);
        repaint();
    }

    void paint(juce::Graphics& g) override
    {
        auto r = getLocalBounds().toFloat().reduced(1.f);
        drawPanel(g, r, p.laneAudibleForDisplay(lane_) ? ui::panel : ui::bg,
                  ui::line, 10.f);
        auto top = r.reduced(10.f, 7.f);
        g.setColour(laneColour(lane_));
        g.fillRoundedRectangle(top.removeFromTop(3.f), 1.5f);
        top.removeFromTop(7.f);
        g.setColour(ui::text);
        g.setFont(uiFont(11.f, true));
        g.drawFittedText(p.laneDisplayName(lane_),
                         top.removeFromTop(15).toNearestInt(),
                         juce::Justification::centredLeft, 1);
        g.setColour(ui::faint);
        g.setFont(uiFont(8.f, false));
        g.drawFittedText("N" + juce::String(p.laneNote(lane_)),
                         top.removeFromTop(11).toNearestInt(),
                         juce::Justification::centredLeft, 1);
        top.removeFromTop(2.f);
        g.setColour(laneColour(lane_).withAlpha(0.12f));
        auto badge = top.removeFromTop(17.f);
        g.fillRoundedRectangle(badge, 4.f);
        g.setColour(laneColour(lane_));
        g.setFont(uiFont(8.f, true));
        g.drawFittedText(source_, badge.toNearestInt().reduced(4, 0),
                         juce::Justification::centred, 1);
    }

    void resized() override
    {
        auto r = getLocalBounds().reduced(7, 6);
        r.removeFromTop(50);
        auto sampleRow = r.removeFromTop(22);
        sampleBtn.setBounds(sampleRow.removeFromLeft(78));
        sampleRow.removeFromLeft(3);
        clearBtn.setBounds(sampleRow.removeFromLeft(24));
        auto modRow = r.removeFromTop(17);
        mute.setBounds(modRow.removeFromLeft(30));
        modRow.removeFromLeft(4);
        solo.setBounds(modRow.removeFromLeft(30));
        r.removeFromTop(8);

        auto place = [&r](juce::Label& label, juce::Slider& slider)
        {
            label.setBounds(r.removeFromTop(12));
            slider.setBounds(r.removeFromTop(20));
            r.removeFromTop(5);
        };
        place(capGain, gain);
        place(capPan, pan);
        place(capTune, tune);
        place(capDecay, decay);
    }

private:
    void setupSlider(juce::Slider& slider, juce::Label& caption,
                     const juce::String& text, const double min,
                     const double max, const double step,
                     std::function<void(double)> onChange)
    {
        caption.setText(text, juce::dontSendNotification);
        caption.setColour(juce::Label::textColourId, ui::faint);
        caption.setFont(uiFont(8.f, true));
        caption.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(caption);
        styleSlider(slider, min, max, step);
        slider.onValueChange = [&slider, cb = std::move(onChange)]
        { cb(slider.getValue()); };
        addAndMakeVisible(slider);
    }

    EzDrumsProcessor& p;
    int lane_;
    std::function<void(int)> loadCallback, clearCallback;
    juce::TextButton sampleBtn, clearBtn, mute, solo;
    juce::Slider gain, pan, tune, decay;
    juce::Label capGain, capPan, capTune, capDecay;
    juce::String source_;
};


// ---- Play page --------------------------------------------------------------
class PlayPage : public juce::Component
{
public:
    explicit PlayPage(EzDrumsProcessor& processor) : p(processor)
    {
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            pads[(size_t) lane] = std::make_unique<PadComponent>(p, lane);
            addAndMakeVisible(*pads[(size_t) lane]);
        }

        setupSlider(swing, swingCap, "SWING", 0.0, 0.6, 0.01,
                    [this](double v) { *p.swingParam() = (float) v; });
        setupSlider(humanize, humanizeCap, "HUMANIZE", 0.0, 1.0, 0.01,
                    [this](double v) { *p.humanizeParam() = (float) v; });
        setupSlider(accent, accentCap, "ACCENT", 0.0, 1.0, 0.01,
                    [this](double v) { *p.accentParam() = (float) v; });

        fillBtn.setButtonText("FILL");
        styleButton(fillBtn);
        fillBtn.onClick = [this] { p.applyFill(); repaintPads(); };
        addAndMakeVisible(fillBtn);

        accentBtn.setButtonText("ACENTOS");
        styleButton(accentBtn);
        accentBtn.onClick = [this] { p.applyAccent(); repaintPads(); };
        addAndMakeVisible(accentBtn);

        clearBtn.setButtonText("VACIAR");
        styleButton(clearBtn);
        clearBtn.onClick = [this] { p.clearGrid(); repaintPads(); };
        addAndMakeVisible(clearBtn);

        exportBtn.setButtonText("EXPORTAR LOOP");
        styleButton(exportBtn, true);
        exportBtn.onClick = [this] { exportLoop(); };
        addAndMakeVisible(exportBtn);

        openFolderBtn.setButtonText("ABRIR EXPORTS");
        styleButton(openFolderBtn);
        openFolderBtn.onClick = [this]
        {
            juce::File::getSpecialLocation(juce::File::userMusicDirectory)
                .getChildFile("EZMusicProduction/Exports")
                .revealToUser();
        };
        addAndMakeVisible(openFolderBtn);

        kitInfo.setColour(juce::Label::textColourId, ui::text);
        kitInfo.setFont(uiFont(12.f, true));
        kitInfo.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(kitInfo);

        patternInfo.setColour(juce::Label::textColourId, ui::muted);
        patternInfo.setFont(uiFont(10.f));
        patternInfo.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(patternInfo);

        pageHint.setColour(juce::Label::textColourId, ui::faint);
        pageHint.setFont(uiFont(9.5f));
        pageHint.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(pageHint);

        tick();
    }

    void tick()
    {
        syncSlider(swing, p.swingValue());
        syncSlider(humanize, p.humanizeValue());
        syncSlider(accent, p.accentValue());

        kitInfo.setText(p.currentKitName()
                            + (p.currentKitIsSample() ? u8("  ·  SAMPLE KIT")
                                                      : u8("  ·  SYNTH KIT")),
                        juce::dontSendNotification);
        const int pat = p.patternParam()->getIndex();
        patternInfo.setText(
            p.patternNameForIndex(pat) + u8("  ·  ")
                + p.patternCategoryForIndex(pat) + u8("  ·  ")
                + juce::String(p.uiStepCount()) + u8(" pasos"),
            juce::dontSendNotification);
        pageHint.setText(
            p.currentKitIsSample() && p.currentKitFolder().isNotEmpty()
                ? "Kit: " + p.currentKitFolder()
                : u8("Los pads aceptan samples propios desde la pestaña MEZCLA."),
            juce::dontSendNotification);

        const int step = p.currentStep();
        if (step != lastStep_)
        {
            lastStep_ = step;
            repaintPads();
        }
    }

    void paint(juce::Graphics& g) override
    {
        g.fillAll(ui::bg);
        drawPanel(g, leftPanel.toFloat(), ui::panel, ui::line, 14.f);
        drawPanel(g, rightPanel.toFloat(), ui::panel, ui::line, 14.f);

        auto r = rightPanel.reduced(16);
        g.setColour(ui::accent);
        g.setFont(uiFont(10.f, true));
        g.drawText("GROOVE", r.removeFromTop(16).toNearestInt(),
                   juce::Justification::centredLeft);
        r.removeFromTop(4);
        r.removeFromTop(132);
        r.removeFromTop(10 + 26 + 10);
        g.setColour(ui::mint);
        g.drawText("KIT", r.removeFromTop(16).toNearestInt(),
                   juce::Justification::centredLeft);
        r.removeFromTop(2 + 20 + 18 + 10);
        g.setColour(ui::accent);
        g.drawText("AUDIO", r.removeFromTop(16).toNearestInt(),
                   juce::Justification::centredLeft);
    }

    void resized() override
    {
        auto area = getLocalBounds().reduced(14);
        const int leftWidth = juce::jmax(520, (int) (area.getWidth() * 0.63f));
        leftPanel = area.removeFromLeft(leftWidth);
        area.removeFromLeft(12);
        rightPanel = area;

        auto gridArea = leftPanel.reduced(14);
        const int gap = 8;
        const int cellW = (gridArea.getWidth() - gap * 3) / 4;
        const int cellH = (gridArea.getHeight() - gap * 3) / 4;
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            const int col = lane % 4;
            const int row = lane / 4;
            pads[(size_t) lane]->setBounds(
                gridArea.getX() + col * (cellW + gap),
                gridArea.getY() + row * (cellH + gap), cellW, cellH);
        }

        auto r = rightPanel.reduced(16);
        r.removeFromTop(20);
        auto place = [&r](juce::Label& cap, juce::Slider& s)
        {
            cap.setBounds(r.removeFromTop(12));
            s.setBounds(r.removeFromTop(28));
            r.removeFromTop(4);
        };
        place(swingCap, swing);
        place(humanizeCap, humanize);
        place(accentCap, accent);
        r.removeFromTop(10);

        auto buttonRow = r.removeFromTop(26);
        const int bw = (buttonRow.getWidth() - 8) / 3;
        fillBtn.setBounds(buttonRow.removeFromLeft(bw));
        buttonRow.removeFromLeft(4);
        accentBtn.setBounds(buttonRow.removeFromLeft(bw));
        buttonRow.removeFromLeft(4);
        clearBtn.setBounds(buttonRow.removeFromLeft(bw));
        r.removeFromTop(10);

        r.removeFromTop(18);
        kitInfo.setBounds(r.removeFromTop(20));
        patternInfo.setBounds(r.removeFromTop(18));
        r.removeFromTop(10);
        r.removeFromTop(18);
        exportBtn.setBounds(r.removeFromTop(28));
        r.removeFromTop(6);
        openFolderBtn.setBounds(r.removeFromTop(26));
        r.removeFromBottom(20);
        pageHint.setBounds(r.removeFromTop(20));
    }

private:
    void setupSlider(juce::Slider& slider, juce::Label& caption,
                     const juce::String& text, const double min,
                     const double max, const double step,
                     std::function<void(double)> callback)
    {
        caption.setText(text, juce::dontSendNotification);
        caption.setColour(juce::Label::textColourId, ui::faint);
        caption.setFont(uiFont(8.f, true));
        caption.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(caption);
        styleSlider(slider, min, max, step);
        slider.setValue(0.0, juce::dontSendNotification);
        slider.onValueChange = [&slider, cb = std::move(callback)]
        { cb(slider.getValue()); };
        addAndMakeVisible(slider);
    }

    static void syncSlider(juce::Slider& slider, const double value)
    {
        if (! slider.isMouseButtonDown()
            && std::abs(slider.getValue() - value) > 0.0005)
            slider.setValue(value, juce::dontSendNotification);
    }

    void repaintPads()
    {
        for (auto& pad : pads)
            if (pad != nullptr)
                pad->repaint();
    }

    void exportLoop()
    {
        const double bpm = p.hostBpm() > 0.0 ? p.hostBpm() : 120.0;
        const auto file = p.defaultExportFile(bpm);
        juce::String error;
        if (p.exportLoop(file, 2, bpm, error))
        {
            juce::AlertWindow::showMessageBoxAsync(
                juce::MessageBoxIconType::InfoIcon, "EZDrums",
                "Loop exportado:\n" + file.getFullPathName());
        }
        else
        {
            juce::AlertWindow::showMessageBoxAsync(
                juce::MessageBoxIconType::WarningIcon, "EZDrums",
                "No se pudo exportar:\n" + error);
        }
    }

    EzDrumsProcessor& p;
    std::array<std::unique_ptr<PadComponent>, kLaneCount> pads;
    juce::Slider swing, humanize, accent;
    juce::Label swingCap, humanizeCap, accentCap;
    juce::TextButton fillBtn, accentBtn, clearBtn, exportBtn, openFolderBtn;
    juce::Label kitInfo, patternInfo, pageHint;
    juce::Rectangle<int> leftPanel, rightPanel;
    int lastStep_ = -2;
};

// ---- Sequencer page ---------------------------------------------------------
class SeqPage : public juce::Component
{
public:
    explicit SeqPage(EzDrumsProcessor& processor) : p(processor)
    {
        sigBox.addItem("Auto", 1);
        sigBox.addItem("4/4", 2);
        sigBox.addItem("3/4", 3);
        sigBox.addItem("6/8", 4);
        sigBox.addItem("5/4", 5);
        sigBox.addItem("7/8", 6);
        sigBox.setSelectedId(p.sigParam()->getIndex() + 1,
                             juce::dontSendNotification);
        sigBox.onChange = [this]
        {
            *p.sigParam() = sigBox.getSelectedItemIndex();
            rebuildGrid();
        };
        addAndMakeVisible(sigBox);

        setupSlider(swing, swingCap, "SWING", 0.0, 0.6, 0.01,
                    [this](double v) { *p.swingParam() = (float) v; });
        setupSlider(humanize, humanizeCap, "HUMANIZE", 0.0, 1.0, 0.01,
                    [this](double v) { *p.humanizeParam() = (float) v; });
        setupSlider(accent, accentCap, "ACCENT", 0.0, 1.0, 0.01,
                    [this](double v) { *p.accentParam() = (float) v; });

        fillBtn.setButtonText("FILL");
        styleButton(fillBtn);
        fillBtn.onClick = [this] { p.applyFill(); repaintCells(); };
        addAndMakeVisible(fillBtn);

        accentBtn.setButtonText("ACENTOS");
        styleButton(accentBtn);
        accentBtn.onClick = [this] { p.applyAccent(); repaintCells(); };
        addAndMakeVisible(accentBtn);

        clearBtn.setButtonText("VACIAR");
        styleButton(clearBtn);
        clearBtn.onClick = [this] { p.clearGrid(); repaintCells(); };
        addAndMakeVisible(clearBtn);

        viewport.setViewedComponent(&gridHost, false);
        viewport.setScrollBarsShown(true, true);
        addAndMakeVisible(viewport);

        info.setColour(juce::Label::textColourId, ui::muted);
        info.setFont(uiFont(9.5f));
        info.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(info);

        hint.setColour(juce::Label::textColourId, ui::faint);
        hint.setFont(uiFont(9.f));
        hint.setJustificationType(juce::Justification::centredLeft);
        hint.setText(u8("Click: activar/borrar  ·  Alt/click derecho: borrar  ·  "
                        "Shift+arrastrar en una celda: velocidad"),
                     juce::dontSendNotification);
        addAndMakeVisible(hint);

        rebuildGrid();
        tick();
    }

    void tick()
    {
        const int steps = p.uiStepCount();
        if (steps != builtSteps_)
            rebuildGrid();

        const int current = p.currentStep();
        if (current != lastStep_)
        {
            lastStep_ = current;
            repaintCells();
        }

        for (auto& lane : laneLabels)
            if (lane != nullptr)
                lane->refresh();

        syncSlider(swing, p.swingValue());
        syncSlider(humanize, p.humanizeValue());
        syncSlider(accent, p.accentValue());
        if (sigBox.getSelectedItemIndex() != p.sigParam()->getIndex())
            sigBox.setSelectedId(p.sigParam()->getIndex() + 1,
                                 juce::dontSendNotification);
        info.setText(u8("Patrón de ") + juce::String(p.uiStepCount())
                         + u8(" pasos  ·  ") + juce::String(p.barNum()) + "/"
                         + juce::String(p.barDen()) + u8("  ·  ")
                         + juce::String(p.hostBpm(), 1) + " BPM",
                     juce::dontSendNotification);
    }

    void paint(juce::Graphics& g) override
    {
        g.fillAll(ui::bg);
        drawPanel(g, getLocalBounds().toFloat().reduced(14.f), ui::panel,
                  ui::line, 14.f);
    }

    void resized() override
    {
        auto area = getLocalBounds().reduced(26);
        auto top = area.removeFromTop(42);
        sigBox.setBounds(top.removeFromLeft(110).reduced(0, 9));
        top.removeFromLeft(10);

        auto placeSlider = [&top](juce::Label& cap, juce::Slider& s)
        {
            auto box = top.removeFromLeft(170);
            cap.setBounds(box.removeFromTop(11));
            s.setBounds(box);
            top.removeFromLeft(8);
        };
        placeSlider(swingCap, swing);
        placeSlider(humanizeCap, humanize);
        placeSlider(accentCap, accent);
        auto buttonArea = top.reduced(0, 9);
        clearBtn.setBounds(buttonArea.removeFromRight(74));
        buttonArea.removeFromRight(4);
        accentBtn.setBounds(buttonArea.removeFromRight(86));
        buttonArea.removeFromRight(4);
        fillBtn.setBounds(buttonArea.removeFromRight(60));

        area.removeFromTop(4);
        hint.setBounds(area.removeFromBottom(18));
        info.setBounds(area.removeFromBottom(16));
        viewport.setBounds(area);
        layoutGrid();
    }

private:
    void setupSlider(juce::Slider& slider, juce::Label& caption,
                     const juce::String& text, const double min,
                     const double max, const double step,
                     std::function<void(double)> callback)
    {
        caption.setText(text, juce::dontSendNotification);
        caption.setColour(juce::Label::textColourId, ui::faint);
        caption.setFont(uiFont(8.f, true));
        caption.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(caption);
        styleSlider(slider, min, max, step);
        slider.setValue(0.0, juce::dontSendNotification);
        slider.onValueChange = [&slider, cb = std::move(callback)]
        { cb(slider.getValue()); };
        addAndMakeVisible(slider);
    }

    static void syncSlider(juce::Slider& slider, const double value)
    {
        if (! slider.isMouseButtonDown()
            && std::abs(slider.getValue() - value) > 0.0005)
            slider.setValue(value, juce::dontSendNotification);
    }

    void rebuildGrid()
    {
        cells.clear();
        laneLabels.clear();
        gridHost.removeAllChildren();
        paintValue = -1;

        builtSteps_ = juce::jlimit(4, kMaxSteps, p.uiStepCount());
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            auto label = std::make_unique<LaneLabel>(p, lane);
            gridHost.addAndMakeVisible(*label);
            laneLabels.push_back(std::move(label));
        }
        for (int lane = 0; lane < kLaneCount; ++lane)
            for (int step = 0; step < builtSteps_; ++step)
            {
                auto* cell = new StepCell(p, &paintValue, lane, step);
                cells.add(cell);
                gridHost.addAndMakeVisible(*cell);
            }
        gridHost.setSize(kLaneLabelWidth + builtSteps_ * kCellWidth + 10,
                         kLaneCount * kCellHeight + 10);
        resized();
    }

    void layoutGrid()
    {
        if (builtSteps_ <= 0 || laneLabels.empty())
            return;
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            laneLabels[(size_t) lane]->setBounds(
                4, lane * kCellHeight + 4, kLaneLabelWidth - 8,
                kCellHeight - 5);
            for (int step = 0; step < builtSteps_; ++step)
            {
                const int index = lane * builtSteps_ + step;
                if (index < cells.size())
                    cells[index]->setBounds(
                        kLaneLabelWidth + step * kCellWidth + 2,
                        lane * kCellHeight + 4, kCellWidth - 5,
                        kCellHeight - 7);
            }
        }
    }

    void repaintCells()
    {
        for (auto* cell : cells)
            cell->repaint();
    }

    static constexpr int kLaneLabelWidth = 154;
    static constexpr int kCellWidth = 33;
    static constexpr int kCellHeight = 26;

    EzDrumsProcessor& p;
    juce::ComboBox sigBox;
    juce::Slider swing, humanize, accent;
    juce::Label swingCap, humanizeCap, accentCap;
    juce::TextButton fillBtn, accentBtn, clearBtn;
    juce::Viewport viewport;
    juce::Component gridHost;
    juce::OwnedArray<StepCell> cells;
    std::vector<std::unique_ptr<LaneLabel>> laneLabels;
    juce::Label info, hint;
    int paintValue = -1;
    int builtSteps_ = -1;
    int lastStep_ = -2;
};

// ---- Mix page ---------------------------------------------------------------
class MixPage : public juce::Component
{
public:
    explicit MixPage(EzDrumsProcessor& processor) : p(processor)
    {
        for (int lane = 0; lane < kLaneCount; ++lane)
        {
            strips[(size_t) lane] = std::make_unique<LaneStrip>(
                p, lane, [this](int l) { chooseSample(l); },
                [this](int l) { clearSample(l); });
            stripsHost.addAndMakeVisible(*strips[(size_t) lane]);
        }

        openKits.setButtonText("ABRIR CARPETA DE KITS");
        styleButton(openKits);
        openKits.onClick = [this] { p.openKitsFolder(); };
        addAndMakeVisible(openKits);

        reloadKit.setButtonText("RECARGAR KIT");
        styleButton(reloadKit);
        reloadKit.onClick = [this] { p.reloadCurrentKit(); refresh(); };
        addAndMakeVisible(reloadKit);

        openSamples.setButtonText(u8("ABRIR LIBRERÍA"));
        styleButton(openSamples);
        openSamples.onClick = [this] { p.openSampleLibraryFolder(); };
        addAndMakeVisible(openSamples);

        kitTitle.setColour(juce::Label::textColourId, ui::text);
        kitTitle.setFont(uiFont(13.f, true));
        kitTitle.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(kitTitle);

        kitPath.setColour(juce::Label::textColourId, ui::faint);
        kitPath.setFont(uiFont(9.f));
        kitPath.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(kitPath);

        pageHint.setColour(juce::Label::textColourId, ui::faint);
        pageHint.setFont(uiFont(9.f));
        pageHint.setJustificationType(juce::Justification::centredLeft);
        pageHint.setText(u8("Cada pad acepta WAV/AIFF/FLAC/OGG. Si no tiene sample "
                            "propio, usa el kit seleccionado. Los cambios se "
                            "guardan con el proyecto."),
                         juce::dontSendNotification);
        addAndMakeVisible(pageHint);

        viewport.setViewedComponent(&stripsHost, false);
        viewport.setScrollBarsShown(true, true);
        addAndMakeVisible(viewport);

        refresh();
    }

    void tick()
    {
        if (++ticks_ % 12 != 0)
            return;
        refresh();
    }

    void refresh()
    {
        kitTitle.setText("KIT: " + p.currentKitName()
                             + (p.currentKitIsSample() ? u8("  ·  SAMPLE")
                                                       : u8("  ·  SYNTH")),
                         juce::dontSendNotification);
        const auto folder = p.currentKitFolder();
        kitPath.setText(folder.isNotEmpty() ? folder
                                            : p.sampleLibraryFolder().getFullPathName(),
                        juce::dontSendNotification);
        for (auto& strip : strips)
            if (strip != nullptr)
                strip->refresh();
    }

    void paint(juce::Graphics& g) override
    {
        g.fillAll(ui::bg);
        drawPanel(g, getLocalBounds().toFloat().reduced(14.f), ui::panel,
                  ui::line, 14.f);
    }

    void resized() override
    {
        auto area = getLocalBounds().reduced(26);
        auto top = area.removeFromTop(58);
        auto buttons = top.removeFromRight(460);
        openKits.setBounds(buttons.removeFromLeft(168).reduced(0, 10));
        buttons.removeFromLeft(6);
        reloadKit.setBounds(buttons.removeFromLeft(112).reduced(0, 10));
        buttons.removeFromLeft(6);
        openSamples.setBounds(buttons.removeFromLeft(120).reduced(0, 10));

        auto info = top;
        kitTitle.setBounds(info.removeFromTop(22));
        kitPath.setBounds(info.removeFromTop(16));

        area.removeFromTop(8);
        pageHint.setBounds(area.removeFromBottom(20));
        viewport.setBounds(area);
        const int stripW = 124;
        const int stripH = juce::jmax(300, area.getHeight() - 18);
        stripsHost.setSize(kLaneCount * stripW + 8, stripH + 8);
        for (int lane = 0; lane < kLaneCount; ++lane)
            strips[(size_t) lane]->setBounds(4 + lane * stripW, 4,
                                             stripW - 8, stripH);
    }

private:
    void chooseSample(const int lane)
    {
        const auto currentPath = p.laneSamplePath(lane);
        juce::File initial = currentPath.isNotEmpty()
                                 ? juce::File(currentPath)
                                 : p.sampleLibraryFolder();
        if (initial.isDirectory())
            initial = initial.getChildFile("*.wav");
        fileChooser = std::make_unique<juce::FileChooser>(
            "Sample para " + p.laneDisplayName(lane), initial,
            "*.wav;*.aif;*.aiff;*.flac;*.ogg;*.mp3");
        juce::Component::SafePointer<MixPage> safe(this);
        fileChooser->launchAsync(
            juce::FileBrowserComponent::openMode
                | juce::FileBrowserComponent::canSelectFiles,
            [safe, lane](const juce::FileChooser& chooser)
            {
                if (safe == nullptr)
                    return;
                const auto file = chooser.getResult();
                if (file == juce::File{})
                    return;
                juce::String error;
                if (! safe->p.loadLaneSample(lane, file, error))
                    juce::AlertWindow::showMessageBoxAsync(
                        juce::MessageBoxIconType::WarningIcon, "EZDrums",
                        error);
                safe->refresh();
            });
    }

    void clearSample(const int lane)
    {
        p.clearLaneSample(lane);
        refresh();
    }

    EzDrumsProcessor& p;
    juce::Viewport viewport;
    juce::Component stripsHost;
    std::array<std::unique_ptr<LaneStrip>, kLaneCount> strips;
    juce::TextButton openKits, reloadKit, openSamples;
    juce::Label kitTitle, kitPath, pageHint;
    std::unique_ptr<juce::FileChooser> fileChooser;
    int ticks_ = 0;
};

// ---- Main editor ------------------------------------------------------------
class EzDrumsEditor : public juce::AudioProcessorEditor, private juce::Timer
{
public:
    explicit EzDrumsEditor(EzDrumsProcessor& processor)
        : juce::AudioProcessorEditor(processor), p(processor)
    {
        setLookAndFeel(&lookAndFeel);

        playPage = std::make_unique<PlayPage>(p);
        seqPage = std::make_unique<SeqPage>(p);
        mixPage = std::make_unique<MixPage>(p);
        addChildComponent(*playPage);
        addChildComponent(*seqPage);
        addChildComponent(*mixPage);

        title.setText("EZDRUMS", juce::dontSendNotification);
        title.setColour(juce::Label::textColourId, ui::text);
        title.setFont(uiFont(24.f, true));
        title.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(title);

        subtitle.setText(u8("HYBRID DRUM MACHINE  ·  16 PADS"),
                         juce::dontSendNotification);
        subtitle.setColour(juce::Label::textColourId, ui::muted);
        subtitle.setFont(uiFont(8.5f, true));
        subtitle.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(subtitle);

        playTab.setButtonText("PLAY");
        seqTab.setButtonText("SECUENCIA");
        mixTab.setButtonText("MEZCLA");
        addAndMakeVisible(playTab);
        addAndMakeVisible(seqTab);
        addAndMakeVisible(mixTab);
        playTab.onClick = [this] { setPage(0); };
        seqTab.onClick = [this] { setPage(1); };
        mixTab.onClick = [this] { setPage(2); };

        kitBox.addItemList(p.kitParam()->getAllValueStrings(), 1);
        kitBox.setSelectedItemIndex(p.kitParam()->getIndex(),
                                    juce::dontSendNotification);
        kitBox.onChange = [this]
        {
            if (updating_)
                return;
            *p.kitParam() = kitBox.getSelectedItemIndex();
            p.ensureSampleKitLoaded();
            syncHeader();
        };
        addAndMakeVisible(kitBox);

        categoryBox.addItem("TODOS", 1);
        const auto categories = p.patternCategories();
        for (int i = 0; i < categories.size(); ++i)
            categoryBox.addItem(categories[i], i + 2);
        categoryBox.setSelectedId(1, juce::dontSendNotification);
        categoryBox.onChange = [this]
        {
            if (! updating_)
                rebuildPatternBox();
        };
        addAndMakeVisible(categoryBox);

        patternBox.onChange = [this]
        {
            if (updating_)
                return;
            const int id = patternBox.getSelectedId();
            if (id > 0)
            {
                *p.patternParam() = id - 1;
                seqPage->tick();
            }
        };
        addAndMakeVisible(patternBox);
        rebuildPatternBox();

        styleSlider(master, 0.0, 2.0, 0.01);
        master.setValue(p.masterLevel(), juce::dontSendNotification);
        master.onValueChange = [this] { *p.lvlParam() = (float) master.getValue(); };
        addAndMakeVisible(master);

        bpmLabel.setColour(juce::Label::textColourId, ui::accent);
        bpmLabel.setFont(uiFont(10.f, true));
        bpmLabel.setJustificationType(juce::Justification::centredRight);
        addAndMakeVisible(bpmLabel);

        statusLabel.setColour(juce::Label::textColourId, ui::muted);
        statusLabel.setFont(uiFont(9.5f, true));
        statusLabel.setJustificationType(juce::Justification::centredRight);
        addAndMakeVisible(statusLabel);

        hintLabel.setColour(juce::Label::textColourId, ui::faint);
        hintLabel.setFont(uiFont(9.f));
        hintLabel.setJustificationType(juce::Justification::centredLeft);
        addAndMakeVisible(hintLabel);

        setResizable(true, true);
        setResizeLimits(980, 640, 1600, 1000);
        setSize(1120, 720);
        setPage(0);
        startTimerHz(30);
        syncHeader();
    }

    ~EzDrumsEditor() override
    {
        stopTimer();
        setLookAndFeel(nullptr);
    }

    void showPageForTest(const int page)
    {
        setPage(juce::jlimit(0, 2, page));
    }

    void paint(juce::Graphics& g) override
    {
        g.fillAll(ui::bg);
        drawPanel(g, headerArea.toFloat(), ui::panel, ui::line, 14.f);
        g.setColour(ui::line);
        g.fillRect(14, headerArea.getBottom() + 8, getWidth() - 28, 1);
        g.setColour(ui::faint);
        g.setFont(uiFont(8.5f, true));
        g.drawText(u8("EZDRUMS 2 · SAMPLE + SYNTH ENGINE"),
                   juce::Rectangle<int>(14, getHeight() - 22,
                                        getWidth() - 28, 14),
                   juce::Justification::centredRight);
    }

    void resized() override
    {
        auto area = getLocalBounds().reduced(14);
        headerArea = area.removeFromTop(100);
        area.removeFromTop(10);
        auto footer = area.removeFromBottom(20);
        hintLabel.setBounds(footer);
        playPage->setBounds(area);
        seqPage->setBounds(area);
        mixPage->setBounds(area);

        auto h = headerArea.reduced(14, 9);
        auto row1 = h.removeFromTop(34);
        title.setBounds(row1.removeFromLeft(190));
        subtitle.setBounds(title.getX(), title.getBottom() + 1, 250, 12);
        row1.removeFromLeft(190 - title.getWidth());
        playTab.setBounds(row1.removeFromLeft(92).reduced(2, 3));
        seqTab.setBounds(row1.removeFromLeft(112).reduced(2, 3));
        mixTab.setBounds(row1.removeFromLeft(92).reduced(2, 3));
        auto right = row1.removeFromRight(240);
        bpmLabel.setBounds(right.removeFromTop(16));
        statusLabel.setBounds(right.removeFromTop(14));

        h.removeFromTop(14);
        auto row2 = h.removeFromTop(28);
        kitBox.setBounds(row2.removeFromLeft(190));
        row2.removeFromLeft(8);
        categoryBox.setBounds(row2.removeFromLeft(132));
        row2.removeFromLeft(8);
        patternBox.setBounds(row2.removeFromLeft(250));
        row2.removeFromLeft(12);
        master.setBounds(row2.removeFromLeft(190));
    }

private:
    void setPage(const int index)
    {
        currentPage_ = index;
        playPage->setVisible(index == 0);
        seqPage->setVisible(index == 1);
        mixPage->setVisible(index == 2);
        playTab.setToggleState(index == 0, juce::dontSendNotification);
        seqTab.setToggleState(index == 1, juce::dontSendNotification);
        mixTab.setToggleState(index == 2, juce::dontSendNotification);
        if (index == 1)
            hintLabel.setText(
                u8("Secuenciador: clic activa/borra · Alt/click derecho borra · "
                   "Shift+arrastrar ajusta la velocidad."),
                juce::dontSendNotification);
        else if (index == 2)
            hintLabel.setText(
                u8("Mezcla: carga samples propios en cualquier pad · Ajusta "
                   "ganancia, pan, afinación y decay por lane."),
                juce::dontSendNotification);
        else
            hintLabel.setText(
                u8("Pads: clic para escuchar · Elige kit y patrón arriba · "
                   "FILL y ACENTOS modifican la rejilla actual."),
                juce::dontSendNotification);
    }

    void rebuildPatternBox()
    {
        const auto category = categoryBox.getText();
        const bool all = category.isEmpty() || category == "TODOS";
        const auto names = p.patternParam()->getAllValueStrings();
        updating_ = true;
        patternBox.clear(juce::dontSendNotification);
        for (int i = 0; i < names.size(); ++i)
        {
            if (! all && i < kPatternCount
                && p.patternCategoryForIndex(i) != category)
                continue;
            patternBox.addItem(names[i], i + 1);
        }
        patternBox.setSelectedId(p.patternParam()->getIndex() + 1,
                                 juce::dontSendNotification);
        updating_ = false;
    }

    void syncHeader()
    {
        updating_ = true;
        const int kit = p.kitParam()->getIndex();
        if (kit >= 0)
            kitBox.setSelectedItemIndex(kit, juce::dontSendNotification);

        const int pattern = p.patternParam()->getIndex();
        if (patternBox.indexOfItemId(pattern + 1) < 0
            && categoryBox.getSelectedId() != 1)
        {
            categoryBox.setSelectedId(1, juce::dontSendNotification);
            rebuildPatternBox();
        }
        else if (patternBox.getSelectedId() != pattern + 1)
            patternBox.setSelectedId(pattern + 1, juce::dontSendNotification);

        if (! master.isMouseButtonDown()
            && std::abs(master.getValue() - (double) p.masterLevel()) > 0.0005)
            master.setValue(p.masterLevel(), juce::dontSendNotification);

        const double bpm = p.hostBpm();
        bpmLabel.setText(juce::String(bpm > 0.0 ? bpm : 120.0, 1) + " BPM",
                         juce::dontSendNotification);
        statusLabel.setText(p.hostPlaying() ? u8("● PLAYING") : u8("○ STOPPED"),
                            juce::dontSendNotification);
        statusLabel.setColour(juce::Label::textColourId,
                              p.hostPlaying() ? ui::good : ui::muted);
        updating_ = false;
    }

    void timerCallback() override
    {
        syncHeader();
        playPage->tick();
        seqPage->tick();
        mixPage->tick();
        repaint();
    }

    EzDrumsProcessor& p;
    DrumsLookAndFeel lookAndFeel;
    std::unique_ptr<PlayPage> playPage;
    std::unique_ptr<SeqPage> seqPage;
    std::unique_ptr<MixPage> mixPage;
    NavButton playTab { "PLAY" }, seqTab { "SECUENCIA" }, mixTab { "MEZCLA" };
    juce::ComboBox kitBox, categoryBox, patternBox;
    juce::Slider master;
    juce::Label title, subtitle, bpmLabel, statusLabel, hintLabel;
    juce::Rectangle<int> headerArea;
    int currentPage_ = 0;
    bool updating_ = false;
};

void setEditorPageForTest(juce::AudioProcessorEditor* editor, const int page)
{
    if (auto* e = dynamic_cast<EzDrumsEditor*>(editor))
        e->showPageForTest(page);
}

bool renderLoopForTest(juce::AudioProcessor* processor, const juce::File& file,
                       const int loops, const double bpm,
                       juce::String& error)
{
    if (auto* p = dynamic_cast<EzDrumsProcessor*>(processor))
        return p->exportLoop(file, loops, bpm, error);
    error = "not an EZDrums processor";
    return false;
}

juce::StringArray laneSourcesForTest(juce::AudioProcessor* processor)
{
    juce::StringArray out;
    if (auto* p = dynamic_cast<EzDrumsProcessor*>(processor))
        for (int lane = 0; lane < p->laneCount(); ++lane)
            out.add(p->laneDisplayName(lane) + "|" + p->laneSourceName(lane));
    return out;
}

bool loadLaneSampleForTest(juce::AudioProcessor* processor, const int lane,
                           const juce::File& file, juce::String& error)
{
    if (auto* p = dynamic_cast<EzDrumsProcessor*>(processor))
        return p->loadLaneSample(lane, file, error);
    error = "not an EZDrums processor";
    return false;
}

juce::File sampleLibraryFolderForTest(juce::AudioProcessor* processor)
{
    if (auto* p = dynamic_cast<EzDrumsProcessor*>(processor))
        return p->sampleLibraryFolder();
    return {};
}

juce::AudioProcessorEditor* EzDrumsProcessor::createEditor()
{
    return new EzDrumsEditor(*this);
}

juce::StringArray availableKitNames()
{
    juce::StringArray names;
    for (const auto& kit : kKits)
        names.add(u8(kit.name));
    for (const auto& info : scanSampleKits())
        if (! names.contains(info.name))
            names.add(info.name);
    return names;
}

juce::AudioProcessor* create() { return new EzDrumsProcessor(); }

} // namespace ezdrums
