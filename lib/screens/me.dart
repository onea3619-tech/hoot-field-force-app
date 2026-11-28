import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../visit_flow.dart';
import '../widgets.dart';
import '../wds.dart';
import 'login.dart';
import 'pin.dart';

/// "أدائي": KPIs (today / week / month), route coverage and visit history.
class MeScreen extends StatefulWidget {
  const MeScreen({super.key});

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  String _period = 'month';
  Map<String, dynamic> _k = {};
  List<Map<String, dynamic>> _visits = [];
  bool _loading = true;
  String? _error;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    app.addListener(_onApp);
    _load();
  }

  @override
  void dispose() {
    app.removeListener(_onApp);
    super.dispose();
  }

  void _onApp() {
    if (app.revision != _rev) _load();
  }

  Future<void> _load() async {
    _rev = app.revision;
    try {
      final res = await api.rpc('kpis', {'period': _period});
      _k = mapOf(res['kpis']);
      final h = await api.rpc('visits', {'limit': 30});
      _visits = listOf(h['visits']);
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _switchRep() async {
    await app.releaseEmployee();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PinScreen()), (_) => false);
  }

  Future<void> _logout() async {
    final ok = await confirm(context, 'تسجيل الخروج', 'بتطلع من اليوزر بالكامل. متأكد؟', ok: 'خروج');
    if (!ok) return;
    if (app.dayOpen) {
      try {
        await app.endDay();
      } catch (_) {}
    }
    await app.releaseEmployee();
    await api.logout();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final k = _k;
    final coverage = numOf(k['coverage']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('أدائي', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (s) {
              if (s == 'switch') _switchRep();
              if (s == 'logout') _logout();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'switch', child: Text('تبديل المندوب (PIN)')),
              PopupMenuItem(value: 'logout', child: Text('تسجيل خروج')),
            ],
          ), const WdsBadge()],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'today', label: Text('اليوم')),
              ButtonSegment(value: 'week', label: Text('الأسبوع')),
              ButtonSegment(value: 'month', label: Text('الشهر')),
            ],
            selected: {_period},
            onSelectionChanged: (s) {
              setState(() {
                _period = s.first;
                _loading = true;
              });
              _load();
            },
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            ErrorRetry(_error!, _load)
          else ...[
            _compliance(k),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.15,
              children: [
                KpiTile('${intOf(k['visits_done'])}', 'زيارات منجزة', icon: Icons.storefront_rounded),
                KpiTile('${intOf(k['unplanned'])}', 'خارج الخطة', icon: Icons.add_location_rounded, color: HootColors.greenDark),
                KpiTile('${intOf(k['missed'])}', 'زيارات فائتة', icon: Icons.event_busy_rounded, color: HootColors.danger),
                KpiTile('${intOf(k['success'])}', 'زيارات ناجحة', icon: Icons.thumb_up_rounded, color: HootColors.greenDark),
                KpiTile('${numOf(k['avg_duration']).round()} د', 'معدل مدة الزيارة', icon: Icons.timer_rounded),
                KpiTile('${intOf(k['in_zone'])}', 'داخل النطاق', icon: Icons.verified_rounded, color: HootColors.greenDark),
                KpiTile(money(k['orders_amount']), 'طلبيات ${app.currency}', icon: Icons.shopping_cart_rounded, color: HootColors.navy),
                KpiTile(money(k['collection_amount']), 'تحصيل ${app.currency}', icon: Icons.payments_rounded, color: HootColors.greenDark),
                KpiTile('${intOf(k['tasks_done'])}', 'مهام منجزة', icon: Icons.task_alt_rounded),
                KpiTile('${numOf(k['distance_km']).toStringAsFixed(0)} كم', 'المسافة', icon: Icons.route_rounded),
                KpiTile('${numOf(k['work_hours']).toStringAsFixed(1)} س', 'ساعات العمل', icon: Icons.schedule_rounded),
                KpiTile('${intOf(k['orders_count'])}', 'عدد الطلبيات', icon: Icons.receipt_long_rounded),
              ],
            ),
            const SectionTitle('تغطية عملاء خط سيري هذا الشهر'),
            CardBox(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('زرت ${intOf(k['route_visited'])} من ${intOf(k['route_customers'])} عميل (${coverage.toStringAsFixed(0)}%)',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: (coverage / 100).clamp(0, 1).toDouble(),
                    minHeight: 10,
                    color: coverage >= 80 ? HootColors.greenDark : const Color(0xFFE08A00),
                    backgroundColor: HootColors.line,
                  ),
                ),
              ]),
            ),
            const SectionTitle('آخر زياراتي'),
            if (_visits.isEmpty) const EmptyState('ما في زيارات بآخر 30 يوم'),
            for (final v in _visits)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => openVisit(context, intOf(v['id'])),
                leading: CircleAvatar(
                  backgroundColor: visitStateColor(strOf(v['state'])).withOpacity(0.15),
                  child: Icon(Icons.storefront_rounded, color: visitStateColor(strOf(v['state']))),
                ),
                title: Text(strOf(mapOf(v['partner'])['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text([
                  dmy(v['date']),
                  if (v['checkin'] != null) hhmm(v['checkin']),
                  if (numOf(v['duration']) > 0) '${numOf(v['duration']).round()} د',
                  strOf(v['outcome']),
                ].where((x) => x.isNotEmpty).join(' · ')),
                trailing: visitStatePill(strOf(v['state'])),
              ),
          ],
          const SizedBox(height: 20),
          Center(
            child: Text('Hoot Field Force v$kAppVersion · ${app.company}',
                style: const TextStyle(color: HootColors.muted, fontSize: 12)),
          ),
          const WdsSignature(),
        ]),
      ),
    );
  }

  Widget _compliance(Map<String, dynamic> k) {
    final c = numOf(k['compliance']);
    final good = c >= 80;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(gradient: HootColors.heroGradient, borderRadius: BorderRadius.circular(22)),
      child: Row(children: [
        SizedBox(
          width: 76,
          height: 76,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(
              value: (c / 100).clamp(0, 1).toDouble(),
              strokeWidth: 8,
              color: good ? HootColors.green : const Color(0xFFFFC34D),
              backgroundColor: Colors.white24,
            ),
            Text('${c.round()}%', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('الالتزام بخطة الزيارات',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 4),
            Text('${intOf(k['planned_done'])} من ${intOf(k['planned'])} زيارة مخططة',
                style: const TextStyle(color: Colors.white70)),
            Text(good ? 'ممتاز، استمر 💪' : 'حاول تلتزم بخط السير أكثر',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }
}
