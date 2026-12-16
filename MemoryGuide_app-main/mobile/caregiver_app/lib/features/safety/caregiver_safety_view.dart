import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/caregiver_realtime_service.dart';
import '../../core/services/caregiver_service_locator.dart';
import '../../core/services/push_notification_service.dart';
import '../../data/models/caregiver_models.dart';
import 'caregiver_landmarks_screen.dart';
import 'caregiver_patient_tracking_screen.dart';
import 'interactive_map.dart';
import 'safe_zone_config_screen.dart';

const _forest = Color(0xFF174D43);
const _mint = Color(0xFFE7F3EC);
const _ink = Color(0xFF1D2C27);
const _muted = Color(0xFF64748B);
const _line = Color(0xFFE2E8F0);
const _red = Color(0xFFDC2626);
const _softRed = Color(0xFFFEF2F2);
const _green = Color(0xFF15803D);
const _softGreen = Color(0xFFE8F5EC);

class CaregiverSafetySection extends StatefulWidget {
  const CaregiverSafetySection({super.key});

  @override
  State<CaregiverSafetySection> createState() => _CaregiverSafetySectionState();
}

class _CaregiverSafetySectionState extends State<CaregiverSafetySection>
    with WidgetsBindingObserver {
  List<LinkedPatient> _patients = [];
  LinkedPatient? _selectedPatient;
  PatientStatus? _patientStatus;
  PatientSettings? _patientSettings;
  List<LandmarkItem> _landmarks = [];
  List<AlertItem> _alerts = [];
  List<CaregiverMessageItem> _messages = [];

  final _messageController = TextEditingController();
  bool _isSendingMessage = false;
  bool _isLoading = true;
  String? _errorMessage;

  Timer? _pollingTimer;
  StreamSubscription<PushEvent>? _pushSub;
  CaregiverRealtimeService? _realtimeService;
  StreamSubscription<String>? _sseSub;
  bool _isRefreshing = false;
  final Set<String> _announcedAlertIds = {};
  bool _initialAlertsLoaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
    _startPolling();
    _subscribeToPushEvents();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _pushSub?.cancel();
    _sseSub?.cancel();
    _realtimeService?.dispose();
    _messageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      refreshPatientLive(silent: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _pollingTimer?.cancel();
    }
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted && _selectedPatient != null) {
        refreshPatientLive(silent: true);
      }
    });
  }

  void _connectRealtimeForPatient(String patientId) {
    final token = CaregiverServiceLocator.instance.authRepository.token;
    if (token == null || token.isEmpty || patientId.isEmpty) return;

    _realtimeService ??= CaregiverRealtimeService();
    _sseSub ??= _realtimeService!.events.listen((eventType) {
      if (!mounted || _selectedPatient == null) return;
      if (eventType == 'alert_updated') {
        _showLiveAlertBannerIfNeeded();
      }
      refreshPatientLive(silent: true);
    });
    _realtimeService!.connect(patientId: patientId, token: token);
  }

  Future<void> _showLiveAlertBannerIfNeeded() async {
    if (_selectedPatient == null) return;
    try {
      final alerts = await CaregiverServiceLocator.instance.caregiverRepository
          .getPatientAlerts(_selectedPatient!.patientId);
      final openAlerts = alerts.where((a) => a.status == 'open').toList();
      if (openAlerts.isNotEmpty && mounted) {
        final latest = openAlerts.first;
        final text = latest.alertType == 'geofence_exit'
            ? '${_selectedPatient!.patient.fullName} moved outside the safe zone!'
            : '${_selectedPatient!.patient.fullName} sent an emergency alert!';
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: _red,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 7),
              content: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
      }
    } catch (_) {}
  }

  void _subscribeToPushEvents() {
    _pushSub = CaregiverServiceLocator.instance.pushNotificationService.events
        .listen((event) {
      if (!mounted) return;

      if (event.source == PushSource.foreground) {
        final patientName = _patients.isNotEmpty
            ? _patients
                .firstWhere(
                  (p) => p.patientId == event.patientId,
                  orElse: () => _selectedPatient ?? _patients.first,
                )
                .patient
                .fullName
            : 'Patient';
        final actionText = event.type == 'geofence_exit'
            ? '$patientName left the safe zone!'
            : '$patientName needs help (Alert)!';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            content: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    actionText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Open',
              textColor: Colors.white,
              onPressed: () {
                _selectPatientAndRefresh(event.patientId);
              },
            ),
          ),
        );
      } else {
        _selectPatientAndRefresh(event.patientId);
      }
    });
  }

  void _selectPatientAndRefresh(String patientId) {
    if (patientId.isNotEmpty && _patients.any((p) => p.patientId == patientId)) {
      setState(() {
        _selectedPatient =
            _patients.firstWhere((p) => p.patientId == patientId);
      });
      _loadSelectedPatientDetails(patientId);
    } else {
      refreshPatientLive(silent: true);
    }
  }

  Future<void> refreshPatientLive({bool silent = true}) async {
    if (_isRefreshing || _selectedPatient == null) return;
    _isRefreshing = true;
    try {
      final repo = CaregiverServiceLocator.instance.caregiverRepository;
      final pid = _selectedPatient!.patientId;
      final results = await Future.wait([
        repo.getPatientAlerts(pid),
        repo.getPatientStatus(pid),
        repo.getPatientSettings(pid),
        repo.getLandmarks(pid),
        repo.getMessages(pid),
      ]);
      if (mounted) {
        final newAlerts = results[0] as List<AlertItem>;
        setState(() {
          _alerts = newAlerts;
          _patientStatus = results[1] as PatientStatus;
          _patientSettings = results[2] as PatientSettings;
          _landmarks = results[3] as List<LandmarkItem>;
          _messages = results[4] as List<CaregiverMessageItem>;
        });
        _notifyForNewOpenAlerts(newAlerts);
      }
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to refresh: $e')),
        );
      }
    } finally {
      _isRefreshing = false;
    }
  }

  void _notifyForNewOpenAlerts(List<AlertItem> alerts) {
    if (!_initialAlertsLoaded) {
      _initialAlertsLoaded = true;
      for (final a in alerts) {
        if (a.status != 'resolved') _announcedAlertIds.add(a.id);
      }
      return;
    }

    for (final alert in alerts) {
      if (alert.status == 'open' && !_announcedAlertIds.contains(alert.id)) {
        _announcedAlertIds.add(alert.id);
        final patientName = _selectedPatient?.patient.fullName ?? 'Patient';
        final isExit = alert.alertType == 'geofence_exit';
        final text = isExit
            ? 'ALERT: $patientName moved outside the safe zone!'
            : 'EMERGENCY: $patientName sent an alert!';
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: _red,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 9),
              content: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
              action: isExit
                  ? SnackBarAction(
                      label: 'Send Return Msg',
                      textColor: Colors.white,
                      onPressed: () {
                        _sendMessage(
                          'Please go back inside your safe zone right away.',
                        );
                      },
                    )
                  : null,
            ),
          );
        break;
      }
    }
  }

  Future<void> _loadData() async {
    final auth = CaregiverServiceLocator.instance.authRepository;
    if (!auth.isAuthenticated) {
      setState(() {
        _isLoading = false;
        _patients = [];
        _selectedPatient = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final repo = CaregiverServiceLocator.instance.caregiverRepository;
    try {
      final list = await repo.listLinkedPatients();
      if (!mounted) return;

      _patients = list;
      if (list.isNotEmpty) {
        _selectedPatient = _selectedPatient != null &&
                list.any((p) => p.patientId == _selectedPatient!.patientId)
            ? list.firstWhere((p) => p.patientId == _selectedPatient!.patientId)
            : list.first;

        await _loadSelectedPatientDetails(_selectedPatient!.patientId);
      } else {
        _selectedPatient = null;
        _patientStatus = null;
        _patientSettings = null;
        _landmarks = [];
        _alerts = [];
        _messages = [];
      }
    } catch (e) {
      if (mounted) {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadSelectedPatientDetails(String patientId) async {
    _connectRealtimeForPatient(patientId);
    final repo = CaregiverServiceLocator.instance.caregiverRepository;
    try {
      final results = await Future.wait([
        repo.getPatientStatus(patientId),
        repo.getPatientSettings(patientId),
        repo.getPatientAlerts(patientId),
        repo.getLandmarks(patientId),
        repo.getMessages(patientId),
      ]);

      if (mounted) {
        setState(() {
          _patientStatus = results[0] as PatientStatus;
          _patientSettings = results[1] as PatientSettings;
          _alerts = results[2] as List<AlertItem>;
          _landmarks = results[3] as List<LandmarkItem>;
          _messages = results[4] as List<CaregiverMessageItem>;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Error loading patient status: $e';
        });
      }
    }
  }

  Future<void> _showLinkPatientDialog() async {
    final codeController = TextEditingController();
    String? dialogError;
    bool isLinking = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.link_rounded, color: _forest),
              SizedBox(width: 8),
              Text(
                'Connect to Patient',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enter the 8-character Link Code shown on the patient’s Wing app.',
                style: TextStyle(fontSize: 15, color: _muted),
              ),
              const SizedBox(height: 16),
              if (dialogError != null) ...[
                Text(
                  dialogError!,
                  style: const TextStyle(color: _red, fontSize: 14),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: codeController,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
                decoration: InputDecoration(
                  labelText: 'Patient Link Code',
                  hintText: 'e.g. DEVLINK1',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isLinking ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _forest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: isLinking
                  ? null
                  : () async {
                      final code = codeController.text.trim();
                      if (code.isEmpty) {
                        setDialogState(
                            () => dialogError = 'Please enter a link code');
                        return;
                      }
                      setDialogState(() {
                        isLinking = true;
                        dialogError = null;
                      });
                      try {
                        await CaregiverServiceLocator
                            .instance.caregiverRepository
                            .linkPatient(code);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        _loadData();
                      } catch (e) {
                        setDialogState(() {
                          isLinking = false;
                          dialogError =
                              e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: isLinking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Connect Patient'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendMessage([String? preset]) async {
    if (_selectedPatient == null) return;
    final content = (preset ?? _messageController.text).trim();
    if (content.isEmpty) return;

    setState(() => _isSendingMessage = true);
    try {
      await CaregiverServiceLocator.instance.caregiverRepository.sendMessage(
        patientId: _selectedPatient!.patientId,
        content: content,
      );
      if (preset == null) _messageController.clear();
      await refreshPatientLive(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _forest,
            content: Text(
              'Message sent to ${_selectedPatient!.patient.fullName}.',
              style: const TextStyle(fontSize: 15),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send message: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSendingMessage = false);
    }
  }

  Future<void> _callPatient(String phone) async {
    final sanitized = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: sanitized));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Dial $phone from your phone app.')),
        );
      }
    }
  }

  Future<void> _acknowledgeAlert(String alertId) async {
    try {
      await CaregiverServiceLocator.instance.caregiverRepository
          .patchAlert(alertId, 'acknowledged');
      if (_selectedPatient != null) {
        _loadSelectedPatientDetails(_selectedPatient!.patientId);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to acknowledge alert: $e')),
        );
      }
    }
  }

  Future<void> _resolveAlert(String alertId) async {
    try {
      await CaregiverServiceLocator.instance.caregiverRepository
          .patchAlert(alertId, 'resolved');
      if (_selectedPatient != null) {
        _loadSelectedPatientDetails(_selectedPatient!.patientId);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to resolve alert: $e')),
        );
      }
    }
  }

  Future<void> _openSafeZoneDialog() async {
    if (_selectedPatient == null || _patientSettings == null) return;

    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SafeZoneConfigScreen(
          patient: _selectedPatient!,
          initialSettings: _patientSettings!,
          patientStatus: _patientStatus,
        ),
      ),
    );

    if (updated == true && mounted) {
      _loadSelectedPatientDetails(_selectedPatient!.patientId);
    }
  }

  Future<void> _openLandmarksScreen() async {
    if (_selectedPatient == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CaregiverLandmarksScreen(
          patient: _selectedPatient!,
          patientStatus: _patientStatus,
          patientSettings: _patientSettings,
        ),
      ),
    );
    if (mounted && _selectedPatient != null) {
      _loadSelectedPatientDetails(_selectedPatient!.patientId);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(32.0),
          child: Center(
            child: CircularProgressIndicator(color: _forest),
          ),
        ),
      );
    }

    final mapLandmarks = _landmarks
        .map((lm) => MapLandmark(
              id: lm.id,
              name: lm.name,
              coordinate: MapCoordinate(lm.latitude, lm.longitude),
              notes: lm.notes,
            ))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Connect to Patient & Patient Selector
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: _line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 380;
                final dropdown = _patients.isEmpty
                    ? const Text(
                        'No patients connected yet',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: _muted,
                        ),
                      )
                    : DropdownButtonHideUnderline(
                        child: DropdownButton<LinkedPatient>(
                          value: _selectedPatient,
                          isExpanded: true,
                          items: _patients.map((p) {
                            return DropdownMenuItem<LinkedPatient>(
                              value: p,
                              child: Text(
                                '${p.patient.fullName} (${p.patient.email})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: _ink,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (p) {
                            if (p != null) {
                              setState(() => _selectedPatient = p);
                              _loadSelectedPatientDetails(p.patientId);
                            }
                          },
                        ),
                      );

                final linkButton = ElevatedButton.icon(
                  onPressed: _showLinkPatientDialog,
                  icon: const Icon(Icons.add_link_rounded, size: 20),
                  label: const Text(
                    'Connect Patient',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _mint,
                    foregroundColor: _forest,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.supervised_user_circle_rounded,
                              color: _forest, size: 28),
                          const SizedBox(width: 10),
                          Expanded(child: dropdown),
                        ],
                      ),
                      const SizedBox(height: 10),
                      linkButton,
                    ],
                  );
                }

                return Row(
                  children: [
                    const Icon(Icons.supervised_user_circle_rounded,
                        color: _forest, size: 28),
                    const SizedBox(width: 12),
                    Expanded(child: dropdown),
                    const SizedBox(width: 8),
                    linkButton,
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),

        if (_errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _softRed,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: _red, fontSize: 15),
            ),
          ),
          const SizedBox(height: 14),
        ],

        if (_selectedPatient == null)
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: _line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                children: [
                  const Icon(Icons.link_off_rounded, size: 52, color: _muted),
                  const SizedBox(height: 14),
                  const Text(
                    'No Connected Patients',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ask the patient for their 8-character Link Code on their Wing app, then tap Connect Patient below.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: _muted, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _forest,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _showLinkPatientDialog,
                      icon: const Icon(Icons.add_link_rounded, size: 22),
                      label: const Text(
                        'Connect to Patient Now',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          // 2. Active Alerts Card (Get alerts if they move out or press SOS)
          _buildAlertsCard(),
          const SizedBox(height: 16),

          // 3. Track Patient Location + Safe Zone + Landmarks
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: _line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: _mint,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.location_on_rounded,
                                color: _forest, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_selectedPatient!.patient.fullName}’s Location',
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: _ink,
                                ),
                              ),
                              Text(
                                _patientStatus?.recordedAt != null
                                    ? 'Updated ${_patientStatus!.recordedAt!.toLocal().hour.toString().padLeft(2, '0')}:${_patientStatus!.recordedAt!.toLocal().minute.toString().padLeft(2, '0')}'
                                    : 'Awaiting GPS update',
                                style: const TextStyle(
                                    fontSize: 14, color: _muted),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_selectedPatient!.patient.phone != null &&
                              _selectedPatient!.patient.phone!.isNotEmpty) ...[
                            IconButton(
                              tooltip: 'Call Patient',
                              icon: const Icon(Icons.phone_rounded,
                                  color: _forest),
                              onPressed: () =>
                                  _callPatient(_selectedPatient!.patient.phone!),
                            ),
                          ],
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: _patientStatus?.insideSafeZone == true
                                  ? _softGreen
                                  : _patientStatus?.insideSafeZone == false
                                      ? _softRed
                                      : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _patientStatus?.insideSafeZone == true
                                    ? const Color(0xFFBBF7D0)
                                    : _patientStatus?.insideSafeZone == false
                                        ? const Color(0xFFFECACA)
                                        : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _patientStatus?.insideSafeZone == true
                                      ? Icons.check_circle_rounded
                                      : _patientStatus?.insideSafeZone == false
                                          ? Icons.warning_rounded
                                          : Icons.gps_not_fixed_rounded,
                                  size: 18,
                                  color: _patientStatus?.insideSafeZone == true
                                      ? _green
                                      : _patientStatus?.insideSafeZone == false
                                          ? _red
                                          : _muted,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _patientStatus?.insideSafeZone == true
                                      ? 'Inside Safe Zone'
                                      : _patientStatus?.insideSafeZone == false
                                          ? 'Outside Safe Zone'
                                          : _patientSettings?.safeZoneEnabled ==
                                                  true
                                              ? 'Locating...'
                                              : 'Safe Zone Not Set',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color:
                                        _patientStatus?.insideSafeZone == true
                                            ? _green
                                            : _patientStatus?.insideSafeZone ==
                                                    false
                                                ? _red
                                                : _muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Location details & Safe Zone Boundary summary
                  _buildMetricsSummary(),

                  // Embedded Live Map Preview
                  if (_patientSettings?.safeZoneLatitude != null ||
                      _patientStatus?.latitude != null ||
                      mapLandmarks.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      height: 220,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: MemoryGuideInteractiveMap(
                        initialCenter: _patientStatus?.latitude != null
                            ? MapCoordinate(_patientStatus!.latitude!,
                                _patientStatus!.longitude!)
                            : (_patientSettings?.safeZoneLatitude != null
                                ? MapCoordinate(
                                    _patientSettings!.safeZoneLatitude!,
                                    _patientSettings!.safeZoneLongitude!)
                                : mapLandmarks.first.coordinate),
                        initialZoom: 15.5,
                        homeLocation:
                            (_patientSettings?.safeZoneLatitude != null &&
                                    _patientSettings?.safeZoneLongitude != null)
                                ? MapCoordinate(
                                    _patientSettings!.safeZoneLatitude!,
                                    _patientSettings!.safeZoneLongitude!)
                                : null,
                        safeZoneRadiusMeters:
                            _patientSettings?.safeZoneEnabled == true
                                ? _patientSettings?.safeZoneRadiusMeters
                                : null,
                        patientLocation: (_patientStatus?.latitude != null &&
                                _patientStatus?.longitude != null)
                            ? MapCoordinate(_patientStatus!.latitude!,
                                _patientStatus!.longitude!)
                            : null,
                        patientAccuracyMeters: _patientStatus?.accuracyMeters,
                        landmarks: mapLandmarks,
                        visualState: _patientStatus?.insideSafeZone == true
                            ? GeofenceVisualState.inside
                            : _patientStatus?.insideSafeZone == false
                                ? GeofenceVisualState.outside
                                : GeofenceVisualState.uncertain,
                        isEditable: false,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // Primary Caregiver Actions: Track Location, Set Safe Zone Boundary, Add Landmarks
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _forest,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.map_rounded, size: 20),
                          label: const Text(
                            'Track Patient Location',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CaregiverPatientTrackingScreen(
                                  patient: _selectedPatient!,
                                  settings: _patientSettings,
                                  landmarks: _landmarks,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _forest,
                            side: const BorderSide(color: _forest, width: 1.4),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.radar_rounded, size: 20),
                          label: const Text(
                            'Set Safe Zone Boundary',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          onPressed: _openSafeZoneDialog,
                        ),
                      ),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _forest,
                            side: const BorderSide(color: _forest, width: 1.4),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.place_rounded, size: 20),
                          label: Text(
                            'Add Landmarks (${_landmarks.length})',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          onPressed: _openLandmarksScreen,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. Send Message to Patient Card (instant sync to patient app)
          _buildSendMessageCard(),
        ],
      ],
    );
  }

  Widget _buildMetricsSummary() {
    final hasHome = _patientSettings?.safeZoneLatitude != null &&
        _patientSettings?.safeZoneLongitude != null;
    final hasPatient = _patientStatus?.latitude != null &&
        _patientStatus?.longitude != null;

    double? distanceMeters;
    if (hasHome && hasPatient) {
      distanceMeters = Geolocator.distanceBetween(
        _patientSettings!.safeZoneLatitude!,
        _patientSettings!.safeZoneLongitude!,
        _patientStatus!.latitude!,
        _patientStatus!.longitude!,
      );
    }

    final String distanceDisplay;
    if (!hasHome) {
      distanceDisplay = 'Set safe zone boundary to measure';
    } else if (!hasPatient) {
      distanceDisplay = 'Waiting for patient GPS';
    } else if (distanceMeters != null) {
      distanceDisplay = distanceMeters < 1000
          ? '${distanceMeters.toStringAsFixed(0)} m from Home'
          : '${(distanceMeters / 1000).toStringAsFixed(2)} km from Home';
    } else {
      distanceDisplay = 'Waiting for patient GPS';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.my_location_rounded, size: 20, color: _forest),
              const SizedBox(width: 8),
              const Text(
                'Coordinates: ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Text(
                  hasPatient
                      ? '${_patientStatus!.latitude!.toStringAsFixed(5)}, ${_patientStatus!.longitude!.toStringAsFixed(5)}'
                      : 'No GPS fix yet',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.straighten_rounded, size: 20, color: _forest),
              const SizedBox(width: 8),
              const Text(
                'Distance: ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Text(
                  distanceDisplay,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.radar_rounded, size: 20, color: _forest),
              const SizedBox(width: 8),
              const Text(
                'Safe Zone: ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Text(
                  _patientSettings?.safeZoneEnabled == true
                      ? 'Active · ${_patientSettings!.safeZoneRadiusMeters.toInt()}m radius'
                      : 'Not configured yet',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color:
                        _patientSettings?.safeZoneEnabled == true ? _green : _muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSendMessageCard() {
    const quickTemplates = [
      'I am on my way to you.',
      'Please head back home.',
      'Everything is okay. Call me anytime.',
    ];

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: _line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _mint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.chat_rounded,
                      color: _forest, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Send Message to ${_selectedPatient!.patient.fullName}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                        ),
                      ),
                      const Text(
                        'Appears immediately on the patient’s Wing screen',
                        style: TextStyle(fontSize: 14, color: _muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: quickTemplates
                  .map(
                    (tpl) => ActionChip(
                      label: Text(
                        tpl,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _forest,
                        ),
                      ),
                      backgroundColor: _mint,
                      side: BorderSide.none,
                      onPressed: _isSendingMessage
                          ? null
                          : () => _messageController.text = tpl,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _messageController,
              maxLines: 2,
              style: const TextStyle(fontSize: 17),
              decoration: const InputDecoration(
                hintText: 'Write a clear, reassuring message...',
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _forest,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isSendingMessage ? null : () => _sendMessage(),
                icon: _isSendingMessage
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, size: 20),
                label: const Text(
                  'Send Message Now',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            if (_messages.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Recent Messages',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 8),
              ..._messages.take(3).map((msg) {
                final t = msg.createdAt.toLocal();
                final timeStr =
                    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _line),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              msg.content,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: _ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$timeStr · ${msg.isRead ? "Read by patient" : "Delivered"}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: msg.isRead ? _green : _muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAlertsCard() {
    final openAlerts = _alerts.where((a) => a.status != 'resolved').toList();
    final isOutsideNow = _patientStatus?.insideSafeZone == false ||
        openAlerts.any((a) => a.alertType == 'geofence_exit');
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: (openAlerts.isNotEmpty || isOutsideNow)
              ? const Color(0xFFFCA5A5)
              : _line,
          width: (openAlerts.isNotEmpty || isOutsideNow) ? 1.8 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.notifications_active_rounded,
                        color: _forest, size: 24),
                    SizedBox(width: 10),
                    Text(
                      'Safety & Boundary Alerts',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                  ],
                ),
                if (openAlerts.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: _softRed,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${openAlerts.length} Open',
                      style: const TextStyle(
                        color: _red,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
              ],
            ),
            if (isOutsideNow) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _softRed,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _red, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${_selectedPatient!.patient.fullName} is outside the safe zone. Ask them to return home.',
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _red,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text(
                          'Send "Go Back to Safe Zone" Alert',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w800),
                        ),
                        onPressed: _isSendingMessage
                            ? null
                            : () => _sendMessage(
                                  'Please go back inside your safe zone right away.',
                                ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (openAlerts.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _softGreen,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified_rounded, color: _green, size: 24),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'All Clear · No active help alerts or safe-zone exits.',
                        style: TextStyle(
                          color: _green,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: openAlerts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final alert = openAlerts[index];
                  final isHelp = alert.alertType == 'help_request';

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isHelp ? _softRed : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isHelp
                            ? const Color(0xFFFECACA)
                            : const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isHelp
                                  ? Icons.emergency_rounded
                                  : Icons.warning_amber_rounded,
                              color: isHelp ? _red : const Color(0xFFD97706),
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isHelp
                                    ? 'Emergency Help Alert'
                                    : 'Left Safe Zone Boundary',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: isHelp ? _red : const Color(0xFF92400E),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                alert.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: alert.status == 'acknowledged'
                                      ? _forest
                                      : _red,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (alert.message != null && alert.message!.isNotEmpty)
                          Text(
                            alert.message!,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Time: ${alert.createdAt.toLocal().hour.toString().padLeft(2, '0')}:${alert.createdAt.toLocal().minute.toString().padLeft(2, '0')}'
                          '${alert.latitude != null ? ' · (${alert.latitude!.toStringAsFixed(4)}, ${alert.longitude!.toStringAsFixed(4)})' : ''}',
                          style: const TextStyle(fontSize: 14, color: _muted),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            if (alert.latitude != null &&
                                alert.longitude != null)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                    foregroundColor: _forest),
                                icon: const Icon(
                                    Icons.location_searching_rounded,
                                    size: 18),
                                label: const Text('View on Map',
                                    style: TextStyle(fontSize: 14)),
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          CaregiverPatientTrackingScreen(
                                        patient: _selectedPatient!,
                                        settings: _patientSettings,
                                        landmarks: _landmarks,
                                        targetLatitude: alert.latitude,
                                        targetLongitude: alert.longitude,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            if (alert.status == 'open')
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _forest,
                                  side: const BorderSide(color: _forest),
                                ),
                                onPressed: () => _acknowledgeAlert(alert.id),
                                child: const Text('Acknowledge',
                                    style: TextStyle(fontSize: 14)),
                              ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _forest,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _resolveAlert(alert.id),
                              child: const Text('Resolve',
                                  style: TextStyle(fontSize: 14)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
