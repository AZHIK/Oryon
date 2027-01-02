/// A refund must survive restarts and reach the server, even when the sale
/// itself has not been sent yet.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:restaurant_pos/database/app_database.dart';
import 'package:restaurant_pos/database/local_profile_repository.dart';
import 'package:restaurant_pos/models/order.dart';
import 'package:restaurant_pos/providers/customer_api_provider.dart';
import 'package:restaurant_pos/providers/orders_provider.dart';
import 'package:restaurant_pos/providers/permissions_provider.dart';
import 'package:restaurant_pos/providers/pos_api_provider.dart';
import 'package:restaurant_pos/providers/sync_status_provider.dart';
import 'package:restaurant_pos/services/inventory_api_service.dart';
import 'package:restaurant_pos/services/pos_api_service.dart';
import 'package:restaurant_pos/sync/customer_sync_service.dart';
import 'package:restaurant_pos/sync/pending_sale_writer.dart';
import 'package:restaurant_pos/sync/pos_catalog_api.dart';
import 'package:restaurant_pos/sync/pos_sync_api.dart';
import 'package:restaurant_pos/sync/refund_sync_service.dart';
import 'package:restaurant_pos/sync/sales_sync_service.dart';
import 'package:restaurant_pos/sync/sync_dtos.dart';
import 'package:restaurant_pos/sync/sync_service.dart';

import 'test_helpers/fake_customer_sync_api.dart';
import 'test_helpers/test_container.dart';

/// A small stand-in for POS Service: it keeps sales and refunds them.
class _Server extends PosCatalogApi implements PosSyncApi, PosApiService {
  bool online = true;
  int? refuseWith;
  final sales = <String, PendingSaleDto>{};
  final refunds = <String, String>{};
  final actionIds = <String>[];

  void _connect() {
    if (!online) throw PosApiException('offline');
  }

  @override
  Future<SyncBatchResult> syncSales(List<PendingSaleDto> batch) async {
    _connect();
    for (final sale in batch) {
      sales[sale.clientSaleId] = sale;
    }
    return SyncBatchResult(
      results: [
        for (final s in batch)
          SyncRowResult(clientSaleId: s.clientSaleId, status: 'created'),
      ],
    );
  }

  @override
  Future<void> voidOrRefund({
    required String businessId,
    required String saleId,
    required String clientActionId,
    required String newStatus,
    required String reason,
  }) async {
    actionIds.add(clientActionId);
    _connect();
    if (refuseWith != null) throw PosApiException('refused', refuseWith);
    refunds[saleId] = newStatus;
  }

  @override
  Future<String> registerTill({
    required String businessId,
    required String deviceId,
  }) async => 'A';

  @override
  Future<List<SaleDto>> fetchSales({required String storeId}) async {
    _connect();
    return [
      for (final sale in sales.values)
        SaleDto(
          id: 'srv-${sale.clientSaleId}',
          businessId: 'biz-1',
          storeId: storeId,
          clientSaleId: sale.clientSaleId,
          status: refunds['srv-${sale.clientSaleId}'] ?? 'completed',
          subtotal: Decimal.fromInt(5000),
          discountAmount: Decimal.zero,
          taxAmount: Decimal.zero,
          total: Decimal.fromInt(5000),
          paymentMethod: 'cash',
          occurredAt: sale.occurredAt,
          syncedAt: sale.occurredAt,
          createdAt: sale.occurredAt,
        ),
    ];
  }

  @override
  Future<List<SaleLineItemDto>> fetchSaleLineItems({
    required String saleId,
  }) async => const [];
}

/// Serves [total] rows, at most 100 a request, like Inventory Service.
class _PagedAdapter implements HttpClientAdapter {
  _PagedAdapter(this.total);

