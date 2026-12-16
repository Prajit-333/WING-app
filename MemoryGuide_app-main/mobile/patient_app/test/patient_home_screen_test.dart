import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patient_app/data/models/patient_model.dart';
import 'package:patient_app/data/models/safe_zone_state.dart';
import 'package:patient_app/features/home/patient_home_screen.dart';

void main() {
  group('PatientHomeScreen Wing Senior-Friendly Tests', () {
    testWidgets('renders Wing branding and only requested patient use cases',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PatientHomeScreen(
            isDevMode: false,
            landmarks: const [
              LandmarkModel(
                id: 'lm-1',
                patientId: 'p-1',
                name: 'City Park',
                latitude: 12.972,
                longitude: 77.595,
              ),
            ],
            messages: [
              CaregiverMessageModel(
                id: 'm-1',
                patientId: 'p-1',
                senderName: 'Alex',
                content: 'Remember to wear your jacket.',
                isRead: false,
                createdAt: DateTime(2026, 12, 15, 10, 30),
              ),
            ],
          ),
        ),
      );

      // Wing title
      expect(find.text('Wing'), findsOneWidget);
      expect(find.text('MemoryGuide'), findsNothing);

      // Safe Zone banner
      expect(find.text('You are safe'), findsOneWidget);

      // Requested patient use cases
      expect(find.text('View Landmarks Map'), findsOneWidget);
      expect(find.text('1 saved landmarks nearby'), findsOneWidget);
      expect(find.text('Call Emergency'), findsOneWidget);
      expect(find.text('SEND ALERT'), findsOneWidget);
      expect(find.text('CALL HELP'), findsOneWidget);

      // Caregiver message displayed immediately
      expect(find.text('Message from Alex'), findsOneWidget);
      expect(find.text('Remember to wear your jacket.'), findsOneWidget);
      expect(find.text('Hear Message'), findsOneWidget);

      // Removed demo items must NOT appear on Home
      expect(find.text('Familiar Voice'), findsNothing);
      expect(find.text('Play Voice'), findsNothing);
      expect(find.text('Sarah'), findsNothing);
      expect(find.text('Get Route to Home'), findsNothing);
      expect(find.byTooltip('Toggle Demo Simulator'), findsNothing);
    });

    testWidgets(
        'shows Get Route to Home voice option when outside safe zone',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PatientHomeScreen(
            isDevMode: false,
            safeZoneInfo: SafeZoneInfo(
              status: SafeZoneStatus.outside,
            ),
          ),
        ),
      );

      expect(find.text('Outside safe zone'), findsOneWidget);
      expect(
        find.text(
            'Please go back to your safe zone. Your caregiver has been alerted.'),
        findsOneWidget,
      );
      expect(find.text('Get Route to Home'), findsOneWidget);
      expect(find.text('Voice guidance back home'), findsOneWidget);
    });

    testWidgets(
        'exposes simulator tool only when isDevMode is true and toggles Get Route to Home on Outside Zone',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PatientHomeScreen(isDevMode: true),
        ),
      );

      final simulatorButton = find.byTooltip('Toggle Demo Simulator');
      expect(simulatorButton, findsOneWidget);

      await tester.tap(simulatorButton);
      await tester.pumpAndSettle();

      expect(find.text('Live Status Simulator'), findsOneWidget);

      await tester.ensureVisible(find.text('Outside Zone'));
      await tester.tap(find.text('Outside Zone'));
      await tester.pumpAndSettle();

      expect(find.text('Outside safe zone'), findsOneWidget);
      expect(find.text('Get Route to Home'), findsOneWidget);

      await tester.ensureVisible(find.text('Inside Home'));
      await tester.tap(find.text('Inside Home'));
      await tester.pumpAndSettle();

      expect(find.text('You are safe'), findsOneWidget);
      expect(find.text('Get Route to Home'), findsNothing);
    });
  });
}
