import 'package:material_ui/material_ui.dart';
import 'package:item_tracker/models/item_model.dart';
import 'package:item_tracker/providers/item_provider.dart';
import 'package:item_tracker/theme/app_colors_extension.dart';
import 'package:item_tracker/theme/app_theme.dart';
import 'package:item_tracker/widgets/add_edit_item_sheet.dart';
import 'package:item_tracker/widgets/item_card.dart';
import 'package:provider/provider.dart';

/// Detail view for an item or container showing tappable ancestor chips
/// ("Kept Inside") and drill-down direct children ("Items Inside This").
class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.itemId,
  });

  final String itemId;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  ItemDetailData? _detail;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    final db = context.read<ItemProvider>().databaseHelper;
    final detail = await db.getItemDetail(widget.itemId);
    if (!mounted) return;
    if (detail == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _detail = detail;
      _loading = false;
    });
  }

  Future<void> _editCurrentItem() async {
    final detail = _detail;
    if (detail == null) return;
    final directParent =
        detail.ancestors.isNotEmpty ? detail.ancestors.first : null;

    final updated = await showAddEditItemSheet(
      context,
      existingItem: detail.item,
      initialParentName: directParent?.name,
      initialParentId: directParent?.id,
    );
    if (updated != null && mounted) {
      await _loadDetail();
    }
  }

  Future<void> _addChildInsideHere() async {
    final detail = _detail;
    if (detail == null) return;

    final created = await showAddEditItemSheet(
      context,
      initialParentName: detail.item.name,
      initialParentId: detail.item.id,
    );
    if (created != null && mounted) {
      await _loadDetail();
    }
  }

  Future<void> _confirmAndDelete() async {
    final detail = _detail;
    if (detail == null) return;

    final provider = context.read<ItemProvider>();
    final childCount =
        await provider.databaseHelper.getDirectChildCount(detail.item.id);
    if (!mounted) return;

    final colors = context.appColors;
    final message = childCount > 0
        ? "'${detail.item.name}' contains $childCount item(s). Deleting it will keep those items safe and move them to Top-level."
        : "Delete '${detail.item.name}'? This action cannot be undone.";

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Item'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                color: colors.secondaryText,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Delete',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontWeight: FontWeight.w600,
                color: colors.errorColor,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await provider.deleteItem(detail.item.id);
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  void _openItemDetail(String targetId) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ItemDetailScreen(itemId: targetId),
          ),
        )
        .then((_) {
      if (mounted) {
        _loadDetail();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final detail = _detail;

    return Container(
      decoration: colors.scaffoldDecoration,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Item Details'),
          actions: detail == null
              ? null
              : [
                  IconButton(
                    tooltip: 'Edit item',
                    onPressed: _editCurrentItem,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete item',
                    onPressed: _confirmAndDelete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colors.errorColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
        ),
        body: _loading || detail == null
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: colors.accentSolid,
                ),
              )
            : RefreshIndicator(
                color: colors.accentSolid,
                onRefresh: _loadDetail,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    _HeaderCard(detail: detail),
                    const SizedBox(height: 18),
                    _LocationPathSection(
                      ancestors: detail.ancestors,
                      onAncestorTap: _openItemDetail,
                    ),
                    const SizedBox(height: 22),
                    _ContentsHeader(
                      childCount: detail.children.length,
                      onAddInside: _addChildInsideHere,
                    ),
                    const SizedBox(height: 10),
                    if (detail.children.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 20,
                        ),
                        decoration: BoxDecoration(
                          color: colors.cardSurface,
                          borderRadius:
                              BorderRadius.circular(AppTheme.cardRadius),
                          border: Border.all(color: colors.cardBorder),
                        ),
                        child: Text(
                          'Nothing stored inside ${detail.item.name} yet.',
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 14,
                            color: colors.secondaryText,
                          ),
                        ),
                      )
                    else
                      ...detail.children.map(
                        (child) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ItemCard(
                            itemWithPath: child,
                            onTap: () => _openItemDetail(child.item.id),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.detail});

  final ItemDetailData detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final count = detail.children.length;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.cardSurface,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: colors.cardBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            detail.item.name,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
              color: colors.primaryText,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: colors.chipBackground,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              count == 0
                  ? 'No nested items'
                  : '$count direct ${count == 1 ? 'item' : 'items'} inside',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.chipText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationPathSection extends StatelessWidget {
  const _LocationPathSection({
    required this.ancestors,
    required this.onAncestorTap,
  });

  final List<BreadcrumbNode> ancestors;
  final ValueChanged<String> onAncestorTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // Render root -> direct parent for natural containment reading in Detail view.
    final rootToParent = ancestors.reversed.toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Kept Inside',
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.secondaryText,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.cardSurface,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            border: Border.all(color: colors.cardBorder, width: 1),
          ),
          child: rootToParent.isEmpty
              ? Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 16,
                      color: colors.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Top-level / Not inside any container',
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 14,
                          color: colors.secondaryText,
                        ),
                      ),
                    ),
                  ],
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (var i = 0; i < rootToParent.length; i++) ...[
                      Material(
                        color: colors.chipBackground,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => onAncestorTap(rootToParent[i].id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Text(
                              rootToParent[i].name,
                              style: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.chipText,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (i < rootToParent.length - 1)
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 15,
                          color: colors.secondaryText,
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _ContentsHeader extends StatelessWidget {
  const _ContentsHeader({
    required this.childCount,
    required this.onAddInside,
  });

  final int childCount;
  final VoidCallback onAddInside;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Row(
      children: [
        Expanded(
          child: Text(
            'Items Inside This ($childCount)',
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.secondaryText,
            ),
          ),
        ),
        Material(
          color: colors.chipBackground,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onAddInside,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: colors.chipText,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Add item inside here',
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.chipText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
