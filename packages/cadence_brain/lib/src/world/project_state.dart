// Project world state: everything the brain can consciously know about the
// current project — parsed from the engine's read-only context JSON
// (`Engine::aiContextJson`), which is the same document the UI, the remote
// protocol and the MCP surface expose.
library;

import '../knowledge/instruments.dart';
import '../knowledge/theory.dart';

class TimeSignature {
  const TimeSignature(this.numerator, this.denominator);
  final int numerator;
  final int denominator;

  double get beatsPerBar => numerator * (4 / denominator);

  @override
  String toString() => '$numerator/$denominator';
}

class ClipState {
  const ClipState({
    required this.clipId,
    required this.startBeat,
    required this.lengthBeats,
    this.notes = const [],
    this.pitchLow = 0,
    this.pitchHigh = 127,
  });

  factory ClipState.fromJson(Map<String, dynamic> json) {
    final notes = <NoteState>[];
    final raw = json['notes'];
    if (raw is List) {
      for (final n in raw.whereType<Map>()) {
        notes.add(NoteState.fromJson(n.cast<String, dynamic>()));
      }
    }
    return ClipState(
      clipId: (json['clip_id'] as num?)?.toInt() ?? -1,
      startBeat: (json['start_beat'] as num?)?.toDouble() ?? 0,
      lengthBeats: (json['length_beats'] as num?)?.toDouble() ?? 0,
      notes: notes,
      pitchLow: (json['pitch_low'] as num?)?.toInt() ?? 0,
      pitchHigh: (json['pitch_high'] as num?)?.toInt() ?? 127,
    );
  }

  final int clipId;
  final double startBeat;
  final double lengthBeats;
  final List<NoteState> notes;
  final int pitchLow;
  final int pitchHigh;

  double get endBeat => startBeat + lengthBeats;

  Map<String, dynamic> toJson() => {
        'clip_id': clipId,
        'start_beat': startBeat,
        'length_beats': lengthBeats,
        'notes': notes.map((n) => n.toJson()).toList(),
      };
}

class NoteState {
  const NoteState({
    required this.pitch,
    required this.startBeat,
    required this.lengthBeats,
    this.velocity = 0.8,
  });

  factory NoteState.fromJson(Map<String, dynamic> json) => NoteState(
        pitch: (json['pitch'] as num?)?.toInt() ?? 60,
        startBeat: (json['start_beat'] as num?)?.toDouble() ?? 0,
        lengthBeats: (json['length_beats'] as num?)?.toDouble() ?? 0.25,
        velocity: (json['velocity'] as num?)?.toDouble() ?? 0.8,
      );

  final int pitch;
  final double startBeat; // clip-relative, in beats
  final double lengthBeats;
  final double velocity;

  double get endBeat => startBeat + lengthBeats;

  Map<String, dynamic> toJson() => {
        'pitch': pitch,
        'start_beat': startBeat,
        'length_beats': lengthBeats,
        'velocity': velocity,
      };
}

class TrackState {
  const TrackState({
    required this.trackId,
    required this.name,
    this.role = '',
    this.instrument = '',
    this.instrumentUid = '',
    this.isMidi = true,
    this.muted = false,
    this.solo = false,
    this.pan = 0,
    this.clips = const [],
    this.noteCount = 0,
  });

  factory TrackState.fromJson(Map<String, dynamic> json) {
    final clips = <ClipState>[];
    final raw = json['clips'];
    if (raw is List) {
      for (final c in raw.whereType<Map>()) {
        clips.add(ClipState.fromJson(c.cast<String, dynamic>()));
      }
    }
    return TrackState(
      trackId: (json['track_id'] as num?)?.toInt() ?? -1,
      name: json['name']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      instrument: json['instrument']?.toString() ?? '',
      instrumentUid: json['instrument_uid']?.toString() ?? '',
      isMidi: json['is_midi'] as bool? ?? true,
      muted: json['muted'] as bool? ?? false,
      solo: json['solo'] as bool? ?? false,
      pan: (json['pan'] as num?)?.toDouble() ?? 0,
      clips: clips,
      noteCount: (json['note_count'] as num?)?.toInt() ?? 0,
    );
  }

