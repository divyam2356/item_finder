import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:item_tracker/data/database_helper.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thrown when an imported CSV is missing required headers or cannot be parsed.
class CsvFormatException implements Exception {
  CsvFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Result of attempting to read a pre-existing backup from public storage.
class BackupLookupResult {
  const BackupLookupResult({
    required this.found,
    required this.rows,
    required this.path,
    this.requiresPermission = false,
  });

  final bool found;
  final List<CsvImportRow> rows;
  final String path;
  final bool requiresPermission;
}

/// Result of a backup write operation.
class BackupWriteResult {
  const BackupWriteResult({
    required this.success,
    required this.path,
    this.errorMessage,
    this.requiresPermission = false,
  });

  final bool success;
  final String path;
  final String? errorMessage;
  final bool requiresPermission;
}

/// Metadata surfaced in the "Backup Info" dialog.
class BackupInfo {
  const BackupInfo({
    required this.displayPath,
    required this.lastBackupAt,
    required this.lastError,
  });

  final String displayPath;
  final DateTime? lastBackupAt;
  final String? lastError;
}

/// RFC 4180 CSV serialization, two-pass import, share export, and
/// Android Scoped Storage auto-backup engine (`Documents/ItemTracker/items_backup.csv`).
class CsvService {
  CsvService({
    DatabaseHelper? databaseHelper,
    MethodChannel? storageChannel,
  })  : _dbHelper = databaseHelper ?? DatabaseHelper.instance,
        _channel = storageChannel ?? const MethodChannel(_channelName);

  static const String _channelName = 'com.itemtracker/storage';
  static const String publicBackupDisplayPath =
      'Documents/ItemTracker/items_backup.csv';
  static const String _prefLastBackupAt = 'last_backup_at';
  static const String _prefLastBackupError = 'last_backup_error';

  static const List<String> csvHeaders = [
    'id',
    'name',
    'parent_id',
    'parent_name',
    'created_at',
    'updated_at',
  ];

  final DatabaseHelper _dbHelper;
  final MethodChannel _channel;

  bool _isBackingUp = false;
  bool _backupQueued = false;
  VoidCallback? onBackupStatusChanged;

  /// Generates RFC 4180 compliant CSV text for all items in the database.
  Future<String> generateCsvString() async {
    final rows = await _dbHelper.exportAllRowsForCsv();
    final table = <List<dynamic>>[
      csvHeaders,
      ...rows.map((row) {
        return [
          row['id'] ?? '',
          row['name'] ?? '',
          row['parent_id'] ?? '',
          row['parent_name'] ?? '',
          row['created_at'] ?? '',
          row['updated_at'] ?? '',
        ];
      }),
    ];
    return const ListToCsvConverter().convert(table);
  }

