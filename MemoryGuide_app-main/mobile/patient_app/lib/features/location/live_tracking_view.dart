import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../core/services/service_locator.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/location_datasource.dart';
import '../../data/models/location_fix.dart';
import '../../data/models/patient_model.dart';
import '../../data/models/safe_zone_config.dart';
import '../../data/repositories/safe_zone_config_repository.dart';
import '../navigation/voice_route_home_screen.dart';
import 'interactive_map.dart';

/// Interactive Landmarks & Live Location Map for patients.
/// Displays live GPS position, Home safe zone boundary (read-only),
/// all caregiver-added landmarks, and a Voice Route Home option when outside.
class LiveTrackingView extends StatefulWidget {
  final LocationSource? locationSource;
  final SafeZoneConfigRepository? configRepository;
  final List<LandmarkModel>? initialLandmarks;

  const LiveTrackingView({
    super.key,
    this.locationSource,
    this.configRepository,
    this.initialLandmarks,
  });

  @override
  State<LiveTrackingView> createState() => _LiveTrackingViewState();
}

class _LiveTrackingViewState extends State<LiveTrackingView> {
  late final LocationSource _source;
  late final SafeZoneConfigRepository _configRepo;

  StreamSubscription<LocationFix>? _fixSub;
  Timer? _staleCheckTimer;
  Timer? _syncTimer;

  SafeZoneConfig? _config;
  LocationFix? _currentFix;
  List<LandmarkModel> _landmarks = [];
  final List<MapCoordinate> _trail = [];

  bool _isLoading = true;
  String? _errorMessage;
  bool _isStale = false;
  bool _showLandmarksSheet = true;

  @override
  void initState() {
    super.initState();
    _landmarks = widget.initialLandmarks ?? [];
    _source = widget.locationSource ?? LocationDataSource().activeSource;
    _configRepo = widget.configRepository ??
        (PatientAppServices.instance.authRepository.isAuthenticated
            ? PatientAppServices.instance.safeZoneConfigRepository
            : MockSafeZoneConfigRepository());

    _initializeTracking();
  }

