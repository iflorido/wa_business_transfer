import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/transfer_state.dart';
import 'whatsapp_service.dart';

Future<String> _computeMD5Isolate(String filePath) async {
  final bytes = await File(filePath).readAsBytes();
  return md5.convert(bytes).toString();
}

class TransferService {
  final TransferState _state;
  final Nearby _nearby = Nearby();
  
  final Map<int, String> _activePayloads = {}; 
  final Map<int, int> _senderPayloadSizes = {}; 
  
  // Variables maestras para el cálculo fluído de barras
  int _completedBytes = 0;
  final Map<int, int> _activePayloadBytes = {};

  bool _isPaused = false;
  bool _isCancelled = false;
  final Map<String, _PendingFile> _pendingFiles = {};

  DateTime? _transferStart;
  int _bytesSent = 0;
  int _totalBytes = 0;
  int _filesSent = 0;
  int _totalFiles = 0;

  static const int _maxRetries = 3;

  TransferService(this._state);

  // ─────────────────────────────────────────────
  //  ENVÍO (dispositivo emisor)
  // ─────────────────────────────────────────────

  Future<void> startSending(String waBasePath, String receiverEndpointId) async {
    _transferStart = DateTime.now();
    _bytesSent = 0;
    _completedBytes = 0;
    _activePayloadBytes.clear();
    _filesSent = 0;
    _totalBytes = 0;
    _totalFiles = 0;
    _isCancelled = false;
    _isPaused = false;

    try {
      final files = <FileToTransfer>[];
      await for (final file in WhatsAppService.getFilesForTransfer(waBasePath)) {
        files.add(file);
        _totalBytes += await file.sizeBytes;
        _totalFiles++;
      }

      if (files.isEmpty) {
        _state.setError('No se encontraron datos de WhatsApp Business');
        return;
      }

      debugPrint('Enviando cabecera de inicio global...');
      WakelockPlus.enable();

      final globalHeader = jsonEncode({
        'type': 'transfer_start',
        'totalFiles': _totalFiles,
        'totalBytes': _totalBytes,
      });
      await _nearby.sendBytesPayload(
          receiverEndpointId, Uint8List.fromList(utf8.encode(globalHeader)));

      _state.setStatus(TransferStatus.transferring);
      await _nearby.stopDiscovery(); // Apagamos radar para mejor WiFi
      
      _updateProgress('Calculando archivos...');
      await Future.delayed(const Duration(milliseconds: 500));

      for (final fileInfo in files) {
        if (_isCancelled) break;
        await _waitIfPaused();
        
        while (_senderPayloadSizes.length >= 15 && !_isCancelled) {
          await Future.delayed(const Duration(milliseconds: 50));
        }

        await _sendFileWithRetry(receiverEndpointId, fileInfo);
      }

      if (!_isCancelled) {
        _state.setStatus(TransferStatus.completed);
        debugPrint('Transferencia completada: $_filesSent archivos');
      }
    } catch (e) {
      debugPrint('Error en startSending: $e');
      _state.setError('Error durante la transferencia: $e');
    } finally {
      WakelockPlus.disable();
    }
  }

  Future<void> _sendFileWithRetry(String endpointId, FileToTransfer fileInfo, {int attempt = 0}) async {
    try {
      await _sendFile(endpointId, fileInfo);
    } catch (e) {
      if (attempt < _maxRetries && !_isCancelled) {
        await Future.delayed(const Duration(seconds: 2));
        await _sendFileWithRetry(endpointId, fileInfo, attempt: attempt + 1);
      } else {
        rethrow;
      }
    }
  }

