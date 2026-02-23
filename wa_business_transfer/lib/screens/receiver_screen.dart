import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../models/transfer_state.dart';
import '../theme/app_theme.dart';
import '../services/discovery_service.dart';
import '../services/transfer_service.dart';
import '../services/whatsapp_service.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class ReceiverScreen extends StatefulWidget {
  const ReceiverScreen({super.key});

  @override
  State<ReceiverScreen> createState() => _ReceiverScreenState();
}

class _ReceiverScreenState extends State<ReceiverScreen> {
  late final DiscoveryService _discovery;
  late final TransferService _transfer;
  String? _pendingDeviceId;
  String? _destinationBase;
  bool _instructionsAccepted = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    final state = context.read<TransferState>();
    _discovery = DiscoveryService(state);
    _transfer = TransferService(state);

    _discovery.transferService = _transfer;

    _discovery.onConnectionRequest = (deviceId, deviceName) {
      if (mounted) setState(() => _pendingDeviceId = deviceId);
    };

    _prepareDestination();
    // Advertising starts only after user accepts instructions
  }

  Future<void> _startAdvertising() async {
    await _discovery.startAdvertising();
  }

  Future<void> _prepareDestination() async {
    _destinationBase = await WhatsAppService.prepareDestinationBasePath();
    _discovery.destinationBase = _destinationBase;
  }

  Future<void> _acceptInstructions() async {
    setState(() => _instructionsAccepted = true);
    await _startAdvertising();
  }

  Future<void> _acceptConnection() async {
    if (_pendingDeviceId == null) return;
    await _discovery.acceptConnection(_pendingDeviceId!);
    if (mounted) setState(() => _pendingDeviceId = null);
  }

  Future<void> _rejectConnection() async {
    if (_pendingDeviceId == null) return;
    await _discovery.rejectConnection(_pendingDeviceId!);
    if (!mounted) return;
    setState(() => _pendingDeviceId = null);
    context.read<TransferState>().resolveApproval();
  }

  @override
  void dispose() {
    _discovery.stopAll();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          const _ReceiverBackground(),
          SafeArea(
            child: Consumer<TransferState>(
              builder: (context, state, _) {
                return Column(
                  children: [
                    _AppBar(
                      title: 'Recibir datos',
                      subtitle: _statusLabel(state.status),
                      color: AppTheme.accentReceive,
                      onBack: () => Navigator.pop(context),
                    ),
                    Expanded(child: _buildBody(state)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(TransferState state) {
    if (state.awaitingApproval) {
      return _ApprovalView(
        deviceName: state.pendingDeviceName ?? 'Dispositivo desconocido',
        onAccept: _acceptConnection,
        onReject: _rejectConnection,
      );
    }

    if (state.status == TransferStatus.transferring ||
        state.status == TransferStatus.paused) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Spacer(),
            
            if (state.progress != null) ...[
              Text(
                state.progress!.currentFile,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
              ),
              const SizedBox(height: 24),
              
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: state.progress!.totalBytes > 0 
                      ? state.progress!.bytesTransferred / state.progress!.totalBytes 
                      : 0.0,
                  minHeight: 14,
                  backgroundColor: AppTheme.accentReceive.withValues(alpha: 0.15),
                  valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accentReceive),
                ),
              ),
              
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${(state.progress!.bytesTransferred / 1024 / 1024).toStringAsFixed(1)} MB / ${(state.progress!.totalBytes / 1024 / 1024).toStringAsFixed(1)} MB',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                  Text(
                    '${(state.progress!.speedBytesPerSec / 1024 / 1024).toStringAsFixed(2)} MB/s',
                    style: const TextStyle(color: AppTheme.success, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ],
              ),
            ] else 
              const _TransferringPlaceholder(),
              
            const Spacer(),
          ],
        ),
      );
    }

    if (state.status == TransferStatus.completed) {
      return const _CompletedView(isSending: false);
    }

    if (state.status == TransferStatus.error) {
      return _ErrorView(
        message: state.errorMessage ?? 'Error desconocido',
        onRetry: () {
          context.read<TransferState>().setStatus(TransferStatus.idle);
          _startAdvertising();
        },
      );
    }

    if (!_instructionsAccepted) {
      return _InstructionsView(onContinue: _acceptInstructions);
    }

    return const _WaitingView();
  }

  String _statusLabel(TransferStatus status) {
    switch (status) {
      case TransferStatus.discovering:  return 'Visible para dispositivos cercanos';
      case TransferStatus.connecting:   return 'Conectando con emisor...';
      case TransferStatus.transferring: return 'Recibiendo datos';
      case TransferStatus.completed:    return '¡Recepción completada!';
      case TransferStatus.error:        return 'Error en la recepción';
      default:                          return 'En espera';
    }
  }
}

