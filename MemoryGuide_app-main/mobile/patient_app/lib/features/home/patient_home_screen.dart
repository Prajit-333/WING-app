import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/errors/failures.dart';
import '../../core/services/service_locator.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/utils/location_helper.dart';
import '../../data/models/location_fix.dart';
import '../../data/models/patient_model.dart';
import '../../data/models/safe_zone_config.dart';
import '../../data/models/safe_zone_state.dart';
import '../help/emergency_sos_button.dart';
import '../location/live_tracking_view.dart';
import '../navigation/voice_route_home_screen.dart';
import '../profile/patient_profile_screen.dart';
import '../safe_zones/safe_zone_banner.dart';
import 'orientation_header.dart';

class PatientHomeScreen extends StatefulWidget {
  final SafeZoneInfo? safeZoneInfo;
  final SafeZoneConfig? safeZoneConfig;
  final LocationFix? currentFix;
  final List<LandmarkModel> landmarks;
  final List<LinkedCaregiverModel> caregivers;
  final List<CaregiverMessageModel> messages;
  final Future<void> Function(String messageId)? onMarkMessageRead;
  final VoidCallback? onRetryLocation;
  final Future<void> Function()? onRefreshSync;

  /// Controls visibility of developer preview controls.
  /// Defaults to [kDebugMode], hiding simulator tools in production builds.
  final bool isDevMode;

