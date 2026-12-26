import 'package:flutter_test/flutter_test.dart';
import 'package:item_tracker/data/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late DatabaseHelper dbHelper;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: DatabaseHelper.configureDatabase,
        onCreate: DatabaseHelper.createSchema,
      ),
    );
    dbHelper = DatabaseHelper.forTesting(db);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('DatabaseHelper', () {
    test('paginates strictly 10 items per page alphabetically', () async {
      final names = [
        'Zebra Lamp',
        'apple Watch',
        'Banana Stand',
        'cherry Bowl',
        'Desk Mat',
        'Extension Cord',
        'Folder 01',
        'Gloves',
        'Hammer',
        'Iron',
        'Jacket',
        'Kettle',
        'Lantern',
        'Mattress',
        'Notebook',
        'Organiser',
        'Pillow',
        'Quilt',
        'Router',
        'Suitcase',
        'Toaster',
        'Umbrella',
        'Vacuum',
        'Wrench',
        'Xylophone',
      ];

      for (final name in names) {
        await dbHelper.saveItem(name: name);
      }

      final page1 = await dbHelper.fetchItemsPage(limit: 10, offset: 0);
      final page2 = await dbHelper.fetchItemsPage(limit: 10, offset: 10);
      final page3 = await dbHelper.fetchItemsPage(limit: 10, offset: 20);

      expect(page1.length, 10);
      expect(page2.length, 10);
      expect(page3.length, 5);

      final combinedNames = [
        ...page1.map((e) => e.item.name),
        ...page2.map((e) => e.item.name),
        ...page3.map((e) => e.item.name),
      ];
      final expectedSorted = [...names]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      expect(combinedNames, equals(expectedSorted));
    });

    test('resolves 4-level Recursive CTE breadcrumbs and child counts',
        () async {
      final loft = await dbHelper.saveItem(name: 'Bedroom Loft');
      final carton = await dbHelper.saveItem(
        name: 'Carton 4',
        parentNameInput: 'Bedroom Loft',
      );
      final file = await dbHelper.saveItem(
        name: 'Blue File',
        parentNameInput: 'Carton 4',
      );
      final warranty = await dbHelper.saveItem(
        name: 'Warranty Papers',
        parentNameInput: 'Blue File',
      );

      final ancestors = await dbHelper.getAncestors(warranty.id);
      expect(
        ancestors.map((a) => a.name).toList(),
        equals(['Blue File', 'Carton 4', 'Bedroom Loft']),
      );

      final page = await dbHelper.fetchItemsPage(limit: 10, offset: 0);
      final byId = {for (final entry in page) entry.item.id: entry};

      expect(byId[loft.id]!.breadcrumbPath, 'Top-level');
      expect(byId[loft.id]!.childCount, 1);

      expect(byId[carton.id]!.breadcrumbPath, 'Bedroom Loft');
      expect(byId[carton.id]!.childCount, 1);

      expect(byId[file.id]!.breadcrumbPath, 'Carton 4 › Bedroom Loft');
      expect(byId[file.id]!.childCount, 1);

      expect(
        byId[warranty.id]!.breadcrumbPath,
        'Blue File › Carton 4 › Bedroom Loft',
      );
      expect(byId[warranty.id]!.childCount, 0);
    });

    test('auto-creates container on save and reuses case-insensitively',
        () async {
      final passport = await dbHelper.saveItem(
        name: 'Passport',
        parentNameInput: '  Safe Box  ',
      );

      expect(passport.parentId, isNotNull);
      final totalAfterFirst = await dbHelper.getItemCount();
      expect(totalAfterFirst, 2);

      final cert = await dbHelper.saveItem(
        name: 'Birth Certificate',
        parentNameInput: 'safe box',
      );

      expect(cert.parentId, equals(passport.parentId));
      final totalAfterSecond = await dbHelper.getItemCount();
      expect(totalAfterSecond, 3);
    });

    test('search matches item name, direct parent name, and escapes LIKE chars',
        () async {
      await dbHelper.saveItem(name: 'Box 4');
      await dbHelper.saveItem(name: 'Blue File', parentNameInput: 'Box 4');
      await dbHelper.saveItem(
        name: '100% Cotton Sheet',
        parentNameInput: 'Blue File',
      );
      await dbHelper.saveItem(name: 'Other Item', parentNameInput: 'Other Box');

      final boxMatches = await dbHelper.fetchItemsPage(
        searchQuery: 'Box 4',
        limit: 10,
        offset: 0,
      );
      expect(
        boxMatches.map((e) => e.item.name).toSet(),
        equals({'Box 4', 'Blue File'}),
      );

      final percentMatches = await dbHelper.fetchItemsPage(
        searchQuery: '100%',
        limit: 10,
        offset: 0,
      );
      expect(percentMatches.length, 1);
      expect(percentMatches.first.item.name, '100% Cotton Sheet');
    });

    test('blocks self-reference and descendant cycles cleanly', () async {
      final root = await dbHelper.saveItem(name: 'Root Box');
      final mid = await dbHelper.saveItem(
        name: 'Middle Pouch',
        parentNameInput: 'Root Box',
      );
      final leaf = await dbHelper.saveItem(
        name: 'Leaf Key',
        parentNameInput: 'Middle Pouch',
      );

      await expectLater(
        () => dbHelper.saveItem(
          id: root.id,
          name: 'Root Box',
          parentNameInput: 'Root Box',
        ),
        throwsA(isA<CircularReferenceException>()),
      );

      await expectLater(
        () => dbHelper.saveItem(
          id: root.id,
          name: 'Root Box',
          parentNameInput: 'Middle Pouch',
        ),
        throwsA(isA<CircularReferenceException>()),
      );

      await expectLater(
        () => dbHelper.saveItem(
          id: root.id,
          name: 'Root Box',
          parentNameInput: 'Leaf Key',
          explicitParentId: leaf.id,
        ),
        throwsA(isA<CircularReferenceException>()),
      );

      final detail = await dbHelper.getItemDetail(root.id);
      expect(detail!.item.parentId, isNull);
      expect(mid.parentId, root.id);
    });

    test('deleting a container safely promotes its children to Top-level',
        () async {
      await dbHelper.saveItem(name: 'Bedroom Loft');
      final carton = await dbHelper.saveItem(
        name: 'Carton 4',
        parentNameInput: 'Bedroom Loft',
      );
      final file = await dbHelper.saveItem(
        name: 'Blue File',
        parentNameInput: 'Carton 4',
      );

      expect(await dbHelper.getDirectChildCount(carton.id), 1);
      await dbHelper.deleteItem(carton.id);

      final fileDetail = await dbHelper.getItemDetail(file.id);
      expect(fileDetail, isNotNull);
      expect(fileDetail!.item.parentId, isNull);
      expect(fileDetail.ancestors, isEmpty);
    });

    test('depth guard terminates safely even on corrupted cycles', () async {
      final now = DateTime.now().toUtc().toIso8601String();
      await db.execute('PRAGMA foreign_keys = OFF');
      await db.insert('items', {
        'id': 'node-a',
        'name': 'Node A',
        'parent_id': 'node-b',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('items', {
        'id': 'node-b',
        'name': 'Node B',
        'parent_id': 'node-a',
        'created_at': now,
        'updated_at': now,
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final ancestors = await dbHelper.getAncestors('node-a');
      expect(ancestors.map((e) => e.id).toList(), equals(['node-b']));

      final page = await dbHelper.fetchItemsPage(limit: 10, offset: 0);
      expect(page.length, 2);
    });
  });
}