// ═══════════════════════════════════════════════════════
//  APP BAR LOCAL
// ═══════════════════════════════════════════════════════

class _AppBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onBack;

  const _AppBar({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          GestureDetector(
            onTap: onBack,
            child: Container(
              width: 40, height: 40,
              decoration: glassDecoration(borderRadius: 12),
              child: const Icon(Icons.arrow_back_ios_new_rounded,
                  color: AppTheme.textPrimary, size: 16),
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle.isNotEmpty)
                Text(subtitle,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: color, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  VISTA DE ESPERA
// ═══════════════════════════════════════════════════════

class _WaitingView extends StatefulWidget {
  const _WaitingView();

  @override
  State<_WaitingView> createState() => _WaitingViewState();
}

class _WaitingViewState extends State<_WaitingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3000))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 200, height: 200,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) => CustomPaint(
                painter: _WaitingPainter(_ctrl.value, AppTheme.accentReceive),
              ),
            ),
          ).animate().fadeIn(duration: 600.ms),

          const SizedBox(height: 32),

          Text('Listo para recibir',
              style: Theme.of(context).textTheme.displayMedium)
              .animate(delay: 200.ms).fadeIn(),

          const SizedBox(height: 12),

          Text(
            'Este dispositivo es visible\npara los emisores cercanos',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppTheme.textSecondary, height: 1.6),
          ).animate(delay: 300.ms).fadeIn(),

          const SizedBox(height: 40),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.accentReceive.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(
                  color: AppTheme.accentReceive.withValues(alpha: 0.3),
                  width: 0.8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BlinkingDot(color: AppTheme.accentReceive),
                SizedBox(width: 8),
                Text('Anunciando presencia',
                    style: TextStyle(
                        color: AppTheme.accentReceive,
                        fontSize: 13,
                        fontWeight: FontWeight.w500)),
              ],
            ),
          ).animate(delay: 400.ms).fadeIn(),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  PLACEHOLDER MIENTRAS LLEGA EL PRIMER PROGRESO
// ═══════════════════════════════════════════════════════

