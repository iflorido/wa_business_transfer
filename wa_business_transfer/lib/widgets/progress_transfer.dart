import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:percent_indicator/percent_indicator.dart';
import '../models/transfer_state.dart';
import '../theme/app_theme.dart';

class ProgressTransferWidget extends StatelessWidget {
  final TransferProgress progress;
  final bool isSending;
  final VoidCallback? onPause;
  final VoidCallback? onCancel;
  final bool isPaused;

  const ProgressTransferWidget({
    super.key,
    required this.progress,
    required this.isSending,
    this.onPause,
    this.onCancel,
    this.isPaused = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSending ? AppTheme.accentSend : AppTheme.accentReceive;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: glassDecoration(
        borderColor: color.withOpacity(0.3),
        borderRadius: 24,
        shadows: glowShadow(color, blur: 30, opacity: 0.15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              _PulsingDot(color: color, active: !isPaused),
              const SizedBox(width: 10),
              Text(
                isPaused ? 'Pausado' : (isSending ? 'Enviando...' : 'Recibiendo...'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: color,
                    ),
              ),
              const Spacer(),
              Text(
                '${progress.filesTransferred}/${progress.totalFiles} archivos',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Archivo actual
          Text(
            progress.currentFile,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 12,
                  color: AppTheme.textDim,
                ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),

          // Barra de progreso principal
          LinearPercentIndicator(
            lineHeight: 8,
            percent: progress.percentage.clamp(0.0, 1.0),
            backgroundColor: AppTheme.surfaceLight,
            progressColor: color,
            barRadius: const Radius.circular(4),
            padding: EdgeInsets.zero,
            animation: true,
            animateFromLastPercent: true,
            animationDuration: 300,
          ),
          const SizedBox(height: 12),

          // Stats row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StatChip(
                value: '${(progress.percentage * 100).toStringAsFixed(1)}%',
                label: 'Completado',
                color: color,
              ),
              _StatChip(
                value: progress.speedLabel,
                label: 'Velocidad',
                color: AppTheme.accent,
              ),
              _StatChip(
                value: progress.transferredLabel,
                label: 'de ${progress.totalLabel}',
                color: AppTheme.textSecondary,
              ),
            ],
          ),

          if (progress.estimated != null) ...[
            const SizedBox(height: 12),
            Center(
              child: Text(
                'Tiempo restante: ${_formatDuration(progress.estimated!)}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 12,
                      color: AppTheme.textDim,
                    ),
              ),
            ),
          ],

          // Controles (solo en emisor)
          if (isSending && (onPause != null || onCancel != null)) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                if (onPause != null)
                  Expanded(
                    child: _ControlButton(
                      label: isPaused ? 'Reanudar' : 'Pausar',
                      icon: isPaused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      onTap: onPause!,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                if (onPause != null && onCancel != null)
                  const SizedBox(width: 12),
                if (onCancel != null)
                  Expanded(
                    child: _ControlButton(
                      label: 'Cancelar',
                      icon: Icons.close_rounded,
                      onTap: onCancel!,
                      color: AppTheme.error,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    ).animate().fadeIn(duration: 500.ms).slideY(begin: 0.1, end: 0);
  }

  String _formatDuration(Duration d) {
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
    return '${d.inSeconds}s';
  }
}

class _PulsingDot extends StatefulWidget {
  final Color color;
  final bool active;
  const _PulsingDot({required this.color, required this.active});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.4, end: 1.0).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: AppTheme.textDim,
          shape: BoxShape.circle,
        ),
      );
    }
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: widget.color.withOpacity(_anim.value),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withOpacity(_anim.value * 0.5),
              blurRadius: 6,
              spreadRadius: 2,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  const _StatChip({required this.value, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: color,
            )),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
              fontSize: 10,
              color: AppTheme.textDim,
            )),
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  const _ControlButton({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3), width: 0.8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: color, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}