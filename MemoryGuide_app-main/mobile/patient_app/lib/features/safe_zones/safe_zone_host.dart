import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/services/realtime_sync_service.dart';
import '../../core/services/service_locator.dart';
import '../../core/services/voice_service.dart';
import '../../data/datasources/location_datasource.dart';
import '../../data/models/patient_model.dart';
import '../../data/models/safe_zone_config.dart';
import '../../data/models/safe_zone_state.dart';
import '../../data/repositories/safe_zone_config_repository.dart';
import '../../data/services/location_uploader.dart';
import '../home/patient_home_screen.dart';
import 'geofence_evaluator.dart';
import 'safe_zone_monitor.dart';

/// Integration host widget for [PatientHomeScreen].
///
/// Owns and manages [SafeZoneMonitor] and [RealtimeSyncService], streaming
/// evaluated [SafeZoneInfo], landmarks, caregiver details, and caregiver messages
/// directly to the patient home screen as fast as possible.
class SafeZoneHost extends StatefulWidget {
  final LocationSource? locationSource;
  final SafeZoneConfigRepository? configRepository;
  final GeofenceEvaluator? evaluator;
  final LocationUploader? uploader;
  final bool isDevMode;

  const SafeZoneHost({
    super.key,
    this.locationSource,
    this.configRepository,
    this.evaluator,
    this.uploader,
    this.isDevMode = kDebugMode,
  });

  @override
  State<SafeZoneHost> createState() => _SafeZoneHostState();
}

