import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Default server: the live Odoo. Changeable from the login screen
/// (long-press the logo) without rebuilding the app.
const String kDefaultBaseUrl = String.fromEnvironment(
  'BASE_URL',
  defaultValue: 'https://houtlive.odoo.com',
);
const String kOldTestUrl = 'https://flex2022-alhoot-drug-test-42741321.dev.odoo.com';
const String kAppVersion = '1.1.0';

class AppConfig {
  static String baseUrl = kDefaultBaseUrl;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('base_url');
    // phones set up during the trial on Test move to Live once
    if (saved == kOldTestUrl && p.getBool('moved_to_live') != true) {
      await p.setString('base_url', kDefaultBaseUrl);
      await p.setBool('moved_to_live', true);
      baseUrl = kDefaultBaseUrl;
      return;
    }
    baseUrl = saved ?? kDefaultBaseUrl;
  }

  static Future<void> save(String url) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('base_url', url);
    baseUrl = url;
  }
}

Future<void> editServerDialog(BuildContext context) async {
  final ctrl = TextEditingController(text: AppConfig.baseUrl);
  final value = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('إعدادات الخادم'),
      content: TextField(
        controller: ctrl,
        textDirection: TextDirection.ltr,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'رابط أودو'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, kDefaultBaseUrl), child: const Text('الافتراضي')),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
  if (value == null || value.isEmpty) return;
  var url = value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  if (!url.startsWith('http')) url = 'https://$url';
  await AppConfig.save(url);
}

class ApiException implements Exception {
  final String message;
  final String code;
  final Map<String, dynamic> data;
  ApiException(this.message, {this.code = 'error', this.data = const {}});

  bool get needsLogin => code == 'session';
  bool get needsPin => code == 'pin_required';

  @override
  String toString() => message;
}

/// Talks to Odoo with the (shared) user's session: web login form, then the
/// Hoot Field Force JSON API under /hff/api/.
class OdooApi {
  OdooApi._();
  static final OdooApi instance = OdooApi._();

  static const _timeout = Duration(seconds: 30);
  String? sessionId;
  String userName = '';

  Uri _u(String path) => Uri.parse('${AppConfig.baseUrl}$path');

  Map<String, String> get _cookie => sessionId == null ? {} : {'Cookie': 'session_id=$sessionId'};

  Future<bool> restore() async {
    final p = await SharedPreferences.getInstance();
    sessionId = p.getString('session_id');
    return sessionId != null;
  }

  Future<void> login(String login, String password) async {
    final client = http.Client();
    try {
      final page = await client.get(_u('/web/login')).timeout(_timeout);
      final anon = _readCookie(page.headers['set-cookie']);
      final csrf = RegExp(r'name="csrf_token"\s+value="([^"]+)"').firstMatch(page.body)?.group(1);
      if (anon == null || csrf == null) throw ApiException('تعذّر فتح صفحة الدخول، تأكد من رابط الخادم');
      final req = http.Request('POST', _u('/web/login'))
        ..followRedirects = false
        ..headers['Cookie'] = 'session_id=$anon'
        ..headers['Content-Type'] = 'application/x-www-form-urlencoded'
        ..bodyFields = {'login': login.trim(), 'password': password, 'csrf_token': csrf, 'redirect': '/odoo'};
      final res = await client.send(req).timeout(_timeout);
      final location = res.headers['location'] ?? '';
      final newSession = _readCookie(res.headers['set-cookie']) ?? anon;
      final redirected = res.statusCode >= 300 && res.statusCode < 400;
      if (!redirected || location.contains('/web/login')) {
        throw ApiException('اسم المستخدم أو كلمة السر غير صحيحة', code: 'auth');
      }
      sessionId = newSession;
    } on TimeoutException {
      throw ApiException('الاتصال بطيء، حاول مرة ثانية', code: 'network');
    } finally {
      client.close();
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('session_id', sessionId!);
  }

  Future<void> logout() async {
    try {
      await _post('/web/session/destroy', {});
    } catch (_) {}
    sessionId = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('session_id');
  }

  String? _readCookie(String? setCookie) {
    if (setCookie == null) return null;
    return RegExp(r'session_id=([^;,\s]+)').firstMatch(setCookie)?.group(1);
  }

  Future<dynamic> _post(String path, Map<String, dynamic> params) async {
    final http.Response res;
    try {
      res = await http
          .post(_u(path),
              headers: {'Content-Type': 'application/json', ..._cookie},
              body: jsonEncode({'jsonrpc': '2.0', 'method': 'call', 'params': params}))
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('الاتصال بطيء، حاول مرة ثانية', code: 'network');
    } catch (_) {
      throw ApiException('ما في اتصال بالإنترنت', code: 'network');
    }
    if (res.statusCode == 404) throw ApiException('الخدمة غير موجودة على الخادم (ثبّت موديول Hoot Field Force)');
    if (res.statusCode >= 500) throw ApiException('الخادم مش متاح حالياً (${res.statusCode})', code: 'network');
    final dynamic body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw ApiException('انتهت الجلسة، سجّل دخول من جديد', code: 'session');
    }
    if (body is Map && body['error'] != null) {
      final err = body['error'];
      var name = '';
      var msg = '';
      if (err is Map && err['data'] is Map) {
        name = ((err['data'] as Map)['name'] ?? '').toString();
        msg = ((err['data'] as Map)['message'] ?? '').toString();
      }
      if (name.contains('SessionExpired') || (err is Map && err['code'] == 100)) {
        throw ApiException('انتهت الجلسة، سجّل دخول من جديد', code: 'session');
      }
      throw ApiException(msg.isNotEmpty ? msg : 'صار خطأ بالخادم');
    }
    return body is Map ? body['result'] : null;
  }

