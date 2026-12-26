/// Core domain models for ItemTracker.
library;

/// Represents a single stored object or container in SQLite.
/// Every item can simultaneously live inside a parent container (`parentId`)
/// and act as a container for other items.
class Item {
  const Item({
    required this.id,
    required this.name,
    this.parentId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? parentId;
  final String createdAt;
  final String updatedAt;

  factory Item.fromMap(Map<String, Object?> map) {
    return Item(
      id: map['id']! as String,
      name: map['name']! as String,
      parentId: map['parent_id'] as String?,
      createdAt: map['created_at']! as String,
      updatedAt: map['updated_at']! as String,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'parent_id': parentId,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  Item copyWith({
    String? id,
    String? name,
    String? parentId,
    bool clearParent = false,
    String? createdAt,
    String? updatedAt,
  }) {
    return Item(
      id: id ?? this.id,
      name: name ?? this.name,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Lightweight ancestor reference returned by the Recursive CTE breadcrumb query.
class BreadcrumbNode {
  const BreadcrumbNode({
    required this.id,
    required this.name,
  });

  final String id;
  final String name;

  factory BreadcrumbNode.fromMap(Map<String, Object?> map) {
    return BreadcrumbNode(
      id: map['id']! as String,
      name: map['name']! as String,
    );
  }
}

/// Item enriched with its resolved ancestor path and direct child count
/// for Home Screen cards and Detail Screen views.
class ItemWithPath {
  const ItemWithPath({
    required this.item,
    required this.ancestors,
    required this.childCount,
  });

  final Item item;

  /// Ordered from direct parent (index 0) up to the root container.
  final List<BreadcrumbNode> ancestors;

  /// Number of direct children currently stored inside this item.
  final int childCount;

  /// Formatted breadcrumb path for single-line cards, e.g.:
  /// `Blue Folder › Box 4 › Bedroom Loft` or `Top-level` when empty.
  String get breadcrumbPath {
    if (ancestors.isEmpty) return 'Top-level';
    return ancestors.map((node) => node.name).join(' › ');
  }

  /// Convenience getter for direct parent name if present.
  String? get directParentName =>
      ancestors.isEmpty ? null : ancestors.first.name;
}

/// Detailed payload for the Item Detail screen.
class ItemDetailData {
  const ItemDetailData({
    required this.item,
    required this.ancestors,
    required this.children,
  });

  final Item item;

  /// Ordered from direct parent (index 0) up to root container.
  final List<BreadcrumbNode> ancestors;

  /// Direct children inside this item, sorted alphabetically.
  final List<ItemWithPath> children;
}

/// Suggestion result for the "Where is it kept?" autocomplete input.
class ContainerSuggestion {
  const ContainerSuggestion({
    required this.id,
    required this.name,
  });

  final String id;
  final String name;

  factory ContainerSuggestion.fromMap(Map<String, Object?> map) {
    return ContainerSuggestion(
      id: map['id']! as String,
      name: map['name']! as String,
    );
  }
}
