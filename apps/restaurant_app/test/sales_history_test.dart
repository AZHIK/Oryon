/// Sales must stay in the ledger across restarts, whether or not they have
/// reached the server.
library;

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:restaurant_pos/database/app_database.dart';
import 'package:restaurant_pos/models/order.dart';
import 'package:restaurant_pos/providers/orders_provider.dart';
import 'package:restaurant_pos/providers/permissions_provider.dart';
import 'package:restaurant_pos/providers/pos_api_provider.dart';
import 'package:restaurant_pos/sync/fake_pos_catalog_api.dart';
import 'package:restaurant_pos/sync/pending_sale_writer.dart';
import 'package:restaurant_pos/sync/pos_catalog_api.dart';
import 'package:restaurant_pos/sync/sales_sync_service.dart';
import 'package:restaurant_pos/sync/sync_service.dart';
import 'package:restaurant_pos/utils/date_range.dart';
import 'package:restaurant_pos/utils/order_number.dart';

import 'test_helpers/fake_sync_api.dart';
import 'test_helpers/test_container.dart';

class _FlakyLinesApi extends FakePosCatalogApi {
  _FlakyLinesApi({super.overrideSales, super.overrideLineItems});

  final failing = <String>{};

  @override
  Future<List<SaleLineItemDto>> fetchSaleLineItems({required String saleId}) {
    if (failing.contains(saleId)) throw Exception('timeout');
    return super.fetchSaleLineItems(saleId: saleId);
  }
}

void main() {
  late AppDatabase db;
  final now = DateTime.now();
  final yesterday = DateTime(now.year, now.month, now.day - 1, 19, 30);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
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

  Order sale(String id, DateTime at) => Order(
    id: id,
    lines: const [
      OrderLine(
        itemId: 'item-1',
        name: 'Pilau',
        emoji: '',
        unitPrice: 5000,
        quantity: 2,
      ),
    ],
    placedAt: at,
    paymentType: PaymentType.cash,
    status: OrderStatus.paid,
    taxRate: 0.18,
    discountRate: 0.1,
    amountTendered: 20000,
  );

  SaleDto serverSale(String id, DateTime at, {String? clientSaleId}) => SaleDto(
    id: id,
    businessId: 'biz-1',
    storeId: 'store-1',
    clientSaleId: clientSaleId ?? 'client-$id',
    status: 'completed',
    subtotal: Decimal.fromInt(10000),
    discountAmount: Decimal.zero,
    taxAmount: Decimal.zero,
    total: Decimal.fromInt(10000),
    paymentMethod: 'cash',
    occurredAt: at,
    syncedAt: at,
    createdAt: at,
  );

  SaleLineItemDto line(String saleId) => SaleLineItemDto(
    id: 'line-$saleId',
    saleId: saleId,
    itemId: 'item-1',
    quantity: Decimal.fromInt(2),
    unitPrice: Decimal.fromInt(5000),
    discountAmount: Decimal.zero,
    lineTotal: Decimal.fromInt(10000),
  );

  /// A fresh container on the same database is an app restart.
  Future<ProviderContainer> launch([PosCatalogApi? api]) async {
    final c = newTestContainer(
      database: db,
      extraOverrides: [
        currentBusinessIdProvider.overrideWithValue('biz-1'),
        currentStoreIdProvider.overrideWithValue('store-1'),
        salesSyncServiceProvider.overrideWithValue(
          SalesSyncService(db: db, api: api ?? FakePosCatalogApi()),
        ),
      ],
    );
    await c.read(ordersProvider.future);
    return c;
  }

  test("yesterday's unsent sale is in the table after a restart", () async {
    final placed = sale('ORD-0007', yesterday);
    await PendingSaleWriter(db).writeIfMappable(placed, storeId: 'store-1');

    final c = await launch();
    final row = c.read(filteredOrdersProvider).single;

    expect(row.id, 'ORD-0007');
    expect(row.placedAt, yesterday);
    expect(row.lines.single.name, 'Pilau');
    expect(row.total, closeTo(placed.total, 0.01));
    expect(row.amountTendered, 20000);
    // Its ticket number must not be handed out a second time.
    expect(nextOrderId(c.read(ordersListProvider)), 'ORD-0008');
  });

  test('a sale refused by the server is still listed', () async {
    await PendingSaleWriter(
      db,
    ).writeIfMappable(sale('ORD-0001', yesterday), storeId: 'store-1');
    await SyncService(
      db: db,
      api: FakeSyncApi(alwaysSucceed: false, alwaysFail: true),
    ).syncNow();

    final c = await launch();
    expect(c.read(filteredOrdersProvider).single.id, 'ORD-0001');
  });

  test('a sent sale is listed once, newest first', () async {
    final writer = PendingSaleWriter(db);
    await writer.writeIfMappable(
      sale('ORD-0001', yesterday),
      storeId: 'store-1',
    );
    await writer.writeIfMappable(sale('ORD-0002', now), storeId: 'store-1');
    final first = (await db.select(db.pendingSales).get()).first;
    final api = FakePosCatalogApi(
      overrideSales: [
        serverSale('s1', yesterday, clientSaleId: first.clientSaleId),
      ],
      overrideLineItems: {
        's1': [line('s1')],
      },
    );
    await SalesSyncService(db: db, api: api).syncSales(storeId: 'store-1');

    final c = await launch(api);
    expect(
      [for (final o in c.read(filteredOrdersProvider)) o.id],
      ['ORD-0002', 'ORD-0001'],
    );
  });

  test('a sale interrupted while sending is sent on the next launch', () async {
    await PendingSaleWriter(
      db,
    ).writeIfMappable(sale('ORD-0001', yesterday), storeId: 'store-1');
    await db
        .update(db.pendingSales)
        .write(const PendingSalesCompanion(syncStatus: Value('syncing')));

    final api = FakeSyncApi();
    await SyncService(db: db, api: api).syncNow();

    expect(api.capturedBatches.single, hasLength(1));
    expect(
      (await db.select(db.pendingSales).get()).single.syncStatus,
      'synced',
    );
  });

  test('one sale failing to load its items does not hide older ones', () async {
    final api = _FlakyLinesApi(
      overrideSales: [serverSale('new', now), serverSale('old', yesterday)],
      overrideLineItems: {
        'new': [line('new')],
        'old': [line('old')],
      },
    )..failing.add('new');
    final service = SalesSyncService(db: db, api: api);

    await service.syncSales(storeId: 'store-1');
    expect(await db.select(db.cachedSales).get(), hasLength(2));
    expect(
      (await db.select(db.cachedSaleLineItems).get()).single.saleId,
      'old',
    );

    api.failing.clear();
    await service.syncSales(storeId: 'store-1');
    expect(await db.select(db.cachedSaleLineItems).get(), hasLength(2));
    expect(service.lastSyncError, isNull);
  });

  test('a date range includes all of its last day', () {
    final range = DateTimeRange(
      start: DateTime(2027, 1, 1),
      end: DateTime(2027, 1, 2),
    );
    expect(isWithinDays(range, DateTime(2027, 1, 2, 23, 59)), isTrue);
    expect(isWithinDays(range, DateTime(2027, 1, 1)), isTrue);
    expect(isWithinDays(range, DateTime(2027, 1, 3)), isFalse);
    expect(isWithinDays(range, DateTime(2026, 12, 31, 23)), isFalse);
  });
}
