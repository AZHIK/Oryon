import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../constants/app_strings.dart';
import '../../models/order.dart';
import '../../providers/orders_provider.dart';
import '../../services/pos_api_service.dart';
import '../../theme/breakpoints.dart';
import '../../utils/dialog_helper.dart';
import '../toast.dart';

/// Refunds [order] and says what happened: done, saved for later, or refused.
Future<void> refundWithFeedback(
  WidgetRef ref,
  Order order, {
  required String reason,
}) async {
  try {
    final result = await ref
        .read(ordersProvider.notifier)
        .refund(order, reason: reason);
    switch (result) {
      case RefundResult.sent:
        Toast.success(AppStrings.orderRefunded(order.id));
      case RefundResult.queued:
        Toast.info(AppStrings.refundQueued(order.id));
    }
  } on PosApiException catch (e) {
    Toast.danger(
      AppStrings.refundFailed(order.id),
      // Without a status the server was never reached.
      detail: e.statusCode == null && order.serverSaleId != null
          ? AppStrings.refundNeedsInternet
          : e.message,
    );
  }
}

/// Confirms a refund and collects the reason in one step.
///
/// Returns the trimmed reason if confirmed, null if cancelled. The backend's
/// void/refund endpoint requires a non-empty reason
/// (`VoidRefundRequest.reason`), so the Refund button stays disabled until
/// one is typed — there is no way to confirm without it.
Future<String?> showRefundConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showAppDialog<String>(
    context: context,
    builder: (_) => _RefundConfirmDialog(title: title, message: message),
  );
}

class _RefundConfirmDialog extends StatefulWidget {
  const _RefundConfirmDialog({required this.title, required this.message});

  final String title;
  final String message;

  @override
  State<_RefundConfirmDialog> createState() => _RefundConfirmDialogState();
}

class _RefundConfirmDialogState extends State<_RefundConfirmDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: Insets.lg),
          TextField(
            controller: _reason,
            autofocus: true,
            decoration: InputDecoration(
              labelText: AppStrings.reasonLabel,
              hintText: AppStrings.refundWhyHint,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppStrings.cancel),
        ),
        FilledButton(
          onPressed: _reason.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_reason.text.trim()),
          child: Text(AppStrings.refundAction),
        ),
      ],
    );
  }
}
