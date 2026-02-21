import 'dart:async';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:flutter/foundation.dart';
import '../models/transfer_state.dart';
import 'transfer_service.dart';

class DiscoveryService {
  static const String _serviceId  = 'com.watransfer.app';
  static const Strategy _strategy = Strategy.P2P_STAR;

  final TransferState _state;
  final Nearby _nearby = Nearby();

  bool _isDiscovering = false;
  bool _isAdvertising = false;

  // Nombre estable para toda la sesión
  final String _deviceName =
      'WA-Transfer-${DateTime.now().millisecondsSinceEpoch % 10000}';

  // TransferService para procesar payloads recibidos
  TransferService? transferService;
  String? destinationBase;

  VoidCallback? onConnectionAccepted;
  Function(String deviceId)? onConnectionRejected;
  Function(String deviceId, String deviceName)? onConnectionRequest;

  DiscoveryService(this._state);

  // ─────────────────────────────────────────────
  //  MODO ENVÍO
  // ─────────────────────────────────────────────

  Future<void> startDiscovering() async {
    await _safeStop();

    try {
      _state.setStatus(TransferStatus.discovering);

      await _nearby.startDiscovery(
        _deviceName,
        _strategy,
        onEndpointFound: (id, name, serviceId) {
          debugPrint('Dispositivo encontrado: $name ($id)');
          _state.addDevice(DiscoveredDevice(
            id: id,
            name: name,
            signalStrength: 85,
            connectionType: ConnectionType.wifiDirect,
          ));
        },
        onEndpointLost: (id) {
          if (id != null) {
            debugPrint('Dispositivo perdido: $id');
            _state.removeDevice(id);
          }
        },
        serviceId: _serviceId,
      );
      _isDiscovering = true;
    } catch (e) {
      if (_isAlreadyActiveError(e)) {
        debugPrint('ALREADY_DISCOVERING — reintentando...');
        await Future.delayed(const Duration(seconds: 1));
        try { await _nearby.stopDiscovery(); } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 600));
        try {
          await _nearby.startDiscovery(
            _deviceName, _strategy,
            onEndpointFound: (id, name, serviceId) {
              _state.addDevice(DiscoveredDevice(
                id: id, name: name,
                signalStrength: 85,
                connectionType: ConnectionType.wifiDirect,
              ));
            },
            onEndpointLost: (id) {
              if (id != null) _state.removeDevice(id);
            },
            serviceId: _serviceId,
          );
          _isDiscovering = true;
        } catch (e2) {
          _state.setError('Error al iniciar búsqueda: $e2');
        }
      } else {
        _state.setError('Error al iniciar búsqueda: $e');
      }
    }
  }

  Future<void> stopDiscovering() async {
    try { await _nearby.stopDiscovery(); } catch (_) {}
    _isDiscovering = false;
  }

  // ─────────────────────────────────────────────
  //  MODO RECEPCIÓN
  // ─────────────────────────────────────────────

  Future<void> startAdvertising() async {
    await _safeStop();

    try {
      _state.setStatus(TransferStatus.discovering);

      await _nearby.startAdvertising(
        _deviceName,
        _strategy,
        onConnectionInitiated: (id, info) {
          debugPrint('Solicitud de conexión de: ${info.endpointName}');
          _state.requestApproval(id, info.endpointName);
          onConnectionRequest?.call(id, info.endpointName);
        },
        onConnectionResult: (id, status) {
          if (status == Status.CONNECTED) {
            debugPrint('Conexión establecida con: $id');
            _state.setStatus(TransferStatus.connecting);
            onConnectionAccepted?.call();
          } else {
            onConnectionRejected?.call(id);
          }
        },
        onDisconnected: (id) {
          debugPrint('Desconectado de: $id');
          _state.setError('Conexión perdida con el dispositivo emisor');
        },
        serviceId: _serviceId,
      );
      _isAdvertising = true;
    } catch (e) {
      if (_isAlreadyActiveError(e)) {
        debugPrint('ALREADY_ADVERTISING — reintentando...');
        await Future.delayed(const Duration(seconds: 1));
        try { await _nearby.stopAdvertising(); } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 600));
        try {
          await _nearby.startAdvertising(
            _deviceName, _strategy,
            onConnectionInitiated: (id, info) {
              _state.requestApproval(id, info.endpointName);
              onConnectionRequest?.call(id, info.endpointName);
            },
            onConnectionResult: (id, status) {
              if (status == Status.CONNECTED) {
                _state.setStatus(TransferStatus.connecting);
                onConnectionAccepted?.call();
              } else {
                onConnectionRejected?.call(id);
              }
            },
            onDisconnected: (id) {
              _state.setError('Conexión perdida con el dispositivo emisor');
            },
            serviceId: _serviceId,
          );
          _isAdvertising = true;
        } catch (e2) {
          _state.setError('Error al iniciar recepción: $e2');
        }
      } else {
        _state.setError('Error al iniciar recepción: $e');
      }
    }
  }

  Future<void> stopAdvertising() async {
    try { await _nearby.stopAdvertising(); } catch (_) {}
    _isAdvertising = false;
  }

  // ─────────────────────────────────────────────
  //  CONEXIÓN (desde el emisor)
  // ─────────────────────────────────────────────

  bool _isConnecting = false;

  Future<void> connectToDevice(DiscoveredDevice device) async {
    // Evitar múltiples llamadas simultáneas (triple requestConnection bug)
    if (_isConnecting) {
      debugPrint('connectToDevice: ya conectando, ignorado');
      return;
    }
    _isConnecting = true;
    try {
      await _nearby.requestConnection(
        _deviceName,
        device.id,
        onConnectionInitiated: (id, info) {
          _state.setStatus(TransferStatus.connecting);
          _nearby.acceptConnection(
            id,
            onPayLoadRecieved: (endpointId, payload) {
              // Conectamos el payload entrante (por si el receptor nos manda algo)
              final ts = transferService;
              final dest = destinationBase;
              if (ts != null && dest != null) {
                ts.handleIncomingPayload(
                  endpointId: endpointId,
                  payload: payload,
                  destinationBase: dest,
                );
              }
            },
            onPayloadTransferUpdate: (endpointId, update) {
              // ¡CLAVE!: Pasamos la actualización de SUBIDA al TransferService
              transferService?.handleSenderPayloadUpdate(
                payloadId: update.id,
                update: update,
              );
            },
          );
        },
        onConnectionResult: (id, status) {
          _isConnecting = false;
          if (status == Status.CONNECTED) {
            _state.setConnectedDevice(device);
            _state.setStatus(TransferStatus.connecting);
            onConnectionAccepted?.call();
          } else {
            _state.setError('Conexión rechazada por el dispositivo receptor');
          }
        },
        onDisconnected: (id) {
          _isConnecting = false;
          _state.setError('La conexión fue interrumpida');
        },
      );
    } catch (e) {
      _isConnecting = false;
      _state.setError('No se pudo conectar: $e');
    }
  }

  // ─────────────────────────────────────────────
  //  ACEPTAR / RECHAZAR (en el receptor)
  // ─────────────────────────────────────────────

  Future<void> acceptConnection(String deviceId) async {
    await _nearby.acceptConnection(
      deviceId,
      onPayLoadRecieved: (endpointId, payload) {
        // ¡CLAVE!: Pasamos el archivo que acaba de llegar a la lógica de guardado
        final ts = transferService;
        final dest = destinationBase;
        if (ts != null && dest != null) {
          ts.handleIncomingPayload(
            endpointId: endpointId,
            payload: payload,
            destinationBase: dest,
          );
        }
      },
      onPayloadTransferUpdate: (endpointId, update) {
        // ¡CLAVE!: Pasamos el progreso de descarga a la barra del receptor
        final ts = transferService;
        final dest = destinationBase;
        if (ts != null && dest != null) {
          ts.handlePayloadUpdate(
            payloadId: update.id, 
            update: update, 
            destinationBase: dest
          );
        }
      },
    );
    _state.resolveApproval();
    _state.setStatus(TransferStatus.transferring);
  }

  Future<void> rejectConnection(String deviceId) async {
    await _nearby.rejectConnection(deviceId);
    _state.resolveApproval();
  }

  // ─────────────────────────────────────────────
  //  STOP
  // ─────────────────────────────────────────────

  Future<void> stopAll() async {
    await _safeStop();
    try { await _nearby.stopAllEndpoints(); } catch (_) {}
  }

  Future<void> _safeStop() async {
    if (_isDiscovering) {
      try { await _nearby.stopDiscovery(); } catch (_) {}
      _isDiscovering = false;
    }
    if (_isAdvertising) {
      try { await _nearby.stopAdvertising(); } catch (_) {}
      _isAdvertising = false;
    }
    await Future.delayed(const Duration(milliseconds: 400));
  }

  bool _isAlreadyActiveError(dynamic e) {
    final s = e.toString();
    return s.contains('8001') || s.contains('8002') ||
           s.contains('ALREADY_ADVERTISING') ||
           s.contains('ALREADY_DISCOVERING');
  }
}