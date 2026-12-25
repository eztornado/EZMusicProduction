// Per-style mixing targets: the "taste" of the mix as data, consumed by the
// engine's deterministic mix assistant (mix_ai). Every style carries the
// loudness/true-peak targets, the tone profile index the engine already
// understands, guard flags (gentle / EQ / dynamics) and per-role balance
// DELTAS over the engine defaults (mix_ai.cpp roleBalanceDb).
//
// Wire contract (docs/design/remote-control.md, mix.analyze):
//   targetLufs / truePeak / profile  — existing fields
//   roles: [{role: "kick", db: 2.0}] — absolute balances, engine clamps ±24 dB
//   gentle / allowEq / allowDynamics — the same flags interpretRequest can set
// Prompt wording still wins for anything it can express (LUFS, profile
// names, "sin EQ", …): the engine applies these values BEFORE interpreting
// the prompt.
//
// This module mirrors two engine tables and a test keeps them in parity with
// engine/src/mix_ai.cpp: roleName strings and the default role balances.
// Pure Dart — no Flutter, no network, no LLM.
library;

/// The engine's mixer roles (mix_ai.cpp Role), mirrored by name.
enum MixRole {
  kick,
  drums,
  perc,
  bass,
  keys,
  guitar,
  pad,
  lead,
  vocal,
  strings,
  brass,
  fx,
  other,
}

/// Default fader balance per role, in dB, exactly as mix_ai.cpp
/// roleBalanceDb() returns them. Style profiles only ship DELTAS on top of
/// these, so untouched roles keep the engine's judgement.
const Map<MixRole, double> kEngineDefaultRoleBalanceDb = {
  MixRole.kick: 0.0,
  MixRole.drums: 0.0,
  MixRole.vocal: 0.0,
  MixRole.bass: -1.0,
  MixRole.lead: -2.0,
  MixRole.keys: -5.0,
  MixRole.guitar: -5.0,
  MixRole.brass: -6.0,
  MixRole.strings: -7.0,
  MixRole.pad: -9.0,
  MixRole.perc: -9.0,
  MixRole.fx: -12.0,
  MixRole.other: -6.0,
};

/// The engine's tone profiles in ToneProfile enum order (mix_ai.h).
const List<String> kToneProfileNames = [
  'pop',
  'electronic',
  'hiphop',
  'rock',
  'acoustic',
  'orchestral',
];

/// Returns the mix.analyze `profile` index for a toneProfile name, or -1
/// when unknown (the engine then infers from the prompt).
int toneProfileIndex(String toneProfile) {
  final i = kToneProfileNames.indexOf(toneProfile);
  return i;
}

/// Mixing targets for one style. [roleBalanceDb] holds DELTAS over
/// [kEngineDefaultRoleBalanceDb], clamped to ±6 dB so a style can nudge the
/// balance but never fight the mix assistant's issue detection.
class StyleMixProfile {
  const StyleMixProfile({
    required this.styleId,
    required this.lufs,
    required this.truePeakDb,
    required this.toneProfile,
    this.gentle = false,
    this.allowEq = true,
    this.allowDynamics = true,
    this.roleBalanceDb = const {},
    this.note = '',
  });

  final String styleId;

  /// Target integrated loudness (LUFS) — engine clamps to [-40, 0].
  final double lufs;

  /// True-peak ceiling in dBTP — engine clamps to [-12, 0].
  final double truePeakDb;

  /// One of [kToneProfileNames]: the engine's master tone curve.
  final String toneProfile;

  /// Keep moves conservative (small steps, fewer fixes per pass).
  final bool gentle;

  /// Let the assistant propose EQ moves.
  final bool allowEq;

  /// Let the assistant propose compressor/limiter moves. Cinematic/academic
  /// material sets this to false to preserve dynamics.
  final bool allowDynamics;

  /// Per-role DELTAS over [kEngineDefaultRoleBalanceDb], in dB.
  final Map<MixRole, double> roleBalanceDb;

  final String note;

  /// Absolute balance for [role] as the engine should use it.
  double balanceForRole(MixRole role) =>
      kEngineDefaultRoleBalanceDb[role]! + (roleBalanceDb[role] ?? 0.0);
}

