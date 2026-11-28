import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'tracker.dart';

/// Session-wide state: the rep (employee) unlocked with his PIN, server
/// settings, lists for drop-downs, today's work day and the running visit.
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState instance = AppState._();

  Map<String, dynamic> employee = {};
  Map<String, dynamic> settings = {};
  Map<String, dynamic> meta = {};
  Map<String, dynamic>? day;
  Map<String, dynamic>? currentVisit;
  String company = '';

  /// Bumped whenever lists (plan, tasks...) should reload.
  int revision = 0;

  bool get dayOpen => day != null && day!['state'] == 'open';
  int get employeeId => intOf(employee['id']);
  String get currency => strOf(settings['currency']).isEmpty ? 'JD' : strOf(settings['currency']);
  List<Map<String, dynamic>> get outcomes => listOf(meta['outcomes']);
  List<Map<String, dynamic>> get noOrderReasons => listOf(meta['no_order_reasons']);
  List<Map<String, dynamic>> get purposes => listOf(meta['purposes']);
  bool get orderAllowed => settings['order_allowed'] != false;
  bool get collectionAllowed => settings['collection_allowed'] != false;

  void apply(Map<String, dynamic> boot) {
    employee = mapOf(boot['employee']);
    settings = mapOf(boot['settings']);
    meta = mapOf(boot['meta']);
    day = boot['day'] == null ? null : mapOf(boot['day']);
    currentVisit = boot['current_visit'] == null ? null : mapOf(boot['current_visit']);
    company = strOf(boot['company']);
    _syncTracker();
    notifyListeners();
  }

  Future<void> bootstrap() async {
    final res = await api.rpc('bootstrap');
    apply(res);
  }

  Future<void> savePinEmployee(int id) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('last_employee', id);
  }

  void _syncTracker() {
    if (dayOpen && !tracker.running) {
      tracker.start(interval: intOf(settings['ping_interval']), distance: intOf(settings['ping_distance']));
    } else if (!dayOpen && tracker.running) {
      tracker.stop();
    }
  }

  Future<void> startDay() async {
    final pos = await tracker.currentPosition();
    final res = await api.rpc('day/start', {
      'lat': pos.latitude,
      'lng': pos.longitude,
      'app_version': kAppVersion,
      'device': 'Android',
    });
    day = mapOf(res['day']);
    _syncTracker();
    revision++;
    notifyListeners();
  }

  Future<void> endDay() async {
    double lat = 0, lng = 0;
    try {
      final pos = await tracker.currentPosition();
      lat = pos.latitude;
      lng = pos.longitude;
    } catch (_) {}
    await tracker.flush();
    final res = await api.rpc('day/end', {'lat': lat, 'lng': lng});
    day = mapOf(res['day']);
    currentVisit = null;
    await tracker.stop();
    revision++;
    notifyListeners();
  }

  void setVisit(Map<String, dynamic>? v) {
    currentVisit = (v != null && v['state'] == 'in_progress') ? v : null;
    revision++;
    notifyListeners();
  }

  void touch() {
    revision++;
    notifyListeners();
  }

  Future<void> releaseEmployee() async {
    try {
      await tracker.stop();
      await api.rpc('pin/release');
    } catch (_) {}
    employee = {};
    day = null;
    currentVisit = null;
    notifyListeners();
  }
}

final app = AppState.instance;
