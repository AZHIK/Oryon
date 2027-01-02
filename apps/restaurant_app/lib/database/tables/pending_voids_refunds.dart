/// Void/refund requests waiting to be sent.
///
/// `PendingVoidsRefunds` follows the same outbox shape as `PendingSales`:
/// an autoincrement local `id` plus a client-generated `clientActionId`
/// idempotency key. Rows are immutable once created; only the sync
/// bookkeeping columns change locally.
///
/// POS Service's void/refund endpoint (`POST .../sales/{sale_id}/void-or-refund`)
/// accepts a `client_action_id` idempotency key, exactly matching this
/// table's `clientActionId`. A sale the app already knows the server id of is
/// refunded with a direct online call (`PosApiService.voidOrRefund`); any
/// other sale is queued here and sent by `RefundSyncService`, after the sale.
///
/// `saleId` references `PendingSales.clientSaleId` (not the local
/// autoincrement `id`), the one id the till and the server share.
library;

import 'package:drift/drift.dart';
import 'pending_sales.dart';

/// Void/refund requests waiting to be sent.
class PendingVoidsRefunds extends Table {
  /// Local row ID (autoincrement).
  IntColumn get id => integer().autoIncrement()();

  /// Client-side idempotency key (UUID v4, unique).
  TextColumn get clientActionId => text().unique()();

  /// The sale this action applies to.
  TextColumn get saleId => text().references(PendingSales, #clientSaleId)();

  /// Requested new status: `voided` or `refunded`.
  TextColumn get newStatus => text()(); // voided|refunded

  /// Reason for the void/refund.
  TextColumn get reason => text()();

  /// Staff member who performed the action.
  /// Soft-references `LocalUserProfiles.id` without an FK constraint: a
  /// profile that is later remotely revoked and deleted should not block
  /// or cascade-delete a historical void/refund record.
  TextColumn get actorUserId => text()();

  /// When the void/refund occurred (device time, UTC).
  DateTimeColumn get occurredAt => dateTime()();

  /// Local sync state: `pending`, `syncing`, `failed`, `synced`.
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  /// Error message from the last sync attempt, if any.
  TextColumn get syncError => text().nullable()();

  /// Number of times this action has been attempted.
  IntColumn get syncAttemptCount => integer().withDefault(const Constant(0))();

  /// Timestamp of the last sync attempt.
  DateTimeColumn get lastAttemptAt => dateTime().nullable()();

  /// When the action was successfully synced to the backend.
  DateTimeColumn get syncedAt => dateTime().nullable()();

  /// Local row creation timestamp.
  DateTimeColumn get createdAt => dateTime()();
}
