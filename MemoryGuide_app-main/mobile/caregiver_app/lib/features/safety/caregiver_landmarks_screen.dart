import 'package:flutter/material.dart';
import '../../core/services/caregiver_service_locator.dart';
import '../../data/models/caregiver_models.dart';
import 'interactive_map.dart';

const _forest = Color(0xFF174D43);
const _mint = Color(0xFFE7F3EC);
const _ink = Color(0xFF1D2C27);
const _muted = Color(0xFF64748B);
const _line = Color(0xFFE2E8F0);
const _red = Color(0xFFDC2626);

/// Interactive Landmark Manager for caregivers.
/// Allows tapping the map, searching an address, or using the patient's current GPS
/// to add and manage familiar landmarks that immediately sync to the patient's Wing app.
class CaregiverLandmarksScreen extends StatefulWidget {
  final LinkedPatient patient;
  final PatientStatus? patientStatus;
  final PatientSettings? patientSettings;

  const CaregiverLandmarksScreen({
    super.key,
    required this.patient,
    this.patientStatus,
    this.patientSettings,
  });

  @override
  State<CaregiverLandmarksScreen> createState() =>
      _CaregiverLandmarksScreenState();
}

class _CaregiverLandmarksScreenState extends State<CaregiverLandmarksScreen> {
  final _nameCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  List<LandmarkItem> _landmarks = [];
  late MapCoordinate _selectedCoord;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final lat = widget.patientStatus?.latitude ??
        widget.patientSettings?.safeZoneLatitude ??
        12.9716;
    final lon = widget.patientStatus?.longitude ??
        widget.patientSettings?.safeZoneLongitude ??
        77.5946;
    _selectedCoord = MapCoordinate(lat, lon);
    _loadLandmarks();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLandmarks() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final items = await CaregiverServiceLocator.instance.caregiverRepository
          .getLandmarks(widget.patient.patientId);
      if (mounted) {
        setState(() {
          _landmarks = items;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _addLandmark() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter a landmark name (e.g. City Park).');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await CaregiverServiceLocator.instance.caregiverRepository.createLandmark(
        patientId: widget.patient.patientId,
        name: name,
        latitude: _selectedCoord.latitude,
        longitude: _selectedCoord.longitude,
        notes: _notesCtrl.text.trim(),
      );
      _nameCtrl.clear();
      _notesCtrl.clear();
      await _loadLandmarks();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _forest,
            content: Text('Added landmark "$name" and synced to patient app.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _deleteLandmark(LandmarkItem lm) async {
    try {
      await CaregiverServiceLocator.instance.caregiverRepository
          .deleteLandmark(widget.patient.patientId, lm.id);
      await _loadLandmarks();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Removed "${lm.name}".')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove landmark: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final homeCoord = (widget.patientSettings?.safeZoneLatitude != null &&
            widget.patientSettings?.safeZoneLongitude != null)
        ? MapCoordinate(
            widget.patientSettings!.safeZoneLatitude!,
            widget.patientSettings!.safeZoneLongitude!,
          )
        : null;

    final patientCoord = (widget.patientStatus?.latitude != null &&
            widget.patientStatus?.longitude != null)
        ? MapCoordinate(
            widget.patientStatus!.latitude!,
            widget.patientStatus!.longitude!,
          )
        : null;

    final mapLandmarks = [
      ..._landmarks.map(
        (lm) => MapLandmark(
          id: lm.id,
          name: lm.name,
          coordinate: MapCoordinate(lm.latitude, lm.longitude),
          notes: lm.notes,
        ),
      ),
      MapLandmark(
        id: 'new-selection',
        name: _nameCtrl.text.trim().isEmpty
            ? 'New Pin'
            : _nameCtrl.text.trim(),
        coordinate: _selectedCoord,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Landmarks · ${widget.patient.patient.fullName}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                MemoryGuideInteractiveMap(
                  initialCenter: _selectedCoord,
                  initialZoom: 16.0,
                  homeLocation: homeCoord,
                  safeZoneRadiusMeters:
                      widget.patientSettings?.safeZoneEnabled == true
                          ? widget.patientSettings?.safeZoneRadiusMeters
                          : null,
                  patientLocation: patientCoord,
                  landmarks: mapLandmarks,
                  isEditable: true,
                  onLocationSelected: (coord) {
                    setState(() => _selectedCoord = coord);
                  },
                ),
                Positioned(
                  top: 72,
                  left: 14,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.touch_app_rounded, size: 16, color: _forest),
                        SizedBox(width: 6),
                        Text(
                          'Tap map or search to place landmark',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: Container(
              color: Colors.white,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Pin: ${_selectedCoord.latitude.toStringAsFixed(5)}, ${_selectedCoord.longitude.toStringAsFixed(5)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _forest,
                          ),
                        ),
                        if (patientCoord != null)
                          TextButton.icon(
                            onPressed: () {
                              setState(() => _selectedCoord = patientCoord);
                            },
                            icon: const Icon(Icons.my_location_rounded, size: 18),
                            label: const Text(
                              'Use Patient GPS',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (_error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: _red, fontSize: 14),
                        ),
                      ),
                    ],
                    TextField(
                      controller: _nameCtrl,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Landmark Name (e.g. City Park, Pharmacy)',
                        prefixIcon: Icon(Icons.place_rounded, color: _forest),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notesCtrl,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Helpful Notes for Patient (optional)',
                        prefixIcon: Icon(Icons.notes_rounded, color: _forest),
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
                        onPressed: _isSaving ? null : _addLandmark,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.add_location_alt_rounded),
                        label: const Text(
                          'Add Landmark',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Saved Landmarks (${_landmarks.length})',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_isLoading)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(color: _forest),
                        ),
                      )
                    else if (_landmarks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'No landmarks added yet. Tap the map above and press Add Landmark.',
                          style: TextStyle(fontSize: 15, color: _muted),
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _landmarks.length,
                        separatorBuilder: (_, _) => const Divider(color: _line),
                        itemBuilder: (_, idx) {
                          final lm = _landmarks[idx];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: _mint,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.place_rounded,
                                  color: _forest, size: 22),
                            ),
                            title: Text(
                              lm.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: _ink,
                              ),
                            ),
                            subtitle: Text(
                              [
                                '${lm.latitude.toStringAsFixed(4)}, ${lm.longitude.toStringAsFixed(4)}',
                                if (lm.notes != null && lm.notes!.isNotEmpty)
                                  lm.notes!,
                              ].join(' · '),
                              style:
                                  const TextStyle(fontSize: 14, color: _muted),
                            ),
                            onTap: () {
                              setState(() {
                                _selectedCoord =
                                    MapCoordinate(lm.latitude, lm.longitude);
                              });
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: _red, size: 22),
                              tooltip: 'Delete landmark',
                              onPressed: () => _deleteLandmark(lm),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
