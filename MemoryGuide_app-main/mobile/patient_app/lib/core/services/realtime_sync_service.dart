import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

/// Listens to Server-Sent Events at `/api/v1/patients/{patientId}/events`
/// so caregiver changes (safe zone, landmarks, messages, linking) appear
/// in the patient app almost instantaneously.
class RealtimeSyncService {
  final StreamController<String> _eventController =
      StreamController<String>.broadcast();
  http.Client? _client;
  StreamSubscription<String>? _lineSub;
  Timer? _reconnectTimer;
  bool _disposed = false;
  bool _connected = false;
  String? _patientId;
  String? _token;

  Stream<String> get events => _eventController.stream;
  bool get isConnected => _connected;

  void connect({required String patientId, required String token}) {
    if (_disposed || patientId.isEmpty || token.isEmpty) return;
    if (_patientId == patientId && _token == token && _client != null) return;
    disconnect();
    _patientId = patientId;
    _token = token;
    _openStream();
  }

  Future<void> _openStream() async {
    if (_disposed || _patientId == null || _token == null) return;
    try {
      final client = http.Client();
      _client = client;
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/patients/$_patientId/events');
      final request = http.Request('GET', uri);
      request.headers['Authorization'] = 'Bearer $_token';
      request.headers['Accept'] = 'text/event-stream';
      request.headers['Cache-Control'] = 'no-cache';

      final response = await client.send(request).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        _scheduleReconnect();
        return;
      }

      _connected = true;
      String? currentEvent;

      _lineSub = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
          } else if (line.isEmpty && currentEvent != null) {
            if (currentEvent != 'connected' && !_eventController.isClosed) {
              _eventController.add(currentEvent!);
            }
            currentEvent = null;
          }
        },
        onError: (_) {
          _connected = false;
          _scheduleReconnect();
        },
        onDone: () {
          _connected = false;
          _scheduleReconnect();
        },
        cancelOnError: true,
      );
    } catch (e) {
      _connected = false;
      debugPrint('[RealtimeSync] SSE connect error: $e');
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _lineSub?.cancel();
    _lineSub = null;
    _client?.close();
    _client = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && _patientId != null && _token != null) {
        _openStream();
      }
    });
  }

  void disconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _lineSub?.cancel();
    _lineSub = null;
    _client?.close();
    _client = null;
    _connected = false;
    _patientId = null;
    _token = null;
  }

  void dispose() {
    _disposed = true;
    disconnect();
    _eventController.close();
  }
}
