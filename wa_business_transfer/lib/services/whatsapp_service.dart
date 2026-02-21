import 'dart:io';
import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/services.dart';
import '../models/transfer_state.dart';

class WhatsAppService {

  static const List<String> _waPossibleBasePaths = [
    '/sdcard/Android/media/com.whatsapp.w4b/WhatsApp Business',
    '/storage/emulated/0/Android/media/com.whatsapp.w4b/WhatsApp Business',
    '/sdcard/WhatsApp Business',
    '/storage/emulated/0/WhatsApp Business',
  ];

  static const String _databasesSubfolder = 'Databases';
  static const String _backupsSubfolder   = 'Backups';

  // WA Business puede usar crypt14 o crypt15 según la versión instalada
  static const List<String> _mainDbCandidates = [
    'msgstore.db.crypt15',
    'msgstore.db.crypt14',
  ];
  static const List<String> _contactsDbCandidates = [
    'wa.db.crypt15',
    'wa.db.crypt14',
  ];

  static const Duration _backupTimeout = Duration(minutes: 5);

  // ─────────────────────────────────────────────────────────
  //  DETECCIÓN
  // ─────────────────────────────────────────────────────────

  static Future<String?> detectWhatsAppBasePath() async {
    for (final path in _waPossibleBasePaths) {
      if (await Directory(path).exists()) return path;
    }
    return null;
  }

  /// Busca el archivo de backup principal (crypt14 o crypt15)
  static Future<File?> _findMainDbFile(String basePath) async {
    for (final name in _mainDbCandidates) {
      final f = File(p.join(basePath, _databasesSubfolder, name));
      if (await f.exists()) return f;
    }
    return null;
  }

  static Future<BackupInfo?> findExistingBackup() async {
    final basePath = await detectWhatsAppBasePath();
    if (basePath == null) return null;

    final mainDb = await _findMainDbFile(basePath);
    if (mainDb == null) return null;

    final stat = await mainDb.stat();
    final mediaDir = Directory(p.join(basePath, 'Media'));
    int mediaBytes = 0;

    if (await mediaDir.exists()) {
      await for (final entity in mediaDir.list(recursive: true)) {
        if (entity is File) mediaBytes += await entity.length();
      }
    }

    return BackupInfo(
      basePath: basePath,
      mainDbPath: mainDb.path,
      lastModified: stat.modified,
      totalMediaBytes: mediaBytes,
      totalDbBytes: await mainDb.length(),
    );
  }

  // ─────────────────────────────────────────────────────────
  //  TRIGGER DE BACKUP
  // ─────────────────────────────────────────────────────────

  static Future<BackupTriggerResult> triggerAndWaitForBackup({
    void Function(BackupTriggerPhase phase)? onPhaseChange,
  }) async {
    onPhaseChange?.call(BackupTriggerPhase.checkingExistingBackup);

    final basePath = await detectWhatsAppBasePath();
    if (basePath == null) {
      return BackupTriggerResult.failure(
        'WhatsApp Business no encontrado. Asegúrate de que está instalado.',
      );
    }

    final existingDb = await _findMainDbFile(basePath);
    DateTime? previousModified;
    if (existingDb != null) {
      previousModified = (await existingDb.stat()).modified;
    }

    onPhaseChange?.call(BackupTriggerPhase.openingWhatsApp);
    await _launchWhatsAppBusiness();

    onPhaseChange?.call(BackupTriggerPhase.waitingForBackup);

    final deadline = DateTime.now().add(_backupTimeout);

    while (DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(seconds: 3));

      final currentDb = await _findMainDbFile(basePath);
      if (currentDb != null) {
        final modified = (await currentDb.stat()).modified;
        final isNew = previousModified == null ||
            modified.isAfter(previousModified!.add(const Duration(seconds: 10)));

        if (isNew) {
          onPhaseChange?.call(BackupTriggerPhase.backupReady);
          final info = await findExistingBackup();
          return BackupTriggerResult.success(info!);
        }
      }
    }