class _SafeZoneHostState extends State<SafeZoneHost>
    with WidgetsBindingObserver {
  late final LocationSource _source;
  late final SafeZoneConfigRepository _configRepo;
  late final SafeZoneMonitor _monitor;
  RealtimeSyncService? _realtimeSync;
  StreamSubscription<String>? _sseSub;
  Timer? _syncRefreshTimer;

  SafeZoneConfig? _config;
  PatientStatusModel? _backendStatus;
  List<LandmarkModel> _landmarks = [];
  List<LinkedCaregiverModel> _caregivers = [];
  List<CaregiverMessageModel> _messages = [];
  String? _lastAnnouncedMessageId;

  bool get _isAuthenticated =>
      PatientAppServices.instance.authRepository.isAuthenticated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _source = widget.locationSource ?? LocationDataSource().activeSource;
    _configRepo = widget.configRepository ??
        (_isAuthenticated
            ? PatientAppServices.instance.safeZoneConfigRepository
            : MockSafeZoneConfigRepository());

    // Only use mock fallback config when running unauthenticated/test mode
    if (!_isAuthenticated) {
      _config = const SafeZoneConfig(
        enabled: true,
        latitude: 12.9716,
        longitude: 77.5946,
        radiusMeters: 150,
        name: 'Home (Maple Street)',
        locationIntervalSeconds: 30,
        trackingEnabled: true,
        geofenceAlertsEnabled: true,
      );
    }

    _monitor = SafeZoneMonitor(
      locationSource: _source,
      configProvider: () => _config,
      evaluator: widget.evaluator ?? const GeofenceEvaluator(),
      uploader: widget.uploader ??
          (_isAuthenticated
              ? PatientAppServices.instance.locationUploader
              : const NoopLocationUploader()),
    );

    _monitor.start();
    _syncAll();

    if (_isAuthenticated) {
      _startRealtimeSync();
      // Fast 4-second fallback poll in case SSE is interrupted
      _syncRefreshTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        _syncAll();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isAuthenticated) {
      _syncAll();
      _startRealtimeSync();
    }
  }

  void _startRealtimeSync() {
    final auth = PatientAppServices.instance.authRepository;
    final userId = auth.currentUser?.id;
    final token = auth.token;
    if (userId == null || token == null) return;

    _realtimeSync ??= RealtimeSyncService();
    _sseSub ??= _realtimeSync!.events.listen((eventType) {
      if (!mounted) return;
      if (eventType == 'settings_updated') {
        _reloadConfig();
      } else if (eventType == 'landmarks_updated') {
        _reloadLandmarks();
      } else if (eventType == 'message_received' ||
          eventType == 'message_read') {
        _reloadMessages(announceNew: eventType == 'message_received');
      } else if (eventType == 'caregiver_linked') {
        _reloadCaregivers();
      } else {
        _syncAll();
      }
    });
    _realtimeSync!.connect(patientId: userId, token: token);
  }

  Future<void> _syncAll() async {
    await Future.wait([
      _reloadConfig(),
      if (_isAuthenticated) _reloadStatus(),
      if (_isAuthenticated) _reloadLandmarks(),
      if (_isAuthenticated) _reloadCaregivers(),
      if (_isAuthenticated) _reloadMessages(announceNew: false),
    ]);
  }

  Future<void> _reloadStatus() async {
    try {
      final status =
          await PatientAppServices.instance.patientRepository.fetchStatus();
      if (mounted) {
        setState(() => _backendStatus = status);
      }
    } catch (_) {}
  }

  Future<void> _reloadConfig() async {
    try {
      final loadedConfig = await _configRepo.load();
      if (!mounted) return;
      final changed = _config != loadedConfig;
      setState(() {
        _config = loadedConfig;
      });
      if (changed) {
        _monitor.reEvaluateLastFix(confirmOutsideImmediately: true);
      }
    } catch (_) {}
  }

  Future<void> _reloadLandmarks() async {
    try {
      final items =
          await PatientAppServices.instance.patientRepository.fetchLandmarks();
      if (mounted) {
        setState(() => _landmarks = items);
      }
    } catch (_) {}
  }

  Future<void> _reloadCaregivers() async {
    try {
      final items =
          await PatientAppServices.instance.patientRepository.fetchCaregivers();
      if (mounted) {
        setState(() => _caregivers = items);
      }
    } catch (_) {}
  }

  Future<void> _reloadMessages({bool announceNew = false}) async {
    try {
      final items =
          await PatientAppServices.instance.patientRepository.fetchMessages();
      if (!mounted) return;
      setState(() => _messages = items);
      if (announceNew && items.isNotEmpty) {
        final newest = items.first;
        if (!newest.isRead && _lastAnnouncedMessageId != newest.id) {
          _lastAnnouncedMessageId = newest.id;
          VoiceService.instance.speak(
            'New message from ${newest.senderName}. ${newest.content}',
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _markMessageRead(String messageId) async {
    try {
      await PatientAppServices.instance.patientRepository
          .markMessageRead(messageId);
      await _reloadMessages();
    } catch (_) {}
  }

  Future<void> _retryLocation() async {
    await _source.stop();
    await _source.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncRefreshTimer?.cancel();
    _sseSub?.cancel();
    _realtimeSync?.dispose();
    _monitor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SafeZoneInfo>(
      valueListenable: _monitor,
      builder: (context, info, _) {
        // If device GPS has not emitted a fix yet (e.g. web/desktop permission pending)
        // but backend already evaluated the latest fix against the caregiver's safe zone,
        // reflect the backend safe-zone state so updates appear immediately.
        SafeZoneInfo effectiveInfo = info;
        if (_monitor.lastFix == null &&
            _config?.isUsable == true &&
            _backendStatus?.insideSafeZone != null) {
          effectiveInfo = SafeZoneInfo(
            status: _backendStatus!.insideSafeZone!
                ? SafeZoneStatus.inside
                : SafeZoneStatus.outside,
            zoneName: _config!.name ?? 'Home Safe Zone',
            lastUpdated: DateTime.now(),
          );
        }

        return PatientHomeScreen(
          safeZoneInfo: effectiveInfo,
          safeZoneConfig: _config,
          currentFix: _monitor.lastFix,
          landmarks: _landmarks,
          caregivers: _caregivers,
          messages: _messages,
          onMarkMessageRead: _markMessageRead,
          onRetryLocation: _retryLocation,
          onRefreshSync: _syncAll,
          isDevMode: widget.isDevMode,
        );
      },
    );
  }
}
