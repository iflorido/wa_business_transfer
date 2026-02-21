import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../models/transfer_state.dart';
import '../theme/app_theme.dart';
import '../services/discovery_service.dart';
import '../services/transfer_service.dart';
import '../services/whatsapp_service.dart';
import '../widgets/device_card.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class SenderScreen extends StatefulWidget {
  const SenderScreen({super.key});

  @override
  State<SenderScreen> createState() => _SenderScreenState();
}

class _SenderScreenState extends State<SenderScreen> {
  late final DiscoveryService _discovery;
  late final TransferService  _transfer;
  bool    _isPaused = false;
  bool    _dbOnly   = false;   // true = solo conversaciones, sin media
  String? _waBasePath;         // ruta del backup de WA detectada
  BackupTriggerPhase? _backupPhase;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    final state = context.read<TransferState>();
    _discovery = DiscoveryService(state);
    _transfer  = TransferService(state);
    _discovery.onConnectionAccepted = _onConnectionAccepted;
    // CRÍTICO: asignar transferService ANTES de cualquier conexión
    _discovery.transferService = _transfer;

    // Paso 0: buscar/generar backup nada más entrar
    WidgetsBinding.instance.addPostFrameCallback((_) => _step0_initBackup());
  }

  // ─────────────────────────────────────────────────────────
  //  PASO 0 · Backup de WhatsApp Business
  // ─────────────────────────────────────────────────────────

  Future<void> _step0_initBackup() async {
    final state = context.read<TransferState>();

    // ¿Ya existe un backup reciente?
    final existing = await WhatsAppService.findExistingBackup();

    if (existing != null && existing.isRecent) {
      // Backup reciente encontrado: no hace falta generar uno nuevo
      _waBasePath = existing.basePath;
      state.setBackupSummary(BackupSummary(
        basePath:   existing.basePath,
        sizeLabel:  existing.sizeLabel,
        ageLabel:   existing.ageLabelShort,
        isRecent:   true,
        totalFiles: 0, // se calculará antes de enviar
      ));
      state.setStatus(TransferStatus.backupDetected);
      return;
    }

    // No hay backup reciente → pedir al usuario que lo genere
    state.setStatus(TransferStatus.waitingForBackup);

    final result = await WhatsAppService.triggerAndWaitForBackup(
      onPhaseChange: (phase) {
        if (mounted) setState(() => _backupPhase = phase);
      },
    );

    if (!mounted) return;

    if (result.succeeded) {
      _waBasePath = result.backupInfo!.basePath;
      state.setBackupSummary(BackupSummary(
        basePath:   result.backupInfo!.basePath,
        sizeLabel:  result.backupInfo!.sizeLabel,
        ageLabel:   result.backupInfo!.ageLabelShort,
        isRecent:   true,
        totalFiles: 0,
      ));
      state.setStatus(TransferStatus.backupDetected);
    } else {
      state.setError(result.errorMessage ?? 'Error al generar el backup');
    }
  }

  // ─────────────────────────────────────────────────────────
  //  PASO 1 · Descubrir dispositivos receptores
  // ─────────────────────────────────────────────────────────

  Future<void> _step1_startDiscovery() async {
    final state = context.read<TransferState>();
    state.setStatus(TransferStatus.discovering);
    await _discovery.startDiscovering();
  }

  // ─────────────────────────────────────────────────────────
  //  PASO 2 · Conexión y transferencia
  // ─────────────────────────────────────────────────────────

  Future<void> _connectToDevice(DiscoveredDevice device) async {
    await _discovery.connectToDevice(device);
  }

  Future<void> _onConnectionAccepted() async {
    final device = context.read<TransferState>().connectedDevice;
    debugPrint('=== onConnectionAccepted: device=${device?.id}, waPath=$_waBasePath');
    if (_waBasePath == null) {
      debugPrint('ERROR: _waBasePath es null');
      return;
    }
    if (device == null) {
      debugPrint('ERROR: connectedDevice es null');
      return;
    }
    await _transfer.startSending(_waBasePath!, device.id, dbOnly: _dbOnly);
  }

  // ─────────────────────────────────────────────────────────
  //  BUILD
  // ─────────────────────────────────────────────────────────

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
          _SenderBg(),
          SafeArea(
            child: Consumer<TransferState>(
              builder: (_, state, __) => Column(
                children: [
                  _TopBar(
                    title: 'Enviar datos',
                    subtitle: _statusLabel(state),
                    color: AppTheme.accentSend,
                    onBack: () => Navigator.pop(context),
                  ),
                  Expanded(child: _buildBody(state)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(TransferState state) {
    switch (state.status) {

      // ── Paso 0: esperando backup ────────────────────────
      case TransferStatus.waitingForBackup:
        return _WaitingBackupView(phase: _backupPhase);

      // ── Paso 0 completado: mostrar resumen del backup ───
      case TransferStatus.backupDetected:
        return _BackupReadyView(
          summary: state.backupSummary!,
          dbOnly: _dbOnly,
          onDbOnlyChanged: (v) => setState(() => _dbOnly = v),
          onContinue: _step1_startDiscovery,
        );

      // ── Paso 1: buscando dispositivos ───────────────────
      case TransferStatus.discovering:
      case TransferStatus.connecting:
        return _DeviceDiscoveryView(
          state: state,
          onDeviceTap: _connectToDevice,
        );

      // ── Paso 2: transfiriendo ───────────────────────────
      case TransferStatus.transferring:
      case TransferStatus.paused:
        return _TransferringView(
          state: state,
          isPaused: _isPaused,
          onPause: () {
            _isPaused ? _transfer.resume() : _transfer.pause();
            setState(() => _isPaused = !_isPaused);
          },
          onCancel: () {
            _transfer.cancel();
            Navigator.pop(context);
          },
        );

      // ── Completado ──────────────────────────────────────
      case TransferStatus.completed:
        return const _DoneView(isSending: true);

      // ── Error ───────────────────────────────────────────
      case TransferStatus.error:
        return _ErrorView(
          message: state.errorMessage ?? 'Error desconocido',
          onRetry: () => _step0_initBackup(),
        );

      default:
        return const _LoadingView();
    }
  }

  String _statusLabel(TransferState state) {
    switch (state.status) {
      case TransferStatus.waitingForBackup:  return 'Esperando backup de WhatsApp...';
      case TransferStatus.backupDetected:    return 'Backup listo para transferir';
      case TransferStatus.discovering:       return 'Buscando dispositivos en recepción...';
      case TransferStatus.connecting:        return 'Conectando...';
      case TransferStatus.transferring:      return 'Enviando datos';
      case TransferStatus.paused:            return 'Pausado';
      case TransferStatus.completed:         return '¡Envío completado!';
      case TransferStatus.error:             return 'Error';
      default:                               return '';
    }
  }
}

// ═══════════════════════════════════════════════════════════════
//  VISTAS INTERNAS
// ═══════════════════════════════════════════════════════════════

/// Paso 0-A: Esperando que WA Business genere el backup
class _WaitingBackupView extends StatelessWidget {
  final BackupTriggerPhase? phase;
  const _WaitingBackupView({this.phase});

  @override
  Widget build(BuildContext context) {
    final step = phase ?? BackupTriggerPhase.checkingExistingBackup;

    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Icono animado
          _SpinningIcon(color: AppTheme.accentSend),
          const SizedBox(height: 32),

          Text('Generando copia de seguridad',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(
            'WhatsApp Business se ha abierto. '
            'Por favor, ve a:\n\n'
            'Ajustes  →  Chats  →  Copia de seguridad  →  Hacer copia',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppTheme.textSecondary, height: 1.7),
          ),
          const SizedBox(height: 32),

          // Indicador de fase
          _PhaseIndicator(currentPhase: step),

          const SizedBox(height: 28),

          // Aviso de espera
          Container(
            padding: const EdgeInsets.all(16),
            decoration: glassDecoration(
              borderColor: AppTheme.warning.withValues(alpha: 0.3),
              tint: AppTheme.warning.withValues(alpha: 0.06),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded,
                    color: AppTheme.warning, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Detección automática activa. '
                    'Cuando WA termine el backup, continuaremos aquí.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppTheme.warning.withValues(alpha: 0.9),
                          fontSize: 12,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ).animate().fadeIn(duration: 500.ms),
    );
  }
}

/// Paso 0-B: Backup detectado → mostrar resumen y continuar
class _BackupReadyView extends StatelessWidget {
  final BackupSummary summary;
  final bool dbOnly;
  final ValueChanged<bool> onDbOnlyChanged;
  final VoidCallback onContinue;
  const _BackupReadyView({
    required this.summary,
    required this.dbOnly,
    required this.onDbOnlyChanged,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Check verde
          Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.success.withValues(alpha: 0.1),
              border: Border.all(color: AppTheme.success.withValues(alpha: 0.4)),
              boxShadow: glowShadow(AppTheme.success, blur: 30, opacity: 0.25),
            ),
            child: const Icon(Icons.check_rounded,
                color: AppTheme.success, size: 42),
          ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),

          const SizedBox(height: 24),
          Text('Backup listo', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 28),

          // Tarjeta de info del backup
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: glassDecoration(
              borderColor: AppTheme.accentSend.withValues(alpha: 0.3),
              shadows: glowShadow(AppTheme.accentSend, blur: 20, opacity: 0.1),
            ),
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.folder_rounded,
                  label: 'Tamaño total',
                  value: summary.sizeLabel,
                  color: AppTheme.accentSend,
                ),
                const SizedBox(height: 12),
                _InfoRow(
                  icon: Icons.schedule_rounded,
                  label: 'Generado',
                  value: summary.ageLabel,
                  color: summary.isRecent ? AppTheme.success : AppTheme.warning,
                ),
                const SizedBox(height: 12),
                _InfoRow(
                  icon: Icons.lock_rounded,
                  label: 'Cifrado',
                  value: 'Por WhatsApp (crypt15)',
                  color: AppTheme.textSecondary,
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Nota sobre cifrado
          Text(
            'El backup viaja cifrado por WhatsApp.\n'
            'Solo se descifrará en el dispositivo destino\n'
            'con el mismo número de teléfono.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.textDim, fontSize: 12, height: 1.6),
          ),

          const SizedBox(height: 24),

          // Toggle: solo conversaciones
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.glass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.glassBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_bubble_outline_rounded,
                    color: AppTheme.textSecondary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Solo conversaciones',
                          style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      Text('Sin fotos, vídeos ni archivos',
                          style: TextStyle(
                              color: AppTheme.textSecondary, fontSize: 12)),
                    ],
                  ),
                ),
                Switch(
                  value: dbOnly,
                  onChanged: onDbOnlyChanged,
                  activeColor: AppTheme.accentSend,
                ),
              ],
            ),
          ).animate(delay: 250.ms).fadeIn(),

          const SizedBox(height: 20),

          // Botón continuar
          _PrimaryButton(
            label: 'Buscar dispositivos receptores',
            icon: Icons.radar_rounded,
            gradient: AppTheme.sendGradient,
            glowColor: AppTheme.accentSend,
            onTap: onContinue,
          ).animate(delay: 300.ms).fadeIn().slideY(begin: 0.1, end: 0),
        ],
      ),
    );
  }
}

