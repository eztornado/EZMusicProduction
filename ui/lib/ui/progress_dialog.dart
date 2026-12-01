// Modal de progreso para operaciones largas (abrir proyecto / renderizar).
//
// La tarea se ejecuta DENTRO del diálogo: así el modal ya está montado antes
// de que arranque el trabajo nativo y no puede cerrarse hasta que termina.
// El render y la restauración de plugins van cediendo el hilo entre pasos,
// por lo que la barra avanza de verdad y la ventana sigue respondiendo.

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'design.dart';

/// Pequeño contrato entre el modal y la tarea que reporta su avance.
class ProgressDialogController {
  ProgressDialogController(String initialMessage)
    : message = ValueNotifier<String>(initialMessage);

  final ValueNotifier<double?> progress = ValueNotifier<double?>(null);
  final ValueNotifier<String> message;
  bool _disposed = false;

  /// [value] null = indeterminate (barra animada sin porcentaje).
  void setProgress(double? value) {
    if (_disposed) return;
    progress.value = value?.clamp(0.0, 1.0).toDouble();
  }

  void setMessage(String value) {
    if (_disposed || message.value == value) return;
    message.value = value;
  }

  void dispose() {
    _disposed = true;
    progress.dispose();
    message.dispose();
  }
}

/// Muestra un modal no descartable y ejecuta [task] cuando ya está visible.
/// Devuelve el mensaje de error de la tarea, o null si terminó bien.
Future<String?> showProgressDialog(
  BuildContext context, {
  required String title,
  required String initialMessage,
  required Future<String?> Function(ProgressDialogController controller) task,
}) {
  return showGeneralDialog<String?>(
    context: context,
    barrierDismissible: false,
    barrierLabel: title,
    barrierColor: const Color(0x99000000),
    // A fade would leave the first frame transparent; the native load then
    // blocks the UI thread and the user never sees the modal. Show it at
    // full opacity immediately instead.
    transitionDuration: Duration.zero,
    pageBuilder:
        (context, animation, secondaryAnimation) => _ProgressDialog(
          title: title,
          initialMessage: initialMessage,
          task: task,
        ),
  );
}

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog({
    required this.title,
    required this.initialMessage,
    required this.task,
  });

  final String title;
  final String initialMessage;
  final Future<String?> Function(ProgressDialogController controller) task;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  late final ProgressDialogController _controller = ProgressDialogController(
    widget.initialMessage,
  );
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // The first frame paints the complete modal before the native call starts.
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAfterPaint());
  }

  Future<void> _startAfterPaint() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    // Give the macOS compositor one beat to present the frame before the
    // synchronous JSON/audio load blocks Dart's UI thread.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    await _run();
  }

  Future<void> _run() async {
    if (_started) return;
    _started = true;
    String? error;
    try {
      error = await widget.task(_controller);
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    Navigator.of(context).pop(error);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppColors.borderStrong),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.hourglass_top_rounded,
                      size: 20,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                ValueListenableBuilder<double?>(
                  valueListenable: _controller.progress,
                  builder: (context, value, _) {
                    final percent =
                        value == null ? null : '${(value * 100).round()}%';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: value,
                            minHeight: 8,
                            backgroundColor: AppColors.surfaceAlt,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Expanded(
                              child: ValueListenableBuilder<String>(
                                valueListenable: _controller.message,
                                builder:
                                    (context, message, _) => Text(
                                      message,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.textDim,
                                        fontSize: 12,
                                      ),
                                    ),
                              ),
                            ),
                            if (percent != null) ...[
                              const SizedBox(width: 12),
                              Text(
                                percent,
                                style: const TextStyle(
                                  color: AppColors.text,
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 14,
                      color: AppColors.textFaint,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.l10n.progressDontClose,
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
