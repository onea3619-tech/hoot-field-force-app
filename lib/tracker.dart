import 'dart:async';
import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Live location tracking during the work day only.
///
/// Positions come from the phone GPS through a foreground service (persistent
/// notification) so they keep coming while the app is in the background.
/// Points are queued on the phone (survives no-internet and app restarts) and
/// sent in batches to /hff/api/ping.
class Tracker extends ChangeNotifier {
  Tracker._();
  static final Tracker instance = Tracker._();

  static const _prefQueue = 'ping_queue';
  StreamSubscription<Position>? _sub;
  Timer? _flushTimer;
  Timer? _batteryTimer;
  final List<Map<String, dynamic>> _queue = [];
  final Battery _battery = Battery();
  int _batteryLevel = 0;
  bool _flushing = false;

  Position? last;
  bool running = false;
  String? problem;
  DateTime? lastSent;

  int get pending => _queue.length;
  int get battery => _batteryLevel;

  Future<void> loadQueue() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefQueue);
      if (raw != null) {
        _queue
          ..clear()
          ..addAll(listOf(jsonDecode(raw)));
      }
    } catch (_) {}
  }

  Future<void> _saveQueue() async {
    try {
      final p = await SharedPreferences.getInstance();
      // keep at most ~2 days of points if the phone stays offline
      if (_queue.length > 3000) _queue.removeRange(0, _queue.length - 3000);
      await p.setString(_prefQueue, jsonEncode(_queue));
    } catch (_) {}
  }

  /// Location service + permission. Returns an Arabic message when not OK.
  static Future<String?> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      await Geolocator.openLocationSettings();
      return 'شغّل الموقع (GPS) من إعدادات الموبايل وارجع للتطبيق';
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied) return 'لازم تسمح للتطبيق يوصل للموقع';
    if (perm == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      return 'افتح إعدادات التطبيق ← الأذونات ← الموقع، واختر "السماح"';
    }
    return null;
  }

  /// One accurate fix (check-in, check-out, start/end day).
  Future<Position> currentPosition() async {
    final err = await ensurePermission();
    if (err != null) throw ApiException(err, code: 'no_location');
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: const Duration(seconds: 25),
        ),
      );
      last = p;
      notifyListeners();
      return p;
    } catch (_) {
      final lk = await Geolocator.getLastKnownPosition();
      if (lk != null && DateTime.now().difference(lk.timestamp).inMinutes < 3) return lk;
      throw ApiException('ما قدرنا نحدد موقعك، اطلع لمكان مكشوف وحاول مرة ثانية', code: 'no_location');
    }
  }

  Future<void> start({int interval = 120, int distance = 75}) async {
    if (running) return;
    final err = await ensurePermission();
    if (err != null) {
      problem = err;
      notifyListeners();
      return;
    }
    await _readBattery();
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
      intervalDuration: Duration(seconds: interval < 30 ? 30 : interval),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Hoot Field Force',
        notificationText: 'يوم العمل شغّال — يتم إرسال موقعك للمشرف',
        notificationChannelName: 'تتبع يوم العمل',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (Object e) {
        problem = 'توقف الموقع: شغّل الـ GPS';
        notifyListeners();
      },
    );
    running = true;
    problem = null;
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(const Duration(seconds: 60), (_) => flush());
    _batteryTimer?.cancel();
    _batteryTimer = Timer.periodic(const Duration(minutes: 5), (_) => _readBattery());
    notifyListeners();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _flushTimer?.cancel();
    _batteryTimer?.cancel();
    running = false;
    notifyListeners();
    await flush();
  }

  Future<void> _readBattery() async {
    try {
      _batteryLevel = await _battery.batteryLevel;
    } catch (_) {}
  }

  void _onPosition(Position p) {
    last = p;
    problem = null;
    _queue.add({
      'ts': odooUtc(p.timestamp),
      'lat': p.latitude,
      'lng': p.longitude,
      'acc': p.accuracy,
      'speed': p.speed,
      'battery': _batteryLevel,
      'mock': p.isMocked,
    });
    _saveQueue();
    notifyListeners();
    if (_queue.length >= 5) flush();
  }

  /// Sends the queued points; on failure they stay queued for the next try.
  Future<void> flush() async {
    if (_flushing || _queue.isEmpty || api.sessionId == null) return;
    _flushing = true;
    try {
      while (_queue.isNotEmpty) {
        final n = _queue.length > 200 ? 200 : _queue.length;
        final batch = _queue.sublist(0, n);
        final res = await api.rpc('ping', {'points': batch});
        _queue.removeRange(0, n);
        await _saveQueue();
        lastSent = DateTime.now();
        if (res['day_open'] == false && running) {
          // the day was closed from Odoo (supervisor / auto close)
          await _sub?.cancel();
          _sub = null;
          running = false;
        }
      }
    } catch (_) {
      // offline or session problem: keep the queue
    } finally {
      _flushing = false;
      notifyListeners();
    }
  }
}

final tracker = Tracker.instance;