  final int total;
  final queries = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    queries.add(options.queryParameters);
    final offset = options.queryParameters['offset'] as int;
    final limit = options.queryParameters['limit'] as int;
    expect(limit, lessThanOrEqualTo(100));
    final rows = [
      for (var i = offset; i < total && i < offset + limit; i++)
        {
          'id': 'r$i',
          'business_id': 'biz-1',
          'recipe_id': 'recipe',
          'recipe_name': 'Pilau',
          'name': 'Recipe $i',
          'store_id': 'store-1',
          'status': 'pending',
          'target_yield_quantity': '1',
          'target_output_quantity': '1',
          'sellable_item_id': 'item-1',
          'sellable_item_name': 'Pilau',
          'leading_component_item_id': 'rice',
          'leading_quantity_used': '1',
          'suggested_output_quantity': '1',
          'actual_output_quantity': '1',
          'yield_goal_quantity': '1',
          'occurred_at': '2027-01-01T10:00:00Z',
          'created_at': '2027-01-01T10:00:00Z',
          'updated_at': '2027-01-01T10:00:00Z',
          'components': const <dynamic>[],
          'ingredients': const <dynamic>[],
          'lines': const <dynamic>[],
        },
    ];
    return ResponseBody.fromString(
      jsonEncode(rows),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late AppDatabase db;
  late _Server server;
  final now = DateTime(2027, 1, 2, 12);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _Server();
    await db
        .into(db.cachedItems)
        .insert(
          CachedItemsCompanion.insert(
            id: 'item-1',
            businessId: 'biz-1',
            businessLocationId: 'store-1',
            name: 'Pilau',
            unitOfMeasure: 'unit',
            reorderThreshold: Decimal.zero,
            reorderQuantity: Decimal.zero,
            itemType: 'sellable',
            createdAtServer: now,
            updatedAtServer: now,
            lastSeenAt: now,
            lastSyncedAt: now,
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> ringUp(String id) => PendingSaleWriter(db).writeIfMappable(
    Order(
      id: id,
      lines: const [
        OrderLine(
          itemId: 'item-1',
          name: 'Pilau',
          emoji: '',
          unitPrice: 5000,
          quantity: 1,
        ),
      ],
      placedAt: now,
      paymentType: PaymentType.cash,
      status: OrderStatus.paid,
      taxRate: 0,
    ),
    storeId: 'store-1',
  );

  /// A fresh container on the same database is an app restart.
  Future<ProviderContainer> launch({bool allowed = true}) async {
    final sales = SalesSyncService(db: db, api: server);
    final c = newTestContainer(
      database: db,
      extraOverrides: [
        currentBusinessIdProvider.overrideWithValue('biz-1'),
        currentStoreIdProvider.overrideWithValue('store-1'),
        hasPermissionProvider.overrideWith((ref, code) => allowed),
        salesSyncServiceProvider.overrideWithValue(sales),
        posApiServiceProvider.overrideWithValue(server),
        customerSyncServiceProvider.overrideWithValue(
          CustomerSyncService(db: db, api: FakeCustomerSyncApi()),
        ),
        syncServiceProvider.overrideWithValue(
          SyncService(
            db: db,
            api: server,
            refunds: RefundSyncService(
              db: db,
              api: server,
              sales: sales,
              businessId: 'biz-1',
            ),
          ),
        ),
      ],
    );
    await c.read(ordersProvider.future);
    return c;
  }

  OrderStatus statusOf(ProviderContainer c) =>
      c.read(ordersListProvider).single.status;

  Future<RefundResult> refundOnly(ProviderContainer c) => c
      .read(ordersProvider.notifier)
      .refund(c.read(ordersListProvider).single, reason: 'Wrong order');

  test('refunding an unsent sale sends the sale, then the refund', () async {
    await ringUp('ORD-0001');
    final c = await launch();

    expect(await refundOnly(c), RefundResult.sent);

    expect(server.sales, hasLength(1));
    expect(server.refunds.values, ['refunded']);
    await c.read(ordersProvider.notifier).refresh();
    expect(statusOf(c), OrderStatus.refunded);
  });

  test('an offline refund survives a restart and is sent later', () async {
    await ringUp('ORD-0001');
    server.online = false;
    expect(await refundOnly(await launch()), RefundResult.queued);

    final restarted = await launch();
    expect(statusOf(restarted), OrderStatus.refunded);
    expect(server.refunds, isEmpty);

    server.online = true;
    await restarted.read(syncServiceProvider).syncNow();
    expect(server.refunds.values, ['refunded']);
    await restarted.read(syncServiceProvider).syncNow();
    expect(server.actionIds, hasLength(1), reason: 'sent once only');
  });

  test(
    'a retry reuses the same id, so money is never returned twice',
    () async {
      await ringUp('ORD-0001');
      final c = await launch();
      server.refuseWith = 503;
      expect(await refundOnly(c), RefundResult.queued);

      server.refuseWith = null;
      await c.read(syncServiceProvider).syncNow();
      expect(server.actionIds.length, greaterThan(1));
      expect(server.actionIds.toSet(), hasLength(1));
    },
  );

  test('a refused refund says so and the sale stays paid', () async {
    await ringUp('ORD-0001');
    final c = await launch();
    server.refuseWith = 403;

    await expectLater(refundOnly(c), throwsA(isA<PosApiException>()));
    expect(statusOf(c), OrderStatus.paid);
  });

  test('staff without permission cannot queue a refund', () async {
    await ringUp('ORD-0001');
    server.online = false;
    final c = await launch(allowed: false);

    await expectLater(refundOnly(c), throwsA(isA<PosApiException>()));
    expect(await db.select(db.pendingVoidsRefunds).get(), isEmpty);
    expect(statusOf(c), OrderStatus.paid);
  });

  test('two sales with one ticket number: only the chosen one', () async {
    await ringUp('ORD-0001');
    await ringUp('ORD-0001');
    final c = await launch();
    final chosen = c.read(ordersListProvider).last;

    await c.read(ordersProvider.notifier).refund(chosen, reason: 'Mistake');

    expect(server.refunds.keys, ['srv-${chosen.clientSaleId}']);
    final refunded = c
        .read(ordersListProvider)
        .where((o) => o.status == OrderStatus.refunded);
    expect(refunded.single.clientSaleId, chosen.clientSaleId);
  });

  test('wiping the device works with a refund waiting', () async {
    await ringUp('ORD-0001');
    server.online = false;
    await refundOnly(await launch());

    await LocalProfileRepository(db).wipeAllLocalData();
    expect(await db.select(db.pendingSales).get(), isEmpty);
  });

  test('recipes, production history and runs load past 100', () async {
    for (final total in [0, 100, 250]) {
      final adapter = _PagedAdapter(total);
      final api = InventoryApiService(
        dio: Dio(BaseOptions(baseUrl: 'http://test'))
          ..httpClientAdapter = adapter,
      );
      expect(await api.fetchRecipes(businessId: 'biz-1'), hasLength(total));
      expect(await api.fetchRuns(businessId: 'biz-1'), hasLength(total));
      adapter.queries.clear();
      final events = await api.fetchProductionEvents(
        businessId: 'biz-1',
        from: DateTime(2027),
      );
      expect(events.map((e) => e.id).toSet(), hasLength(total));
      // Every page keeps the date filter.
      expect(adapter.queries.every((q) => q['from'] == '2027-01-01'), isTrue);
    }
  });
}
