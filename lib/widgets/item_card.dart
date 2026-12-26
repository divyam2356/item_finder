import 'package:material_ui/material_ui.dart';
import 'package:item_tracker/models/item_model.dart';
import 'package:item_tracker/theme/app_colors_extension.dart';
import 'package:item_tracker/theme/app_theme.dart';

/// Minimalist inventory card showing item name, single-line ancestor
/// breadcrumb, and an optional count chip when the item contains children.
class ItemCard extends StatelessWidget {
  const ItemCard({
    super.key,
    required this.itemWithPath,
    required this.onTap,
  });

  final ItemWithPath itemWithPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasAncestors = itemWithPath.ancestors.isNotEmpty;

    return Material(
      color: colors.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        side: BorderSide(color: colors.cardBorder, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: colors.accentSolid.withValues(alpha: 0.08),
        highlightColor: colors.accentSolid.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemWithPath.item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.primaryText,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          hasAncestors
                              ? Icons.inventory_2_outlined
                              : Icons.place_outlined,
                          size: 14,
                          color: colors.secondaryText,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            itemWithPath.breadcrumbPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: colors.secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (itemWithPath.childCount > 0) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.chipBackground,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${itemWithPath.childCount} inside',
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.chipText,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
