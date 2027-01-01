import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/inventory_item.dart';
import '../../constants/app_strings.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_movement.dart';
import '../../theme/app_theme.dart';
import '../../theme/breakpoints.dart';
import '../../utils/formatters.dart';
import '../../widgets/labeled_form_field.dart';
import '../../widgets/responsive_form_dialog.dart';
import '../../widgets/selectable_option_card.dart';
import 'stock_dialog_shared.dart';
import '../../widgets/toast.dart';

/// Why stock is being corrected.
///
/// A restock is a genuinely different event from a recount, so the reason
/// decides which [StockMovementType] the ledger records — otherwise every
/// delivery would file itself under "Adjustment" and the history would lose the
/// distinction the moment it was written.
enum AdjustReason {
  restock('adjustReasonAdd', 'Restock', StockMovementType.restock),
  recount('adjustReasonRecount', 'Recount / correction', StockMovementType.adjustment),
  damaged('adjustReasonDamaged', 'Damaged', StockMovementType.adjustment),
  other('adjustReasonOther', 'Other', StockMovementType.adjustment);

  const AdjustReason(this.labelKey, this.labelDefault, this.movementType);
  final String labelKey;
  final String labelDefault;
  final StockMovementType movementType;
  String get label => L10n.t(labelKey, labelDefault);
}

/// Opens the stock adjustment dialog for [item].
Future<void> showStockAdjustDialog(BuildContext context, InventoryItem item) {
  return showResponsiveFormDialog<void>(
    context,
    builder: (_) => StockAdjustDialog(item: item),
  );
}

class StockAdjustDialog extends ConsumerStatefulWidget {
  const StockAdjustDialog({super.key, required this.item});

  final InventoryItem item;

  @override
  ConsumerState<StockAdjustDialog> createState() => _StockAdjustDialogState();
}

class _StockAdjustDialogState extends ConsumerState<StockAdjustDialog> {
  final _quantity = TextEditingController();
  final _notes = TextEditingController();

  bool _adding = true;
  AdjustReason _reason = AdjustReason.restock;
  bool _submitting = false;

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  double? get _amount => parseQuantity(_quantity.text);

  double get _delta => _adding ? (_amount ?? 0) : -(_amount ?? 0);

  double get _newLevel => (widget.item.stock + _delta).clamp(0, double.infinity);

  /// Removing more than is on the shelf is a data-entry mistake, not a
  /// negative stock level. The provider would clamp it silently; catching it
  /// here means the user finds out before the ledger records a number they
  /// did not intend.
  String? get _error {
    final amount = _amount;
    if (amount == null) return null;
    if (amount == 0) return AppStrings.amountPositive;
    if (!_adding && amount > widget.item.stock) {
      return AppStrings.onlyInStock(
        Fmt.quantity(widget.item.stock),
        widget.item.unit,
      );
    }
    return null;
  }

  bool get _canSubmit =>
      !_submitting && _amount != null && _amount! > 0 && _error == null;

  Future<void> _submit() async {
    final note = _notes.text.trim();
    final newLevelLabel = AppStrings.newLevelLabel(
      Fmt.quantity(_newLevel),
      widget.item.unit,
    );

    setState(() => _submitting = true);
    try {
      await applyAdjustment(
        ref: ref,
        item: widget.item,
        delta: _delta,
        type: _reason.movementType,
        reason: note.isEmpty
            ? _reason.label
            : AppStrings.adjustReasonWith(_reason.label, note),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      Toast.success(AppStrings.adjustedTo(widget.item.name, newLevelLabel));
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      Toast.danger(AppStrings.adjustFailed(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return ResponsiveFormDialog(
      title: AppStrings.adjustStock,
      width: kStockDialogWidth,
      actions: [
        OutlinedButton(
          key: StockDialogKeys.cancel,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppStrings.cancel),
        ),
        FilledButton(
          key: StockDialogKeys.submit,
          onPressed: _canSubmit ? _submit : null,
          child: Text(AppStrings.confirmAdjustment),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockItemContext(item: item),
          const SizedBox(height: Insets.xl),

          LabeledFormField(
            label: AppStrings.adjustType,
            isRequired: true,
            child: SelectableOptionGrid(
              perRow: 2,
              children: [
                SelectableOptionCard(
                  label: AppStrings.addStockOption,
                  subtitle: AppStrings.deliveryOrFound,
                  icon: Icons.add_circle_outline_rounded,
                  selected: _adding,
                  onTap: () => setState(() => _adding = true),
                ),
                SelectableOptionCard(
                  label: AppStrings.removeStockOption,
                  subtitle: AppStrings.correctionOrLoss,
                  icon: Icons.remove_circle_outline_rounded,
                  selected: !_adding,
                  onTap: () => setState(() => _adding = false),
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.lg),

          StockQuantityField(
            controller: _quantity,
            item: item,
            errorText: _error,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Insets.md),

          StockPreviewLine(
            label: AppStrings.newStockLevel,
            value: '${Fmt.quantity(_newLevel)} ${item.unit}',
            tone: _delta == 0
                ? null
                : (_delta > 0
                      ? context.semantic.success
                      : context.semantic.warning),
            icon: _delta >= 0
                ? Icons.trending_up_rounded
                : Icons.trending_down_rounded,
          ),
          const SizedBox(height: Insets.lg),

          LabeledFormField(
            label: AppStrings.reasonLabel,
            isRequired: true,
            child: DropdownButtonFormField<AdjustReason>(
              key: StockDialogKeys.reason,
              initialValue: _reason,
              isExpanded: true,
              items: [
                for (final reason in AdjustReason.values)
                  DropdownMenuItem(
                    value: reason,
                    child: Text(
                      reason.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _reason = value ?? _reason),
            ),
          ),
          const SizedBox(height: Insets.lg),

          StockNotesField(
            controller: _notes,
            hint: AppStrings.adjustNotesHint,
          ),
        ],
      ),
    );
  }
}
