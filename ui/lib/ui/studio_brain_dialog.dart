// Studio Brain: the local music-intelligence dialog.
//
// Prompt in (ES/EN), musical decisions out — no LLM, no network. The brain
// interprets the intent, plans the arrangement from its knowledge base
// (styles, corpus, learned preferences), generates every note and hands the
// engine a validated plan that applies as ONE undo entry. The user's 👍/👎
// feeds the learning store, biasing future generations.
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:cadence_brain/cadence_brain.dart';

import '../ai/brain_service.dart';
import '../debug/debug_log.dart';
import '../engine/engine_service.dart';
import '../l10n/l10n.dart';
import 'design.dart';

/// Opens the Studio Brain dialog. Returns true when a plan was applied.
Future<bool?> showStudioBrainDialog(
  BuildContext context,
  EngineService service, {
  double? anchorSeconds,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _StudioBrainBody(
      service: service,
      anchorSeconds: anchorSeconds ?? service.positionSeconds,
    ),
  );
}

class _StudioBrainBody extends StatefulWidget {
  const _StudioBrainBody({required this.service, required this.anchorSeconds});

  final EngineService service;
  final double anchorSeconds;

  @override
  State<_StudioBrainBody> createState() => _StudioBrainBodyState();
}

class _StudioBrainBodyState extends State<_StudioBrainBody> {
  late final BrainService _brainService =
      BrainService.instance(widget.service.engine);
  late final TextEditingController _prompt = TextEditingController();
  late String _statsText = _brainService.statsText();

  BrainTask _task = BrainTask.compose;
  String? _styleId; // null = leave it to the intent
  int? _seed;
  bool _busy = false;
  bool _applied = false;
  String? _error;
  BrainResult? _result;
  String? _applySummary;
  Timer? _vaeTimer;
  bool _vaeBusy = false;
  int? _melodyTrackId;
  bool get _musicVaeAvailable => widget.service.aiModelAvailable(0);

  @override
  void initState() {
    super.initState();
    _task = widget.service.hasAnyMidiMaterial ? BrainTask.extend : BrainTask.compose;
    // Rebuild on keystrokes: the Generate button enables with a prompt.
    _prompt.addListener(_onPromptChanged);
  }

