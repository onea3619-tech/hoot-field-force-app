import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../visit_flow.dart';
import '../widgets.dart';
import '../wds.dart';
import 'customers.dart';
import 'plans.dart';
import 'shell.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _visits = [];
  Map<String, dynamic> _kpis = {};
  int _openTasks = 0;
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
      final pos = tracker.last;
      final res = await api.rpc('today', {
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
      });
      _visits = listOf(res['visits']);
      _kpis = mapOf(res['kpis']);
      _openTasks = intOf(res['open_tasks']);
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: ListenableBuilder(
          listenable: app,
          builder: (_, __) => Row(children: [
            Avatar(strOf(app.employee['name']), size: 38, color: hexColor(strOf(app.employee['color']))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('أهلاً ${personName(strOf(app.employee['name'])).split(' ').first}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                Text(dmy(DateTime.now()), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
              ]),
            ),
          ]),
        ),
        actions: const [_TrackingIcon(), SizedBox(width: 8), WdsBadge()],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await tracker.flush();
          try {
            await app.bootstrap();
          } catch (_) {}
          await _load();
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          const _DayCard(),
          const SizedBox(height: 10),
          CardBox(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlansScreen())),
            child: const Row(children: [
              Icon(Icons.event_note_rounded, color: HootColors.blue),
              SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('خططي للزيارات', style: TextStyle(fontWeight: FontWeight.w900)),
                  Text('اعمل خطتك اليومية أو الأسبوعية أو الشهرية وابعثها لمديرك للاعتماد',
                      style: TextStyle(fontSize: 12, color: HootColors.muted)),
                ]),
              ),
              Icon(Icons.chevron_left_rounded),
            ]),
          ),
          const SizedBox(height: 14),
          _kpiRow(),
          if (_openTasks > 0) ...[
            const SizedBox(height: 12),
            CardBox(
              color: const Color(0xFFFFF6E5),
              onTap: () => shellTab.value = 2,
              child: Row(children: [
                const Icon(Icons.assignment_late_rounded, color: Color(0xFFE08A00)),
                const SizedBox(width: 10),
                Expanded(child: Text('عندك $_openTasks مهام مفتوحة', style: const TextStyle(fontWeight: FontWeight.w800))),
                const Icon(Icons.chevron_left_rounded),
              ]),
            ),
          ],
          SectionTitle('خطة اليوم',
              trailing: TextButton.icon(
                onPressed: () {
                  customersScope.value = 'nearby';
                  shellTab.value = 1;
                },
                icon: const Icon(Icons.add_location_alt_rounded, size: 18),
                label: const Text('زيارة خارج الخطة'),
              )),
          if (_loading)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            ErrorRetry(_error!, _load)
          else if (_visits.isEmpty)
            const EmptyState('ما في زيارات مخططة لليوم.\nتقدر تعمل زيارة لأي عميل من "العملاء".', icon: Icons.event_available_rounded)
          else
            for (var i = 0; i < _visits.length; i++) _visitTile(i + 1, _visits[i]),
          const WdsSignature(),
        ]),
      ),
    );
  }

  Widget _kpiRow() {
    final planned = intOf(_kpis['planned']);
    final done = intOf(_kpis['planned_done']);
    return Row(children: [
      Expanded(child: KpiTile('$done/$planned', 'من الخطة', icon: Icons.checklist_rounded)),
      const SizedBox(width: 8),
      Expanded(
          child: KpiTile('${intOf(_kpis['unplanned'])}', 'خارج الخطة',
              icon: Icons.add_location_rounded, color: HootColors.greenDark)),
      const SizedBox(width: 8),
      Expanded(
          child: KpiTile(money(_kpis['orders_amount']), 'طلبيات ${app.currency}',
              icon: Icons.shopping_cart_rounded, color: HootColors.navy)),
      const SizedBox(width: 8),
      Expanded(
          child: KpiTile(money(_kpis['collection_amount']), 'تحصيل',
              icon: Icons.payments_rounded, color: HootColors.greenDark)),
    ]);
  }

  Widget _visitTile(int n, Map<String, dynamic> v) {
    final p = mapOf(v['partner']);
    final state = strOf(v['state']);
    final canStart = state == 'planned' || state == 'missed';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        onTap: () => state == 'in_progress' || state == 'done'
            ? openVisit(context, intOf(v['id']))
            : Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerScreen(partner: p, visitId: intOf(v['id'])))),
        child: Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: visitStateColor(state).withOpacity(0.15),
            child: Text('$n', style: TextStyle(color: visitStateColor(state), fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(strOf(p['name']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 3),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                visitStatePill(state),
                if (v['planned'] != true) const Pill('خارج الخطة', color: HootColors.greenDark),
                if (strOf(p['city']).isNotEmpty)
                  Text(strOf(p['city']), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                if (p['distance'] != null && canStart)
                  Text('· ${distanceText(p['distance'])}', style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                if (strOf(v['plan_note']).isNotEmpty || strOf(v['purpose']).isNotEmpty)
                  Text([strOf(v['purpose']), strOf(v['plan_note'])].where((x) => x.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 12, color: HootColors.blue)),
                if (state == 'done')
                  Text('${hhmm(v['checkin'])} · ${numOf(v['duration']).round()} د · ${strOf(v['outcome'])}',
                      style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                if (intOf(v['open_tasks']) > 0)
                  Pill('${intOf(v['open_tasks'])} مهام', color: const Color(0xFFE08A00), icon: Icons.task_alt_rounded),
              ]),
            ]),
          ),
          if (canStart)
            FilledButton(
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), minimumSize: Size.zero),
              onPressed: () => startVisit(context, p, visitId: intOf(v['id'])),
              child: const Text('ابدأ'),
            )
          else if (state == 'in_progress')
            const Icon(Icons.play_circle_fill_rounded, color: HootColors.blue, size: 30),
        ]),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, tracker]),
      builder: (context, _) {
        final day = app.day;
        if (!app.dayOpen) {
          final closed = day != null && day['state'] == 'closed';
          return Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: HootColors.heroGradient, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(closed ? 'أنهيت يوم العمل الساعة ${hhmm(day?['end'])}' : 'صباح الخير 👋',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                  closed
                      ? 'قطعت ${numOf(day?['distance_km']).toStringAsFixed(1)} كم اليوم. تقدر تفتح اليوم من جديد إذا لسا بالشغل.'
                      : 'ابدأ يوم العمل عشان تبدأ الزيارات. موقعك بيتسجّل بس لحد ما تنهي اليوم.',
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 14),
              BusyButton(
                label: closed ? 'إعادة فتح يوم العمل' : 'ابدأ يوم العمل',
                icon: Icons.play_arrow_rounded,
                color: HootColors.green,
                onPressed: () async {
                  try {
                    await app.startDay();
                    if (context.mounted) toast(context, 'بدأ يوم العمل، بالتوفيق!');
                  } catch (e) {
                    if (handleAuthError(e)) return;
                    if (context.mounted) toast(context, errText(e), error: true);
                  }
                },
              ),
            ]),
          );
        }
        final problem = tracker.problem;
        final d = day!;
        return CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                    color: problem == null && tracker.running ? HootColors.greenDark : HootColors.danger,
                    shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('بالدوام من ${hhmm(d['start'])}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              ),
              Text('${numOf(d['distance_km']).toStringAsFixed(1)} كم',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: HootColors.blue)),
            ]),
            const SizedBox(height: 6),
            Text(
              problem ??
                  (tracker.running
                      ? 'التتبع شغّال${tracker.pending > 0 ? ' · ${tracker.pending} موقع بانتظار الإرسال' : ''}${tracker.lastSent != null ? ' · آخر إرسال ${hhmm(tracker.lastSent)}' : ''}'
                      : 'التتبع متوقف — اضغط "تشغيل التتبع"'),
              style: TextStyle(fontSize: 12.5, color: problem == null ? HootColors.muted : HootColors.danger),
            ),
            const SizedBox(height: 12),
            Row(children: [
              if (!tracker.running || problem != null) ...[
                Expanded(
                  child: BusyButton(
                    label: 'تشغيل التتبع',
                    icon: Icons.gps_fixed_rounded,
                    outlined: true,
                    onPressed: () => tracker.start(
                        interval: intOf(app.settings['ping_interval']), distance: intOf(app.settings['ping_distance'])),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: BusyButton(
                  label: 'إنهاء يوم العمل',
                  icon: Icons.stop_rounded,
                  outlined: true,
                  color: HootColors.danger,
                  onPressed: () async {
                    final ok = await confirm(context, 'إنهاء يوم العمل',
                        app.currentVisit != null
                            ? 'عندك زيارة جارية وبتنسكّر تلقائياً. متأكد بدك تنهي اليوم؟'
                            : 'بعد الإنهاء بيوقف تتبع موقعك. متأكد؟',
                        ok: 'إنهاء');
                    if (!ok) return;
                    try {
                      await app.endDay();
                      if (context.mounted) toast(context, 'يعطيك العافية، انتهى يوم العمل');
                    } catch (e) {
                      if (handleAuthError(e)) return;
                      if (context.mounted) toast(context, errText(e), error: true);
                    }
                  },
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }
}

class _TrackingIcon extends StatelessWidget {
  const _TrackingIcon();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: tracker,
        builder: (_, __) {
          final on = tracker.running && tracker.problem == null;
          return Tooltip(
            message: on ? 'التتبع شغّال' : 'التتبع متوقف',
            child: Pill(on ? 'GPS' : 'GPS متوقف',
                color: on ? HootColors.greenDark : HootColors.muted,
                icon: on ? Icons.gps_fixed_rounded : Icons.gps_off_rounded),
          );
        },
      );
}