  Future<void> _sendFile(String endpointId, FileToTransfer fileInfo) async {
    final file = fileInfo.file;
    final fileSize = await fileInfo.sizeBytes;
    final md5Hash = await compute(_computeMD5Isolate, file.path);

    final header = jsonEncode({
      'type': 'file_header',
      'path': fileInfo.relativePath,
      'size': fileSize,
      'md5': md5Hash,
    });
    
    await _nearby.sendBytesPayload(
        endpointId, Uint8List.fromList(utf8.encode(header)));

    final payloadId = await _nearby.sendFilePayload(endpointId, file.path);
    _senderPayloadSizes[payloadId] = fileSize; 
  }

  void handleSenderPayloadUpdate({
    required int payloadId,
    required PayloadTransferUpdate update,
  }) {
    // Solo contamos en la barra los archivos reales (ignoramos las cabeceras json)
    if (!_senderPayloadSizes.containsKey(payloadId)) return;

    _activePayloadBytes[payloadId] = update.bytesTransferred;
    int currentActive = _activePayloadBytes.values.fold(0, (sum, val) => sum + val);
    
    _bytesSent = _completedBytes + currentActive;
    if (_bytesSent > _totalBytes) _bytesSent = _totalBytes;

    if (update.status == PayloadStatus.SUCCESS) {
      _completedBytes += update.totalBytes;
      _activePayloadBytes.remove(payloadId);
      _senderPayloadSizes.remove(payloadId); 
      _filesSent++;
    } else if (update.status == PayloadStatus.FAILURE || update.status == PayloadStatus.CANCELED) {
      _activePayloadBytes.remove(payloadId);
      _senderPayloadSizes.remove(payloadId);
    }

    _updateProgress('Enviando...');
  }

  // ─────────────────────────────────────────────
  //  RECEPCIÓN (dispositivo receptor)
  // ─────────────────────────────────────────────

  Future<void> handleIncomingPayload({
    required String endpointId,
    required Payload payload,
    required String destinationBase,
  }) async {
    if (payload.type == PayloadType.BYTES) {
      final data = payload.bytes!;
      final json = jsonDecode(utf8.decode(data));

      switch (json['type']) {
        case 'transfer_start':
          WakelockPlus.enable();
          
          // Uso de num.toInt() para evitar errores si Dart lo lee como double gigante
          _totalFiles = (json['totalFiles'] as num).toInt();
          _totalBytes = (json['totalBytes'] as num).toInt();
          
          _transferStart = DateTime.now();
          _bytesSent = 0;
          _completedBytes = 0;
          _activePayloadBytes.clear();
          _filesSent = 0;
          
          _pendingFiles.clear();
          _activePayloads.clear();
          _state.setStatus(TransferStatus.transferring);
          
          await _nearby.stopAdvertising(); // Apagamos radar
          _updateProgress('Preparando espacio...');
          break;
          
        case 'file_header':
          _handleFileHeader(json);
          break;
      }
    } else if (payload.type == PayloadType.FILE) {
      await _handleFilePayload(payload, destinationBase);
    }
  }

  void _handleFileHeader(Map<String, dynamic> json) {
    final path = json['path'] as String;
    _pendingFiles[path] = _PendingFile(
      relativePath: path,
      expectedSize: (json['size'] as num).toInt(),
      expectedMD5: json['md5'] as String,
    );
  }

  Future<void> _handleFilePayload(Payload payload, String destinationBase) async {
    // ignore: deprecated_member_use
    if (payload.filePath == null) return;

    final pendingEntry = _pendingFiles.entries.firstWhere(
      (e) => !e.value.completed && e.value.pendingPath == null,
      orElse: () => throw StateError('No hay cabecera previa para este archivo'),
    );

    final pending = pendingEntry.value;
    // ignore: deprecated_member_use
    pending.pendingPath = payload.filePath;
    _activePayloads[payload.id] = pending.relativePath;
  }

