import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../../core/services/voice_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/location_datasource.dart';
import '../../data/models/location_fix.dart';
import '../../data/models/patient_model.dart';
import '../location/interactive_map.dart';

class RouteStepItem {
  final String instruction;
  final double distanceMeters;
  final MapCoordinate target;
  final IconData icon;

  const RouteStepItem({
    required this.instruction,
    required this.distanceMeters,
    required this.target,
    required this.icon,
  });
}

/// Computes compass direction ("north", "northeast", etc.) from start to end.
String compassDirectionBetween(
  double fromLat,
  double fromLon,
  double toLat,
  double toLon,
) {
  final lat1 = fromLat * math.pi / 180.0;
  final lat2 = toLat * math.pi / 180.0;
  final dLon = (toLon - fromLon) * math.pi / 180.0;

  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  final bearing = (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;

  const directions = [
    'North',
    'North-East',
    'East',
    'South-East',
    'South',
    'South-West',
    'West',
    'North-West',
  ];
  final idx = ((bearing + 22.5) / 45.0).floor() % 8;
  return directions[idx];
}

/// Turns an OSRM step object into a plain, elderly-friendly spoken instruction.
RouteStepItem parseOsrmStep(Map<String, dynamic> step) {
  final maneuver = step['maneuver'] as Map<String, dynamic>? ?? {};
  final type = maneuver['type']?.toString() ?? 'continue';
  final modifier = maneuver['modifier']?.toString() ?? '';
  final street = (step['name']?.toString() ?? '').trim();
  final distance = (step['distance'] as num?)?.toDouble() ?? 0.0;
  final loc = maneuver['location'] as List<dynamic>? ?? const [0.0, 0.0];
  final lon = (loc.isNotEmpty ? (loc[0] as num).toDouble() : 0.0);
  final lat = (loc.length > 1 ? (loc[1] as num).toDouble() : 0.0);

  final distLabel = distance >= 1000
      ? '${(distance / 1000).toStringAsFixed(1)} kilometers'
      : '${distance.round()} meters';
  final onStreet = street.isNotEmpty ? ' onto $street' : '';

  String text;
  IconData icon = Icons.arrow_upward_rounded;

  if (type == 'arrive') {
    text = 'You have arrived back at Home.';
    icon = Icons.home_rounded;
  } else if (type == 'depart') {
    final dirText = modifier.isNotEmpty ? 'Head $modifier' : 'Start walking';
    text = '$dirText$onStreet for $distLabel.';
    icon = Icons.directions_walk_rounded;
  } else if (modifier.contains('left')) {
    text = 'Turn left$onStreet and walk $distLabel.';
    icon = Icons.turn_left_rounded;
  } else if (modifier.contains('right')) {
    text = 'Turn right$onStreet and walk $distLabel.';
    icon = Icons.turn_right_rounded;
  } else if (modifier.contains('uturn')) {
    text = 'Turn around$onStreet and walk $distLabel.';
    icon = Icons.u_turn_left_rounded;
  } else {
    text = 'Continue straight$onStreet for $distLabel.';
    icon = Icons.straight_rounded;
  }

  return RouteStepItem(
    instruction: text,
    distanceMeters: distance,
    target: MapCoordinate(lat, lon),
    icon: icon,
  );
}

/// Full-screen voice-guided route back to Home (or a destination) for older patients.
class VoiceRouteHomeScreen extends StatefulWidget {
  final double destinationLatitude;
  final double destinationLongitude;
  final String destinationName;
  final double safeZoneRadiusMeters;
  final LocationFix? initialFix;
  final LocationSource? locationSource;
  final List<LandmarkModel> landmarks;

  const VoiceRouteHomeScreen({
    super.key,
    required this.destinationLatitude,
    required this.destinationLongitude,
    this.destinationName = 'Home',
    this.safeZoneRadiusMeters = 150,
    this.initialFix,
    this.locationSource,
    this.landmarks = const [],
  });

  @override
  State<VoiceRouteHomeScreen> createState() => _VoiceRouteHomeScreenState();
}

class _VoiceRouteHomeScreenState extends State<VoiceRouteHomeScreen> {
  late final LocationSource _source;
  StreamSubscription<LocationFix>? _fixSub;
  LocationFix? _currentFix;

  List<MapCoordinate> _routePoints = [];
  List<RouteStepItem> _steps = [];
  int _currentStepIndex = 0;
  bool _isLoadingRoute = true;
  bool _isMuted = VoiceService.instance.isMuted;
  bool _arrivedAnnounced = false;
  bool _usingFallback = false;

  @override
  void initState() {
    super.initState();
    _currentFix = widget.initialFix;
    _source = widget.locationSource ?? LocationDataSource().activeSource;
    _startNavigation();
  }

  Future<void> _startNavigation() async {
    _fixSub = _source.fixes.listen(_onFix);
    try {
      await _source.start();
    } catch (_) {}

    if (_currentFix != null) {
      await _fetchRoute(_currentFix!);
    } else {
      // Wait briefly for GPS or use fallback message
      setState(() => _isLoadingRoute = true);
      VoiceService.instance.speak(
        'Finding your location to guide you back to ${widget.destinationName}.',
      );
    }
  }

  void _onFix(LocationFix fix) {
    if (!fix.isValid || !mounted) return;
    final hadNoFix = _currentFix == null;
    setState(() {
      _currentFix = fix;
    });

    if (hadNoFix) {
      _fetchRoute(fix);
      return;
    }

    final distToHome = Geolocator.distanceBetween(
      fix.latitude,
      fix.longitude,
      widget.destinationLatitude,
      widget.destinationLongitude,
    );

    if (distToHome <= math.max(30.0, widget.safeZoneRadiusMeters * 0.7)) {
      if (!_arrivedAnnounced) {
        _arrivedAnnounced = true;
        setState(() {
          if (_steps.isNotEmpty) {
            _currentStepIndex = _steps.length - 1;
          }
        });
        VoiceService.instance.speak(
          'You have arrived safely inside ${widget.destinationName}.',
        );
      }
      return;
    }

    if (_usingFallback) {
      _buildFallbackRoute(fix, speakNow: false);
      return;
    }

    // Advance along OSRM steps when within 25m of next step's waypoint
    if (_steps.isNotEmpty && _currentStepIndex < _steps.length - 1) {
      final nextStep = _steps[_currentStepIndex + 1];
      final distToNext = Geolocator.distanceBetween(
        fix.latitude,
        fix.longitude,
        nextStep.target.latitude,
        nextStep.target.longitude,
      );
      if (distToNext <= 25.0) {
        setState(() {
          _currentStepIndex++;
        });
        VoiceService.instance.speak(_steps[_currentStepIndex].instruction);
      }
    }
  }

  Future<void> _fetchRoute(LocationFix origin) async {
    if (mounted) {
      setState(() => _isLoadingRoute = true);
    }
    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/foot/'
        '${origin.longitude},${origin.latitude};'
        '${widget.destinationLongitude},${widget.destinationLatitude}'
        '?steps=true&overview=full&geometries=geojson',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'WingApp/1.0'})
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = json['routes'] as List<dynamic>? ?? [];
        if (routes.isNotEmpty) {
          final route = routes.first as Map<String, dynamic>;
          final geometry = route['geometry'] as Map<String, dynamic>?;
          final coords = geometry?['coordinates'] as List<dynamic>? ?? [];
          final parsedPoints = coords
              .whereType<List>()
              .where((pair) => pair.length >= 2)
              .map((pair) => MapCoordinate(
                    (pair[1] as num).toDouble(),
                    (pair[0] as num).toDouble(),
                  ))
              .toList();

          final legs = route['legs'] as List<dynamic>? ?? [];
          final parsedSteps = <RouteStepItem>[];
          for (final leg in legs) {
            final steps = (leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? [];
            for (final step in steps) {
              if (step is Map<String, dynamic>) {
                parsedSteps.add(parseOsrmStep(step));
              }
            }
          }

          if (parsedPoints.isNotEmpty && parsedSteps.isNotEmpty) {
            if (!mounted) return;
            setState(() {
              _routePoints = parsedPoints;
              _steps = parsedSteps;
              _currentStepIndex = 0;
              _isLoadingRoute = false;
              _usingFallback = false;
            });
            VoiceService.instance.speak(
              'Route to ${widget.destinationName} ready. ${_steps.first.instruction}',
            );
            return;
          }
        }
      }
    } catch (_) {
      // Fallback to direct compass guidance
    }

    _buildFallbackRoute(origin, speakNow: true);
  }

  void _buildFallbackRoute(LocationFix origin, {required bool speakNow}) {
    final distance = Geolocator.distanceBetween(
      origin.latitude,
      origin.longitude,
      widget.destinationLatitude,
      widget.destinationLongitude,
    );
    final compass = compassDirectionBetween(
      origin.latitude,
      origin.longitude,
      widget.destinationLatitude,
      widget.destinationLongitude,
    );
    final distLabel = distance >= 1000
        ? '${(distance / 1000).toStringAsFixed(1)} kilometers'
        : '${distance.round()} meters';

    final step1 = RouteStepItem(
      instruction:
          'Walk $distLabel $compass toward ${widget.destinationName}.',
      distanceMeters: distance,
      target: MapCoordinate(
        widget.destinationLatitude,
        widget.destinationLongitude,
      ),
      icon: Icons.explore_rounded,
    );
    final step2 = RouteStepItem(
      instruction: 'You have arrived at ${widget.destinationName}.',
      distanceMeters: 0,
      target: MapCoordinate(
        widget.destinationLatitude,
        widget.destinationLongitude,
      ),
      icon: Icons.home_rounded,
    );

    if (!mounted) return;
    setState(() {
      _usingFallback = true;
      _isLoadingRoute = false;
      _routePoints = [
        MapCoordinate(origin.latitude, origin.longitude),
        MapCoordinate(
          widget.destinationLatitude,
          widget.destinationLongitude,
        ),
      ];
      _steps = [step1, step2];
      _currentStepIndex = 0;
    });

    if (speakNow) {
      VoiceService.instance.speak(step1.instruction);
    }
  }

  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
    });
    VoiceService.instance.setMuted(_isMuted);
    if (!_isMuted && _steps.isNotEmpty) {
      VoiceService.instance.speak(_steps[_currentStepIndex].instruction);
    }
  }

  @override
  void dispose() {
    VoiceService.instance.stop();
    _fixSub?.cancel();
    _source.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final homeCoord = MapCoordinate(
      widget.destinationLatitude,
      widget.destinationLongitude,
    );
    final patientCoord = _currentFix != null
        ? MapCoordinate(_currentFix!.latitude, _currentFix!.longitude)
        : null;

    double? totalRemainingMeters;
    if (_currentFix != null) {
      totalRemainingMeters = Geolocator.distanceBetween(
        _currentFix!.latitude,
        _currentFix!.longitude,
        widget.destinationLatitude,
        widget.destinationLongitude,
      );
    }

    final currentStep =
        _steps.isNotEmpty ? _steps[_currentStepIndex] : null;

    final mapLandmarks = widget.landmarks
        .map((lm) => MapLandmark(
              id: lm.id,
              name: lm.name,
              coordinate: MapCoordinate(lm.latitude, lm.longitude),
              notes: lm.notes,
            ))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Route to ${widget.destinationName}',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        backgroundColor: Colors.white,
        foregroundColor: PatientAppTheme.deepNavy,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              iconSize: 30,
              tooltip: _isMuted ? 'Unmute Voice' : 'Mute Voice',
              icon: Icon(
                _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                color: _isMuted
                    ? PatientAppTheme.helpRed
                    : PatientAppTheme.primaryBlue,
              ),
              onPressed: _toggleMute,
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          MemoryGuideInteractiveMap(
            initialCenter: patientCoord ?? homeCoord,
            initialZoom: 16.0,
            homeLocation: homeCoord,
            safeZoneRadiusMeters: widget.safeZoneRadiusMeters,
            patientLocation: patientCoord,
            patientAccuracyMeters: _currentFix?.accuracyMeters,
            landmarks: mapLandmarks,
            routePoints: _routePoints,
            visualState: _arrivedAnnounced
                ? GeofenceVisualState.inside
                : GeofenceVisualState.outside,
            isEditable: false,
          ),
          if (_isLoadingRoute)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: const Row(
                  children: [
                    CircularProgressIndicator(
                      color: PatientAppTheme.primaryBlue,
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Preparing voice route to Home...',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: PatientAppTheme.deepNavy,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 18,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _arrivedAnnounced
                      ? PatientAppTheme.primaryGreen
                      : PatientAppTheme.primaryBlue,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: _arrivedAnnounced
                              ? PatientAppTheme.softGreen
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          currentStep?.icon ?? Icons.directions_walk_rounded,
                          size: 34,
                          color: _arrivedAnnounced
                              ? PatientAppTheme.primaryGreen
                              : PatientAppTheme.primaryBlue,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (totalRemainingMeters != null)
                              Text(
                                totalRemainingMeters < 1000
                                    ? '${totalRemainingMeters.round()} meters to ${widget.destinationName}'
                                    : '${(totalRemainingMeters / 1000).toStringAsFixed(1)} km to ${widget.destinationName}',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: PatientAppTheme.primaryBlue,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              currentStep?.instruction ??
                                  'Follow the blue line back to ${widget.destinationName}.',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: PatientAppTheme.primaryText,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 56,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: PatientAppTheme.primaryBlue,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: currentStep == null
                                ? null
                                : () {
                                    VoiceService.instance.setMuted(false);
                                    setState(() => _isMuted = false);
                                    VoiceService.instance
                                        .speak(currentStep.instruction);
                                  },
                            icon: const Icon(Icons.volume_up_rounded, size: 26),
                            label: const Text(
                              'Repeat Voice',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_steps.length > 1 &&
                          _currentStepIndex < _steps.length - 1) ...[
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 56,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: PatientAppTheme.deepNavy,
                              side: const BorderSide(
                                color: PatientAppTheme.primaryBlue,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                            ),
                            onPressed: () {
                              setState(() => _currentStepIndex++);
                              VoiceService.instance
                                  .speak(_steps[_currentStepIndex].instruction);
                            },
                            child: const Text(
                              'Next',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
