import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/transfer_state.dart';
import 'whatsapp_service.dart';

class TransferService {
  final TransferState _state;
  final Nearby _nearby = Nearby();
  
  final Map<int, String> _activePayloads = {}; 
  final Map<int, int> _senderPayloadSizes = {}; 
  
  // Historiales para evitar bloqueos por desincronización de Android
  final Map<int, PayloadTransferUpdate> _senderPayloadUpdates = {};
  final Map<int, PayloadTransferUpdate> _receiverPayloadUpdates = {};

  Completer<void>? _currentFileCompleter;
  
  int _completedBytes = 0;
  final Map<int, int> _activePayloadBytes = {};

  bool _isPaused = false;
  bool _isCancelled = false;
  final List<String> _skippedFiles = [];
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

  Future<void> startSending(String waBasePath, String receiverEndpointId, {bool dbOnly = false}) async {
    _transferStart = DateTime.now();
    _bytesSent = 0;
    _completedBytes = 0;
    _activePayloadBytes.clear();
    _senderPayloadUpdates.clear();
    _filesSent = 0;
    _totalBytes = 0;
    _totalFiles = 0;
    _isCancelled = false;
    _skippedFiles.clear();
    _isPaused = false;

    try {
      final files = <FileToTransfer>[];
      await for (final file in WhatsAppService.getFilesForTransfer(waBasePath, dbOnly: dbOnly)) {
        files.add(file);
        _totalBytes += await file.sizeBytes;
        _totalFiles++;
      }

      if (files.isEmpty) {
        _state.setError('No se encontraron datos de WhatsApp');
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
      await _nearby.stopDiscovery();
      
      _refreshUIProgress('Iniciando transferencia...');
      await Future.delayed(const Duration(milliseconds: 500));

      for (final fileInfo in files) {
        if (_isCancelled) break;
        await _waitIfPaused();
        
        await _sendFileWithRetry(receiverEndpointId, fileInfo);
      }

      if (!_isCancelled) {
        // Notificar al receptor que el emisor ha terminado (incluyendo archivos saltados)
        final endMsg = jsonEncode({
          'type': 'transfer_end',
          'filesSent': _filesSent,
          'filesSkipped': _skippedFiles.length,
        });
        try {
          await _nearby.sendBytesPayload(
              receiverEndpointId, Uint8List.fromList(utf8.encode(endMsg)));
          debugPrint('transfer_end enviado al receptor');
          // Esperar a que el receptor procese el transfer_end antes de cerrar
          await Future.delayed(const Duration(seconds: 4));
        } catch (_) {}
        
        _state.setStatus(TransferStatus.completed);
        debugPrint('Transferencia completada: $_filesSent archivos enviados, ${_skippedFiles.length} saltados');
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
        debugPrint('Reintento ${attempt + 1} para ${fileInfo.relativePath}');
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
    
    // Adiós al MD5: La transferencia será instantánea.
    final header = jsonEncode({
      'type': 'file_header',
      'path': fileInfo.relativePath,
      'size': fileSize,
    });
    
    _currentFileCompleter = Completer<void>();

    await _nearby.sendBytesPayload(
        endpointId, Uint8List.fromList(utf8.encode(header)));

    final int payloadId = await _nearby.sendFilePayload(endpointId, file.path);
    _senderPayloadSizes[payloadId] = fileSize; 

    // Revisamos si Android se adelantó y ya terminó
    final lastUpdate = _senderPayloadUpdates[payloadId];
    if (lastUpdate != null) {
      if (lastUpdate.status == PayloadStatus.SUCCESS) {
        _finishSenderFile(payloadId);
      } else if (lastUpdate.status == PayloadStatus.FAILURE || lastUpdate.status == PayloadStatus.CANCELED) {
        _failSenderFile(payloadId);
      }
    }

    await _currentFileCompleter!.future;
  }

  void handleSenderPayloadUpdate({
    required int payloadId,
    required PayloadTransferUpdate update,
  }) {
    _senderPayloadUpdates[payloadId] = update;
    
    // Si no es un archivo de WA (es un JSON), lo guardamos en el historial y salimos
    if (!_senderPayloadSizes.containsKey(payloadId)) return; 

    _activePayloadBytes[payloadId] = update.bytesTransferred;

    if (update.status == PayloadStatus.SUCCESS) {
      _finishSenderFile(payloadId);
    } else if (update.status == PayloadStatus.FAILURE || update.status == PayloadStatus.CANCELED) {
      _failSenderFile(payloadId);
    } else {
      final expectedSize = _senderPayloadSizes[payloadId] ?? 0;
      if (expectedSize > 0 && update.bytesTransferred >= expectedSize) {
        debugPrint('Emisor: completado por bytes ($payloadId)');
        _finishSenderFile(payloadId);
      }
    }

    _refreshUIProgress('Enviando datos...');
  }

  void _finishSenderFile(int payloadId) {
    final size = _senderPayloadSizes.remove(payloadId) ?? 0;
    _completedBytes += size;
    _activePayloadBytes.remove(payloadId);
    _filesSent++;
    
    if (_currentFileCompleter != null && !_currentFileCompleter!.isCompleted) {
      _currentFileCompleter!.complete();
    }
  }

  void _failSenderFile(int payloadId) {
    _senderPayloadSizes.remove(payloadId);
    _activePayloadBytes.remove(payloadId);
    
    if (_currentFileCompleter != null && !_currentFileCompleter!.isCompleted) {
      _currentFileCompleter!.completeError(Exception('Fallo de red al enviar'));
    }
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
        case 'transfer_end':
          // El emisor terminó — completar aunque queden archivos pendientes
          final pendingCount = _pendingFiles.values.where((f) => !f.completed).length;
          debugPrint('transfer_end recibido. Pendientes aún: $pendingCount — esperando ${const Duration(seconds: 2).inSeconds}s y completando');
          await Future.delayed(const Duration(seconds: 2));
          if (_state.status != TransferStatus.completed) {
            WakelockPlus.disable();
            _state.setStatus(TransferStatus.completed);
          }
          break;

        case 'transfer_start':
          WakelockPlus.enable();
          
          _totalFiles = (json['totalFiles'] as num).toInt();
          _totalBytes = (json['totalBytes'] as num).toInt();
          
          _transferStart = DateTime.now();
          _bytesSent = 0;
          _completedBytes = 0;
          _activePayloadBytes.clear();
          _receiverPayloadUpdates.clear();
          _filesSent = 0;
          
          _pendingFiles.clear();
          _activePayloads.clear();
          _state.setStatus(TransferStatus.transferring);
          
          await _nearby.stopAdvertising();
          _refreshUIProgress('Preparando espacio...');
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
    );
  }

  Future<void> _handleFilePayload(Payload payload, String destinationBase) async {
    try {
      // ignore: deprecated_member_use
      String? sourcePath = payload.filePath;
      
      if (sourcePath == null || sourcePath.isEmpty) {
        sourcePath = payload.uri;
        if (sourcePath == null || sourcePath.isEmpty) return;
      }

      final matching = _pendingFiles.entries.where(
        (e) => !e.value.completed && e.value.pendingPath == null
      );
      
      if (matching.isEmpty) return;

      final pendingEntry = matching.first;
      final pending = pendingEntry.value;
      pending.pendingPath = sourcePath;
      
      final int payloadId = payload.id;
      _activePayloads[payloadId] = pending.relativePath;

      // Antídoto de sincronización en el receptor
      final lastUpdate = _receiverPayloadUpdates[payloadId];
      if (lastUpdate != null) {
        if (lastUpdate.status == PayloadStatus.SUCCESS) {
          await _finishReceiverFile(payloadId, destinationBase);
        } else if (lastUpdate.status == PayloadStatus.FAILURE || lastUpdate.status == PayloadStatus.CANCELED) {
          _failReceiverFile(payloadId);
        }
      }
    } catch (e) {
      debugPrint('Error en _handleFilePayload: $e');
    }
  }

  Future<void> handlePayloadUpdate({
    required int payloadId,
    required PayloadTransferUpdate update,
    required String destinationBase,
  }) async {
    
    _receiverPayloadUpdates[payloadId] = update;
    if (!_activePayloads.containsKey(payloadId)) return;

    _activePayloadBytes[payloadId] = update.bytesTransferred;
    _refreshUIProgress('Recibiendo datos...');

    if (update.status == PayloadStatus.SUCCESS) {
      await _finishReceiverFile(payloadId, destinationBase);
    } else if (update.status == PayloadStatus.FAILURE || update.status == PayloadStatus.CANCELED) {
      _failReceiverFile(payloadId);
    }
  }

  Future<void> _finishReceiverFile(int payloadId, String destinationBase) async {
    try {
      final relativePath = _activePayloads.remove(payloadId);
      if (relativePath == null) return;
      
      final pending = _pendingFiles[relativePath]!;
      if (pending.completed) return;

      _completedBytes += pending.expectedSize;
      _activePayloadBytes.remove(payloadId);
      
      _refreshUIProgress('Guardando archivo...');

      // Respiro para que Android suelte el archivo de caché
      await Future.delayed(const Duration(milliseconds: 150));

      final sourcePath = pending.pendingPath!;
      final destPath = p.join(destinationBase, pending.relativePath);
      await Directory(p.dirname(destPath)).create(recursive: true);

      if (sourcePath.startsWith('content://')) {
        await Nearby().copyFileAndDeleteOriginal(sourcePath, destPath);
      } else {
        final tempFile = File(sourcePath);
        if (await tempFile.exists()) {
          await tempFile.copy(destPath);
          await tempFile.delete();
        }
      }

      pending.completed = true;
      _filesSent++;
      _refreshUIProgress(pending.relativePath);

      if (_filesSent >= _totalFiles) {
        debugPrint('¡Transferencia completada en el receptor!');
        WakelockPlus.disable();
        _state.setStatus(TransferStatus.completed);
      }
    } catch (e) {
      debugPrint('Error al guardar archivo en receptor: $e');
      _failReceiverFile(payloadId);
    }
  }

  void _failReceiverFile(int payloadId) {
    _activePayloadBytes.remove(payloadId);
    _activePayloads.remove(payloadId);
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

  void _refreshUIProgress(String currentFile) {
    if (_transferStart == null || _totalBytes == 0) return;
    
    int currentActive = _activePayloadBytes.values.fold(0, (sum, val) => sum + val);
    _bytesSent = _completedBytes + currentActive;
    if (_bytesSent > _totalBytes) _bytesSent = _totalBytes;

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
      currentCategory: FileTransferCategory.unknown,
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
  bool completed = false;
  String? pendingPath;

  _PendingFile({
    required this.relativePath,
    required this.expectedSize,
  });
}