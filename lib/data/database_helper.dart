import 'package:item_tracker/models/item_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Thrown when saving an item would place it inside itself or one of its
/// own descendants.
class CircularReferenceException implements Exception {
  CircularReferenceException([
    this.message =
        'Cannot place an item inside itself or inside one of its own contents.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when attempting to save an item with an empty or whitespace-only name.
class EmptyItemNameException implements Exception {
  EmptyItemNameException([this.message = 'Item name cannot be empty.']);

  final String message;

  @override
  String toString() => message;
}

/// Parsed representation of a single row during CSV import.
class CsvImportRow {
  const CsvImportRow({
    this.id,
    required this.name,
    this.parentId,
    this.parentName,
    this.createdAt,
    this.updatedAt,
  });

  final String? id;
  final String name;
  final String? parentId;
  final String? parentName;
  final String? createdAt;
  final String? updatedAt;
}

/// SQLite persistence layer for ItemTracker using a self-referencing adjacency
/// list (`items` table) and Recursive CTEs for multi-level hierarchy resolution.
class DatabaseHelper {
  DatabaseHelper._internal();

  /// Creates an instance backed by an already-open [Database] (for tests).
  DatabaseHelper.forTesting(Database db) : _db = db;

  static final DatabaseHelper instance = DatabaseHelper._internal();

  static const String _dbName = 'item_tracker.db';
  static const int _dbVersion = 1;
  static const int maxHierarchyDepth = 50;
  static const Uuid _uuid = Uuid();

  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);
    _db = await openDatabase(
      fullPath,
      version: _dbVersion,
      onConfigure: configureDatabase,
      onCreate: createSchema,
    );
    return _db!;
  }

  /// Enables SQLite foreign key constraints on every connection.
  static Future<void> configureDatabase(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// Creates the `items` table and case-insensitive / parent lookup indexes.
  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        parent_id TEXT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (parent_id) REFERENCES items(id) ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_items_name_nocase ON items(name COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX idx_items_parent_id ON items(parent_id)',
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  static String _escapeLike(String raw) {
    return raw
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  /// Returns the total number of items stored in the database.
  Future<int> getItemCount() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) AS cnt FROM items');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Fetches a strictly paginated alphabetical slice (`LIMIT` / `OFFSET`) of
  /// items with direct child counts and batch-resolved ancestor breadcrumbs.
  ///
  /// When [searchQuery] is non-empty, matches items whose own name OR direct
  /// parent container name contains [searchQuery] (case-insensitive).
  Future<List<ItemWithPath>> fetchItemsPage({
    String searchQuery = '',
    int limit = 10,
    int offset = 0,
  }) async {
    final db = await database;
    final cleanQuery = searchQuery.trim();
    final likeArg = '%${_escapeLike(cleanQuery)}%';

    final rows = await db.rawQuery(
      '''
      SELECT
        i.id,
        i.name,
        i.parent_id,
        i.created_at,
        i.updated_at,
        (SELECT COUNT(*) FROM items c WHERE c.parent_id = i.id) AS child_count
      FROM items i
      LEFT JOIN items p ON i.parent_id = p.id
      WHERE (? = '' OR i.name LIKE ? ESCAPE '\\' COLLATE NOCASE OR p.name LIKE ? ESCAPE '\\' COLLATE NOCASE)
      ORDER BY i.name COLLATE NOCASE ASC, i.id ASC
      LIMIT ? OFFSET ?
      ''',
      [cleanQuery, likeArg, likeArg, limit, offset],
    );

    if (rows.isEmpty) return const [];

    final ids = rows.map((r) => r['id']! as String).toList(growable: false);
    final ancestorMap = await _batchFetchAncestors(db, ids);

    return rows.map((row) {
      final item = Item.fromMap(row);
      final childCount = (row['child_count'] as num?)?.toInt() ?? 0;
      return ItemWithPath(
        item: item,
        ancestors: ancestorMap[item.id] ?? const [],
        childCount: childCount,
      );
    }).toList(growable: false);
  }

  /// Batch-resolves ancestor chains for a page of item IDs in a single
  /// Recursive CTE query so scrolling stays locked at 60fps.
  Future<Map<String, List<BreadcrumbNode>>> _batchFetchAncestors(
    DatabaseExecutor db,
    List<String> itemIds,
  ) async {
    if (itemIds.isEmpty) return const {};

    final placeholders = List.filled(itemIds.length, '?').join(', ');
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE batch_ancestors(target_id, id, name, parent_id, depth) AS (
        SELECT i.id, p.id, p.name, p.parent_id, 1
        FROM items i
        JOIN items p ON i.parent_id = p.id
        WHERE i.id IN ($placeholders)
        UNION ALL
        SELECT ba.target_id, p.id, p.name, p.parent_id, ba.depth + 1
        FROM batch_ancestors ba
        JOIN items p ON ba.parent_id = p.id
        WHERE ba.depth < ?
      )
      SELECT target_id, id, name, depth
      FROM batch_ancestors
      ORDER BY target_id ASC, depth ASC
      ''',
      [...itemIds, maxHierarchyDepth],
    );

    final result = <String, List<BreadcrumbNode>>{};
    final seenPerTarget = <String, Set<String>>{};

    for (final row in rows) {
      final targetId = row['target_id']! as String;
      final ancestorId = row['id']! as String;
      final seen = seenPerTarget.putIfAbsent(targetId, () => {targetId});
      if (!seen.add(ancestorId)) continue;

      result.putIfAbsent(targetId, () => []).add(
            BreadcrumbNode(
              id: ancestorId,
              name: row['name']! as String,
            ),
          );
    }

    return result;
  }

  /// Computes the full ancestor chain for [itemId] ordered from direct parent
  /// (`depth = 1`) up to the root container, guarded by [maxHierarchyDepth].
  Future<List<BreadcrumbNode>> getAncestors(String itemId) async {
    final db = await database;
    return _getAncestorsWithExecutor(db, itemId);
  }

  Future<List<BreadcrumbNode>> _getAncestorsWithExecutor(
    DatabaseExecutor db,
    String itemId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ancestor_chain(id, name, parent_id, depth) AS (
        SELECT p.id, p.name, p.parent_id, 1
        FROM items i
        JOIN items p ON i.parent_id = p.id
        WHERE i.id = ?
        UNION ALL
        SELECT p.id, p.name, p.parent_id, ac.depth + 1
        FROM ancestor_chain ac
        JOIN items p ON ac.parent_id = p.id
        WHERE ac.depth < ?
      )
      SELECT id, name FROM ancestor_chain ORDER BY depth ASC
      ''',
      [itemId, maxHierarchyDepth],
    );

    final seen = <String>{itemId};
    final ancestors = <BreadcrumbNode>[];
    for (final row in rows) {
      final node = BreadcrumbNode.fromMap(row);
      if (seen.add(node.id)) {
        ancestors.add(node);
      }
    }
    return ancestors;
  }

  /// Returns `true` if setting `parent_id = newParentId` on [itemId] would
  /// create a cycle (either self-parenting or placing inside a descendant).
  Future<bool> wouldCreateCycle(
    DatabaseExecutor exec,
    String itemId,
    String? newParentId,
  ) async {
    if (newParentId == null) return false;
    if (newParentId == itemId) return true;

    final rows = await exec.rawQuery(
      '''
      WITH RECURSIVE descendants(id, depth) AS (
        SELECT id, 1 FROM items WHERE parent_id = ?
        UNION ALL
        SELECT i.id, d.depth + 1
        FROM items i
        JOIN descendants d ON i.parent_id = d.id
        WHERE d.depth < ?
      )
      SELECT 1 FROM descendants WHERE id = ? LIMIT 1
      ''',
      [itemId, maxHierarchyDepth, newParentId],
    );
    return rows.isNotEmpty;
  }

  /// Atomically creates or updates an item, resolving [parentNameInput] and
  /// auto-creating a missing top-level container if needed.
  ///
  /// Throws [EmptyItemNameException] if [name] is blank, or
  /// [CircularReferenceException] if the operation would create a cycle.
  Future<Item> saveItem({
    String? id,
    required String name,
    String? parentNameInput,
    String? explicitParentId,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw EmptyItemNameException();
    }

    final cleanParent = (parentNameInput ?? '').trim();
    final now = DateTime.now().toUtc().toIso8601String();
    final db = await database;

    return db.transaction<Item>((txn) async {
      String? resolvedParentId;

      if (cleanParent.isNotEmpty) {
        if (explicitParentId != null) {
          final existingById = await txn.rawQuery(
            'SELECT id, name FROM items WHERE id = ? LIMIT 1',
            [explicitParentId],
          );
          if (existingById.isNotEmpty) {
            final existingName = existingById.first['name']! as String;
            if (existingName.toLowerCase() == cleanParent.toLowerCase()) {
              resolvedParentId = explicitParentId;
            }
          }
        }

        if (resolvedParentId == null) {
          final existingByName = await txn.rawQuery(
            'SELECT id FROM items WHERE name = ? COLLATE NOCASE LIMIT 1',
            [cleanParent],
          );
          if (existingByName.isNotEmpty) {
            resolvedParentId = existingByName.first['id']! as String;
          } else {
            if (cleanName.toLowerCase() == cleanParent.toLowerCase()) {
              throw CircularReferenceException();
            }
            final newContainerId = _uuid.v4();
            await txn.insert('items', {
              'id': newContainerId,
              'name': cleanParent,
              'parent_id': null,
              'created_at': now,
              'updated_at': now,
            });
            resolvedParentId = newContainerId;
          }
        }
      }

      if (id != null) {
        if (await wouldCreateCycle(txn, id, resolvedParentId)) {
          throw CircularReferenceException();
        }
        final existingRows = await txn.query(
          'items',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingRows.isEmpty) {
          throw StateError('Cannot update missing item $id');
        }
        final existing = Item.fromMap(existingRows.first);
        await txn.update(
          'items',
          {
            'name': cleanName,
            'parent_id': resolvedParentId,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        return existing.copyWith(
          name: cleanName,
          parentId: resolvedParentId,
          clearParent: resolvedParentId == null,
          updatedAt: now,
        );
      } else {
        final newId = _uuid.v4();
        final created = Item(
          id: newId,
          name: cleanName,
          parentId: resolvedParentId,
          createdAt: now,
          updatedAt: now,
        );
        await txn.insert('items', created.toMap());
        return created;
      }
    });
  }

  /// Searches existing items as candidate parent containers for autocomplete.
  Future<List<ContainerSuggestion>> searchContainerSuggestions(
    String query, {
    String? excludeItemId,
    int limit = 6,
  }) async {
    final db = await database;
    final clean = query.trim();

    if (clean.isEmpty) {
      final rows = await db.rawQuery(
        '''
        SELECT id, name FROM items
        WHERE (? IS NULL OR id != ?)
        ORDER BY updated_at DESC, name COLLATE NOCASE ASC
        LIMIT ?
        ''',
        [excludeItemId, excludeItemId, limit],
      );
      return rows.map(ContainerSuggestion.fromMap).toList(growable: false);
    }

    final likeArg = '%${_escapeLike(clean)}%';
    final rows = await db.rawQuery(
      '''
      SELECT id, name FROM items
      WHERE name LIKE ? ESCAPE '\\' COLLATE NOCASE
        AND (? IS NULL OR id != ?)
      ORDER BY
        CASE WHEN name = ? COLLATE NOCASE THEN 0 ELSE 1 END,
        name COLLATE NOCASE ASC
      LIMIT ?
      ''',
      [likeArg, excludeItemId, excludeItemId, clean, limit],
    );
    return rows.map(ContainerSuggestion.fromMap).toList(growable: false);
  }

  /// Returns `true` if an item with exact case-insensitive [name] exists.
  Future<bool> containerExistsByName(
    String name, {
    String? excludeItemId,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return false;
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT 1 FROM items
      WHERE name = ? COLLATE NOCASE
        AND (? IS NULL OR id != ?)
      LIMIT 1
      ''',
      [clean, excludeItemId, excludeItemId],
    );
    return rows.isNotEmpty;
  }

  /// Fetches full details for a single item, including ancestor chain and
  /// direct child items sorted alphabetically.
  Future<ItemDetailData?> getItemDetail(String itemId) async {
    final db = await database;
    final itemRows = await db.query(
      'items',
      where: 'id = ?',
      whereArgs: [itemId],
      limit: 1,
    );
    if (itemRows.isEmpty) return null;

    final item = Item.fromMap(itemRows.first);
    final ancestors = await _getAncestorsWithExecutor(db, itemId);

    final childRows = await db.rawQuery(
      '''
      SELECT
        i.id,
        i.name,
        i.parent_id,
        i.created_at,
        i.updated_at,
        (SELECT COUNT(*) FROM items c WHERE c.parent_id = i.id) AS child_count
      FROM items i
      WHERE i.parent_id = ?
      ORDER BY i.name COLLATE NOCASE ASC, i.id ASC
      ''',
      [itemId],
    );

    final childAncestors = [
      BreadcrumbNode(id: item.id, name: item.name),
      ...ancestors,
    ];

    final children = childRows.map((row) {
      return ItemWithPath(
        item: Item.fromMap(row),
        ancestors: childAncestors,
        childCount: (row['child_count'] as num?)?.toInt() ?? 0,
      );
    }).toList(growable: false);

    return ItemDetailData(
      item: item,
      ancestors: ancestors,
      children: children,
    );
  }

  /// Returns the number of direct children inside [itemId].
  Future<int> getDirectChildCount(String itemId) async {
    final db = await database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) FROM items WHERE parent_id = ?',
      [itemId],
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Deletes [itemId]. Thanks to `ON DELETE SET NULL`, any direct children are
  /// safely promoted to top-level items.
  Future<void> deleteItem(String itemId) async {
    final db = await database;
    await db.delete(
      'items',
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Exports all items joined with their direct parent name for CSV generation.
  Future<List<Map<String, Object?>>> exportAllRowsForCsv() async {
    final db = await database;
    return db.rawQuery('''
      SELECT
        i.id,
        i.name,
        i.parent_id,
        p.name AS parent_name,
        i.created_at,
        i.updated_at
      FROM items i
      LEFT JOIN items p ON i.parent_id = p.id
      ORDER BY i.name COLLATE NOCASE ASC, i.id ASC
    ''');
  }

  /// Imports CSV rows inside a single atomic two-pass transaction:
  /// Pass 1 upserts all item nodes with `parent_id = NULL`.
  /// Pass 2 links parents by `parent_id` or `parent_name` (auto-creating
  /// missing containers) while skipping self-links or cycles.
  Future<int> importCsvRows(List<CsvImportRow> rows) async {
    if (rows.isEmpty) return 0;

    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();

    return db.transaction<int>((txn) async {
      final normalized = <_NormalizedImportRow>[];

      for (final row in rows) {
        final cleanName = row.name.trim();
        if (cleanName.isEmpty) continue;

        final cleanId = (row.id ?? '').trim();
        final resolvedId = cleanId.isEmpty ? _uuid.v4() : cleanId;
        final cleanParentId = (row.parentId ?? '').trim();
        final cleanParentName = (row.parentName ?? '').trim();
        final cleanCreatedAt = (row.createdAt ?? '').trim();
        final cleanUpdatedAt = (row.updatedAt ?? '').trim();

        normalized.add(
          _NormalizedImportRow(
            id: resolvedId,
            name: cleanName,
            parentId: cleanParentId.isEmpty ? null : cleanParentId,
            parentName: cleanParentName.isEmpty ? null : cleanParentName,
            createdAt: cleanCreatedAt.isEmpty ? now : cleanCreatedAt,
            updatedAt: cleanUpdatedAt.isEmpty ? now : cleanUpdatedAt,
          ),
        );
      }

      if (normalized.isEmpty) return 0;

      // Pass 1: Upsert all nodes with parent_id = NULL so every ID exists
      // before parent relationships are resolved, and without triggering
      // ON DELETE SET NULL on pre-existing children.
      for (final row in normalized) {
        final existing = await txn.rawQuery(
          'SELECT id FROM items WHERE id = ? LIMIT 1',
          [row.id],
        );
        if (existing.isNotEmpty) {
          await txn.update(
            'items',
            {
              'name': row.name,
              'parent_id': null,
              'updated_at': row.updatedAt,
            },
            where: 'id = ?',
            whereArgs: [row.id],
          );
        } else {
          await txn.insert('items', {
            'id': row.id,
            'name': row.name,
            'parent_id': null,
            'created_at': row.createdAt,
            'updated_at': row.updatedAt,
          });
        }
      }

      // Pass 2: Link parents by parent_id or fallback parent_name.
      for (final row in normalized) {
        String? resolvedParentId;

        if (row.parentId != null) {
          final byId = await txn.rawQuery(
            'SELECT id FROM items WHERE id = ? LIMIT 1',
            [row.parentId],
          );
          if (byId.isNotEmpty) {
            resolvedParentId = byId.first['id']! as String;
          }
        }

        if (resolvedParentId == null && row.parentName != null) {
          final byName = await txn.rawQuery(
            'SELECT id FROM items WHERE name = ? COLLATE NOCASE LIMIT 1',
            [row.parentName],
          );
          if (byName.isNotEmpty) {
            resolvedParentId = byName.first['id']! as String;
          } else {
            final newContainerId = _uuid.v4();
            await txn.insert('items', {
              'id': newContainerId,
              'name': row.parentName,
              'parent_id': null,
              'created_at': now,
              'updated_at': now,
            });
            resolvedParentId = newContainerId;
          }
        }

        if (resolvedParentId != null &&
            resolvedParentId != row.id &&
            !(await wouldCreateCycle(txn, row.id, resolvedParentId))) {
          await txn.update(
            'items',
            {'parent_id': resolvedParentId},
            where: 'id = ?',
            whereArgs: [row.id],
          );
        }
      }

      return normalized.length;
    });
  }
}

class _NormalizedImportRow {
  const _NormalizedImportRow({
    required this.id,
    required this.name,
    required this.parentId,
    required this.parentName,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? parentId;
  final String? parentName;
  final String createdAt;
  final String updatedAt;
}