class _TransferringPlaceholder extends StatelessWidget {
  const _TransferringPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 40),
          const CircularProgressIndicator(color: AppTheme.accentReceive),
          const SizedBox(height: 24),
          Text('Recibiendo archivos...',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Los datos están llegando',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppTheme.textSecondary)),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  DIÁLOGO DE APROBACIÓN
// ═══════════════════════════════════════════════════════

class _ApprovalView extends StatelessWidget {
  final String deviceName;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const _ApprovalView({
    required this.deviceName,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80, height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.warning.withValues(alpha: 0.1),
                border: Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
                boxShadow: glowShadow(AppTheme.warning, blur: 30, opacity: 0.25),
              ),
              child: const Icon(Icons.link_rounded,
                  color: AppTheme.warning, size: 38),
            ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),

            const SizedBox(height: 24),

            Text('Solicitud de conexión',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(height: 1.6),
                children: [
                  const TextSpan(
                    text: 'Un dispositivo cercano',
                    style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w600),
                  ),
                  const TextSpan(
                    text: ' quiere enviar datos de\nWhatsApp Business a este dispositivo',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Nombre del dispositivo emisor
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: glassDecoration(
                borderColor: AppTheme.accentReceive.withValues(alpha: 0.3),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.smartphone_rounded,
                      color: AppTheme.accentReceive, size: 16),
                  const SizedBox(width: 8),
                  Text(deviceName,
                      style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13)),
                ],
              ),
            ),

            const SizedBox(height: 32),

            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: onReject,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.error.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: AppTheme.error.withValues(alpha: 0.3),
                            width: 0.8),
                      ),
                      child: const Center(
                        child: Text('Rechazar',
                            style: TextStyle(
                                color: AppTheme.error,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onTap: onAccept,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        gradient: AppTheme.receiveGradient,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: glowShadow(AppTheme.accentReceive,
                            blur: 20, opacity: 0.3),
                      ),
                      child: const Center(
                        child: Text('Aceptar',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
              ],
            ).animate(delay: 300.ms).fadeIn().slideY(begin: 0.1, end: 0),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  VISTA COMPLETADA
// ═══════════════════════════════════════════════════════

class _CompletedView extends StatelessWidget {
  final bool isSending;
  const _CompletedView({required this.isSending});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 100, height: 100,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.success.withValues(alpha: 0.1),
              border: Border.all(
                  color: AppTheme.success.withValues(alpha: 0.4), width: 1),
              boxShadow: glowShadow(AppTheme.success, blur: 40, opacity: 0.3),
            ),
            child: const Icon(Icons.check_rounded,
                color: AppTheme.success, size: 50),
          ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
          const SizedBox(height: 24),
          Text('¡Listo!',
              style: Theme.of(context).textTheme.displayMedium)
              .animate(delay: 200.ms).fadeIn(),
          const SizedBox(height: 8),
          Text(
            isSending
                ? 'Todos los datos han sido enviados\ncorrectamente'
                : 'Todos los datos han sido recibidos.\n\n'
                  'Instala WhatsApp Business, introduce\n'
                  'tu número y acepta restaurar el backup.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppTheme.textSecondary, height: 1.5),
          ).animate(delay: 300.ms).fadeIn(),
          const SizedBox(height: 40),
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: BoxDecoration(
                gradient: AppTheme.receiveGradient,
                borderRadius: BorderRadius.circular(16),
                boxShadow:
                    glowShadow(AppTheme.accentReceive, blur: 20, opacity: 0.3),
              ),
              child: const Text('Volver al inicio',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ).animate(delay: 400.ms).fadeIn().slideY(begin: 0.1, end: 0),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  VISTA DE ERROR
// ═══════════════════════════════════════════════════════

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80, height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.error.withValues(alpha: 0.1),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.4)),
              ),
              child: const Icon(Icons.error_outline_rounded,
                  color: AppTheme.error, size: 40),
            ),
            const SizedBox(height: 20),
            Text('Error', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppTheme.textSecondary)),
            const SizedBox(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppTheme.glass,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.glassBorder),
                    ),
                    child: const Text('Volver',
                        style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: onRetry,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: AppTheme.receiveGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text('Reintentar',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  HELPERS VISUALES
// ═══════════════════════════════════════════════════════

class _WaitingPainter extends CustomPainter {
  final double progress;
  final Color color;
  _WaitingPainter(this.progress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;

    for (int i = 0; i < 4; i++) {
      final p = (progress + i / 4) % 1.0;
      final radius = p * maxR;
      final opacity = (1 - p) * 0.35;
      canvas.drawCircle(center, radius,
          Paint()
            ..color = color.withValues(alpha: opacity)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }

    canvas.drawCircle(center, 10,
        Paint()
          ..color = color.withValues(alpha: 0.9)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawCircle(center, 10, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WaitingPainter old) => old.progress != progress;
}

class _BlinkingDot extends StatefulWidget {
  final Color color;
  const _BlinkingDot({required this.color});

  @override
  State<_BlinkingDot> createState() => _BlinkingDotState();
}

class _BlinkingDotState extends State<_BlinkingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          width: 7, height: 7,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: _c.value),
            shape: BoxShape.circle,
          ),
        ),
      );
}

