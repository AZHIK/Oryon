/// Sends refunds and voids queued for sales that had not reached the server.
library;

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../services/pos_api_service.dart';
import 'sales_sync_service.dart';

/// Drains `PendingVoidsRefunds`. `SyncService` runs it after sending sales,
/// because a refund can only target a sale the server already has.
class RefundSyncService {
  RefundSyncService({
    required this._db,
    required this._api,
    required this._sales,
    required this._businessId,
  });

  final AppDatabase _db;
  final PosApiService _api;
  final SalesSyncService _sales;
  final String _businessId;

  String? lastError;

  Future<void> drain() async {
    lastError = null;
    final waiting =
        await (_db.select(_db.pendingVoidsRefunds)
              ..where((row) => row.syncStatus.equals('pending'))
              ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]))
            .get();
    if (waiting.isEmpty) return;

    final pulledStores = <String>{};
    for (final refund in waiting) {
      final sale = await (_db.select(
        _db.pendingSales,
      )..where((row) => row.clientSaleId.equals(refund.saleId))).getSingle();
      // The sale goes first. If it is still waiting, so is its refund.
      if (sale.syncStatus != 'synced') continue;

      var serverId = await _serverIdOf(refund.saleId);
      if (serverId == null && pulledStores.add(sale.storeId)) {
        await _sales.syncSales(storeId: sale.storeId);
        serverId = await _serverIdOf(refund.saleId);
      }
      if (serverId == null) continue;

      try {
        await _api.voidOrRefund(
          businessId: _businessId,
          saleId: serverId,
          // The same id on every attempt, so a retry never refunds twice.
          clientActionId: refund.clientActionId,
          newStatus: refund.newStatus,
          reason: refund.reason,
        );
        await _finish(refund, 'synced');
      } on PosApiException catch (e) {
        final code = e.statusCode;
        if (code == 409) {
          // Already refunded or voided, for example from another device.
          await _finish(refund, 'synced');
        } else if (code == 403 || code == 404 || code == 422) {
          lastError = e.message;
          await _finish(refund, 'failed', error: e.message);
        } else {
          // Offline, signed out or a server fault: keep it and try later.
          lastError = e.message;
          await (_db.update(
            _db.pendingVoidsRefunds,
          )..where((row) => row.id.equals(refund.id))).write(
            PendingVoidsRefundsCompanion(
              syncError: Value(e.message),
              syncAttemptCount: Value(refund.syncAttemptCount + 1),
              lastAttemptAt: Value(DateTime.now()),
            ),
          );
          return;
        }
      }
    }
  }

  Future<String?> _serverIdOf(String clientSaleId) async {
    final sale = await (_db.select(
      _db.cachedSales,
    )..where((row) => row.clientSaleId.equals(clientSaleId))).getSingleOrNull();
    return sale?.id;
  }

  Future<void> _finish(
    PendingVoidsRefund refund,
    String status, {
    String? error,
  }) {
    final now = DateTime.now();
    return (_db.update(
      _db.pendingVoidsRefunds,
    )..where((row) => row.id.equals(refund.id))).write(
      PendingVoidsRefundsCompanion(
        syncStatus: Value(status),
        syncError: Value(error),
        syncAttemptCount: Value(refund.syncAttemptCount + 1),
        lastAttemptAt: Value(now),
        syncedAt: Value(status == 'synced' ? now : null),
      ),
    );
  }
}