    return BackupTriggerResult.failure(
      'No se detectó backup en ${_backupTimeout.inMinutes} minutos.\n'
      'Ve a WA Business → Ajustes → Chats → Copia de seguridad → Hacer copia.',
    );
  }

  static Future<void> _launchWhatsAppBusiness() async {
    const platform = MethodChannel('com.watransfer.app/system');
    try {
      await platform.invokeMethod('launchApp', {'packageName': 'com.whatsapp.w4b'});
    } catch (_) {}
  }

  // ─────────────────────────────────────────────────────────
  //  ARCHIVOS A TRANSFERIR
  // ─────────────────────────────────────────────────────────

  static Stream<FileToTransfer> getFilesForTransfer(String basePath, {bool dbOnly = false}) async* {
    // 1. Bases de datos (Databases/)
    final dbDir = Directory(p.join(basePath, _databasesSubfolder));
    if (await dbDir.exists()) {
      await for (final entity in dbDir.list()) {
        if (entity is File) {
          yield FileToTransfer(
            file: entity,
            relativePath: _relPath(entity.path, basePath),
            priority: TransferPriority.critical,
            category: FileCategory.database,
          );
        }
      }
    }

    // 2. Backups adicionales (Backups/)
    final backupsDir = Directory(p.join(basePath, _backupsSubfolder));
    if (await backupsDir.exists()) {
      await for (final entity in backupsDir.list()) {
        if (entity is File) {
          yield FileToTransfer(
            file: entity,
            relativePath: _relPath(entity.path, basePath),
            priority: TransferPriority.critical,
            category: FileCategory.database,
          );
        }
      }
    }

    // 3. Claves
    for (final name in ['key', 'account.info']) {
      final f = File(p.join(basePath, name));
      if (await f.exists()) {
        yield FileToTransfer(
          file: f,
          relativePath: _relPath(f.path, basePath),
          priority: TransferPriority.critical,
          category: FileCategory.key,
        );
      }
    }

    // 4. Media (omitida si dbOnly=true)
    if (!dbOnly) {
      final mediaDir = Directory(p.join(basePath, 'Media'));
      if (await mediaDir.exists()) {
        await for (final entity in mediaDir.list(recursive: true)) {
          if (entity is File) {
            yield FileToTransfer(
              file: entity,
              relativePath: _relPath(entity.path, basePath),
              priority: TransferPriority.normal,
              category: FileCategory.media,
            );
          }
        }
      }
    }
  }

  static String _relPath(String filePath, String basePath) =>
      p.relative(filePath, from: basePath);

  static Future<({int totalBytes, int totalFiles})> calculateTransferSize(
      String basePath) async {
    int bytes = 0, files = 0;
    await for (final f in getFilesForTransfer(basePath)) {
      bytes += await f.sizeBytes;
      files++;
    }
    return (totalBytes: bytes, totalFiles: files);
  }

  // ─────────────────────────────────────────────────────────
  //  RECEPCIÓN
  // ─────────────────────────────────────────────────────────

  static Future<String> prepareDestinationBasePath() async {
    for (final basePath in _waPossibleBasePaths) {
      final parent = Directory(p.dirname(basePath));
      if (await parent.exists()) {
        await _createWADirectoryStructure(basePath);
        return basePath;
      }
    }
    final ext = await getExternalStorageDirectory();
    if (ext != null) {
      final basePath = p.normalize(p.join(ext.path,
          '..', '..', '..', '..', 'Android', 'media',
          'com.whatsapp.w4b', 'WhatsApp Business'));
      await _createWADirectoryStructure(basePath);
      return basePath;
    }
    throw Exception('No se puede preparar la ruta de destino');
  }

  static Future<void> _createWADirectoryStructure(String basePath) async {
    final dirs = [
      p.join(basePath, 'Databases'),
      p.join(basePath, 'Backups'),
      p.join(basePath, 'Media', 'WhatsApp Business Images'),
      p.join(basePath, 'Media', 'WhatsApp Business Images', 'Sent'),
      p.join(basePath, 'Media', 'WhatsApp Business Video'),
      p.join(basePath, 'Media', 'WhatsApp Business Video', 'Sent'),
      p.join(basePath, 'Media', 'WhatsApp Business Audio'),
      p.join(basePath, 'Media', 'WhatsApp Business Documents'),
      p.join(basePath, 'Media', 'WhatsApp Business Voice Notes'),
      p.join(basePath, 'Media', 'WhatsApp Business Stickers'),
    ];
    for (final dir in dirs) {
      await Directory(dir).create(recursive: true);
    }
  }

  static Future<void> writeReceivedFile({
    required String relativePath,
    required List<int> data,
    required String destinationBasePath,
  }) async {
    final waFolderName = p.basename(destinationBasePath);
    String cleanRelative = relativePath;
    final prefix = waFolderName + p.separator;
    if (cleanRelative.startsWith(prefix)) {
      cleanRelative = cleanRelative.substring(prefix.length);
    }

    final fullPath = p.join(destinationBasePath, cleanRelative);
    final file = File(fullPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data, flush: true);
  }

  // ─────────────────────────────────────────────────────────
  //  VALIDACIÓN
  // ─────────────────────────────────────────────────────────

  static Future<ValidationResult> validateReceivedBackup(
      String destinationBasePath) async {
    final missing = <String>[];
    final present = <String>[];

    // Buscar cualquier variante crypt14/crypt15
    File? found;
    String? foundName;
    for (final name in _mainDbCandidates) {
      final f = File(p.join(destinationBasePath, _databasesSubfolder, name));
      if (await f.exists()) {
        found = f;
        foundName = name;
        break;
      }
    }

    if (found == null) {
      missing.add('msgstore.db.crypt14/15');
      return ValidationResult(
          isValid: false, presentFiles: present, missingFiles: missing);
    }

    final size = await found.length();
    if (size < 1024) {
      return ValidationResult(
        isValid: false,
        presentFiles: present,
        missingFiles: missing,
        errorMessage: 'El archivo $foundName parece corrupto ($size bytes)',
      );
    }

    present.add(foundName!);
    return ValidationResult(
        isValid: true, presentFiles: present, missingFiles: missing);
  }
}

