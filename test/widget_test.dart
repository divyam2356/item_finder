import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:item_tracker/data/csv_service.dart';
import 'package:item_tracker/data/database_helper.dart';
import 'package:item_tracker/main.dart';
import 'package:item_tracker/providers/item_provider.dart';
import 'package:item_tracker/providers/theme_provider.dart';
import 'package:item_tracker/theme/app_colors_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late DatabaseHelper dbHelper;
  late CsvService csvService;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: DatabaseHelper.configureDatabase,
        onCreate: DatabaseHelper.createSchema,
      ),
    );
    dbHelper = DatabaseHelper.forTesting(db);
    csvService = CsvService(
      databaseHelper: dbHelper,
      storageChannel: const MethodChannel('com.itemtracker/storage_test'),
    );
  });

  tearDown(() async {
    await dbHelper.close();
  });

  Widget buildTestApp({
    required ThemeProvider themeProvider,
    required ItemProvider itemProvider,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
        ChangeNotifierProvider<ItemProvider>.value(value: itemProvider),
      ],
      child: const ItemTrackerApp(),
    );
  }

  testWidgets('Theme toggle switches Light/Dark and persists in SharedPreferences',
      (tester) async {
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
    final itemProvider = ItemProvider(
      databaseHelper: dbHelper,
      csvService: csvService,
    );

    await tester.pumpWidget(
      buildTestApp(themeProvider: themeProvider, itemProvider: itemProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('ItemTracker'), findsOneWidget);
    expect(find.text('Nothing tracked yet'), findsOneWidget);

    final ctxBefore = tester.element(find.text('ItemTracker'));
    expect(
      ctxBefore.appColors.scaffoldBackgroundColor,
      const Color(0xFFFFFFFF),
    );
    expect(ctxBefore.appColors.scaffoldGradient, isNotNull);

    await tester.tap(find.byIcon(Icons.dark_mode_outlined));
    await tester.pumpAndSettle();

    final ctxAfter = tester.element(find.text('ItemTracker'));
    expect(
      ctxAfter.appColors.scaffoldBackgroundColor,
      const Color(0xFF000000),
    );
    expect(ctxAfter.appColors.scaffoldGradient, isNull);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ThemeProvider.prefKey), 'dark');
  });

  testWidgets('Add sheet shows auto-create container hint and saves item',
      (tester) async {
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
    final itemProvider = ItemProvider(
      databaseHelper: dbHelper,
      csvService: csvService,
    );

    await tester.pumpWidget(
      buildTestApp(themeProvider: themeProvider, itemProvider: itemProvider),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).first,
      'Warranty Papers',
    );
    await tester.enterText(
      find.byType(TextField).last,
      'Blue File',
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(
      find.text('+ Will auto-create container "Blue File"'),
      findsOneWidget,
    );

    await tester.tap(find.text('Save Item'));
    await tester.pumpAndSettle();

    expect(find.text('Blue File'), findsNWidgets(2));
    expect(find.text('Warranty Papers'), findsOneWidget);
    expect(find.text('1 inside'), findsOneWidget);
  });

  testWidgets('Home screen loads 10 items first and lazy-loads more on scroll',
      (tester) async {
    for (var i = 1; i <= 15; i++) {
      final padded = i.toString().padLeft(2, '0');
      await dbHelper.saveItem(name: 'Item $padded');
    }

    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
    final itemProvider = ItemProvider(
      databaseHelper: dbHelper,
      csvService: csvService,
    );

    await tester.pumpWidget(
      buildTestApp(themeProvider: themeProvider, itemProvider: itemProvider),
    );
    await tester.pumpAndSettle();

    expect(itemProvider.items.length, 10);
    expect(itemProvider.hasMore, isTrue);

    await tester.scrollUntilVisible(
      find.text('Item 15'),
      300,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();

    expect(itemProvider.items.length, 15);
    expect(itemProvider.hasMore, isFalse);
    expect(find.text('Item 15'), findsOneWidget);
  });

  testWidgets('Detail screen displays breadcrumbs and warns before deleting container',
      (tester) async {
    await dbHelper.saveItem(name: 'Bedroom Loft');
    await dbHelper.saveItem(name: 'Carton 4', parentNameInput: 'Bedroom Loft');
    await dbHelper.saveItem(name: 'Blue File', parentNameInput: 'Carton 4');

    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
    final itemProvider = ItemProvider(
      databaseHelper: dbHelper,
      csvService: csvService,
    );

    await tester.pumpWidget(
      buildTestApp(themeProvider: themeProvider, itemProvider: itemProvider),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Carton 4').first);
    await tester.pumpAndSettle();

    expect(find.text('Item Details'), findsOneWidget);
    expect(find.text('Kept Inside'), findsOneWidget);
    expect(find.text('Items Inside This (1)'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('contains 1 item(s)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Carton 4'), findsNothing);
    expect(find.text('Blue File'), findsOneWidget);
    expect(find.text('Top-level'), findsNWidgets(2));
  });
}
