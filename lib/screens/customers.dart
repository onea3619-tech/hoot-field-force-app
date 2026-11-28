import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../visit_flow.dart';
import '../widgets.dart';
import '../wds.dart';
import 'account.dart';
import 'chatter.dart';
import 'record.dart';

/// 'route' (my route) / 'nearby' / 'all'
final customersScope = ValueNotifier<String>('route');

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  bool _hasMore = false;
  String? _error;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    customersScope.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    customersScope.removeListener(_reload);
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _reload() => _load(reset: true);

  Future<void> _load({bool reset = false}) async {
    final req = ++_req;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _items = [];
    });
    try {
      final scope = customersScope.value;
      var pos = tracker.last;
      if (scope == 'nearby' && pos == null) {
        try {
          pos = await tracker.currentPosition();
        } catch (e) {
          throw ApiException(errText(e));
        }
      }
      final res = await api.rpc('customers', {
        'q': _q.text.trim(),
        'scope': scope,
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
        'offset': reset ? 0 : _items.length,
        'limit': 40,
      });
      if (req != _req) return;
      final list = listOf(res['customers']);
      _items = reset ? list : [..._items, ...list];
      _hasMore = res['has_more'] == true;
    } catch (e) {
      if (handleAuthError(e)) return;
      if (req == _req) _error = errText(e);
    }
    if (mounted && req == _req) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()], title: const Text('العملاء', style: TextStyle(fontWeight: FontWeight.w900))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _q,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 450), _reload);
            },
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم، الرقم المرجعي، الهاتف أو المدينة',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _q.clear();
                        _reload();
                      }),
            ),
          ),
        ),
        ValueListenableBuilder<String>(
          valueListenable: customersScope,
          builder: (_, scope, __) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'route', label: Text('خط سيري'), icon: Icon(Icons.route_rounded)),
                ButtonSegment(value: 'nearby', label: Text('قريبين مني'), icon: Icon(Icons.near_me_rounded)),
                ButtonSegment(value: 'all', label: Text('الكل'), icon: Icon(Icons.groups_rounded)),
              ],
              selected: {scope},
              onSelectionChanged: (s) => customersScope.value = s.first,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _items.length + 1,
              itemBuilder: (context, i) {
                if (i < _items.length) return _tile(_items[i]);
                if (_loading) {
                  return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                }
                if (_error != null) return ErrorRetry(_error!, _reload);
                if (_items.isEmpty) {
                  return EmptyState(customersScope.value == 'nearby'
                      ? 'ما في عملاء بمواقع مسجلة قريبة منك (3 كم)'
                      : 'ما في نتائج');
                }
                if (_hasMore) {
                  return TextButton(onPressed: () => _load(), child: const Text('عرض المزيد'));
                }
                return const SizedBox(height: 20);
              },
            ),
          ),
        ),
      ]),
    );
  }

  Widget _tile(Map<String, dynamic> c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerScreen(partner: c))),
          child: Row(children: [
            const CircleAvatar(
              backgroundColor: Color(0x1A2458BF),
              child: Icon(Icons.local_pharmacy_rounded, color: HootColors.blue),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(strOf(c['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (c['in_route'] == true) const Pill('خط سيري', color: HootColors.blue),
                  if (c['located'] != true) const Pill('بلا موقع', color: Color(0xFFE08A00)),
                  if (strOf(c['city']).isNotEmpty)
                    Text(strOf(c['city']), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                  if (c['distance'] != null)
                    Text('· ${distanceText(c['distance'])}', style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                  if (c['last_visit'] != null)
                    Text('· آخر زيارة ${dmy(utc(c['last_visit']))}',
                        style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                ]),
              ]),
            ),
            const Icon(Icons.chevron_left_rounded, color: HootColors.muted),
          ]),
        ),
      );
}