// ─────────────────────────────────────────────────────────
//  MODELOS
// ─────────────────────────────────────────────────────────

enum TransferPriority { critical, high, normal }
enum FileCategory { database, key, media }

enum BackupTriggerPhase {
  checkingExistingBackup,
  openingWhatsApp,
  waitingForBackup,
  backupReady,
}

class FileToTransfer {
  final File file;
  final String relativePath;
  final TransferPriority priority;
  final FileCategory category;

  const FileToTransfer({
    required this.file,
    required this.relativePath,
    required this.priority,
    required this.category,
  });

  Future<int> get sizeBytes => file.length();
}

class BackupInfo {
  final String basePath;
  final String mainDbPath;
  final DateTime lastModified;
  final int totalMediaBytes;
  final int totalDbBytes;

  const BackupInfo({
    required this.basePath,
    required this.mainDbPath,
    required this.lastModified,
    required this.totalMediaBytes,
    required this.totalDbBytes,
  });

  int get totalBytes => totalDbBytes + totalMediaBytes;
  bool get isRecent => DateTime.now().difference(lastModified).inDays < 7;

  String get ageLabelShort {
    final diff = DateTime.now().difference(lastModified);
    if (diff.inMinutes < 2)  return 'Recién generado';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours   < 24) return 'Hace ${diff.inHours} h';
    return 'Hace ${diff.inDays} día${diff.inDays == 1 ? '' : 's'}';
  }

  String get sizeLabel {
    final mb = totalBytes / (1024 * 1024);
    return mb > 1024
        ? '${(mb / 1024).toStringAsFixed(2)} GB'
        : '${mb.toStringAsFixed(1)} MB';
  }
}

class BackupTriggerResult {
  final bool succeeded;
  final BackupInfo? backupInfo;
  final String? errorMessage;

  const BackupTriggerResult._({
    required this.succeeded,
    this.backupInfo,
    this.errorMessage,
  });

  factory BackupTriggerResult.success(BackupInfo info) =>
      BackupTriggerResult._(succeeded: true, backupInfo: info);

  factory BackupTriggerResult.failure(String message) =>
      BackupTriggerResult._(succeeded: false, errorMessage: message);
}

class ValidationResult {
  final bool isValid;
  final List<String> presentFiles;
  final List<String> missingFiles;
  final String? errorMessage;

  const ValidationResult({
    required this.isValid,
    required this.presentFiles,
    required this.missingFiles,
    this.errorMessage,
  });
}