  /// Calls /hff/api/<name>. Returns the reply map or throws [ApiException].
  Future<Map<String, dynamic>> rpc(String name, [Map<String, dynamic> params = const {}]) async {
    final res = await _post('/hff/api/$name', params);
    if (res is! Map) throw ApiException('رد غير متوقع من الخادم');
    final map = Map<String, dynamic>.from(res);
    if (map['ok'] != true) {
      throw ApiException((map['error'] ?? 'صار خطأ').toString(),
          code: (map['code'] ?? 'error').toString(), data: map);
    }
    return map;
  }

  /// Best effort: unlocks the shared-user PIN module (flex_shared_user_employee_pin)
  /// so writes made with the user's own rights (orders...) are allowed.
  Future<void> unlockSharedPin(int employeeId, String pin) async {
    try {
      await _post('/flex_pin/unlock', {'employee_id': employeeId, 'pin': pin});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> dashboard(Map<String, dynamic> params) async {
    final res = await _post('/hff/dashboard/data', params);
    return Map<String, dynamic>.from(res as Map);
  }
}

final api = OdooApi.instance;

// ───────────── small JSON helpers ─────────────
double numOf(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
int intOf(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
String strOf(dynamic v) => (v == null || v == false) ? '' : v.toString();
Map<String, dynamic> mapOf(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> listOf(dynamic v) =>
    v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : <Map<String, dynamic>>[];

/// Odoo sends UTC "YYYY-MM-DD HH:MM:SS".
DateTime? utc(dynamic v) {
  final s = strOf(v);
  if (s.isEmpty) return null;
  return DateTime.tryParse('${s.replaceFirst(' ', 'T')}Z')?.toLocal();
}

String two(int n) => n.toString().padLeft(2, '0');

String hhmm(dynamic v) {
  final d = v is DateTime ? v : utc(v);
  if (d == null) return '-';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${two(d.minute)} ${d.hour < 12 ? 'ص' : 'م'}';
}

String dmy(dynamic v) {
  final d = v is DateTime ? v : (DateTime.tryParse(strOf(v)) ?? utc(v));
  if (d == null) return '-';
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

String odooUtc(DateTime d) {
  final u = d.toUtc();
  return '${u.year}-${two(u.month)}-${two(u.day)} ${two(u.hour)}:${two(u.minute)}:${two(u.second)}';
}

String money(dynamic v) {
  final n = numOf(v);
  final s = n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2);
  final parts = s.split('.');
  final buf = StringBuffer();
  final digits = parts[0];
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0 && digits[i - 1] != '-') buf.write(',');
    buf.write(digits[i]);
  }
  return parts.length > 1 ? '$buf.${parts[1]}' : buf.toString();
}

String distanceText(dynamic meters) {
  if (meters == null) return '';
  final m = numOf(meters);
  return m < 1000 ? '${m.round()} م' : '${(m / 1000).toStringAsFixed(1)} كم';
}
