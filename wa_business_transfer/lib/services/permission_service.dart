import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';

class PermissionService {

  /// Solicita los permisos correctos según la versión de Android.
  static Future<PermissionResult> requestAllPermissions() async {
    final sdkInt = await _getAndroidSDKVersion();
    debugPrint('Android SDK detectado: $sdkInt');

    final permissions = <Permission>[];

    // Localización: necesaria en TODAS las versiones para WiFi Direct
    permissions.add(Permission.location);

    // Almacenamiento según versión
    if (sdkInt >= 33) {
      permissions.add(Permission.photos);
      permissions.add(Permission.videos);
      permissions.add(Permission.audio);
    } else {
      permissions.add(Permission.storage);
    }

    // MANAGE_EXTERNAL_STORAGE (API 30+)
    if (sdkInt >= 30) {
      permissions.add(Permission.manageExternalStorage);
    }

    // Bluetooth según versión
    if (sdkInt >= 31) {
      // Android 12+
      permissions.add(Permission.bluetoothScan);
      permissions.add(Permission.bluetoothAdvertise);
      permissions.add(Permission.bluetoothConnect);
    } else {
      // Android 11 y anteriores
      permissions.add(Permission.bluetooth);
    }

    // NEARBY_WIFI_DEVICES solo en Android 13+
    if (sdkInt >= 33) {
      permissions.add(Permission.nearbyWifiDevices);
    }

    final statuses = await permissions.request();

    final denied = <String>[];
    final permanentlyDenied = <String>[];

    for (final entry in statuses.entries) {
      if (entry.value.isPermanentlyDenied) {
        permanentlyDenied.add(_name(entry.key));
      } else if (entry.value.isDenied) {
        denied.add(_name(entry.key));
      }
    }

    return PermissionResult(
      allGranted: denied.isEmpty && permanentlyDenied.isEmpty,
      deniedPermissions: denied,
      permanentlyDeniedPermissions: permanentlyDenied,
    );
  }

  static Future<bool> arePermissionsGranted() async {
    final locationOk = await Permission.location.isGranted;
    final storageOk  = await Permission.manageExternalStorage.isGranted ||
                       await Permission.storage.isGranted;
    return locationOk && storageOk;
  }

  static Future<void> openSettings() => openAppSettings();

  // ── Detección real de versión Android ────────────────────
  // Para que sea 100% preciso añade device_info_plus al pubspec:
  //   device_info_plus: ^10.1.0
  // Y reemplaza este método por:
  //   final info = await DeviceInfoPlugin().androidInfo;
  //   return info.version.sdkInt;
  static Future<int> _getAndroidSDKVersion() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return info.version.sdkInt;
    } catch (_) {
      return 30;
      }
    }

  static String _name(Permission p) => p.toString().split('.').last;
}

class PermissionResult {
  final bool allGranted;
  final List<String> deniedPermissions;
  final List<String> permanentlyDeniedPermissions;

  const PermissionResult({
    required this.allGranted,
    required this.deniedPermissions,
    required this.permanentlyDeniedPermissions,
  });
}