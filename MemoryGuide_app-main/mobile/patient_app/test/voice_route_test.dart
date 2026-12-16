import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patient_app/data/datasources/location_datasource.dart';
import 'package:patient_app/data/models/location_fix.dart';
import 'package:patient_app/features/navigation/voice_route_home_screen.dart';

void main() {
  group('Voice Route Navigation Helpers & Widget Tests', () {
    test('compassDirectionBetween computes cardinal and intercardinal bearings', () {
      expect(compassDirectionBetween(12.0, 77.0, 12.1, 77.0), 'North');
      expect(compassDirectionBetween(12.0, 77.0, 12.0, 77.1), 'East');
      expect(compassDirectionBetween(12.1, 77.0, 12.0, 77.0), 'South');
      expect(compassDirectionBetween(12.0, 77.1, 12.0, 77.0), 'West');
      expect(compassDirectionBetween(12.0, 77.0, 12.1, 77.1), 'North-East');
    });

    test('parseOsrmStep formats readable turn-by-turn directions', () {
      final leftTurn = parseOsrmStep({
        'distance': 85.4,
        'name': 'Maple Street',
        'maneuver': {
          'type': 'turn',
          'modifier': 'left',
          'location': [77.59, 12.97],
        },
      });
      expect(leftTurn.instruction, 'Turn left onto Maple Street and walk 85 meters.');
      expect(leftTurn.target.latitude, 12.97);
      expect(leftTurn.target.longitude, 77.59);

      final arrive = parseOsrmStep({
        'distance': 0,
        'name': '',
        'maneuver': {
          'type': 'arrive',
          'location': [77.59, 12.97],
        },
      });
      expect(arrive.instruction, 'You have arrived back at Home.');
    });

    testWidgets('VoiceRouteHomeScreen renders clear large guidance UI', (tester) async {
      final fix = LocationFix(
        latitude: 12.975,
        longitude: 77.595,
        accuracyMeters: 8.0,
        timestamp: DateTime.now().toUtc(),
      );
      final mockSource = MockLocationSource(
        tickDuration: const Duration(seconds: 30),
        customRoute: [fix],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: VoiceRouteHomeScreen(
            destinationLatitude: 12.9716,
            destinationLongitude: 77.5946,
            destinationName: 'Home',
            initialFix: fix,
            locationSource: mockSource,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Route to Home'), findsOneWidget);
      expect(find.text('Repeat Voice'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      mockSource.dispose();
    });
  });
}