  void _onPromptChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _vaeTimer?.cancel();
    _prompt.removeListener(_onPromptChanged);
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
      _applied = false;
      _applySummary = null;
    });
    DebugLog.write('ia', 'Studio Brain: ${_task.name} — "${_prompt.text}"');
    try {
      final result = await _brainService.run(
        _task,
        _prompt.text,
        seed: _seed,
        styleId: _styleId,
        anchorSeconds: widget.anchorSeconds,
      );
      if (!mounted) return;
      setState(() => _result = result);
      DebugLog.write('ia',
          'Studio Brain: ${result.plan.tracks.length} pistas, ${result.plan.totalNotes} notas, ${result.composition.progressionRoman}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
      DebugLog.write('ia', 'Studio Brain error: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final result = _result;
    if (result == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summary = await _brainService.apply(result);
      widget.service.refresh();
      if (!mounted) return;
      final appliedTracks = (summary['tracks'] as List?) ?? const [];
      for (final track in appliedTracks.whereType<Map>()) {
        if (track['role']?.toString() == 'melody') {
          _melodyTrackId = (track['track_id'] as num?)?.toInt();
          break;
        }
      }
      setState(() {
        _applied = true;
        _applySummary = '${summary['summary'] ?? ''} (revisión ${summary['revision'] ?? '?'})';
      });
      DebugLog.write('ia', 'Studio Brain aplicado');
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Regenera la melodía del hook con MusicVAE (modelos locales de Magenta:
  /// nivel de nota entrenado con música real — NO es un LLM). Sondea el job
  /// y aplica como UNA entrada de undo.
  void _regenerateMelodyWithMusicVAE() {
    final result = _result;
    final trackId = _melodyTrackId;
    if (result == null || trackId == null || _vaeBusy) return;

    final hook = result.composition.sections.firstWhere(
        (s) => s.section.kind == 'hook' || s.section.kind == 'chorus',
        orElse: () => result.composition.sections.first);
    final beatSeconds = 60.0 / result.composition.tempoBpm;
    final anchorSeconds = hook.startBeat * beatSeconds;
    final hookBars = hook.bars;

    final started = widget.service.startAiGeneration(
      trackId: trackId,
      anchorSeconds: anchorSeconds,
      mode: 0, // melody
      bars: hookBars.clamp(1, 16),
      temperature: 0.95,
      seed: result.plan.totalNotes,
      replaceClip: true,
      harmonize: true,
      useModel: true,
    );
    if (!started) {
      setState(() => _error = widget.service.lastError);
      return;
    }
    DebugLog.write('ia',
        'MusicVAE: melodía del hook (track $trackId, anchor ${anchorSeconds.toStringAsFixed(1)}s, $hookBars bars)');
    setState(() => _vaeBusy = true);
    _vaeTimer = Timer.periodic(const Duration(milliseconds: 150), (timer) {
      widget.service.pollAiGeneration();
      final state = widget.service.aiGeneration.state;
      if (state == 2 && widget.service.aiGeneration.ok) {
        timer.cancel();
        final clipId = widget.service.applyAiGeneration();
        widget.service.refresh();
        if (!mounted) return;
        setState(() {
          _vaeBusy = false;
          _applySummary = '🎵 Melodía MusicVAE aplicada (clip $clipId) — key ${widget.service.aiGeneration.key}';
        });
        DebugLog.write('ia', 'MusicVAE aplicada: clip $clipId');
      } else if (state == 3 || (state == 2 && !widget.service.aiGeneration.ok)) {
        timer.cancel();
        if (!mounted) return;
        setState(() {
          _vaeBusy = false;
          _error = widget.service.aiGeneration.error;
        });
      }
    });
  }

  void _feedback(bool accepted) {
    final result = _result;
    if (result == null) return;
    _brainService.recordFeedback(result, accepted);
    setState(() => _statsText = _brainService.statsText());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Dialog(
      backgroundColor: AppColors.surfaceHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(l10n),
              const SizedBox(height: 12),
              _taskSelector(),
              const SizedBox(height: 10),
              _promptField(l10n),
              const SizedBox(height: 10),
              _optionsRow(),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            _error!,
                            style: TextStyle(color: AppColors.danger, fontSize: 12),
                          ),
                        ),
                      if (_result != null) ...[
                        _preview(),
                        const SizedBox(height: 10),
                      ],
                      if (_applied && _result != null) _feedbackRow(l10n),
                    ],
                  ),
                ),
              ),
              _actions(l10n),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(l10n) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.psychology_alt_rounded, color: AppColors.accent, size: 20),
        Text(
          l10n.brainDialogTitle,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: blend(AppColors.surface, AppColors.accent, 0.15),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            l10n.brainLocalBadge,
            style: TextStyle(fontSize: 10, color: AppColors.accent),
          ),
        ),
        Text(
          _statsText,
          style: TextStyle(fontSize: 11, color: AppColors.textDim),
        ),
      ],
    );
  }

  Widget _taskSelector() {
    return Wrap(
      spacing: 6,
      children: [
        for (final task in const [
          (BrainTask.compose, 'brainTaskCompose'),
          (BrainTask.extend, 'brainTaskExtend'),
          (BrainTask.complement, 'brainTaskComplement'),
          (BrainTask.fix, 'brainTaskFix'),
        ])
          _chip(
            label: _taskLabel(task.$1, task.$2),
            selected: _task == task.$1,
            onTap: () => setState(() {
              _task = task.$1;
              _result = null;
              _applied = false;
              _applySummary = null;
            }),
          ),
      ],
    );
  }

  String _taskLabel(BrainTask task, String key) {
    final l10n = context.l10n;
    return switch (task) {
      BrainTask.compose => l10n.brainTaskCompose,
      BrainTask.extend => l10n.brainTaskExtend,
      BrainTask.complement => l10n.brainTaskComplement,
      BrainTask.fix => l10n.brainTaskFix,
      _ => key,
    };
  }

  Widget _promptField(l10n) {
    return TextField(
      controller: _prompt,
      enabled: !_busy,
      maxLines: 2,
      minLines: 1,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: l10n.brainPromptHint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (_) => _generate(),
    );
  }

  Widget _optionsRow() {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.brainStyleLabel,
              style: TextStyle(fontSize: 12, color: AppColors.textDim),
            ),
            const SizedBox(width: 6),
            DropdownButton<String?>(
              value: _styleId,
              isDense: true,
              underline: const SizedBox.shrink(),
              hint: Text(context.l10n.brainStyleAuto, style: const TextStyle(fontSize: 12)),
              items: [
                DropdownMenuItem(
                  value: null,
                  child: Text(context.l10n.brainStyleAuto, style: const TextStyle(fontSize: 12)),
                ),
                for (final style in styleLibrary)
                  DropdownMenuItem(
                    value: style.id,
                    child: Text(style.nameEs, style: const TextStyle(fontSize: 12)),
                  ),
              ],
              onChanged: (value) => setState(() => _styleId = value),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.brainSeedLabel,
              style: TextStyle(fontSize: 12, color: AppColors.textDim),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 76,
              child: TextField(
                enabled: !_busy,
                style: const TextStyle(fontSize: 12),
                decoration:
                    const InputDecoration(isDense: true, border: OutlineInputBorder()),
                keyboardType: TextInputType.number,
                onChanged: (value) => _seed = int.tryParse(value),
              ),
            ),
          ],
        ),
        Text(
          context.l10n.brainPrivacyNote,
          style: TextStyle(fontSize: 10, color: AppColors.textFaint),
        ),
      ],
    );
  }

  Widget _preview() {
    final result = _result!;
    final composition = result.composition;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DefaultTextStyle(
        style: TextStyle(fontSize: 12, color: AppColors.text, height: 1.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 14, color: AppColors.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    result.digest,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${composition.totalBars} compases · ${composition.tempoBpm.round()} bpm · '
              '${composition.key.name(spanish: true)} · '
              'progresión ${composition.progressionRoman}',
            ),
            if (result.corpusInspiration != null)
              Text('inspiración: ${result.corpusInspiration!.title}'),
            if (result.warnings.isNotEmpty)
              Text(
                result.warnings.join('\n'),
                style: TextStyle(fontSize: 11, color: AppColors.warning),
              ),
            const SizedBox(height: 8),
            for (final track in result.plan.tracks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(
                          color: _trackColor(track.color),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${track.name} — ${track.clips.length} clips · '
                        '${track.noteCount} notas',
                      ),
                    ),
                    if (result.requiresClearTracks.contains(track.trackId))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: blend(AppColors.surface, AppColors.warning, 0.25),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          context.l10n.brainReplacesTrack,
                          style: TextStyle(fontSize: 9, color: AppColors.warning),
                        ),
                      ),
                  ],
                ),
              ),
            if (_applySummary != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '✓ $_applySummary',
                  style: TextStyle(color: AppColors.success),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _trackColor(int index) {
    const palette = [
      Color(0xFFE05555), Color(0xFFE08B3C), Color(0xFFD9B93B),
      Color(0xFF5FBF6E), Color(0xFF45B8AC), Color(0xFF5A8FE0),
      Color(0xFF9A6FE0), Color(0xFFD46FA8),
    ];
    return index >= 0 && index < palette.length ? palette[index] : AppColors.accent;
  }

  Widget _feedbackRow(l10n) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_musicVaeAvailable && _melodyTrackId != null)
          TextButton.icon(
            onPressed: _vaeBusy ? null : _regenerateMelodyWithMusicVAE,
            icon: _vaeBusy
                ? const SizedBox(
                    width: 14, height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_fix_high, size: 16),
            label: Text(l10n.brainMusicVaeButton,
                style: const TextStyle(fontSize: 12)),
          ),
        Text(
          l10n.brainFeedbackQuestion,
          style: TextStyle(fontSize: 12, color: AppColors.textDim),
        ),
        IconButton(
          icon: Icon(Icons.thumb_up_outlined, size: 18),
          tooltip: l10n.brainFeedbackUpTooltip,
          color: AppColors.success,
          onPressed: _busy ? null : () => _feedback(true),
        ),
        IconButton(
          icon: Icon(Icons.thumb_down_outlined, size: 18),
          tooltip: l10n.brainFeedbackDownTooltip,
          color: AppColors.danger,
          onPressed: _busy ? null : () => _feedback(false),
        ),
        Text(
          l10n.brainFeedbackNote,
          style: TextStyle(fontSize: 10, color: AppColors.textFaint),
        ),
      ],
    );
  }

  Widget _actions(l10n) {
    return Row(
      children: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.brainClose),
        ),
        const Spacer(),
        if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 8),
        if (_result != null && !_applied)
          _primaryButton(
            label: l10n.brainApplyButton,
            onPressed: _busy ? null : _apply,
          ),
        if (!_busy && _result == null)
          _primaryButton(
            label: l10n.brainGenerateButton,
            onPressed: _prompt.text.trim().isEmpty ? null : _generate,
          ),
      ],
    );
  }

  Widget _primaryButton({required String label, VoidCallback? onPressed}) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.onAccent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13)),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? blend(AppColors.surface, AppColors.accent, 0.2)
              : AppColors.surface,
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: selected ? AppColors.accent : AppColors.text,
          ),
        ),
      ),
    );
  }
}
