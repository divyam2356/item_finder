import 'package:flutter_test/flutter_test.dart';
import 'package:item_tracker/data/csv_service.dart';
import 'package:item_tracker/data/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database sourceDb;
  late DatabaseHelper sourceHelper;
  late CsvService sourceCsv;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    sourceDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: DatabaseHelper.configureDatabase,
        onCreate: DatabaseHelper.createSchema,
      ),
    );
    sourceHelper = DatabaseHelper.forTesting(sourceDb);
    sourceCsv = CsvService(databaseHelper: sourceHelper);
  });

  tearDown(() async {
    await sourceHelper.close();
  });

  Future<DatabaseHelper> openFreshHelper() async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: DatabaseHelper.configureDatabase,
        onCreate: DatabaseHelper.createSchema,
      ),
    );
    return DatabaseHelper.forTesting(db);
  }

  group('CsvService', () {
    test('round-trips nested hierarchy with commas, quotes, and newlines',
        () async {
      await sourceHelper.saveItem(name: 'Bedroom, "Master" Loft');
      await sourceHelper.saveItem(
        name: 'Box "A",\nShelf 1',
        parentNameInput: 'Bedroom, "Master" Loft',
      );
      final papers = await sourceHelper.saveItem(
        name: 'Warranty, Papers "2026"',
        parentNameInput: 'Box "A",\nShelf 1',
      );

      final csvText = await sourceCsv.generateCsvString();
      expect(
        csvText.startsWith('id,name,parent_id,parent_name,created_at,updated_at'),
        isTrue,
      );

      final targetHelper = await openFreshHelper();
      try {
        final targetCsv = CsvService(databaseHelper: targetHelper);
        final importedCount = await targetCsv.importFromCsvString(csvText);
        expect(importedCount, 3);

        final detail = await targetHelper.getItemDetail(papers.id);
        expect(detail, isNotNull);
        expect(detail!.item.name, 'Warranty, Papers "2026"');
        expect(
          detail.ancestors.map((a) => a.name).toList(),
          equals(['Box "A",\nShelf 1', 'Bedroom, "Master" Loft']),
        );
      } finally {
        await targetHelper.close();
      }
    });

    test('two-pass import links parents even when child precedes parent in CSV',
        () async {
      const csvInput = 'id,name,parent_id,parent_name,created_at,updated_at\n'
          'id-leaf,Warranty Papers,id-file,Blue File,2026-01-01T00:00:00Z,2026-01-01T00:00:00Z\n'
          'id-file,Blue File,id-box,Carton 4,2026-01-01T00:00:00Z,2026-01-01T00:00:00Z\n'
          'id-box,Carton 4,,,2026-01-01T00:00:00Z,2026-01-01T00:00:00Z\n';

      final count = await sourceCsv.importFromCsvString(csvInput);
      expect(count, 3);

      final ancestors = await sourceHelper.getAncestors('id-leaf');
      expect(
        ancestors.map((a) => a.name).toList(),
        equals(['Blue File', 'Carton 4']),
      );
    });

    test('hand-edited CSV without IDs generates UUIDs and auto-creates parents',
        () async {
      const csvInput = '\uFEFFname,parent_name\n'
          'Passport,Red Folder\n'
          'Spare Keys,\n';

      final count = await sourceCsv.importFromCsvString(csvInput);
      expect(count, 2);
      expect(await sourceHelper.getItemCount(), 3);

      final items = await sourceHelper.fetchItemsPage(limit: 10, offset: 0);
      final passport =
          items.firstWhere((e) => e.item.name == 'Passport');
      expect(passport.breadcrumbPath, 'Red Folder');
    });

    test('rejects invalid CSVs and ignores self-referential parent links',
        () async {
      await expectLater(
        () => sourceCsv.importFromCsvString('   '),
        throwsA(isA<CsvFormatException>()),
      );

      await expectLater(
        () => sourceCsv.importFromCsvString('id,title,parent\n1,Lamp,Box\n'),
        throwsA(isA<CsvFormatException>()),
      );

      const selfLinkCsv =
          'id,name,parent_id,parent_name,created_at,updated_at\n'
          'id-self,Self Box,id-self,Self Box,2026-01-01T00:00:00Z,2026-01-01T00:00:00Z\n';

      final count = await sourceCsv.importFromCsvString(selfLinkCsv);
      expect(count, 1);

      final detail = await sourceHelper.getItemDetail('id-self');
      expect(detail!.item.parentId, isNull);
    });
  });
}
