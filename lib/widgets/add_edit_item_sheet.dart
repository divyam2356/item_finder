import 'dart:async';

import 'package:item_tracker/data/database_helper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:item_tracker/models/item_model.dart';
import 'package:item_tracker/providers/item_provider.dart';
import 'package:item_tracker/theme/app_colors_extension.dart';
import 'package:item_tracker/theme/app_theme.dart';
import 'package:provider/provider.dart';

/// Opens the Add / Edit bottom sheet with keyboard-safe padding and transparent
/// outer background so the rounded 24px top sheet corners render cleanly.
Future<Item?> showAddEditItemSheet(
  BuildContext context, {
  Item? existingItem,
  String? initialName,
  String? initialParentName,
  String? initialParentId,
}) {
  return showModalBottomSheet<Item>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AddEditItemSheet(
      existingItem: existingItem,
      initialName: initialName,
      initialParentName: initialParentName,
      initialParentId: initialParentId,
    ),
  );
}

class AddEditItemSheet extends StatefulWidget {
  const AddEditItemSheet({
    super.key,
    this.existingItem,
    this.initialName,
    this.initialParentName,
    this.initialParentId,
  });

  final Item? existingItem;
  final String? initialName;
  final String? initialParentName;
  final String? initialParentId;

  @override
  State<AddEditItemSheet> createState() => _AddEditItemSheetState();
}

class _AddEditItemSheetState extends State<AddEditItemSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _parentController;
  final FocusNode _parentFocusNode = FocusNode();

  String? _selectedParentId;
  List<ContainerSuggestion> _suggestions = const [];
  bool _exactMatchExists = true;
  bool _showSuggestions = false;
  bool _isSaving = false;
  String? _errorMessage;
  Timer? _queryDebounce;

  bool get _isEditing => widget.existingItem != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.existingItem?.name ?? widget.initialName ?? '',
    );
    _parentController = TextEditingController(
      text: widget.initialParentName ?? '',
    );
    _selectedParentId = widget.initialParentId ?? widget.existingItem?.parentId;

    _parentFocusNode.addListener(_onParentFocusChanged);
    _evaluateParentInput(_parentController.text, showDropdown: false);
  }

  @override
  void dispose() {
    _queryDebounce?.cancel();
    _parentFocusNode.removeListener(_onParentFocusChanged);
    _parentFocusNode.dispose();
    _nameController.dispose();
    _parentController.dispose();
    super.dispose();
  }

  void _onParentFocusChanged() {
    if (!mounted) return;
    if (_parentFocusNode.hasFocus) {
      _evaluateParentInput(_parentController.text, showDropdown: true);
    } else {
      setState(() => _showSuggestions = false);
    }
  }

  void _onParentTextChanged(String value) {
    _selectedParentId = null;
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
    _queryDebounce?.cancel();
    _queryDebounce = Timer(const Duration(milliseconds: 120), () {
      _evaluateParentInput(value, showDropdown: _parentFocusNode.hasFocus);
    });
  }

  Future<void> _evaluateParentInput(
    String rawText, {
    required bool showDropdown,
  }) async {
    final db = context.read<ItemProvider>().databaseHelper;
    final clean = rawText.trim();
    final excludeId = widget.existingItem?.id;

    final results = await Future.wait([
      db.searchContainerSuggestions(clean, excludeItemId: excludeId, limit: 6),
      if (clean.isNotEmpty)
        db.containerExistsByName(clean)
      else
        Future.value(true),
    ]);

    if (!mounted) return;
    final suggestions = results[0] as List<ContainerSuggestion>;
    final exists = results[1] as bool;

    setState(() {
      _suggestions = suggestions;
      _exactMatchExists = exists;
      _showSuggestions = showDropdown && suggestions.isNotEmpty;
    });
  }

  void _selectSuggestion(ContainerSuggestion suggestion) {
    _parentController.text = suggestion.name;
    _parentController.selection = TextSelection.fromPosition(
      TextPosition(offset: suggestion.name.length),
    );
    setState(() {
      _selectedParentId = suggestion.id;
      _exactMatchExists = true;
      _showSuggestions = false;
      _errorMessage = null;
    });
  }

  void _clearParentField() {
    _parentController.clear();
    setState(() {
      _selectedParentId = null;
      _exactMatchExists = true;
      _errorMessage = null;
    });
    _evaluateParentInput('', showDropdown: _parentFocusNode.hasFocus);
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final provider = context.read<ItemProvider>();
      final saved = await provider.saveItem(
        id: widget.existingItem?.id,
        name: _nameController.text,
        parentNameInput: _parentController.text,
        explicitParentId: _selectedParentId,
      );
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
    } on CircularReferenceException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.message;
          _isSaving = false;
        });
      }
    } on EmptyItemNameException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.message;
          _isSaving = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not save item: $e';
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final viewInsetsBottom = MediaQuery.of(context).viewInsets.bottom;
    final typedParent = _parentController.text.trim();
    final showAutoCreateHint = typedParent.isNotEmpty && !_exactMatchExists;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: Container(
        decoration: BoxDecoration(
          color: colors.bottomSheetSurface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppTheme.bottomSheetTopRadius),
          ),
          border: Border(
            top: BorderSide(color: colors.cardBorder, width: 1),
            left: BorderSide(color: colors.cardBorder, width: 1),
            right: BorderSide(color: colors.cardBorder, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.cardBorder,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _isEditing ? 'Edit Item' : 'Add Item',
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: colors.primaryText,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Item Name',
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameController,
                    autofocus: !_isEditing,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: colors.primaryText,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'e.g., Warranty Papers, Mattress, Box 4',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter an item name.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Where is it kept? (optional)',
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _parentController,
                    focusNode: _parentFocusNode,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: _onParentTextChanged,
                    onSubmitted: (_) => _submit(),
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: colors.primaryText,
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g., Blue File, Carton 4 (leave blank for Top-level)',
                      prefixIcon: Icon(
                        Icons.inventory_2_outlined,
                        size: 19,
                        color: colors.secondaryText,
                      ),
                      suffixIcon: _parentController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Move to Top-level',
                              onPressed: _clearParentField,
                              icon: Icon(
                                Icons.close_rounded,
                                size: 19,
                                color: colors.secondaryText,
                              ),
                            )
                          : null,
                    ),
                  ),
                  if (showAutoCreateHint) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.chipBackground,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '+ Will auto-create container "$typedParent"',
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.chipText,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_showSuggestions && _suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 196),
                      decoration: BoxDecoration(
                        color: colors.cardSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.cardBorder, width: 1),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: colors.dividerColor,
                        ),
                        itemBuilder: (context, index) {
                          final suggestion = _suggestions[index];
                          return InkWell(
                            onTap: () => _selectSuggestion(suggestion),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.subdirectory_arrow_right_rounded,
                                    size: 16,
                                    color: colors.secondaryText,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      suggestion.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontFamily,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: colors.primaryText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.errorColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colors.errorColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: colors.errorColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.errorColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _GradientPrimaryButton(
                    label: _isEditing ? 'Update Item' : 'Save Item',
                    isLoading: _isSaving,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GradientPrimaryButton extends StatelessWidget {
  const _GradientPrimaryButton({
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Container(
      height: 50,
      decoration: BoxDecoration(
        gradient: colors.accentGradient,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          child: Center(
            child: isLoading
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colors.accentForeground,
                    ),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.accentForeground,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