class _ReceiverBackground extends StatelessWidget {
  const _ReceiverBackground();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: -80, left: -80,
      child: Container(
        width: 280, height: 280,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [
            AppTheme.accentReceive.withValues(alpha: 0.09),
            Colors.transparent,
          ]),
        ),
      ),
    );
  }
}
// ═══════════════════════════════════════════════════════
//  INSTRUCCIONES PRE-TRANSFERENCIA
// ═══════════════════════════════════════════════════════

class _InstructionsView extends StatelessWidget {
  final VoidCallback onContinue;
  const _InstructionsView({required this.onContinue});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),

          // Título
          Text('Antes de empezar',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('Sigue estos pasos para que la restauración funcione correctamente.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppTheme.textSecondary)),

          const SizedBox(height: 24),

          const _StepCard(
            number: '1',
            icon: Icons.download_rounded,
            color: AppTheme.accentReceive,
            title: 'WhatsApp Business instalado',
            description:
                'Asegúrate de que WhatsApp Business está instalado en este dispositivo '
                'antes de continuar. La app debe estar instalada para que las carpetas '
                'de destino existan.',
          ),

          const _StepCard(
            number: '2',
            icon: Icons.wifi_tethering_rounded,
            color: AppTheme.accentSend,
            title: 'Mantén las pantallas encendidas',
            description:
                'Durante toda la transferencia, mantén ambos dispositivos con la pantalla '
                'encendida y la app en primer plano. Bloquear el teléfono puede interrumpir la conexión.',
          ),

          const _StepCard(
            number: '3',
            icon: Icons.phonelink_erase_rounded,
            color: AppTheme.warning,
            title: 'Después de recibir: reinstala WA',
            description:
                'Una vez completada la transferencia:'
                '① Desinstala WhatsApp Business'
                '② Vuelve a instalarlo desde Play Store'
                '③ Introduce tu número de teléfono'
                '④ Acepta restaurar la copia de seguridad',
          ),

          const _StepCard(
            number: '4',
            icon: Icons.lock_outline_rounded,
            color: AppTheme.textSecondary,
            title: 'Mismo número de teléfono',
            description:
                'WhatsApp Business solo restaura si introduces el mismo número '
                'de teléfono que tenía el dispositivo de origen. Sin esto, '
                'no podrá descifrar el backup.',
          ),

          const SizedBox(height: 28),

          // Botón continuar
          GestureDetector(
            onTap: onContinue,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: AppTheme.receiveGradient,
                borderRadius: BorderRadius.circular(16),
                boxShadow: glowShadow(AppTheme.accentReceive, blur: 20, opacity: 0.3),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline_rounded,
                      color: Colors.white, size: 20),
                  SizedBox(width: 10),
                  Text('Entendido, comenzar recepción',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 15)),
                ],
              ),
            ),
          ).animate(delay: 300.ms).fadeIn().slideY(begin: 0.1, end: 0),

          const SizedBox(height: 16),
        ],
      ).animate().fadeIn(duration: 400.ms),
    );
  }
}

class _StepCard extends StatelessWidget {
  final String number;
  final IconData icon;
  final Color color;
  final String title;
  final String description;

  const _StepCard({
    required this.number,
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: glassDecoration(
        borderColor: color.withValues(alpha: 0.25),
        tint: color.withValues(alpha: 0.04),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Número + icono
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.12),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                const SizedBox(height: 5),
                Text(description,
                    style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                        height: 1.6)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}