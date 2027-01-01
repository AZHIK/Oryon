import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/auth/auth_dtos.dart';
import 'package:restaurant_pos/providers/auth_provider.dart';
import 'package:restaurant_pos/theme/app_theme.dart';
import 'package:restaurant_pos/widgets/settings/identifier_status.dart';

import '../test_helpers/fake_identity_backend.dart';

void main() {
  late FakeIdentityBackendState backend;
  final saved = <String>[];

  Future<void> pump(WidgetTester tester, IdentifierKind kind) async {
    saved.clear();
    final dio = Dio(BaseOptions(baseUrl: 'http://identity.test/api/v1'))
      ..httpClientAdapter = FakeIdentityAdapter(backend);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [identityServiceDioProvider.overrideWithValue(dio)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: IdentifierStatus(kind: kind, onSaved: saved.add),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(IdentifierStatus.inputKey), text);
    await tester.tap(find.byKey(IdentifierStatus.submitKey));
    await tester.pumpAndSettle();
  }

  setUp(() => backend = FakeIdentityBackendState());

  testWidgets('phone user adds an email, then verifies it', (tester) async {
    backend
      ..phone = '+255712345678'
      ..isPhoneVerified = true;
    await pump(tester, IdentifierKind.email);

    await tester.tap(find.byKey(IdentifierStatus.addKey(IdentifierKind.email)));
    await tester.pumpAndSettle();
    await submit(tester, 'amina@venue.com');

    expect(backend.email, 'amina@venue.com');
    expect(saved, ['amina@venue.com']);
    expect(find.textContaining('Not verified'), findsOneWidget);

    await tester.tap(
      find.byKey(IdentifierStatus.verifyKey(IdentifierKind.email)),
    );
    await tester.pumpAndSettle();

    // A wrong code keeps the dialog open and says why.
    await submit(tester, '000000');
    expect(find.textContaining('Invalid or expired'), findsOneWidget);
    expect(backend.isEmailVerified, isFalse);

    await submit(tester, '123456');
    expect(backend.isEmailVerified, isTrue);
    expect(find.text('Verified'), findsOneWidget);
    expect(
      find.byKey(IdentifierStatus.addKey(IdentifierKind.email)),
      findsNothing,
    );
  });

  testWidgets('email user adds a phone in international format', (
    tester,
  ) async {
    backend
      ..email = 'amina@venue.com'
      ..isEmailVerified = true;
    await pump(tester, IdentifierKind.phone);

    await tester.tap(find.byKey(IdentifierStatus.addKey(IdentifierKind.phone)));
    await tester.pumpAndSettle();
    await submit(tester, '0712345678');

    expect(backend.phone, '+255712345678');
    expect(backend.email, 'amina@venue.com');
    expect(
      find.byKey(IdentifierStatus.verifyKey(IdentifierKind.phone)),
      findsOneWidget,
    );
  });
}
