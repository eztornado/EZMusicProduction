// Arrangement plan model + validator, mirroring the engine's
// `cadence::ai::parseArrangementPlan` (engine/src/ai_arranger.cpp) exactly:
// same aliases, same clamps, same limits, same error discipline (either the
// whole plan is valid or nothing applies).
//
// The composer produces this JSON; the engine consumes it in a single undo
// step. Validating here first gives the brain a local, testable gate before
// anything touches the project.
library;

import 'dart:convert';

import '../knowledge/theory.dart';

const int kMaxTracks = 16;
const int kMaxClipsPerTrack = 16;
const int kMaxNotesPerClip = 4000;
const int kMaxNotes = 12000;
const double kMaxBeat = 4096.0;

class PlanNote {
  PlanNote({
    required this.pitch,
    this.startBeat = 0,
    this.lengthBeats = 0.25,
    this.velocity = 0.8,
  });

  factory PlanNote.fromJson(Map<String, dynamic> json, {List<String>? errors}) {
    final note = PlanNote(pitch: 60);
    final pitch = firstProperty(json, const ['pitch', 'note', 'midi']);
    if (pitch != null) {
      final parsed = parsePitchValue(pitch as Object);
      if (parsed == null) {
        errors?.add('pitch "$pitch" is not a MIDI number or note name');
      } else if (parsed < 0 || parsed > 127) {
        errors?.add('pitch $parsed is outside 0..127');
      } else {
        note.pitch = parsed;
      }
    }
    final start = firstNumber(json, const ['start_beat', 'start_beats', 'startBeat', 'start']);
    if (start != null) {
      note.startBeat = start.clamp(0, kMaxBeat).toDouble();
    }
    final length = firstNumber(json, const ['length_beats', 'lengthBeats', 'length']);
    if (length != null) {
      note.lengthBeats = length.clamp(0.01, 64).toDouble();
    }
    final velocity = firstNumber(json, const ['velocity', 'vel']);
    if (velocity != null) {
      final v = velocity > 1.0 ? velocity / 127.0 : velocity;
      note.velocity = v.clamp(0.01, 1.0).toDouble();
    }
    return note;
  }

  int pitch;
  double startBeat;
  double lengthBeats;
  double velocity;

  Map<String, dynamic> toJson() => {
        'pitch': pitch,
        'start_beat': _num(startBeat),
        'length_beats': _num(lengthBeats),
        'velocity': _num(velocity),
      };

  double get endBeat => startBeat + lengthBeats;
}

class PlanClip {
  PlanClip({this.startBeat = 0, this.lengthBeats = 0, List<PlanNote>? notes})
      : notes = notes ?? [];

  factory PlanClip.fromJson(Map<String, dynamic> json, {List<String>? errors}) {
    final clip = PlanClip();
    final start = firstNumber(json, const ['start_beat', 'start_beats', 'startBeat', 'start']);
    if (start != null) {
      clip.startBeat = start.clamp(0, kMaxBeat).toDouble();
    }
    final length = firstNumber(json, const ['length_beats', 'lengthBeats', 'length']);
    if (length != null) {
      clip.lengthBeats = length.clamp(0.01, kMaxBeat).toDouble();
    }
    final notes = json['notes'];
    if (notes is! List) {
      errors?.add('clip has no notes array (use [] for an empty clip)');
      return clip;
    }
    if (notes.length > kMaxNotesPerClip) {
      errors?.add('clip has ${notes.length} notes; the maximum per clip is $kMaxNotesPerClip');
    }
    for (final n in notes.take(kMaxNotesPerClip)) {
      if (n is! Map) {
        errors?.add('a note is not an object');
        continue;
      }
      clip.notes.add(PlanNote.fromJson((n).cast<String, dynamic>(), errors: errors));
    }
    for (final note in clip.notes) {
      clip.lengthBeats = clip.lengthBeats > note.endBeat ? clip.lengthBeats : note.endBeat;
    }
    if (clip.lengthBeats <= 0 || clip.lengthBeats > kMaxBeat) {
      errors?.add('clip has an invalid length');
    }
    return clip;
  }

  double startBeat;
  double lengthBeats;
  List<PlanNote> notes;

  Map<String, dynamic> toJson() => {
        'start_beat': _num(startBeat),
        'length_beats': _num(lengthBeats),
        'notes': notes.map((n) => n.toJson()).toList(),
      };

  double get endBeat => startBeat + lengthBeats;
}

