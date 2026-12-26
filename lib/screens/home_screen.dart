import 'package:material_ui/material_ui.dart';
import 'package:item_tracker/data/csv_service.dart';
import 'package:item_tracker/providers/item_provider.dart';
import 'package:item_tracker/providers/theme_provider.dart';
import 'package:item_tracker/screens/item_detail_screen.dart';
import 'package:item_tracker/theme/app_colors_extension.dart';
import 'package:item_tracker/theme/app_theme.dart';
import 'package:item_tracker/widgets/add_edit_item_sheet.dart';
import 'package:item_tracker/widgets/item_card.dart';
import 'package:item_tracker/widgets/search_bar_widget.dart';
import 'package:provider/provider.dart';

enum _HomeMenuAction { exportCsv, importCsv, backupInfo }

/// Primary screen featuring the pinned search bar, 10-item alphabetical lazy
/// list, theme toggle, CSV overflow menu, and gradient Add FAB.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  bool _hasSearchText = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(() {
      final hasText = _searchController.text.isNotEmpty;
      if (hasText != _hasSearchText) {
        setState(() => _hasSearchText = hasText);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeInventory();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      context.read<ItemProvider>().loadMore();
    }
  }

  Future<void> _initializeInventory() async {
    final provider = context.read<ItemProvider>();
    await provider.loadInitial();
    if (!mounted) return;

    final backup = await provider.checkStartupBackupIfEmpty();
    if (backup != null && mounted) {
      await _showRestoreBackupDialog(backup);
    }
  }

  Future<void> _showRestoreBackupDialog(BackupLookupResult backup) async {
    final colors = context.appColors;
    final itemCount = backup.rows.length;

    final restore = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Backup Found'),
        content: Text(
          'We found $itemCount saved item${itemCount == 1 ? '' : 's'} from a previous backup. Restore them now?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Start Fresh',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                color: colors.secondaryText,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Restore',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontWeight: FontWeight.w600,
                color: colors.accentSolid,
              ),
            ),
          ),
        ],
      ),
    );

    if (restore == true && mounted) {
      final restoredCount =
          await context.read<ItemProvider>().restoreBackupRows(backup.rows);
      if (mounted) {
        _showSnackBar('Restored $restoredCount items from backup.');
      }
    }
  }

  Future<void> _handleMenuAction(_HomeMenuAction action) async {
    final provider = context.read<ItemProvider>();
    switch (action) {
      case _HomeMenuAction.exportCsv:
        try {
          await provider.exportCsv();
        } catch (e) {
          if (mounted) _showSnackBar('Export failed: $e');
        }
      case _HomeMenuAction.importCsv:
        try {
          final count = await provider.importCsv();
          if (count != null && mounted) {
            _showSnackBar('Imported $count items successfully.');
          }
        } on CsvFormatException catch (e) {
          if (mounted) _showSnackBar(e.message);
        } catch (e) {
          if (mounted) _showSnackBar('Import failed: $e');
        }
      case _HomeMenuAction.backupInfo:
        await _showBackupInfoDialog();
    }
  }

  Future<void> _showBackupInfoDialog() async {
    final provider = context.read<ItemProvider>();
    final info = await provider.csvService.getBackupInfo();
    if (!mounted) return;
    final colors = context.appColors;

    String timestampText;
    if (info.lastBackupAt != null) {
      final dt = info.lastBackupAt!;
      final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      final period = dt.hour >= 12 ? 'PM' : 'AM';
      timestampText =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} at $hour12:$minute $period';
    } else {
      timestampText = 'Not backed up yet';
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Auto-Backup Info'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Public Storage Path',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.secondaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              info.displayPath,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.primaryText,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Last Synced',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.secondaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              timestampText,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: colors.primaryText,
              ),
            ),
            if (info.lastError != null && info.lastError!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                info.lastError!,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12.5,
                  color: colors.errorColor,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              final res = await provider.csvService
                  .writeAutoBackupNow(allowPermissionPrompt: true);
              if (!mounted) return;
              if (res.success) {
                _showSnackBar('Backup saved to ${res.path}');
              } else {
                _showSnackBar(res.errorMessage ?? 'Backup failed.');
              }
            },
            child: Text(
              'Back Up Now',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontWeight: FontWeight.w600,
                color: colors.accentSolid,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              'Close',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                color: colors.secondaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final themeProvider = context.watch<ThemeProvider>();
    final isDark = themeProvider.isDarkEffective(context);
    final itemProvider = context.watch<ItemProvider>();

    return Container(
      decoration: colors.scaffoldDecoration,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('ItemTracker'),
          actions: [
            IconButton(
              tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
              onPressed: () => themeProvider.toggleTheme(context),
              icon: Icon(
                isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
            ),
            PopupMenuButton<_HomeMenuAction>(
              tooltip: 'More options',
              onSelected: _handleMenuAction,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: _HomeMenuAction.exportCsv,
                  child: Row(
                    children: [
                      Icon(Icons.ios_share_rounded, size: 19),
                      SizedBox(width: 10),
                      Text('Export CSV'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _HomeMenuAction.importCsv,
                  child: Row(
                    children: [
                      Icon(Icons.file_download_outlined, size: 19),
                      SizedBox(width: 10),
                      Text('Import CSV'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _HomeMenuAction.backupInfo,
                  child: Row(
                    children: [
                      Icon(Icons.info_outline_rounded, size: 19),
                      SizedBox(width: 10),
                      Text('Backup Info'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: SearchBarWidget(
                controller: _searchController,
                hasText: _hasSearchText,
                onChanged: itemProvider.onSearchChanged,
                onClear: () {
                  _searchController.clear();
                  itemProvider.clearSearch();
                },
              ),
            ),
            Expanded(
              child: _buildBody(context, itemProvider),
            ),
          ],
        ),
        floatingActionButton: _GradientFab(
          onPressed: () => showAddEditItemSheet(context),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ItemProvider provider) {
    final colors = context.appColors;

    if (provider.isInitialLoading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: colors.accentSolid,
        ),
      );
    }

    if (provider.items.isEmpty) {
      if (provider.searchQuery.isNotEmpty) {
        return _EmptySearchState(
          query: provider.searchQuery,
          onQuickAdd: () => showAddEditItemSheet(
            context,
            initialName: provider.searchQuery,
          ),
        );
      }
      return const _EmptyInventoryState();
    }

    final itemCount = provider.items.length + (provider.hasMore ? 1 : 0);

    return RefreshIndicator(
      color: colors.accentSolid,
      onRefresh: provider.loadInitial,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          if (index >= provider.items.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: provider.isLoadingMore
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: colors.accentSolid,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            );
          }

          final entry = provider.items[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ItemCard(
              itemWithPath: entry,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ItemDetailScreen(itemId: entry.item.id),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _GradientFab extends StatelessWidget {
  const _GradientFab({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        gradient: colors.accentGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colors.accentSolid.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: FloatingActionButton(
        onPressed: onPressed,
        backgroundColor: Colors.transparent,
        foregroundColor: colors.accentForeground,
        elevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.add_rounded, size: 28),
      ),
    );
  }
}

class _EmptyInventoryState extends StatelessWidget {
  const _EmptyInventoryState();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colors.chipBackground,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.inventory_2_outlined,
                size: 30,
                color: colors.chipText,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing tracked yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colors.primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap + to log where you kept an item.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: colors.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({
    required this.query,
    required this.onQuickAdd,
  });

  final String query;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 40,
              color: colors.secondaryText.withValues(alpha: 0.75),
            ),
            const SizedBox(height: 14),
            Text(
              "No items match '$query'",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.primaryText,
              ),
            ),
            const SizedBox(height: 16),
            Material(
              color: colors.chipBackground,
              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onQuickAdd,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    "Add '$query'",
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.chipText,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
