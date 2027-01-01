import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/theme/app_theme.dart';
import 'package:restaurant_pos/widgets/toast.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (context, child) => ToastHost(child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(title: Text('Dialog')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
  }

  for (final type in ToastType.values) {
    testWidgets('a ${type.name} toast always goes away by itself', (
      tester,
    ) async {
      await pump(tester);
      Toast.show(
        type,
        'Plain',
        // An action used to keep an alert on screen forever.
      );
      Toast.show(
        type,
        'With action',
        action: ToastAction(label: 'Go', onPressed: () {}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Plain'), findsOneWidget);
      expect(find.text('With action'), findsOneWidget);

      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('Plain'), findsNothing);
      expect(find.text('With action'), findsNothing);
    });
  }

  test('text and icons are readable on every type, light and dark', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final s = theme.semantic;
      final c = theme.colorScheme;
      for (final (tone, background) in [
        (s.success, s.successContainer),
        (s.info, s.infoContainer),
        (s.warning, s.warningContainer),
        (s.danger, s.dangerContainer),
      ]) {
        // 4.5 is the WCAG AA minimum for body text.
        expect(_contrast(c.onSurface, background), greaterThan(4.5));
        expect(_contrast(c.onSurfaceVariant, background), greaterThan(4.5));
        expect(_contrast(tone, background), greaterThan(4.5));
        expect(_contrast(c.surface, tone), greaterThan(4.5));
      }
    }
  });

  testWidgets('phone: full width at the top; computer: top right', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 844));
    Toast.success('Saved');
    await tester.pumpAndSettle();
    var box = tester.getRect(find.byType(Dismissible));
    expect(box.width, greaterThan(360));
    expect(box.top, lessThan(20));

    await pump(tester, size: const Size(1440, 900));
    await tester.pumpAndSettle();
    box = tester.getRect(find.byType(Dismissible));
    expect(box.width, 400);
    expect(box.right, 1440 - 24);

    await pump(tester, size: const Size(800, 1100));
    await tester.pumpAndSettle();
    box = tester.getRect(find.byType(Dismissible));
    expect(box.width, 400);
    expect(box.center.dx, 400);
  });

  testWidgets('shows above an open dialog, and can be closed', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    Toast.danger('Could not save');
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Could not save'), findsNothing);
    expect(find.text('Dialog'), findsOneWidget);
  });

  testWidgets('a repeat restarts the toast instead of stacking', (
    tester,
  ) async {
    await pump(tester);
    Toast.info('Same');
    await tester.pumpAndSettle();
    Toast.info('Same');
    await tester.pumpAndSettle();
    expect(find.text('Same'), findsOneWidget);
  });

  testWidgets('stays while the mouse is on it', (tester) async {
    await pump(tester);
    Toast.success('Read me');
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Read me')));
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Read me'), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Read me'), findsNothing);
  });

  test('no screen goes back to SnackBar', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('showSnackBar('))
          file.path,
    ];
    expect(offenders, isEmpty);
  });
}