  /// Parses an RFC 4180 CSV string into [CsvImportRow] objects.
  ///
  /// Throws [CsvFormatException] if the file is empty or missing the `name`
  /// header column.
  List<CsvImportRow> parseCsvToRows(String rawContent) {
    var normalized = rawContent;
    if (normalized.startsWith('\uFEFF')) {
      normalized = normalized.substring(1);
    }
    normalized = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    if (normalized.trim().isEmpty) {
      throw CsvFormatException('The selected CSV file is empty.');
    }

    final parsed = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(normalized);

    if (parsed.isEmpty) {
      throw CsvFormatException('No rows found in the CSV file.');
    }

    final headerRow = parsed.first
        .map((cell) => cell.toString().trim().toLowerCase())
        .toList(growable: false);

    final nameIndex = headerRow.indexOf('name');
    if (nameIndex == -1) {
      throw CsvFormatException(
        'Invalid CSV format: missing required "name" header column.',
      );
    }

    final idIndex = headerRow.indexOf('id');
    final parentIdIndex = headerRow.indexOf('parent_id');
    final parentNameIndex = headerRow.indexOf('parent_name');
    final createdAtIndex = headerRow.indexOf('created_at');
    final updatedAtIndex = headerRow.indexOf('updated_at');

    String? cellAt(List<dynamic> row, int index) {
      if (index < 0 || index >= row.length) return null;
      final value = row[index]?.toString().trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final result = <CsvImportRow>[];
    for (var i = 1; i < parsed.length; i++) {
      final row = parsed[i];
      if (row.isEmpty ||
          row.every((c) => c == null || c.toString().trim().isEmpty)) {
        continue;
      }
      final name = cellAt(row, nameIndex);
      if (name == null || name.isEmpty) continue;

      result.add(
        CsvImportRow(
          id: cellAt(row, idIndex),
          name: name,
          parentId: cellAt(row, parentIdIndex),
          parentName: cellAt(row, parentNameIndex),
          createdAt: cellAt(row, createdAtIndex),
          updatedAt: cellAt(row, updatedAtIndex),
        ),
      );
    }

    return result;
  }

  /// Imports CSV text into SQLite via a two-pass atomic transaction.
  Future<int> importFromCsvString(String csvContent) async {
    final rows = parseCsvToRows(csvContent);
    if (rows.isEmpty) {
      throw CsvFormatException('No valid items were found in the CSV file.');
    }
    return _dbHelper.importCsvRows(rows);
  }

  /// Triggers an asynchronous, serialized auto-backup to
  /// `Documents/ItemTracker/items_backup.csv` so UI operations never stutter.
  void triggerAutoBackup() {
    if (_isBackingUp) {
      _backupQueued = true;
      return;
    }
    unawaited(_runBackupLoop());
  }

  Future<void> _runBackupLoop() async {
    _isBackingUp = true;
    try {
      do {
        _backupQueued = false;
        await writeAutoBackupNow();
      } while (_backupQueued);
    } finally {
      _isBackingUp = false;
    }
  }

  /// Synchronizes the current database state to `Documents/ItemTracker/items_backup.csv`.
  Future<BackupWriteResult> writeAutoBackupNow({
    bool allowPermissionPrompt = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final csvContent = await generateCsvString();

      if (!Platform.isAndroid) {
        final fallbackDir = await getApplicationDocumentsDirectory();
        final dir = Directory(p.join(fallbackDir.path, 'ItemTracker'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final file = File(p.join(dir.path, 'items_backup.csv'));
        await file.writeAsString(csvContent, encoding: utf8, flush: true);
        await _recordBackupSuccess(prefs);
        return BackupWriteResult(success: true, path: file.path);
      }

      final sdkInt = await _getAndroidSdkInt();
      if (sdkInt > 0 && sdkInt <= 28) {
        var status = await Permission.storage.status;
        if (!status.isGranted && allowPermissionPrompt) {
          status = await Permission.storage.request();
        }
        if (!status.isGranted) {
          const msg =
              'Storage permission needed for public Documents/ItemTracker auto-backup.';
          await _recordBackupError(prefs, msg);
          return const BackupWriteResult(
            success: false,
            path: publicBackupDisplayPath,
            errorMessage: msg,
            requiresPermission: true,
          );
        }
      }

      final response = await _channel.invokeMapMethod<String, dynamic>(
        'writeBackupCsv',
        {'content': csvContent},
      );

      final success = response?['success'] == true;
      final path =
          (response?['path'] as String?) ?? publicBackupDisplayPath;
      final error = response?['error'] as String?;

      if (success) {
        await _recordBackupSuccess(prefs);
        return BackupWriteResult(success: true, path: path);
      } else {
        final message = error ?? 'Auto-backup failed.';
        await _recordBackupError(prefs, message);
        return BackupWriteResult(
          success: false,
          path: path,
          errorMessage: message,
          requiresPermission: response?['requiresPermission'] == true,
        );
      }
    } catch (e) {
      final msg = e.toString();
      await _recordBackupError(prefs, msg);
      return BackupWriteResult(
        success: false,
        path: publicBackupDisplayPath,
        errorMessage: msg,
      );
    }
  }

  /// Checks whether an existing `Documents/ItemTracker/items_backup.csv` is
  /// accessible on startup when the database is empty.
  Future<BackupLookupResult> checkForExistingBackup() async {
    try {
      if (!Platform.isAndroid) {
        final fallbackDir = await getApplicationDocumentsDirectory();
        final file = File(
          p.join(fallbackDir.path, 'ItemTracker', 'items_backup.csv'),
        );
        if (!await file.exists()) {
          return BackupLookupResult(
            found: false,
            rows: const [],
            path: file.path,
          );
        }
        final content = await file.readAsString();
        final rows = parseCsvToRows(content);
        return BackupLookupResult(
          found: rows.isNotEmpty,
          rows: rows,
          path: file.path,
        );
      }

      final sdkInt = await _getAndroidSdkInt();
      if (sdkInt > 0 && sdkInt <= 28) {
        final status = await Permission.storage.status;
        if (!status.isGranted) {
          return const BackupLookupResult(
            found: false,
            rows: [],
            path: publicBackupDisplayPath,
            requiresPermission: true,
          );
        }
      }

      final response = await _channel.invokeMapMethod<String, dynamic>(
        'readBackupCsv',
      );
      final found = response?['found'] == true;
      final content = response?['content'] as String?;
      final path =
          (response?['path'] as String?) ?? publicBackupDisplayPath;

      if (!found || content == null || content.trim().isEmpty) {
        return BackupLookupResult(found: false, rows: const [], path: path);
      }

      final rows = parseCsvToRows(content);
      return BackupLookupResult(
        found: rows.isNotEmpty,
        rows: rows,
        path: path,
      );
    } catch (_) {
      return const BackupLookupResult(
        found: false,
        rows: [],
        path: publicBackupDisplayPath,
      );
    }
  }

  /// Exports a timestamped CSV (`item_tracker_YYYYMMDD_HHMM.csv`) via Android's
  /// share sheet while also ensuring the public auto-backup is refreshed.
  Future<void> exportAndShareCsv() async {
    final csvContent = await generateCsvString();
    triggerAutoBackup();

    final tempDir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp = '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}';

    final fileName = 'item_tracker_$stamp.csv';
    final file = File(p.join(tempDir.path, fileName));
    await file.writeAsString(csvContent, encoding: utf8, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv', name: fileName)],
      subject: 'ItemTracker Inventory Export ($stamp)',
    );
  }

  /// Opens the system file picker for a `.csv` file and imports it in an atomic
  /// two-pass SQLite transaction. Returns the imported item count, or `null` if
  /// the user canceled selection.
  Future<int?> pickAndImportCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: true,
    );

    if (result == null || result.files.isEmpty) return null;

    final picked = result.files.first;
    String content;
    if (picked.bytes != null) {
      content = utf8.decode(picked.bytes!, allowMalformed: true);
    } else if (picked.path != null) {
      content = await File(picked.path!).readAsString();
    } else {
      throw CsvFormatException('Unable to read the selected CSV file.');
    }

    final count = await importFromCsvString(content);
    await writeAutoBackupNow(allowPermissionPrompt: true);
    return count;
  }

  /// Reads stored backup status metadata for the Backup Info dialog.
  Future<BackupInfo> getBackupInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_prefLastBackupAt);
    final error = prefs.getString(_prefLastBackupError);
    DateTime? parsedDate;
    if (iso != null) {
      parsedDate = DateTime.tryParse(iso)?.toLocal();
    }

    String displayPath = publicBackupDisplayPath;
    if (Platform.isAndroid) {
      try {
        final info = await _channel.invokeMapMethod<String, dynamic>(
          'getBackupDisplayInfo',
        );
        final path = info?['path'] as String?;
        if (path != null && path.isNotEmpty) {
          displayPath = path;
        }
      } catch (_) {}
    }

    return BackupInfo(
      displayPath: displayPath,
      lastBackupAt: parsedDate,
      lastError: error,
    );
  }

  Future<int> _getAndroidSdkInt() async {
    try {
      final sdk = await _channel.invokeMethod<int>('getSdkInt');
      return sdk ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _recordBackupSuccess(SharedPreferences prefs) async {
    await prefs.setString(
      _prefLastBackupAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    await prefs.remove(_prefLastBackupError);
    onBackupStatusChanged?.call();
  }

  Future<void> _recordBackupError(
    SharedPreferences prefs,
    String error,
  ) async {
    await prefs.setString(_prefLastBackupError, error);
    onBackupStatusChanged?.call();
  }
}