/// Paso 1: Descubrimiento de dispositivos
class _DeviceDiscoveryView extends StatelessWidget {
  final TransferState state;
  final Function(DiscoveredDevice) onDeviceTap;

  const _DeviceDiscoveryView({
    required this.state,
    required this.onDeviceTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 24),

          Center(child: _RadarWidget(searching: state.devices.isEmpty)),
          const SizedBox(height: 28),

          if (state.devices.isEmpty) ...[
            Center(
              child: Column(
                children: [
                  Text('Buscando...',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Asegúrate de que el otro dispositivo\nestá en modo Recibir',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: AppTheme.textDim),
                  ),
                ],
              ).animate(delay: 300.ms).fadeIn(),
            ),
          ] else ...[
            Text('Dispositivos en modo recepción',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('Toca uno para iniciar la transferencia',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                itemCount: state.devices.length,
                itemBuilder: (_, i) => DeviceCard(
                  device: state.devices[i],
                  index: i,
                  onTap: () => onDeviceTap(state.devices[i]),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Paso 2: Transferencia en curso (CON BARRA ANIMADA)
class _TransferringView extends StatelessWidget {
  final TransferState state;
  final bool isPaused;
  final VoidCallback onPause;
  final VoidCallback onCancel;

  const _TransferringView({
    required this.state,
    required this.isPaused,
    required this.onPause,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final device = state.connectedDevice;
    final progress = state.progress;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const SizedBox(height: 8),
          if (device != null) _ConnectedDeviceChip(device: device),
          
          const Spacer(),
          
          if (progress != null) ...[
            Text(
              progress.currentFile,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
            ),
            const SizedBox(height: 24),
            
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: progress.totalBytes > 0 
                    ? progress.bytesTransferred / progress.totalBytes 
                    : 0.0,
                minHeight: 14,
                backgroundColor: AppTheme.accentSend.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation<Color>(AppTheme.accentSend),
              ),
            ),
            
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${(progress.bytesTransferred / 1024 / 1024).toStringAsFixed(1)} MB / ${(progress.totalBytes / 1024 / 1024).toStringAsFixed(1)} MB',
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                ),
                Text(
                  '${(progress.speedBytesPerSec / 1024 / 1024).toStringAsFixed(2)} MB/s',
                  style: const TextStyle(color: AppTheme.success, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ],
            ),
          ] else ...[
            const CircularProgressIndicator(color: AppTheme.accentSend),
            const SizedBox(height: 16),
            const Text('Preparando envío...', style: TextStyle(color: AppTheme.textSecondary)),
          ],

          const Spacer(),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: onCancel,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text('Cancelar',
                      style: TextStyle(color: AppTheme.error, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  VISTAS DE ESTADO FINAL
// ═══════════════════════════════════════════════════════════════

class _DoneView extends StatelessWidget {
  final bool isSending;
  const _DoneView({required this.isSending});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100, height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.success.withValues(alpha: 0.1),
                border: Border.all(color: AppTheme.success.withValues(alpha: 0.4)),
                boxShadow: glowShadow(AppTheme.success, blur: 40, opacity: 0.3),
              ),
              child: const Icon(Icons.check_rounded,
                  color: AppTheme.success, size: 50),
            ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
            const SizedBox(height: 24),
            Text('¡Transferencia completada!',
                style: Theme.of(context).textTheme.displayMedium),
            const SizedBox(height: 10),
            Text(
              isSending
                  ? 'Todos los datos fueron enviados.\n\n'
                    'El receptor debe ahora instalar WhatsApp Business, '
                    'introducir el mismo número de teléfono y aceptar la restauración.'
                  : 'Todos los datos fueron recibidos.\n\n'
                    'Instala WhatsApp Business, introduce tu número y acepta restaurar.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: AppTheme.textSecondary, height: 1.6),
            ),
            const SizedBox(height: 36),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                decoration: BoxDecoration(
                  gradient: AppTheme.sendGradient,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: glowShadow(AppTheme.accentSend, blur: 20, opacity: 0.3),
                ),
                child: const Text('Volver al inicio',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ).animate(delay: 400.ms).fadeIn().slideY(begin: 0.1, end: 0),
          ],
        ),
      ),
    );
  }
}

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
            Text('Algo salió mal',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppTheme.textSecondary, height: 1.5)),
            const SizedBox(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppTheme.glass,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.glassBorder),
                    ),
                    child: const Text('Salir',
                        style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: onRetry,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: AppTheme.sendGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text('Reintentar',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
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

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) => const Center(
        child: CircularProgressIndicator(color: AppTheme.accent),
      );
}