  const PatientHomeScreen({
    super.key,
    this.safeZoneInfo,
    this.safeZoneConfig,
    this.currentFix,
    this.landmarks = const [],
    this.caregivers = const [],
    this.messages = const [],
    this.onMarkMessageRead,
    this.onRetryLocation,
    this.onRefreshSync,
    this.isDevMode = kDebugMode,
  });

  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen> {
  late SafeZoneInfo _currentSafeZoneInfo;
  bool _showSimulator = false;
  bool _announcedOutside = false;

  @override
  void initState() {
    super.initState();
    _currentSafeZoneInfo = widget.safeZoneInfo ??
        const SafeZoneInfo(
          status: SafeZoneStatus.inside,
          zoneName: 'Home',
        );

    _initPatientData();
    _handleExitAnnouncementIfNeeded();
  }

  void _handleExitAnnouncementIfNeeded() {
    final isOut =
        _currentSafeZoneInfo.effectiveStatus == SafeZoneStatus.outside;
    if (isOut && !_announcedOutside) {
      _announcedOutside = true;
      VoiceService.instance.speak(
        'Alert. You are outside your safe zone. Please go back to your safe zone. Tap Get Route to Home for voice directions.',
      );
    } else if (!isOut &&
        _currentSafeZoneInfo.effectiveStatus == SafeZoneStatus.inside) {
      _announcedOutside = false;
    }
  }

  void _initPatientData() {
    final auth = PatientAppServices.instance.authRepository;
    if (auth.isAuthenticated && widget.safeZoneInfo == null) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus() async {
    try {
      final status =
          await PatientAppServices.instance.patientRepository.fetchStatus();
      if (!mounted) return;
      if (status.insideSafeZone != null) {
        _setStatus(
          status.insideSafeZone!
              ? SafeZoneStatus.inside
              : SafeZoneStatus.outside,
          status.insideSafeZone! ? 'Safe Zone' : 'Outside Safe Zone',
        );
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant PatientHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.safeZoneInfo != null &&
        widget.safeZoneInfo != oldWidget.safeZoneInfo) {
      _currentSafeZoneInfo = widget.safeZoneInfo!;
      _handleExitAnnouncementIfNeeded();
    }
  }

  void _setStatus(SafeZoneStatus status, [String? zoneName]) {
    setState(() {
      _currentSafeZoneInfo = SafeZoneInfo(
        status: status,
        zoneName: zoneName,
        lastUpdated: DateTime.now(),
      );
    });
    _handleExitAnnouncementIfNeeded();
  }

  Future<void> _dialPhone(String number) async {
    final sanitized = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: sanitized);
    try {
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Please dial $number using your phone app.',
              style: const TextStyle(fontSize: 17),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Please dial $number using your phone app.',
              style: const TextStyle(fontSize: 17),
            ),
          ),
        );
      }
    }
  }

  void _openEmergencyCallSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.phone_in_talk_rounded,
                    color: PatientAppTheme.helpRed,
                    size: 32,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Call Emergency',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: PatientAppTheme.deepNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Choose who you would like to call right now:',
                style: TextStyle(
                  fontSize: 18,
                  color: PatientAppTheme.secondaryText,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 66,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PatientAppTheme.helpRed,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  icon: const Icon(Icons.local_hospital_rounded, size: 28),
                  label: const Text(
                    'Call Emergency (911)',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _dialPhone('911');
                  },
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 60,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PatientAppTheme.helpRed,
                    side: const BorderSide(
                        color: PatientAppTheme.helpRed, width: 1.8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  icon: const Icon(Icons.call_rounded, size: 26),
                  label: const Text(
                    'Call International SOS (112)',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _dialPhone('112');
                  },
                ),
              ),
              if (widget.caregivers.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'CALL YOUR CAREGIVER',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: PatientAppTheme.secondaryText,
                  ),
                ),
                const SizedBox(height: 10),
                ...widget.caregivers.map((cg) {
                  final hasPhone = cg.phone != null && cg.phone!.trim().isNotEmpty;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      height: 64,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PatientAppTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: const Color(0xFFE2E8F0),
                          disabledForegroundColor: PatientAppTheme.secondaryText,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        icon: const Icon(Icons.person_rounded, size: 26),
                        label: Text(
                          hasPhone
                              ? 'Call ${cg.fullName} (${cg.phone})'
                              : '${cg.fullName} (No phone saved)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        onPressed: hasPhone
                            ? () {
                                Navigator.pop(ctx);
                                _dialPhone(cg.phone!);
                              }
                            : null,
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openVoiceRouteHome() {
    final cfg = widget.safeZoneConfig;
    final homeLat = cfg?.latitude ?? 12.9716;
    final homeLon = cfg?.longitude ?? 77.5946;
    final homeName = cfg?.name ?? 'Home';
    final radius = cfg?.radiusMeters?.toDouble() ?? 150.0;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VoiceRouteHomeScreen(
          destinationLatitude: homeLat,
          destinationLongitude: homeLon,
          destinationName: homeName,
          safeZoneRadiusMeters: radius,
          initialFix: widget.currentFix,
          landmarks: widget.landmarks,
        ),
      ),
    );
  }

  void _openAllMessagesSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, controller) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Messages from Caregiver',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: PatientAppTheme.deepNavy,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  controller: controller,
                  itemCount: widget.messages.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, idx) {
                    final msg = widget.messages[idx];
                    final localTime = msg.createdAt.toLocal();
                    final timeStr =
                        '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: msg.isRead
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: msg.isRead
                              ? PatientAppTheme.borders
                              : const Color(0xFF93C5FD),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                msg.senderName,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: PatientAppTheme.primaryBlue,
                                ),
                              ),
                              Text(
                                timeStr,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: PatientAppTheme.secondaryText,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            msg.content,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: PatientAppTheme.primaryText,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 48,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor:
                                          PatientAppTheme.primaryBlue,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.volume_up_rounded),
                                    label: const Text(
                                      'Hear Message',
                                      style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    onPressed: () {
                                      VoiceService.instance.speak(
                                        'Message from ${msg.senderName}. ${msg.content}',
                                      );
                                      if (!msg.isRead) {
                                        widget.onMarkMessageRead?.call(msg.id);
                                      }
                                    },
                                  ),
                                ),
                              ),
                              if (!msg.isRead) ...[
                                const SizedBox(width: 8),
                                SizedBox(
                                  height: 48,
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        widget.onMarkMessageRead?.call(msg.id),
                                    child: const Text(
                                      'Mark Read',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = PatientAppServices.instance.authRepository;
    final patientName = auth.currentUser?.fullName.isNotEmpty == true
        ? auth.currentUser!.fullName.split(' ').first
        : 'Friend';
    final linkCode = auth.currentUser?.linkCode;
    final isOutside =
        _currentSafeZoneInfo.effectiveStatus == SafeZoneStatus.outside;
    final isGpsUnavailable =
        _currentSafeZoneInfo.effectiveStatus == SafeZoneStatus.unavailable;
    final unconfiguredAuthenticated = auth.isAuthenticated &&
        widget.safeZoneConfig != null &&
        !widget.safeZoneConfig!.isUsable;
    final latestMessage =
        widget.messages.isNotEmpty ? widget.messages.first : null;

    return Scaffold(
      extendBodyBehindAppBar: false,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.shield_rounded,
              color: PatientAppTheme.primaryBlue,
              size: 28,
            ),
            SizedBox(width: 10),
            Text(
              'Wing',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 26,
                color: PatientAppTheme.deepNavy,
                letterSpacing: -0.4,
              ),
            ),
          ],
        ),
        backgroundColor: Colors.white.withValues(alpha: 0.85),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.0),
          child: Container(
            height: 1.0,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        actions: [
          IconButton(
            iconSize: 28,
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: PatientAppTheme.borders, width: 1.2),
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: PatientAppTheme.deepNavy,
                size: 24,
              ),
            ),
            tooltip: 'My Profile',
            onPressed: () {
              Navigator.of(context)
                  .push(
                MaterialPageRoute(
                  builder: (_) => const PatientProfileScreen(),
                ),
              )
                  .then((_) {
                if (mounted) setState(() {});
              });
            },
          ),
          if (widget.isDevMode)
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: IconButton(
                tooltip: 'Toggle Demo Simulator',
                icon: Icon(
                  _showSimulator ? Icons.tune_rounded : Icons.tune_outlined,
                  size: 24,
                  color: _showSimulator
                      ? PatientAppTheme.primaryBlue
                      : PatientAppTheme.secondaryText,
                ),
                onPressed: () {
                  setState(() {
                    _showSimulator = !_showSimulator;
                  });
                },
              ),
            ),
        ],
      ),
      body: GlassAtmosphere(
        isDark: false,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    if (widget.onRefreshSync != null) {
                      await widget.onRefreshSync!();
                    } else {
                      await _loadStatus();
                    }
                  },
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18.0, vertical: 16.0),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Large Greeting & Date
                            OrientationHeader(patientName: patientName),
                            const SizedBox(height: 16),

                            // Link Code banner shown on Home when unlinked so caregiver can connect quickly
                            if (linkCode != null && widget.caregivers.isEmpty)
                              Container(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: const Color(0xFF93C5FD),
                                    width: 1.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.link_rounded,
                                        color: PatientAppTheme.primaryBlue,
                                        size: 32),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'CAREGIVER LINK CODE',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.6,
                                              color:
                                                  PatientAppTheme.primaryBlue,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            linkCode,
                                            style: const TextStyle(
                                              fontSize: 24,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 2,
                                              color: PatientAppTheme.deepNavy,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      height: 48,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              PatientAppTheme.primaryBlue,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                        icon: const Icon(Icons.copy_rounded,
                                            size: 20),
                                        label: const Text(
                                          'Copy',
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        onPressed: () {
                                          Clipboard.setData(
                                              ClipboardData(text: linkCode));
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Link code copied!',
                                                style: TextStyle(fontSize: 17),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // 2. Safe Zone Status Hero Card
                            SafeZoneBanner(info: _currentSafeZoneInfo),

                            if (widget.safeZoneConfig?.isUsable == true) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: PatientAppTheme.borders,
                                    width: 1.4,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.radar_rounded,
                                      color: PatientAppTheme.primaryBlue,
                                      size: 24,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Safe Zone Active · ${widget.safeZoneConfig!.radiusMeters}m radius',
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          color: PatientAppTheme.deepNavy,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            if (unconfiguredAuthenticated) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                      color: const Color(0xFFFDE68A),
                                      width: 1.5),
                                ),
                                child: const Text(
                                  'Safe zone boundary not set yet. Ask your caregiver to set Home in Wing Caregiver.',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],

                            if (isGpsUnavailable &&
                                !unconfiguredAuthenticated &&
                                widget.onRetryLocation != null) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 58,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFB45309),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                  icon: const Icon(Icons.gps_fixed_rounded,
                                      size: 26),
                                  label: const Text(
                                    'Turn On Location',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  onPressed: widget.onRetryLocation,
                                ),
                              ),
                            ],

                            // 3. OUTSIDE SAFE ZONE -> Urgent Return Alert + Voice Route Way to Home
                            if (isOutside) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: PatientAppTheme.helpRed,
                                    width: 2,
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      color: PatientAppTheme.helpRed,
                                      size: 34,
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        'Please go back to your safe zone. Your caregiver has been alerted.',
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF991B1B),
                                          height: 1.3,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 76,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        PatientAppTheme.primaryBlue,
                                    foregroundColor: Colors.white,
                                    elevation: 3,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(22),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.record_voice_over_rounded,
                                    size: 32,
                                  ),
                                  label: const Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Get Route to Home',
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        'Voice guidance back home',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  onPressed: _openVoiceRouteHome,
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),

                            // 4. Caregiver Message Card (fast synced from caregiver)
                            if (latestMessage != null) ...[
                              _buildCaregiverMessageCard(latestMessage),
                              const SizedBox(height: 18),
                            ],

                            // 5. View Landmarks Map (Large high-contrast button card)
                            _SeniorActionCard(
                              icon: Icons.map_rounded,
                              iconBg: const Color(0xFFEFF6FF),
                              iconColor: PatientAppTheme.primaryBlue,
                              borderColor: const Color(0xFFBFDBFE),
                              title: 'View Landmarks Map',
                              subtitle: widget.landmarks.isEmpty
                                  ? 'See your location and Home on the map'
                                  : '${widget.landmarks.length} saved landmarks nearby',
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => LiveTrackingView(
                                      initialLandmarks: widget.landmarks,
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 14),

                            // 6. Call Emergency (Large high-contrast button card)
                            _SeniorActionCard(
                              icon: Icons.phone_in_talk_rounded,
                              iconBg: const Color(0xFFFEF2F2),
                              iconColor: PatientAppTheme.helpRed,
                              borderColor: const Color(0xFFFECACA),
                              title: 'Call Emergency',
                              subtitle: widget.caregivers.isNotEmpty
                                  ? 'Dial 911, 112, or call ${widget.caregivers.first.fullName}'
                                  : 'Dial emergency services (911 / 112)',
                              onTap: _openEmergencyCallSheet,
                            ),
                            const SizedBox(height: 22),

                            // 7. Send Alert (SOS Emergency Assistance)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 22),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: const Color(0xFFFCA5A5),
                                  width: 1.8,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFDC2626)
                                        .withValues(alpha: 0.08),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.emergency_outlined,
                                        color: PatientAppTheme.helpRed,
                                        size: 24,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'SEND ALERT',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.8,
                                          color: PatientAppTheme.helpRed,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Press below at any time if you feel lost or need immediate help.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                      color: PatientAppTheme.primaryText,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  EmergencySosButton(
                                    isDemoMode: !auth.isAuthenticated,
                                    onTriggered: () async {
                                      if (auth.isAuthenticated) {
                                        dynamic position;
                                        try {
                                          position = await LocationHelper
                                              .getCurrentPosition();
                                        } catch (_) {}
                                        try {
                                          await PatientAppServices
                                              .instance.patientRepository
                                              .triggerHelp(
                                            latitude: position?.latitude ??
                                                widget.currentFix?.latitude,
                                            longitude: position?.longitude ??
                                                widget.currentFix?.longitude,
                                          );
                                        } on ApiException catch (e) {
                                          if (e.code ==
                                              'DUPLICATE_HELP_REQUEST') {
                                            return;
                                          }
                                          rethrow;
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.isDevMode && _showSimulator) _buildSimulatorBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaregiverMessageCard(CaregiverMessageModel msg) {
    final localTime = msg.createdAt.toLocal();
    final timeStr =
        '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: msg.isRead ? Colors.white : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: msg.isRead
              ? PatientAppTheme.borders
              : PatientAppTheme.primaryBlue,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: PatientAppTheme.primaryBlue.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.mark_chat_unread_rounded,
                color: PatientAppTheme.primaryBlue,
                size: 24,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Message from ${msg.senderName}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: PatientAppTheme.primaryBlue,
                  ),
                ),
              ),
              Text(
                timeStr,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: PatientAppTheme.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            msg.content,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: PatientAppTheme.primaryText,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PatientAppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.volume_up_rounded, size: 24),
                    label: const Text(
                      'Hear Message',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    onPressed: () {
                      VoiceService.instance.speak(
                        'Message from ${msg.senderName}. ${msg.content}',
                      );
                      if (!msg.isRead) {
                        widget.onMarkMessageRead?.call(msg.id);
                      }
                    },
                  ),
                ),
              ),
              if (widget.messages.length > 1) ...[
                const SizedBox(width: 10),
                SizedBox(
                  height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PatientAppTheme.deepNavy,
                      side: const BorderSide(
                        color: PatientAppTheme.primaryBlue,
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _openAllMessagesSheet,
                    child: Text(
                      'All (${widget.messages.length})',
                      style: const TextStyle(
                        fontSize: 17,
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
    );
  }

  Widget _buildSimulatorBar() {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.9),
              width: 1.2,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Live Status Simulator',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: PatientAppTheme.primaryText,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _showSimulator = false),
                        child: const Icon(Icons.close,
                            size: 20, color: PatientAppTheme.secondaryText),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('Inside Home', SafeZoneStatus.inside,
                            'Home'),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                            'Outside Zone', SafeZoneStatus.outside, null),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                            'Locating GPS', SafeZoneStatus.locating, null),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                            'Location Paused', SafeZoneStatus.unavailable, null),
                        const SizedBox(width: 8),
                        _buildFilterChip(
                            'Signal Delayed', SafeZoneStatus.stale, 'Home'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(
      String label, SafeZoneStatus status, String? zoneName) {
    final isSelected = _currentSafeZoneInfo.effectiveStatus == status;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isSelected
              ? PatientAppTheme.primaryBlue
              : PatientAppTheme.primaryText,
        ),
      ),
      selected: isSelected,
      selectedColor: const Color(0xFFEFF6FF),
      backgroundColor: Colors.white,
      side: BorderSide(
        color:
            isSelected ? PatientAppTheme.primaryBlue : PatientAppTheme.borders,
      ),
      onSelected: (_) => _setStatus(status, zoneName),
    );
  }
}

class _SeniorActionCard extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final Color borderColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SeniorActionCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.borderColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor, width: 1.8),
            boxShadow: [
              BoxShadow(
                color: iconColor.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: iconColor, size: 34),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: PatientAppTheme.deepNavy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: PatientAppTheme.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: iconColor, size: 32),
            ],
          ),
        ),
      ),
    );
  }
}