class PlanTrack {
  PlanTrack({
    this.trackId = -1,
    this.name = '',
    this.role = '',
    this.instrument = '',
    this.instrumentName = '',
    this.color = -1,
    this.hasVolume = false,
    this.volumeDb = 0,
    this.hasPan = false,
    this.pan = 0,
    List<PlanClip>? clips,
  }) : clips = clips ?? [];

  factory PlanTrack.fromJson(Map<String, dynamic> json, int index, {List<String>? errors}) {
    final track = PlanTrack(
      name: firstText(json, const ['name']) ?? 'Track ${index + 1}',
      role: (firstText(json, const ['role']) ?? '').toLowerCase(),
      instrument: (firstText(json, const ['instrument', 'sound']) ?? '').toLowerCase(),
      instrumentName: firstText(json, const ['instrument_name', 'instrumentName']) ?? '',
    );
    final id = firstNumber(json, const ['track_id', 'trackId', 'id']);
    if (id != null) {
      track.trackId = id > 0 ? id.toInt() : -1;
    }
    final color = firstNumber(json, const ['color', 'color_index']);
    if (color != null) {
      track.color = color.toInt().clamp(0, 15);
    }
    final volume = firstNumber(json, const ['volume_db', 'volumeDb', 'gain_db']);
    if (volume != null) {
      track.hasVolume = true;
      track.volumeDb = volume.clamp(-60, 12).toDouble();
    }
    final pan = firstNumber(json, const ['pan']);
    if (pan != null) {
      track.hasPan = true;
      track.pan = pan.clamp(-1, 1).toDouble();
    }
    final clips = json['clips'];
    if (clips is List) {
      if (clips.length > kMaxClipsPerTrack) {
        errors?.add('track "${track.name}" has ${clips.length} clips; the maximum is $kMaxClipsPerTrack');
      }
      for (final c in clips.take(kMaxClipsPerTrack)) {
        if (c is! Map) {
          errors?.add('a clip of track "${track.name}" is not an object');
          continue;
        }
        track.clips.add(PlanClip.fromJson(c.cast<String, dynamic>(), errors: errors));
      }
    }
    return track;
  }

  int trackId; // > 0 reuses an existing project track
  String name;
  String role; // drums, bass, chords, melody, pad, arp, texture, fx, strings…
  String instrument; // drums, piano, bass, sub, keys, pad, lead, gm:40…
  String instrumentName;
  int color;
  bool hasVolume;
  double volumeDb;
  bool hasPan;
  double pan;
  List<PlanClip> clips;

  Map<String, dynamic> toJson() => {
        if (trackId > 0) 'track_id': trackId,
        'name': name,
        if (role.isNotEmpty) 'role': role,
        if (instrument.isNotEmpty) 'instrument': instrument,
        if (instrumentName.isNotEmpty) 'instrument_name': instrumentName,
        if (color >= 0) 'color': color,
        if (hasVolume) 'volume_db': _num(volumeDb),
        if (hasPan) 'pan': _num(pan),
        'clips': clips.map((c) => c.toJson()).toList(),
      };

  int get noteCount => clips.fold(0, (sum, c) => sum + c.notes.length);
  double get endBeat => clips.fold(0.0, (end, c) => c.endBeat > end ? c.endBeat : end);
}

class ArrangementPlan {
  ArrangementPlan({
    this.title = '',
    this.summary = '',
    this.tempoBpm,
    List<PlanTrack>? tracks,
    List<int>? clearTracks,
  })  : tracks = tracks ?? [],
        clearTracks = clearTracks ?? [];

  /// Tempo con el que se compuso el plan. Al aplicar, el proyecto adopta
  /// este BPM (antes el plan sonaba a 74 en el resumen pero el transporte
  /// se quedaba a 120).
  final double? tempoBpm;

  factory ArrangementPlan.fromJson(Map<String, dynamic> json) {
    // Accept the nesting variants the engine accepts.
    var root = json;
    for (final wrapper in const ['plan', 'arrangement']) {
      final nested = root[wrapper];
      if (nested is Map && nested['tracks'] != null) {
        root = nested.cast<String, dynamic>();
        break;
      }
    }
    final errors = <String>[];
    final rawTempo = root['tempo_bpm'] ?? root['tempo'];
    final plan = ArrangementPlan(
      title: firstText(root, const ['title', 'name']) ?? '',
      summary: firstText(root, const ['summary', 'description', 'notes']) ?? '',
      tempoBpm:
          rawTempo is num
              ? rawTempo.toDouble()
              : double.tryParse('${rawTempo ?? ''}'),
    );
    final tracks = root['tracks'];
    if (tracks is List) {
      for (final t in tracks) {
        if (t is! Map) {
          errors.add('a track is not an object');
          continue;
        }
        plan.tracks.add(PlanTrack.fromJson(t.cast<String, dynamic>(), plan.tracks.length, errors: errors));
      }
    }
    final clear = root['clear_tracks'];
    if (clear is List) {
      for (final id in clear) {
        // Números y strings numéricos se aceptan; cualquier otra cosa se
        // salta (paridad con integerValue del parser C++).
        final trackId = id is num
            ? id.toInt()
            : int.tryParse('$id'.trim()) ?? -1;
        if (trackId > 0) plan.clearTracks.add(trackId);
      }
    }
    plan.parseErrors.addAll(errors);
    return plan;
  }