/// The 12 styles of the library. Loudness targets follow common mastering
/// practice per genre (streaming normalization makes -14 the neutral point;
/// club/electronic genres sit louder, dynamic acoustic/orchestral genres sit
/// quieter with gentler moves).
const Map<String, StyleMixProfile> kStyleMixProfiles = {
  'pop': StyleMixProfile(
    styleId: 'pop',
    lufs: -14,
    truePeakDb: -1.0,
    toneProfile: 'pop',
    note:
        'Referencia de streaming: los valores por defecto del engine ya '
        'son el balance pop.',
  ),
  'rock': StyleMixProfile(
    styleId: 'rock',
    lufs: -12,
    truePeakDb: -1.0,
    toneProfile: 'rock',
    roleBalanceDb: {MixRole.guitar: 2.0, MixRole.drums: 1.0, MixRole.bass: 0.5},
    note: 'Guitarras adelante y batería con pegada; más volumen integrado.',
  ),
  'edm': StyleMixProfile(
    styleId: 'edm',
    lufs: -9,
    truePeakDb: -0.8,
    toneProfile: 'electronic',
    roleBalanceDb: {
      MixRole.kick: 2.0,
      MixRole.bass: 1.5,
      MixRole.lead: 1.0,
      MixRole.pad: -1.0,
    },
    note: 'Loudness de club con el kick dominando; pads detrás del lead.',
  ),
  'trap': StyleMixProfile(
    styleId: 'trap',
    lufs: -9,
    truePeakDb: -0.8,
    toneProfile: 'hiphop',
    roleBalanceDb: {
      MixRole.kick: 2.0,
      MixRole.bass: 2.0,
      MixRole.drums: 0.5,
      MixRole.lead: -1.0,
      MixRole.keys: -1.0,
    },
    note: '808 y kick al frente; hats con brillo sin dominar; melodías atrás.',
  ),
  'reggaeton': StyleMixProfile(
    styleId: 'reggaeton',
    lufs: -10,
    truePeakDb: -0.8,
    toneProfile: 'hiphop',
    roleBalanceDb: {
      MixRole.drums: 1.5,
      MixRole.bass: 1.0,
      MixRole.vocal: 1.0,
      MixRole.keys: -0.5,
    },
    note: 'Dembow adelante y vocal por encima del beat.',
  ),
  'lofi': StyleMixProfile(
    styleId: 'lofi',
    lufs: -16,
    truePeakDb: -1.5,
    toneProfile: 'hiphop',
    gentle: true,
    roleBalanceDb: {
      MixRole.keys: 1.5,
      MixRole.pad: 1.0,
      MixRole.fx: 1.0,
      MixRole.bass: 0.5,
      MixRole.drums: -1.0,
    },
    note: 'Suave y cálido: piano/rhodes adelante, batería envuelta.',
  ),
  'rnb': StyleMixProfile(
    styleId: 'rnb',
    lufs: -13,
    truePeakDb: -1.0,
    toneProfile: 'pop',
    roleBalanceDb: {
      MixRole.vocal: 2.0,
      MixRole.bass: 0.5,
      MixRole.keys: 0.5,
      MixRole.drums: -1.0,
    },
    note: 'La voz manda; groove limpio detrás.',
  ),
  'folk': StyleMixProfile(
    styleId: 'folk',
    lufs: -16,
    truePeakDb: -1.5,
    toneProfile: 'acoustic',
    gentle: true,
    roleBalanceDb: {
      MixRole.vocal: 2.0,
      MixRole.guitar: 2.0,
      MixRole.strings: 0.5,
      MixRole.drums: -1.5,
      MixRole.bass: -0.5,
    },
    note: 'Acústico íntimo: voz y guitarra al frente, moves suaves.',
  ),
  'cinematic': StyleMixProfile(
    styleId: 'cinematic',
    lufs: -18,
    truePeakDb: -1.5,
    toneProfile: 'orchestral',
    gentle: true,
    allowDynamics: false,
    roleBalanceDb: {
      MixRole.strings: 2.0,
      MixRole.brass: 1.5,
      MixRole.drums: 0.5,
      MixRole.pad: -1.0,
    },
    note: 'Preserva la dinámica orquestal: sin compresión/limitado por rol.',
  ),
  'latin': StyleMixProfile(
    styleId: 'latin',
    lufs: -11,
    truePeakDb: -1.0,
    toneProfile: 'acoustic',
    roleBalanceDb: {
      MixRole.drums: 1.5,
      MixRole.perc: 1.5,
      MixRole.bass: 1.0,
      MixRole.keys: 1.0,
      MixRole.vocal: 0.5,
    },
    note: 'Ritmo adelante: batería y percusión tropical por encima del resto.',
  ),
  'funk': StyleMixProfile(
    styleId: 'funk',
    lufs: -12,
    truePeakDb: -1.0,
    toneProfile: 'pop',
    roleBalanceDb: {
      MixRole.bass: 2.0,
      MixRole.drums: 1.5,
      MixRole.guitar: 1.5,
      MixRole.keys: 0.5,
      MixRole.pad: -1.0,
    },
    note: 'El groove es el protagonista: bajo, batería y guitarra rítmica.',
  ),
  'synthwave': StyleMixProfile(
    styleId: 'synthwave',
    lufs: -12,
    truePeakDb: -1.0,
    toneProfile: 'electronic',
    roleBalanceDb: {
      MixRole.bass: 1.5,
      MixRole.lead: 1.5,
      MixRole.drums: 0.5,
      MixRole.pad: 0.5,
    },
    note: 'Bajo sintético y lead nostálgico al frente, pads anchos detrás.',
  ),
};

