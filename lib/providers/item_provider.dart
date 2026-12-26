import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:item_tracker/data/csv_service.dart';
import 'package:item_tracker/data/database_helper.dart';
import 'package:item_tracker/models/item_model.dart';

/// State manager for paginated alphabetical inventory listing, debounced search,
/// atomic CRUD operations, and automatic CSV backup status.
class ItemProvider extends ChangeNotifier {
  ItemProvider({
    DatabaseHelper? databaseHelper,
    CsvService? csvService,
  })  : _dbHelper = databaseHelper ?? DatabaseHelper.instance,
        _csvService = csvService ??
            CsvService(
              databaseHelper: databaseHelper ?? DatabaseHelper.instance,
            ) {
    _csvService.onBackupStatusChanged = _refreshBackupStatus;
  }

  static const int pageSize = 10;

  final DatabaseHelper _dbHelper;
  final CsvService _csvService;

  DatabaseHelper get databaseHelper => _dbHelper;
  CsvService get csvService => _csvService;

  List<ItemWithPath> items = [];
  int _offset = 0;
  bool hasMore = true;
  bool isInitialLoading = false;
  bool isLoadingMore = false;
  String searchQuery = '';
  Timer? _debounce;
  String? lastBackupStatus;
  int totalDatabaseCount = 0;

  Future<void> _refreshBackupStatus() async {
    final info = await _csvService.getBackupInfo();
    if (info.lastError != null && info.lastError!.isNotEmpty) {
      lastBackupStatus = 'Backup pending: ${info.lastError}';
    } else if (info.lastBackupAt != null) {
      lastBackupStatus = 'Backed up at ${_formatTime(info.lastBackupAt!)}';
    }
    notifyListeners();
  }

  static String _formatTime(DateTime dt) {
    final hour24 = dt.hour;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    return '$hour12:$minute $period';
  }

  /// Resets pagination and loads strictly the first 10 items alphabetically.
  Future<void> loadInitial() async {
    isInitialLoading = true;
    _offset = 0;
    hasMore = true;
    items = [];
    notifyListeners();

    try {
      final fetched = await _dbHelper.fetchItemsPage(
        searchQuery: searchQuery,
        limit: pageSize,
        offset: 0,
      );
      totalDatabaseCount = await _dbHelper.getItemCount();
      items = fetched;
      _offset = fetched.length;
      hasMore = fetched.length == pageSize;
    } finally {
      isInitialLoading = false;
      notifyListeners();
    }
  }

  /// Appends the next 10 alphabetical items when scrolling near the list bottom.
  Future<void> loadMore() async {
    if (isLoadingMore || !hasMore || isInitialLoading) return;

    isLoadingMore = true;
    notifyListeners();

    try {
      final fetched = await _dbHelper.fetchItemsPage(
        searchQuery: searchQuery,
        limit: pageSize,
        offset: _offset,
      );
      items = [...items, ...fetched];
      _offset += fetched.length;
      hasMore = fetched.length == pageSize;
    } finally {
      isLoadingMore = false;
      notifyListeners();
    }
  }

  /// Debounces search typing (250ms) and resets pagination for filtered queries.
  void onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      final trimmed = query.trim();
      if (trimmed == searchQuery) return;
      searchQuery = trimmed;
      loadInitial();
    });
  }

  /// Clears the active search immediately without waiting for debounce.
  void clearSearch() {
    _debounce?.cancel();
    if (searchQuery.isEmpty) return;
    searchQuery = '';
    loadInitial();
  }

  /// Saves a new or edited item atomically, triggers non-blocking CSV backup,
  /// and refreshes the alphabetical list.
  Future<Item> saveItem({
    String? id,
    required String name,
    String? parentNameInput,
    String? explicitParentId,
  }) async {
    final saved = await _dbHelper.saveItem(
      id: id,
      name: name,
      parentNameInput: parentNameInput,
      explicitParentId: explicitParentId,
    );
    _csvService.triggerAutoBackup();
    await loadInitial();
    return saved;
  }

  /// Deletes an item (children promoted to Top-level via `ON DELETE SET NULL`),
  /// triggers CSV auto-backup, and refreshes the list.
  Future<void> deleteItem(String itemId) async {
    await _dbHelper.deleteItem(itemId);
    _csvService.triggerAutoBackup();
    await loadInitial();
  }

  /// Checks if the database is empty and a prior public backup CSV exists.
  Future<BackupLookupResult?> checkStartupBackupIfEmpty() async {
    final count = await _dbHelper.getItemCount();
    if (count > 0) return null;
    final lookup = await _csvService.checkForExistingBackup();
    if (lookup.found && lookup.rows.isNotEmpty) {
      return lookup;
    }
    return null;
  }

  /// Restores rows discovered from a pre-existing backup on startup.
  Future<int> restoreBackupRows(List<CsvImportRow> rows) async {
    final count = await _dbHelper.importCsvRows(rows);
    _csvService.triggerAutoBackup();
    await loadInitial();
    return count;
  }

  /// Imports a user-selected `.csv` file and reloads the inventory.
  Future<int?> importCsv() async {
    final count = await _csvService.pickAndImportCsv();
    if (count != null) {
      await loadInitial();
    }
    return count;
  }

  /// Exports a timestamped `.csv` through Android's share sheet.
  Future<void> exportCsv() async {
    await _csvService.exportAndShareCsv();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