  Future<void> _initializeTracking() async {
    await _refreshRemoteData();

    _fixSub = _source.fixes.listen(
      _handleLocationFix,
      onError: _handleLocationError,
    );

    _staleCheckTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _checkStaleness();
    });

    _syncTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) _refreshRemoteData();
    });

    try {
      await _source.start();
      if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      _handleLocationError(e);
    }
  }

  Future<void> _refreshRemoteData() async {
    try {
      final config = await _configRepo.load();
      List<LandmarkModel> landmarks = _landmarks;
      if (PatientAppServices.instance.authRepository.isAuthenticated) {
        landmarks = await PatientAppServices.instance.patientRepository
            .fetchLandmarks();
      }
      if (mounted) {
        setState(() {
          _config = config;
          _landmarks = landmarks;
        });
      }
    } catch (_) {}
  }

  void _handleLocationFix(LocationFix fix) {
    if (!fix.isValid) return;

    if (PatientAppServices.instance.authRepository.isAuthenticated) {
      PatientAppServices.instance.locationUploader.upload(fix);
    }

    if (mounted) {
      setState(() {
        _currentFix = fix;
        _isStale = false;
        _errorMessage = null;
        _isLoading = false;

        final coord = MapCoordinate(fix.latitude, fix.longitude);
        if (_trail.isEmpty || _trail.last != coord) {
          _trail.add(coord);
          if (_trail.length > 30) {
            _trail.removeAt(0);
          }
        }
      });
    }
  }

  void _handleLocationError(dynamic error) {
    if (mounted) {
      setState(() {
        _errorMessage = 'Please enable phone GPS so we can show your map.';
        _isLoading = false;
      });
    }
  }

  void _checkStaleness() {
    if (_currentFix == null) return;
    final age = DateTime.now().toUtc().difference(_currentFix!.timestamp);
    final isStale = age > const Duration(seconds: 45);
    if (isStale != _isStale && mounted) {
      setState(() => _isStale = isStale);
    }
  }

  @override
  void dispose() {
    _staleCheckTimer?.cancel();
    _syncTimer?.cancel();
    _fixSub?.cancel();
    _source.stop();
    super.dispose();
  }

  GeofenceVisualState _computeVisualState(double? distanceMeters) {
    if (_currentFix == null) return GeofenceVisualState.inactive;
    if (_isStale) return GeofenceVisualState.uncertain;
    final accuracy = _currentFix!.accuracyMeters ?? 0.0;
    if (accuracy > 100.0) return GeofenceVisualState.uncertain;

    final cfg = _config;
    if (cfg == null || !cfg.isUsable) return GeofenceVisualState.inactive;

    final radius = cfg.radiusMeters!.toDouble();
    if (distanceMeters != null) {
      if (distanceMeters + accuracy <= radius) return GeofenceVisualState.inside;
      if (distanceMeters - accuracy > radius) return GeofenceVisualState.outside;
      return GeofenceVisualState.uncertain;
    }
    return GeofenceVisualState.inactive;
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _config;
    final homeCoord = (cfg != null &&
            cfg.isUsable &&
            cfg.latitude != null &&
            cfg.longitude != null)
        ? MapCoordinate(cfg.latitude!, cfg.longitude!)
        : null;

    final patientCoord = _currentFix != null
        ? MapCoordinate(_currentFix!.latitude, _currentFix!.longitude)
        : null;

    double? distanceMeters;
    if (homeCoord != null && patientCoord != null) {
      distanceMeters = Geolocator.distanceBetween(
        homeCoord.latitude,
        homeCoord.longitude,
        patientCoord.latitude,
        patientCoord.longitude,
      );
    }

    final visualState = _computeVisualState(distanceMeters);
    final firstLandmarkCoord = _landmarks.isNotEmpty
        ? MapCoordinate(_landmarks.first.latitude, _landmarks.first.longitude)
        : null;
    final initialCenter = patientCoord ??
        homeCoord ??
        firstLandmarkCoord ??
        const MapCoordinate(12.9716, 77.5946);

    final mapLandmarks = _landmarks
        .map((lm) => MapLandmark(
              id: lm.id,
              name: lm.name,
              coordinate: MapCoordinate(lm.latitude, lm.longitude),
              notes: lm.notes,
            ))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Landmarks Map',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
        ),
        backgroundColor: Colors.white,
        foregroundColor: PatientAppTheme.deepNavy,
        elevation: 0,
        actions: [
          IconButton(
            iconSize: 28,
            icon: Icon(
              _showLandmarksSheet
                  ? Icons.expand_more_rounded
                  : Icons.place_rounded,
              color: PatientAppTheme.primaryBlue,
            ),
            tooltip: _showLandmarksSheet ? 'Hide List' : 'Show Landmarks',
            onPressed: () {
              setState(() => _showLandmarksSheet = !_showLandmarksSheet);
            },
          ),
          IconButton(
            iconSize: 28,
            icon: const Icon(Icons.refresh_rounded,
                color: PatientAppTheme.primaryBlue),
            tooltip: 'Refresh Map',
            onPressed: () async {
              setState(() => _isLoading = true);
              await _refreshRemoteData();
              await _source.start();
              if (mounted) setState(() => _isLoading = false);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          MemoryGuideInteractiveMap(
            initialCenter: initialCenter,
            initialZoom: 16.0,
            homeLocation: homeCoord,
            safeZoneRadiusMeters:
                cfg?.isUsable == true ? cfg?.radiusMeters?.toDouble() : null,
            patientLocation: patientCoord,
            patientAccuracyMeters: _currentFix?.accuracyMeters,
            movementTrail: _trail,
            landmarks: mapLandmarks,
            visualState: visualState,
            isEditable: false,
          ),
          if (_isLoading)
            Positioned(
              top: 14,
              left: 16,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: const Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: PatientAppTheme.primaryBlue,
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'Finding your location...',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_errorMessage != null)
            Positioned(
              top: 14,
              left: 16,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: PatientAppTheme.helpRed, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: PatientAppTheme.helpRed,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_showLandmarksSheet)
            Positioned(
              left: 12,
              right: 12,
              bottom: 16,
              child: Container(
                constraints: const BoxConstraints(maxHeight: 280),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: PatientAppTheme.borders, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          visualState == GeofenceVisualState.outside
                              ? 'Outside Safe Zone · Go Home'
                              : visualState == GeofenceVisualState.inside
                                  ? 'Inside Safe Zone'
                                  : 'Nearby Landmarks (${_landmarks.length})',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: visualState == GeofenceVisualState.outside
                                ? PatientAppTheme.helpRed
                                : PatientAppTheme.deepNavy,
                          ),
                        ),
                        if (distanceMeters != null)
                          Text(
                            distanceMeters < 1000
                                ? '${distanceMeters.round()}m from Home'
                                : '${(distanceMeters / 1000).toStringAsFixed(1)}km from Home',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: PatientAppTheme.secondaryText,
                            ),
                          ),
                      ],
                    ),
                    if (visualState == GeofenceVisualState.outside &&
                        homeCoord != null) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: PatientAppTheme.primaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.directions_rounded, size: 24),
                          label: const Text(
                            'Get Voice Route to Home',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => VoiceRouteHomeScreen(
                                  destinationLatitude: homeCoord.latitude,
                                  destinationLongitude: homeCoord.longitude,
                                  destinationName: cfg?.name ?? 'Home',
                                  safeZoneRadiusMeters:
                                      cfg?.radiusMeters?.toDouble() ?? 150,
                                  initialFix: _currentFix,
                                  landmarks: _landmarks,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (_landmarks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          'No landmarks added by your caregiver yet.',
                          style: TextStyle(
                            fontSize: 16,
                            color: PatientAppTheme.secondaryText,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _landmarks.length,
                          separatorBuilder: (_, __) => const Divider(height: 12),
                          itemBuilder: (context, idx) {
                            final lm = _landmarks[idx];
                            String? lmDistText;
                            if (patientCoord != null) {
                              final d = Geolocator.distanceBetween(
                                patientCoord.latitude,
                                patientCoord.longitude,
                                lm.latitude,
                                lm.longitude,
                              );
                              lmDistText = d < 1000
                                  ? '${d.round()} m away'
                                  : '${(d / 1000).toStringAsFixed(1)} km away';
                            }
                            return Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.place_rounded,
                                    color: Color(0xFFD97706),
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        lm.name,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: PatientAppTheme.primaryText,
                                        ),
                                      ),
                                      if (lmDistText != null ||
                                          (lm.notes != null &&
                                              lm.notes!.isNotEmpty))
                                        Text(
                                          [
                                            if (lmDistText != null) lmDistText,
                                            if (lm.notes != null &&
                                                lm.notes!.isNotEmpty)
                                              lm.notes!,
                                          ].join(' · '),
                                          style: const TextStyle(
                                            fontSize: 15,
                                            color: PatientAppTheme.secondaryText,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Hear landmark info',
                                  icon: const Icon(
                                    Icons.volume_up_rounded,
                                    color: PatientAppTheme.primaryBlue,
                                    size: 26,
                                  ),
                                  onPressed: () {
                                    final notesPart = (lm.notes != null &&
                                            lm.notes!.isNotEmpty)
                                        ? '. ${lm.notes}'
                                        : '';
                                    final distPart = lmDistText != null
                                        ? ', $lmDistText'
                                        : '';
                                    VoiceService.instance.speak(
                                      '${lm.name}$distPart$notesPart',
                                    );
                                  },
                                ),
                              ],
                            );
                          },
                        ),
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