/// Profile for a style id of the library, or null when the style has no
/// profile (unknown id).
StyleMixProfile? mixProfileForStyleId(String styleId) =>
    kStyleMixProfiles[styleId];

/// A mix.analyze request ready for any [AppController]: resolved targets,
/// role balances (absolute dB) and guard flags.
class MixRequest {
  const MixRequest(this.payload);

  /// The exact JSON payload for the mix.analyze command.
  final Map<String, dynamic> payload;

  /// Role balances as an absolute map keyed by engine role name.
  Map<String, double> get roleBalanceDb => {
    for (final row in (payload['roles'] as List<dynamic>? ?? const []))
      (row as Map<String, dynamic>)['role'] as String:
          (row['db'] as num).toDouble(),
  };
}

/// Builds a mix.analyze payload. Explicit arguments win over the style
/// profile; the profile wins over the engine defaults (which stay in charge
/// for anything neither provides).
MixRequest buildMixRequest({
  StyleMixProfile? profile,
  String prompt = '',
  double? targetLufs,
  double? truePeak,
  int? profileIndex,
  bool masterOnly = false,
  int maxIssues = 12,
}) {
  final lufs = targetLufs ?? profile?.lufs ?? -14.0;
  final tp = truePeak ?? profile?.truePeakDb ?? -1.0;
  final tone =
      profileIndex ??
      (profile != null ? toneProfileIndex(profile.toneProfile) : -1);
  final balances = <Map<String, dynamic>>[
    if (profile != null)
      for (final entry in profile.roleBalanceDb.entries)
        {'role': entry.key.name, 'db': profile.balanceForRole(entry.key)},
  ];
  return MixRequest({
    'prompt': prompt,
    'targetLufs': lufs,
    'truePeak': tp,
    'profile': tone,
    'masterOnly': masterOnly,
    'maxIssues': maxIssues.clamp(1, 32),
    if (balances.isNotEmpty) 'roles': balances,
    if (profile != null) ...{
      'gentle': profile.gentle,
      'allowEq': profile.allowEq,
      'allowDynamics': profile.allowDynamics,
    },
  });
}

/// Convenience: mix.analyze payload for a style id of the library.
MixRequest buildMixRequestForStyle(
  String styleId, {
  String prompt = '',
  double? targetLufs,
  double? truePeak,
  bool masterOnly = false,
  int maxIssues = 12,
}) => buildMixRequest(
  profile: mixProfileForStyleId(styleId),
  prompt: prompt,
  targetLufs: targetLufs,
  truePeak: truePeak,
  masterOnly: masterOnly,
  maxIssues: maxIssues,
);

/// Consistency check used by the tests: every style covered, every value
/// within the engine's clamps, deltas meaningful. Returns human-readable
/// problems; empty means the library is coherent.
List<String> validateStyleMixProfiles() {
  const styleIds = {
    'pop',
    'rock',
    'edm',
    'trap',
    'reggaeton',
    'lofi',
    'rnb',
    'folk',
    'cinematic',
    'latin',
    'funk',
    'synthwave',
  };
  final problems = <String>[];
  for (final id in styleIds) {
    if (!kStyleMixProfiles.containsKey(id)) {
      problems.add('falta perfil para el estilo $id');
    }
  }
  for (final entry in kStyleMixProfiles.entries) {
    final p = entry.value;
    if (!styleIds.contains(entry.key)) {
      problems.add('id de estilo desconocido: ${entry.key}');
    }
    if (p.styleId != entry.key) {
      problems.add('${entry.key}: styleId no coincide');
    }
    if (p.lufs < -40 || p.lufs > 0) {
      problems.add('${entry.key}: LUFS fuera del clamp del engine');
    }
    if (p.truePeakDb < -12 || p.truePeakDb > 0) {
      problems.add('${entry.key}: true peak fuera del clamp del engine');
    }
    if (toneProfileIndex(p.toneProfile) < 0) {
      problems.add('${entry.key}: toneProfile inválido (${p.toneProfile})');
    }
    for (final delta in p.roleBalanceDb.values) {
      if (delta < -6 || delta > 6) {
        problems.add('${entry.key}: delta de rol fuera de ±6 dB ($delta)');
      }
    }
  }
  return problems;
}