  String title;
  String summary;
  List<PlanTrack> tracks;

  /// Track ids whose MIDI clips the engine erases in the SAME undo entry
  /// (fix mode replaces their content). Engine: `clear_tracks` in the plan.
  final List<int> clearTracks;
  final List<String> parseErrors = [];

  int get totalNotes => tracks.fold(0, (sum, t) => sum + t.noteCount);
  double get endBeat => tracks.fold(0.0, (end, t) => t.endBeat > end ? t.endBeat : end);

  bool get isValid => validate().isEmpty;

  /// The engine's rules, verbatim. An empty list means the plan applies.
  List<String> validate() {
    final errors = List<String>.of(parseErrors);
    if (tracks.isEmpty) {
      errors.add('the plan has no tracks');
    }
    if (tracks.length > kMaxTracks) {
      errors.add('the plan has ${tracks.length} tracks; the maximum is $kMaxTracks');
    }
    for (final id in clearTracks) {
      if (id <= 0) errors.add('clear_tracks ids must be positive track ids');
    }
    for (final track in tracks) {
      if (track.clips.length > kMaxClipsPerTrack) {
        errors.add('track "${track.name}" has ${track.clips.length} clips; '
            'the maximum is $kMaxClipsPerTrack');
      }
      for (final clip in track.clips) {
        if (clip.notes.length > kMaxNotesPerClip) {
          errors.add('clip of track "${track.name}" has ${clip.notes.length} '
              'notes; the maximum per clip is $kMaxNotesPerClip');
        }
        if (clip.lengthBeats <= 0 || clip.lengthBeats > kMaxBeat) {
          errors.add('clip of track "${track.name}" has an invalid length');
        }
      }
    }
    var total = 0;
    for (final track in tracks) {
      total += track.noteCount;
    }
    if (total > kMaxNotes) {
      errors.add('the plan has more than $kMaxNotes notes');
    }
    return errors;
  }

  Map<String, dynamic> toJson() => {
        if (title.isNotEmpty) 'title': title,
        if (summary.isNotEmpty) 'summary': summary,
        if (tempoBpm != null) 'tempo_bpm': tempoBpm,
        if (clearTracks.isNotEmpty) 'clear_tracks': clearTracks,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  /// Ready for the engine (applyAiArrangement / arrange.applyPlan).
  String toJsonString() => jsonEncode(toJson());

  /// Absolute-timeline notes of a track (clip start + note start), for
  /// analysis and evaluation.
  List<PlannedNote> absoluteNotes(PlanTrack track) {
    final out = <PlannedNote>[];
    for (final clip in track.clips) {
      for (final note in clip.notes) {
        out.add(PlannedNote(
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
}

class PlannedNote {
  const PlannedNote({
    required this.pitch,
    required this.startBeat,
    required this.lengthBeats,
    this.velocity = 0.8,
  });
  final int pitch;
  final double startBeat;
  final double lengthBeats;
  final double velocity;

  double get endBeat => startBeat + lengthBeats;
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

dynamic firstProperty(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value != null) return value;
  }
  return null;
}

String? firstText(Map<String, dynamic> json, List<String> keys) {
  final value = firstProperty(json, keys);
  return value == null ? null : '$value';
}

double? firstNumber(Map<String, dynamic> json, List<String> keys) {
  final value = firstProperty(json, keys);
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// Accepts MIDI numbers and note names ("C4", "Bb2", "Sol#3"), like the
/// engine's `pitchValue`.
int? parsePitchValue(Object value) {
  if (value is num) return value.toInt();
  if (value is bool) return null;
  final s = '$value'.trim();
  if (s.isEmpty) return null;
  final asInt = int.tryParse(s);
  if (asInt != null) return asInt;
  return parseNoteName(s);
}

num _num(double v) => v == v.roundToDouble() && v.abs() < 1e10 ? v.toInt() : v;
