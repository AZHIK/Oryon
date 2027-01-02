/// Order numbers: the same on every device, never shared by two sales.
library;

import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:restaurant_pos/database/app_database.dart';
import 'package:restaurant_pos/database/local_profile_repository.dart';
import 'package:restaurant_pos/models/order.dart';
import 'package:restaurant_pos/providers/orders_provider.dart';
import 'package:restaurant_pos/providers/permissions_provider.dart';
import 'package:restaurant_pos/providers/auth_provider.dart';
import 'package:restaurant_pos/providers/pos_api_provider.dart';
import 'package:restaurant_pos/providers/till_provider.dart';
import 'package:restaurant_pos/services/pos_api_service.dart';
import 'package:restaurant_pos/sync/fake_pos_catalog_api.dart';
import 'package:restaurant_pos/sync/pending_sale_writer.dart';
import 'package:restaurant_pos/sync/pos_catalog_api.dart';
import 'package:restaurant_pos/sync/sales_sync_service.dart';
import 'package:restaurant_pos/sync/sync_service.dart';
import 'package:restaurant_pos/utils/order_number.dart';

import 'test_helpers/fake_sync_api.dart';
import 'test_helpers/test_container.dart';

/// Gives out letters the way POS Service does.
class _Tills implements PosApiService {
  bool online = true;
  final letters = <String, String>{};

  @override
  Future<String> registerTill({
    required String businessId,
    required String deviceId,
  }) async {
    if (!online) throw PosApiException('offline');
    return letters.putIfAbsent(
      deviceId,
      () => String.fromCharCode(65 + letters.length),
    );
  }

  @override
  Future<void> voidOrRefund({
    required String businessId,
    required String saleId,
    required String clientActionId,
    required String newStatus,
    required String reason,
  }) async {}
}

class _SignedIn extends AuthNotifier {
  @override
  AuthContext build() => const AuthContext(accessToken: 'token');
}

Order _order(String id, {String? clientSaleId}) => Order(
  id: id,
  clientSaleId: clientSaleId,
  lines: const [
    OrderLine(
      itemId: 'item-1',
      name: 'Pilau',
      emoji: '',
      unitPrice: 5000,
      quantity: 1,
    ),
  ],
  placedAt: DateTime(2027, 1, 2, 12),
  paymentType: PaymentType.cash,
  status: OrderStatus.paid,
  taxRate: 0,
);

Future<AppDatabase> _device() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final now = DateTime(2027);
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
  await LocalProfileRepository(db).provisionDevice(
    businessId: 'biz-1',
    businessLocationId: 'store-1',
    businessName: 'Olive',
  );
  return db;
}

ProviderContainer _launch(AppDatabase db, _Tills tills, {PosCatalogApi? api}) =>
    newTestContainer(
      database: db,
      extraOverrides: [
        authProvider.overrideWith(_SignedIn.new),
        currentBusinessIdProvider.overrideWithValue('biz-1'),
        currentStoreIdProvider.overrideWithValue('store-1'),
        posApiServiceProvider.overrideWithValue(tills),
        salesSyncServiceProvider.overrideWithValue(
          SalesSyncService(db: db, api: api ?? FakePosCatalogApi()),
        ),
      ],
    );

void main() {
  group('nextOrderId', () {
    test('continues after this device and after old numbers', () {
      final orders = [
        _order('ORD-0041'),
        _order('ORD-A-0042'),
        _order('ORD-B-0900'),
      ];
      expect(nextOrderId(orders, letter: 'A'), 'ORD-A-0043');
      expect(nextOrderId(orders, letter: 'B'), 'ORD-B-0901');
      expect(nextOrderId(orders), 'ORD-0042');
      expect(nextOrderId(const [], letter: 'AA'), 'ORD-AA-0001');
    });

    test('a UUID or short code never changes the next number', () {
      const uuid = '48291305-1111-4111-8111-482913056127';
      final orders = [
        _order('ORD-A-0007'),
        _order(uuid),
        _order(shortOrderCode(uuid), clientSaleId: uuid),
      ];
      expect(shortOrderCode(uuid), 'ORD-482913');
      expect(nextOrderId(orders, letter: 'A'), 'ORD-A-0008');
    });
  });

  test('the receipt number keeps the letter', () {
    expect(_order('ORD-A-0042').receiptSuffix, 'A-0042');
    expect(_order('ORD-0042').receiptSuffix, '0042');
    expect(_order('ORD-3F9A2C').receiptSuffix, '3F9A2C');
  });

  test('two devices get different letters and keep them offline', () async {
    final tills = _Tills();
    final first = await _device();
    final second = await _device();

    expect(await _launch(first, tills).read(tillLetterProvider.future), 'A');
    expect(await _launch(second, tills).read(tillLetterProvider.future), 'B');

    tills.online = false;
    expect(await _launch(second, tills).read(tillLetterProvider.future), 'B');
  });

  test('a device offline at first gets one letter once online', () async {
    final tills = _Tills()..online = false;
    final db = await _device();
    expect(await _launch(db, tills).read(tillLetterProvider.future), isNull);

    tills.online = true;
    expect(await _launch(db, tills).read(tillLetterProvider.future), 'A');
    expect(tills.letters, hasLength(1));
    // Signing in to the same business again must not lose it.
    await LocalProfileRepository(db).provisionDevice(
      businessId: 'biz-1',
      businessLocationId: 'store-2',
      businessName: 'Olive',
    );
    expect(await _launch(db, tills).read(tillLetterProvider.future), 'A');
  });

  test('a sale has the same number on both devices', () async {
    final db = await _device();
    await PendingSaleWriter(db).writeIfMappable(
      _order(
        'ORD-A-0042',
        clientSaleId: '3f9a2c00-0000-4000-8000-000000000001',
      ),
      storeId: 'store-1',
    );
    final sync = FakeSyncApi();
    await SyncService(db: db, api: sync).syncNow();
    final sent = sync.capturedBatches.single.single;
    expect(sent.toJson()['order_number'], 'ORD-A-0042');

    SaleDto dto(String clientSaleId, String? number) => SaleDto(
      id: 'srv-$clientSaleId',
      businessId: 'biz-1',
      storeId: 'store-1',
      clientSaleId: clientSaleId,
      orderNumber: number,
      status: 'completed',
      subtotal: Decimal.zero,
      discountAmount: Decimal.zero,
      taxAmount: Decimal.zero,
      total: Decimal.zero,
      paymentMethod: 'cash',
      occurredAt: DateTime(2027),
      syncedAt: DateTime(2027),
      createdAt: DateTime(2027),
    );
    final other = await _device();
    final api = FakePosCatalogApi(
      overrideSales: [
        dto(sent.clientSaleId, sent.orderNumber),
        dto('b7c81e00-0000-4000-8000-000000000002', null),
      ],
    );
    await SalesSyncService(db: other, api: api).syncSales(storeId: 'store-1');
    final c = _launch(other, _Tills(), api: api);
    final orders = await c.read(ordersProvider.future);

    expect({for (final o in orders) o.id}, {'ORD-A-0042', 'ORD-B7C81E'});
  });

  test('two sales with one number each open their own details', () async {
    final db = await _device();
    for (final ref in ['first', 'second']) {
      await PendingSaleWriter(db).writeIfMappable(
        _order('ORD-0001', clientSaleId: ref),
        storeId: 'store-1',
      );
    }
    final c = _launch(db, _Tills());
    await c.read(ordersProvider.future);

    expect(c.read(orderByIdProvider('first'))!.clientSaleId, 'first');
    expect(c.read(orderByIdProvider('second'))!.clientSaleId, 'second');
  });
}
