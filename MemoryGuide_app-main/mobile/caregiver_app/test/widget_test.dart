import 'package:caregiver_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _setViewport(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Wing caregiver home renders only core safety & connect controls without demo schedule/meds',
    (tester) async {
      await tester.pumpWidget(const MemoryGuideApp());

      expect(find.text('Wing'), findsOneWidget);
      expect(find.text('CAREGIVER PORTAL'), findsOneWidget);
      expect(find.text('Connect Patient'), findsOneWidget);
      expect(find.text('No Connected Patients'), findsOneWidget);

      // Removed demo use cases must not appear on Home
      expect(find.text('MemoryGuide'), findsNothing);
      expect(find.text('Today’s rhythm'), findsNothing);
      expect(find.text('Morning walk'), findsNothing);
      expect(find.text('Next medication'), findsNothing);
      expect(find.text('Elaine Brooks'), findsNothing);
      expect(find.text('Schedule'), findsNothing);
      expect(find.text('Medicine'), findsNothing);
    },
  );

  testWidgets('profile avatar and Profile navigation open Profile tab', (
    tester,
  ) async {
    await tester.pumpWidget(const MemoryGuideApp());

    await tester.tap(find.byTooltip('View profile'));
    await tester.pumpAndSettle();
    expect(find.text('Your Profile'), findsOneWidget);
    expect(find.text('WING CAREGIVER'), findsOneWidget);

    await _openTab(tester, 'Home');
    await _openTab(tester, 'Profile');
    expect(find.text('Your Profile'), findsOneWidget);
  });

  testWidgets('Wing caregiver dashboard and Profile fit mobile and desktop', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MemoryGuideApp());

    for (final viewport in [const Size(320, 800), const Size(1200, 900)]) {
      await _setViewport(tester, viewport);
      expect(tester.takeException(), isNull, reason: 'Dashboard at $viewport');

      await _openTab(tester, 'Profile');
      expect(tester.takeException(), isNull, reason: 'Profile at $viewport');

      await _openTab(tester, 'Home');
    }
  });
}
