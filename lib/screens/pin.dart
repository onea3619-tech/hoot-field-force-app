import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';
import 'login.dart';
import 'shell.dart';

/// Pick your name (employees of the shared user) and type your PIN.
class PinScreen extends StatefulWidget {
  const PinScreen({super.key});

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  List<Map<String, dynamic>> _employees = [];
  Map<String, dynamic>? _selected;
  String _pin = '';
  String? _error;
  bool _loading = true;
  bool _busy = false;
  String _user = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await api.rpc('session');
      final p = await SharedPreferences.getInstance();
      final lastId = p.getInt('last_employee');
      _employees = listOf(res['employees']);
      _user = strOf(res['user']);
      if (_employees.length == 1) {
        _selected = _employees.first;
      } else if (lastId != null) {
        for (final e in _employees) {
          if (intOf(e['id']) == lastId) _selected = e;
        }
      }
    } on ApiException catch (e) {
      if (e.needsLogin && mounted) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
        return;
      }
      _error = e.message;
    } catch (e) {
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _submit() async {
    if (_selected == null || _pin.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await api.rpc('pin', {'employee_id': _selected!['id'], 'pin': _pin});
      // also unlock the shared-user PIN module of the web client (same employee + PIN)
      await api.unlockSharedPin(intOf(_selected!['id']), _pin);
      app.apply(res);
      await app.savePinEmployee(intOf(_selected!['id']));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Shell()), (_) => false);
    } catch (e) {
      setState(() {
        _error = errText(e);
        _pin = '';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tap(String d) {
    if (_busy) return;
    setState(() {
      _error = null;
      if (d == '<') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < 8) {
        _pin += d;
      }
    });
  }

  Future<void> _logout() async {
    await api.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text(_selected == null ? 'مين أنت؟' : 'أدخل رمزك السري'),
        leading: _selected != null && _employees.length > 1
            ? IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: () => setState(() {
                  _selected = null;
                  _pin = '';
                  _error = null;
                }))
            : null,
        actions: [
          IconButton(tooltip: 'تسجيل خروج', onPressed: _logout, icon: const Icon(Icons.logout_rounded)), const WdsBadge()],
      ),
      body: SafeArea(child: _loading ? const Center(child: CircularProgressIndicator()) : _body()),
    );
  }

  Widget _body() {
    if (_employees.isEmpty) {
      return ListView(children: [
        EmptyState(
          _error ?? 'لا يوجد مناديب ميدانيين مرتبطين باليوزر "$_user".\nفعّل خيار "مندوب ميداني" وحدد PIN على بطاقة الموظف.',
          icon: Icons.badge_rounded,
          action: OutlinedButton(onPressed: _load, child: const Text('تحديث')),
        ),
      ]);
    }
    if (_selected == null) {
      return GridView.count(
        padding: const EdgeInsets.all(16),
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.82,
        children: [
          for (final e in _employees)
            CardBox(
              padding: const EdgeInsets.all(8),
              onTap: () => setState(() => _selected = e),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Avatar(strOf(e['name']), size: 54, color: hexColor(strOf(e['color']))),
                const SizedBox(height: 8),
                Text(strOf(e['name']),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ]),
            ),
        ],
      );
    }
    final e = _selected!;
    return Column(children: [
      const SizedBox(height: 12),
      Avatar(strOf(e['name']), size: 76, color: hexColor(strOf(e['color']))),
      const SizedBox(height: 10),
      Text(strOf(e['name']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
      if (strOf(e['job']).isNotEmpty) Text(strOf(e['job']), style: const TextStyle(color: HootColors.muted)),
      const SizedBox(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < (_pin.length < 4 ? 4 : _pin.length); i++)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 7),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < _pin.length ? HootColors.blue : HootColors.line,
            ),
          ),
      ]),
      SizedBox(
        height: 44,
        child: Center(
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
              : Text(_error ?? '',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: HootColors.danger, fontWeight: FontWeight.w700)),
        ),
      ),
      Expanded(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: GridView.count(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 18,
            childAspectRatio: 1.35,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '<', '0', 'ok'])
                _key(d),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _key(String d) {
    final isOk = d == 'ok';
    return Material(
      color: isOk ? HootColors.blue : HootColors.bg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => isOk ? _submit() : _tap(d),
        child: Center(
          child: d == '<'
              ? const Icon(Icons.backspace_rounded, color: HootColors.navy)
              : isOk
                  ? const Icon(Icons.check_rounded, color: Colors.white, size: 30)
                  : Text(d, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}