  Future<void> handlePayloadUpdate({
    required int payloadId,
    required PayloadTransferUpdate update,
    required String destinationBase,
  }) async {
    
    // Si no está en activos, es un JSON de cabecera, lo ignoramos para la barra
    if (!_activePayloads.containsKey(payloadId)) return;

    // Actualización fluida continua
    _activePayloadBytes[payloadId] = update.bytesTransferred;
    int currentActive = _activePayloadBytes.values.fold(0, (sum, val) => sum + val);
    
    _bytesSent = _completedBytes + currentActive;
    if (_bytesSent > _totalBytes) _bytesSent = _totalBytes;
    
    _updateProgress('Recibiendo datos...');

    if (update.status == PayloadStatus.SUCCESS) {
      _completedBytes += update.totalBytes;
      _activePayloadBytes.remove(payloadId);

      final relativePath = _activePayloads[payloadId]!;
      final pending = _pendingFiles[relativePath]!;
      
      final tempFile = File(pending.pendingPath!);
      final destPath = p.join(destinationBase, pending.relativePath);

      await Directory(p.dirname(destPath)).create(recursive: true);
      await tempFile.copy(destPath);
      await tempFile.delete(); 

      final receivedMD5 = await compute(_computeMD5Isolate, destPath);
      if (receivedMD5 != pending.expectedMD5) {
        await File(destPath).delete();
        WakelockPlus.disable();
        throw Exception('Fallo de integridad en $relativePath');
      }

      pending.completed = true;
      _activePayloads.remove(payloadId); 
      _filesSent++;
      
      _updateProgress(pending.relativePath);

      if (_filesSent >= _totalFiles) {
        debugPrint('¡Transferencia completada en el receptor!');
        WakelockPlus.disable();
        _state.setStatus(TransferStatus.completed);
      }
    } else if (update.status == PayloadStatus.FAILURE || update.status == PayloadStatus.CANCELED) {
      _activePayloadBytes.remove(payloadId);
      _activePayloads.remove(payloadId);
      WakelockPlus.disable();
      _state.setError('Fallo en la red al recibir un archivo.');
    }
  }

  // ─────────────────────────────────────────────
  //  CONTROL
  // ─────────────────────────────────────────────

  void pause() {
    _isPaused = true;
    _state.setStatus(TransferStatus.paused);
  }

  void resume() {
    _isPaused = false;
    _state.setStatus(TransferStatus.transferring);
  }

  void cancel() {
    _isCancelled = true;
    _nearby.stopAllEndpoints();
    WakelockPlus.disable();
    _state.setStatus(TransferStatus.idle);
  }

  Future<void> _waitIfPaused() async {
    while (_isPaused && !_isCancelled) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }

  // ─────────────────────────────────────────────
  //  UTILIDADES
  // ─────────────────────────────────────────────

  void _updateProgress(String currentFile, {FileTransferCategory category = FileTransferCategory.unknown}) {
    if (_transferStart == null || _totalBytes == 0) return;
    final elapsed = DateTime.now().difference(_transferStart!);
    final elapsedSec = elapsed.inMilliseconds / 1000.0;
    final speed = elapsedSec > 0 ? _bytesSent / elapsedSec : 0.0;

    Duration? estimated;
    if (speed > 0 && _totalBytes > _bytesSent) {
      final remaining = (_totalBytes - _bytesSent) / speed;
      estimated = Duration(seconds: remaining.toInt());
    }

    final double percent = (_bytesSent / _totalBytes) * 100;
    final String visualLabel = '${percent.toStringAsFixed(1)}% completado ($_filesSent/$_totalFiles)';

    _state.updateProgress(TransferProgress(
      currentFile: visualLabel,
      currentCategory: category,
      bytesTransferred: _bytesSent,
      totalBytes: _totalBytes,
      filesTransferred: _filesSent,
      totalFiles: _totalFiles,
      speedBytesPerSec: speed,
      elapsed: elapsed,
      estimated: estimated,
    ));
  }
}

class _PendingFile {
  final String relativePath;
  final int expectedSize;
  final String expectedMD5;
  bool completed = false;
  String? pendingPath;

  _PendingFile({
    required this.relativePath,
    required this.expectedSize,
    required this.expectedMD5,
  });
}