/// Customer card: balance, last orders and visits, open tasks, location,
/// and the "start visit" button.
class CustomerScreen extends StatefulWidget {
  const CustomerScreen({super.key, required this.partner, this.visitId});
  final Map<String, dynamic> partner;
  final int? visitId;

  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  Map<String, dynamic>? _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final pos = tracker.last;
      final res = await api.rpc('customer', {
        'id': widget.partner['id'],
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
      });
      _c = mapOf(res['customer']);
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _pinLocation() async {
    final ok = await confirm(context, 'تثبيت موقع الصيدلية',
        'تأكد إنك واقف عند باب الصيدلية. الموقع بيوصل للمشرف ليعتمده.', ok: 'ثبّت موقعي هنا');
    if (!ok) return;
    try {
      final pos = await tracker.currentPosition();
      final res = await api.rpc('customer/location', {
        'id': widget.partner['id'],
        'lat': pos.latitude,
        'lng': pos.longitude,
        'acc': pos.accuracy,
        if (app.currentVisit != null && intOf(mapOf(app.currentVisit!['partner'])['id']) == intOf(widget.partner['id']))
          'visit_id': app.currentVisit!['id'],
      });
      if (!mounted) return;
      toast(context, res['state'] == 'approved' ? 'تم تثبيت الموقع' : 'تم إرسال الموقع للمشرف للاعتماد');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  int? get _visitHere {
    final cv = app.currentVisit;
    if (cv != null && intOf(mapOf(cv['partner'])['id']) == intOf(widget.partner['id'])) return intOf(cv['id']);
    return null;
  }

  Widget _actions(Map<String, dynamic> c) {
    final p = {'id': widget.partner['id'], 'name': c['name'] ?? widget.partner['name']};
    Widget tile(IconData icon, String label, Color color, VoidCallback onTap) => Material(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(height: 4),
              Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12)),
            ]),
          ),
        );
    Future<void> doc(String model, String title) async {
      await newDocument(context, model, p, visitId: _visitHere, title: title);
      _load();
    }
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 0.95,
      children: [
        tile(Icons.badge_rounded, 'بطاقة العميل', HootColors.navy, () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => RecordScreen(model: 'res.partner', id: intOf(widget.partner['id']))));
          _load();
        }),
        tile(Icons.receipt_long_rounded, 'كشف الحساب', HootColors.blue,
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LedgerScreen(partner: p)))),
        tile(Icons.folder_open_rounded, 'المستندات', const Color(0xFF7B5CC4),
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DocsScreen(partner: p)))),
        tile(Icons.add_shopping_cart_rounded, 'طلبية', HootColors.blue, () => doc('sale.order', 'طلبية جديدة')),
        tile(Icons.payments_rounded, 'سند قبض', HootColors.greenDark, () => doc('account.payment', 'سند قبض نقدي')),
        tile(Icons.description_rounded, 'شيك PDC', const Color(0xFF0B8F8F), () => doc('pdc.wizard', 'شيك آجل PDC')),
        tile(Icons.assignment_return_rounded, 'مرتجع', HootColors.danger, () => doc('account.move', 'مرتجع (إشعار دائن)')),
        tile(Icons.forum_rounded, 'ملاحظات وأنشطة', const Color(0xFFE08A00), () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ChatterScreen(model: 'res.partner', id: intOf(widget.partner['id']), title: strOf(p['name']))));
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c ?? widget.partner;
    final phone = strOf(c['phone']).isNotEmpty ? strOf(c['phone']) : strOf(c['mobile']);
    final lat = c['lat'];
    final lng = c['lng'];
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()], title: Text(strOf(c['name']), maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [
          CardBox(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(strOf(c['name']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              if (strOf(c['ref']).isNotEmpty)
                Text('رقم العميل ${strOf(c['ref'])}', style: const TextStyle(color: HootColors.muted)),
              const SizedBox(height: 6),
              if (strOf(c['street']).isNotEmpty || strOf(c['city']).isNotEmpty)
                Text([strOf(c['street']), strOf(c['city'])].where((x) => x.isNotEmpty).join('، ')),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (c['located'] == true && c['verified'] == true)
                  const Pill('موقع مثبّت', color: HootColors.greenDark, icon: Icons.verified_rounded)
                else if (c['located'] == true)
                  const Pill('موقع غير مؤكد', color: Color(0xFFE08A00), icon: Icons.location_on_rounded)
                else
                  const Pill('بلا موقع', color: HootColors.danger, icon: Icons.location_off_rounded),
                if (c['pending_location'] == true) const Pill('موقع بانتظار اعتماد المشرف', color: HootColors.muted),
                if (c['distance'] != null) Pill('يبعد ${distanceText(c['distance'])}', color: HootColors.blue),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                if (phone.isNotEmpty)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                      icon: const Icon(Icons.call_rounded),
                      label: const Text('اتصال'),
                    ),
                  ),
                if (phone.isNotEmpty) const SizedBox(width: 8),
                if (lat != null && lng != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => launchUrl(
                          Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.directions_rounded),
                      label: const Text('الاتجاهات'),
                    ),
                  ),
              ]),
              if (c['verified'] != true && c['pending_location'] != true)
                TextButton.icon(
                  onPressed: _pinLocation,
                  icon: const Icon(Icons.add_location_alt_rounded),
                  label: Text(c['located'] == true ? 'الموقع غلط؟ ثبّت موقع الصيدلية من مكانك' : 'ثبّت موقع الصيدلية من مكانك'),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          _actions(c),
          if (_error != null) ErrorRetry(_error!, _load),
          if (_c == null && _error == null)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          if (_c != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: KpiTile(money(c['balance']), 'الرصيد المستحق ${app.currency}',
                      icon: Icons.account_balance_wallet_rounded,
                      color: numOf(c['balance']) > 0 ? HootColors.danger : HootColors.greenDark)),
              const SizedBox(width: 8),
              Expanded(
                  child: KpiTile(numOf(c['credit_limit']) > 0 ? money(c['credit_limit']) : '-', 'السقف الائتماني',
                      icon: Icons.speed_rounded)),
              const SizedBox(width: 8),
              Expanded(
                  child: KpiTile(strOf(c['pricelist']).isEmpty ? '-' : strOf(c['pricelist']), 'قائمة الأسعار',
                      icon: Icons.sell_rounded, color: HootColors.navy)),
            ]),
            if (listOf(c['tasks']).isNotEmpty) ...[
              const SectionTitle('مهام عند هذا العميل'),
              for (final t in listOf(c['tasks']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CardBox(
                    color: const Color(0xFFFFF6E5),
                    child: Row(children: [
                      const Icon(Icons.task_alt_rounded, color: Color(0xFFE08A00)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(strOf(t['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                          if (strOf(t['description']).isNotEmpty)
                            Text(strOf(t['description']), style: const TextStyle(fontSize: 12.5, color: HootColors.muted)),
                        ]),
                      ),
                    ]),
                  ),
                ),
            ],
            const SectionTitle('آخر الطلبيات'),
            if (listOf(c['orders']).isEmpty) const Text('لا يوجد', style: TextStyle(color: HootColors.muted)),
            for (final o in listOf(c['orders']))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.receipt_long_rounded, color: HootColors.blue),
                title: Text(strOf(o['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(dmy(utc(o['date']))),
                trailing: Text('${money(o['amount'])} ${app.currency}', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            const SectionTitle('آخر الزيارات'),
            if (listOf(c['visits']).isEmpty) const Text('لا يوجد', style: TextStyle(color: HootColors.muted)),
            for (final v in listOf(c['visits']))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history_rounded, color: HootColors.greenDark),
                title: Text('${dmy(utc(v['date']))} · ${strOf(v['employee'])}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([strOf(v['outcome']), if (intOf(v['duration']) > 0) '${intOf(v['duration'])} د', strOf(v['note'])]
                    .where((x) => x.isNotEmpty)
                    .join(' · ')),
              ),
          ],
        ]),
      ),
      bottomSheet: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final cv = app.currentVisit;
          final here = cv != null && intOf(mapOf(cv['partner'])['id']) == intOf(widget.partner['id']);
          return Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => here
                    ? openVisit(context, intOf(cv!['id']))
                    : startVisit(context, widget.partner, visitId: widget.visitId),
                icon: Icon(here ? Icons.play_circle_fill_rounded : Icons.login_rounded),
                label: Text(here ? 'متابعة الزيارة الجارية' : 'ابدأ الزيارة (Check-in)'),
              ),
            ),
          );
        },
      ),
    );
  }
}