  final int trackId;
  final String name;
  final String role;
  final String instrument;
  final String instrumentUid;
  final bool isMidi;
  final bool muted;
  final bool solo;
  final double pan;
  final List<ClipState> clips;
  final int noteCount;

  /// Notes with absolute timeline positions (clip start + note start).
  List<NoteState> absoluteNotes() {
    final out = <NoteState>[];
    for (final clip in clips) {
      for (final note in clip.notes) {
        out.add(NoteState(
          pitch: note.pitch,
          startBeat: clip.startBeat + note.startBeat,
          lengthBeats: note.lengthBeats,
          velocity: note.velocity,
        ));
      }
    }
    out.sort((a, b) => a.startBeat.compareTo(b.startBeat));
    return out;
  }

  double get endBeat => clips.fold(0.0, (end, c) => c.endBeat > end ? c.endBeat : end);
}

class ChordSpan {
  const ChordSpan({
    required this.bar,
    required this.startBeat,
    required this.lengthBeats,
    required this.chord,
  });
  final int bar;
  final double startBeat;
  final double lengthBeats;
  final Chord chord;

  String get symbol => chord.symbol;
}

/// The world model: project state + installed sound catalog.
class ProjectState {
  const ProjectState({
    required this.projectName,
    required this.tempoBpm,
    required this.timeSignature,
    required this.tracks,
    required this.catalog,
    this.key,
    this.chordSpans = const [],
    this.hasMaterial = false,
    this.windowStartBeat = 0,
    this.windowBeats = 16,
    this.selectedTrackId = -1,
    this.analysisDensityPerBeat = 0,
    this.analysisMedianPitch = 60,
  });

  factory ProjectState.empty({double tempoBpm = 120}) => ProjectState(
        projectName: '',
        tempoBpm: tempoBpm,
        timeSignature: const TimeSignature(4, 4),
        tracks: const [],
        catalog: InstrumentCatalog(
          ezsynthPresets: const [],
          gmPrograms: const [],
          ezorqPrograms: const [],
          ezdrumsKits: const [],
          vstInstruments: const [],
        ),
      );