// ═══════════════════════════════════════════════════════════════
//  WIDGETS AUXILIARES
// ═══════════════════════════════════════════════════════════════

class _TopBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onBack;

  const _TopBar({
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

class _PhaseIndicator extends StatelessWidget {
  final BackupTriggerPhase currentPhase;
  const _PhaseIndicator({required this.currentPhase});

  @override
  Widget build(BuildContext context) {
    final phases = [
      (BackupTriggerPhase.checkingExistingBackup, 'Comprobando backup'),
      (BackupTriggerPhase.openingWhatsApp, 'Abriendo WhatsApp'),
      (BackupTriggerPhase.waitingForBackup, 'Esperando backup'),
      (BackupTriggerPhase.backupReady, 'Backup detectado'),
    ];

    return Column(
      children: phases.asMap().entries.map((entry) {
        final index = entry.key;
        final phase = entry.value.$1;
        final label = entry.value.$2;
        final isDone = currentPhase.index > phase.index;
        final isActive = currentPhase == phase;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Container(
                width: 24, height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isDone
                      ? AppTheme.success.withValues(alpha: 0.15)
                      : isActive
                          ? AppTheme.accentSend.withValues(alpha: 0.15)
                          : AppTheme.glass,
                  border: Border.all(
                    color: isDone
                        ? AppTheme.success
                        : isActive
                            ? AppTheme.accentSend
                            : AppTheme.textDim,
                    width: 1,
                  ),
                ),
                child: Center(
                  child: isDone
                      ? const Icon(Icons.check_rounded, size: 13, color: AppTheme.success)
                      : isActive
                          ? const SizedBox(
                              width: 10, height: 10,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.5, color: AppTheme.accentSend))
                          : Text('${index + 1}',
                              style: const TextStyle(
                                  color: AppTheme.textDim, fontSize: 10)),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  color: isDone
                      ? AppTheme.success
                      : isActive
                          ? AppTheme.textPrimary
                          : AppTheme.textDim,
                  fontSize: 13,
                  fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        ),
        Text(value,
            style: TextStyle(
                color: color, fontSize: 13, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _ConnectedDeviceChip extends StatelessWidget {
  final DiscoveredDevice device;
  const _ConnectedDeviceChip({required this.device});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: glassDecoration(),
      child: Row(
        children: [
          const Icon(Icons.smartphone_rounded,
              color: AppTheme.accentSend, size: 20),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(device.name,
                  style: Theme.of(context).textTheme.titleMedium),
              Text('Conectado · WiFi Direct',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 11, color: AppTheme.textDim)),
            ],
          ),
          const Spacer(),
          Container(
            width: 8, height: 8,
            decoration: const BoxDecoration(
                color: AppTheme.success, shape: BoxShape.circle),
          ),
        ],
      ),
    ).animate().fadeIn();
  }
}

class _PrimaryButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final LinearGradient gradient;
  final Color glowColor;
  final VoidCallback onTap;

  const _PrimaryButton({
    required this.label,
    required this.icon,
    required this.gradient,
    required this.glowColor,
    required this.onTap,
  });

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            gradient: widget.gradient,
            borderRadius: BorderRadius.circular(16),
            boxShadow: _pressed
                ? []
                : glowShadow(widget.glowColor, blur: 20, opacity: 0.3),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Text(widget.label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 15)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpinningIcon extends StatefulWidget {
  final Color color;
  const _SpinningIcon({required this.color});

  @override
  State<_SpinningIcon> createState() => _SpinningIconState();
}

class _SpinningIconState extends State<_SpinningIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))..repeat();
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _ctrl,
      child: Container(
        width: 72, height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.1),
          border: Border.all(color: widget.color.withValues(alpha: 0.4), width: 2),
          boxShadow: glowShadow(widget.color, blur: 24, opacity: 0.25),
        ),
        child: Icon(Icons.autorenew_rounded, color: widget.color, size: 36),
      ),
    );
  }
}

class _RadarWidget extends StatefulWidget {
  final bool searching;
  const _RadarWidget({required this.searching});

  @override
  State<_RadarWidget> createState() => _RadarWidgetState();
}

class _RadarWidgetState extends State<_RadarWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2000))..repeat();
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (!widget.searching) return const SizedBox(height: 120);
    return SizedBox(
      width: 160, height: 160,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => CustomPaint(
          painter: _RadarPainter(_ctrl.value, AppTheme.accentSend),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final double t;
  final Color color;
  _RadarPainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;
    for (int i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      canvas.drawCircle(c, maxR * p,
          Paint()
            ..color = color.withValues(alpha: (1 - p) * 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    }
    canvas.drawCircle(c, 8, Paint()..color = color.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(_RadarPainter o) => o.t != t;
}

class _SenderBg extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Positioned(
        top: -50, right: -50,
        child: Container(
          width: 250, height: 250,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              AppTheme.accentSend.withValues(alpha: 0.08),
              Colors.transparent,
            ]),
          ),
        ),
      );
}