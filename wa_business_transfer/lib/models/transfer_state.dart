import 'package:flutter/foundation.dart';

// ═══════════════════════════════════════════════════════════════
//  ENUMS
// ═══════════════════════════════════════════════════════════════

enum AppMode { home, sending, receiving }

enum ConnectionType { wifiDirect, bluetooth }

/// Estados completos del flujo — ahora incluye la fase de backup
enum TransferStatus {
  idle,

  // ── Fase 0 (solo emisor): generar backup en WA Business ──
  waitingForBackup,      // Abierto WA, esperando que el usuario haga backup
  backupDetected,        // El archivo .crypt15 se actualizó correctamente

  // ── Fase 1: conexión entre dispositivos ──
  discovering,           // Buscando / anunciando dispositivos
  connecting,            // Handshake en curso

  // ── Fase 2: transferencia ──
  transferring,          // Enviando / recibiendo archivos
  paused,                // Transferencia pausada por el usuario

  // ── Estados finales ──
  validating,            // Receptor comprobando integridad del backup
  completed,             // Todo correcto
  error,
}

// ═══════════════════════════════════════════════════════════════
//  MODELOS
// ═══════════════════════════════════════════════════════════════

class DiscoveredDevice {
  final String id;
  final String name;
  final int signalStrength; // 0-100
  final ConnectionType connectionType;
  bool isConnecting;

  DiscoveredDevice({
    required this.id,
    required this.name,
    required this.signalStrength,
    required this.connectionType,
    this.isConnecting = false,
  });
}

class TransferProgress {
  final String currentFile;
  final FileTransferCategory currentCategory;
  final int bytesTransferred;
  final int totalBytes;
  final int filesTransferred;
  final int totalFiles;
  final double speedBytesPerSec;
  final Duration elapsed;
  final Duration? estimated;

  const TransferProgress({
    required this.currentFile,
    required this.currentCategory,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.filesTransferred,
    required this.totalFiles,
    required this.speedBytesPerSec,
    required this.elapsed,
    this.estimated,
  });

  double get percentage => totalBytes == 0 ? 0 : bytesTransferred / totalBytes;

  String get speedLabel {
    if (speedBytesPerSec > 1024 * 1024) {
      return '${(speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    } else if (speedBytesPerSec > 1024) {
      return '${(speedBytesPerSec / 1024).toStringAsFixed(0)} KB/s';
    }
    return '${speedBytesPerSec.toStringAsFixed(0)} B/s';
  }

  String get transferredLabel => _fmt(bytesTransferred);
  String get totalLabel       => _fmt(totalBytes);

  String _fmt(int bytes) {
    if (bytes > 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes > 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (bytes > 1024)        return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}

/// Categoría del archivo que se está transfiriendo en este momento
enum FileTransferCategory { database, key, media, unknown }

// Información del backup detectado en el emisor
class BackupSummary {
  final String basePath;
  final String sizeLabel;
  final String ageLabel;
  final bool isRecent;
  final int totalFiles;

  const BackupSummary({
    required this.basePath,
    required this.sizeLabel,
    required this.ageLabel,
    required this.isRecent,
    required this.totalFiles,
  });
}

// ═══════════════════════════════════════════════════════════════
//  STATE PROVIDER
// ═══════════════════════════════════════════════════════════════

class TransferState extends ChangeNotifier {
  AppMode       _mode   = AppMode.home;
  TransferStatus _status = TransferStatus.idle;

  List<DiscoveredDevice> _devices        = [];
  DiscoveredDevice?      _connectedDevice;
  TransferProgress?      _progress;
  BackupSummary?         _backupSummary;
  String?                _errorMessage;
  bool                   _awaitingApproval = false;
  String?                _pendingDeviceName;
  String?                _pendingDeviceId;

  // Getters
  AppMode                get mode              => _mode;
  TransferStatus         get status            => _status;
  List<DiscoveredDevice> get devices           => List.unmodifiable(_devices);
  DiscoveredDevice?      get connectedDevice   => _connectedDevice;
  TransferProgress?      get progress          => _progress;
  BackupSummary?         get backupSummary     => _backupSummary;
  String?                get errorMessage      => _errorMessage;
  bool                   get awaitingApproval  => _awaitingApproval;
  String?                get pendingDeviceName => _pendingDeviceName;
  String?                get pendingDeviceId   => _pendingDeviceId;

  // ── Setters ────────────────────────────────────────────────

  void setMode(AppMode mode) {
    _mode = mode;
    _reset(keepMode: true);
    notifyListeners();
  }

  void setStatus(TransferStatus status) {
    _status = status;
    notifyListeners();
  }

  void setBackupSummary(BackupSummary summary) {
    _backupSummary = summary;
    notifyListeners();
  }

  void addDevice(DiscoveredDevice device) {
    if (!_devices.any((d) => d.id == device.id)) {
      _devices.add(device);
      notifyListeners();
    }
  }

  void removeDevice(String deviceId) {
    _devices.removeWhere((d) => d.id == deviceId);
    notifyListeners();
  }

  void setConnectedDevice(DiscoveredDevice? device) {
    _connectedDevice = device;
    notifyListeners();
  }

  void updateProgress(TransferProgress progress) {
    _progress = progress;
    notifyListeners();
  }

  void setError(String message) {
    _errorMessage = message;
    _status = TransferStatus.error;
    notifyListeners();
  }

  void requestApproval(String deviceId, String deviceName) {
    _awaitingApproval = true;
    _pendingDeviceId   = deviceId;
    _pendingDeviceName = deviceName;
    notifyListeners();
  }

  void resolveApproval() {
    _awaitingApproval = false;
    _pendingDeviceId   = null;
    _pendingDeviceName = null;
    notifyListeners();
  }

  void reset() {
    _reset(keepMode: false);
    notifyListeners();
  }

  void _reset({required bool keepMode}) {
    if (!keepMode) _mode = AppMode.home;
    _status            = TransferStatus.idle;
    _devices           = [];
    _connectedDevice   = null;
    _progress          = null;
    _backupSummary     = null;
    _errorMessage      = null;
    _awaitingApproval  = false;
    _pendingDeviceName = null;
    _pendingDeviceId   = null;
  }
}