  /// Parses the engine's context JSON (`aiContextJson` / `project.context`).
  factory ProjectState.fromContextJson(Map<String, dynamic> json) {
    final tracks = <TrackState>[];
    final rawTracks = json['tracks'];
    if (rawTracks is List) {
      for (final t in rawTracks.whereType<Map>()) {
        tracks.add(TrackState.fromJson(t.cast<String, dynamic>()));
      }
    }
    final catalogRaw = json['available_instruments'];
    final catalog = catalogRaw is Map
        ? InstrumentCatalog.fromJson(catalogRaw.cast<String, dynamic>())
        : InstrumentCatalog(
            ezsynthPresets: const [],
            gmPrograms: const [],
            ezorqPrograms: const [],
            ezdrumsKits: const [],
            vstInstruments: const [],
          );

    final beatsPerBar = (json['beats_per_bar'] as num?)?.toDouble() ??
        ((json['time_signature_numerator'] as num?)?.toDouble() ?? 4) *
            (4 / ((json['time_signature_denominator'] as num?)?.toDouble() ?? 4));

    // Chords: prefer the structured array, fall back to the chord line.
    final chordSpans = <ChordSpan>[];
    final analysis = json['analysis'];
    final windowBeats = (json['window_beats'] as num?)?.toDouble() ?? beatsPerBar * 16;
    final windowStart = (json['window_start_beat'] as num?)?.toDouble() ?? 0;
    if (analysis is Map) {
      final chords = analysis['chords'];
      final barBeats = beatsPerBar;
      if (chords is List) {
        for (final c in chords.whereType<Map>()) {
          final symbol = c['symbol']?.toString() ?? '';
          final chord = parseChordSymbol(symbol);
          if (chord == null) continue;
          final bar = (c['bar'] as num?)?.toInt() ?? chordSpans.length;
          chordSpans.add(ChordSpan(
            bar: bar,
            startBeat: windowStart + bar * barBeats,
            lengthBeats: barBeats,
            chord: chord,
          ));
        }
      } else if (analysis['chord_line'] is String && (analysis['chord_line'] as String).isNotEmpty) {
        final symbols = (analysis['chord_line'] as String)
            .split('|')
            .map((s) => s.trim())
            .toList();
        for (var i = 0; i < symbols.length; i++) {
          final chord = parseChordSymbol(symbols[i]);
          if (chord == null) continue;
          chordSpans.add(ChordSpan(
            bar: i,
            startBeat: windowStart + i * barBeats,
            lengthBeats: barBeats,
            chord: chord,
          ));
        }
      }
    }

    final keyText = json['key']?.toString() ?? '';
    return ProjectState(
      projectName: json['project_name']?.toString() ?? '',
      tempoBpm: (json['tempo_bpm'] as num?)?.toDouble() ?? 120,
      timeSignature: TimeSignature(
        (json['time_signature_numerator'] as num?)?.toInt() ?? 4,
        (json['time_signature_denominator'] as num?)?.toInt() ?? 4,
      ),
      tracks: tracks,
      catalog: catalog,
      key: keyText.isEmpty || keyText == 'unspecified' ? null : parseKey(keyText),
      chordSpans: chordSpans,
      hasMaterial: json['has_material'] as bool? ?? tracks.any((t) => t.noteCount > 0),
      windowStartBeat: windowStart,
      windowBeats: windowBeats,
      selectedTrackId: (json['selected_track_id'] as num?)?.toInt() ?? -1,
      analysisDensityPerBeat: (analysis is Map
          ? (analysis['density_per_beat'] as num?)?.toDouble()
          : null) ?? 0,
      analysisMedianPitch: (analysis is Map
          ? (analysis['median_pitch'] as num?)?.toInt()
          : null) ?? 60,
    );
  }

  final String projectName;
  final double tempoBpm;
  final TimeSignature timeSignature;
  final List<TrackState> tracks;
  final InstrumentCatalog catalog;
  final Key? key;
  final List<ChordSpan> chordSpans;
  final bool hasMaterial;
  final double windowStartBeat;
  final double windowBeats;
  final int selectedTrackId;
  final double analysisDensityPerBeat;
  final int analysisMedianPitch;

  double get beatsPerBar => timeSignature.beatsPerBar;

  int get totalNotes => tracks.fold(0, (sum, t) => sum + (t.noteCount > 0 ? t.noteCount : t.clips.fold(0, (s, c) => s + c.notes.length)));

  double get lastMaterialBeat {
    var last = 0.0;
    for (final track in tracks) {
      last = track.endBeat > last ? track.endBeat : last;
    }
    return last;
  }

  /// Chord at a timeline position (beats), or null.
  Chord? chordAt(double beat) {
    for (final span in chordSpans) {
      if (beat >= span.startBeat && beat < span.startBeat + span.lengthBeats) {
        return span.chord;
      }
    }
    return chordSpans.isEmpty ? null : chordSpans.last.chord;
  }

  /// Tracks already covering a musical role (by declared role or instrument
  /// profile).
  List<TrackState> tracksForRole(String role) {
    final byRole = tracks.where((t) => t.role == role && t.isMidi).toList();
    if (byRole.isNotEmpty) return byRole;
    final resolved = resolveInstrumentToken(role);
    return tracks.where((t) {
      if (!t.isMidi) return false;
      final profile = resolveInstrumentToken(t.instrument.isNotEmpty ? t.instrument : t.name);
      return resolved != null && profile != null && profile.profile.role == resolved.profile.role;
    }).toList();
  }
}
