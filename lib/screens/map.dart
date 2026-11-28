import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../visit_flow.dart';
import '../widgets.dart';
import '../wds.dart';
import 'customers.dart';

/// Today's plan and nearby customers on OpenStreetMap.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _ctrl = MapController();
  List<Map<String, dynamic>> _plan = [];
  List<Map<String, dynamic>> _nearby = [];
  bool _loading = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      var pos = tracker.last;
      try {
        pos ??= await tracker.currentPosition();
      } catch (_) {}
      final today = await api.rpc('today', {
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
      });
      _plan = listOf(today['visits']);
      if (pos != null) {
        final near = await api.rpc('customers', {'scope': 'nearby', 'lat': pos.latitude, 'lng': pos.longitude, 'limit': 100});
        final planIds = {for (final v in _plan) intOf(mapOf(v['partner'])['id'])};
        _nearby = listOf(near['customers']).where((c) => !planIds.contains(intOf(c['id']))).toList();
        if (_ready) _ctrl.move(LatLng(pos.latitude, pos.longitude), 14);
      }
    } catch (e) {
      if (handleAuthError(e)) return;
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  LatLng? _point(Map<String, dynamic> p) {
    final lat = p['lat'];
    final lng = p['lng'];
    if (lat == null || lng == null) return null;
    return LatLng(numOf(lat), numOf(lng));
  }

  void _showCustomer(Map<String, dynamic> p, {Map<String, dynamic>? visit}) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(strOf(p['name']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            if (visit != null) visitStatePill(strOf(visit['state'])),
            if (p['distance'] != null) Pill('يبعد ${distanceText(p['distance'])}'),
            if (strOf(p['city']).isNotEmpty) Pill(strOf(p['city']), color: HootColors.muted),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => CustomerScreen(partner: p, visitId: visit == null ? null : intOf(visit['id']))));
                },
                child: const Text('تفاصيل العميل'),
              ),
            ),
            const SizedBox(width: 8),
            if (visit == null || visit['state'] == 'planned' || visit['state'] == 'missed')
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    startVisit(context, p, visitId: visit == null ? null : intOf(visit['id']));
                  },
                  child: const Text('ابدأ الزيارة'),
                ),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = tracker.last;
    final markers = <Marker>[];
    for (final c in _nearby) {
      final pt = _point(c);
      if (pt == null) continue;
      markers.add(Marker(
        point: pt,
        width: 34,
        height: 34,
        child: GestureDetector(
          onTap: () => _showCustomer(c),
          child: const Icon(Icons.location_on_rounded, color: HootColors.muted, size: 34),
        ),
      ));
    }
    for (var i = 0; i < _plan.length; i++) {
      final v = _plan[i];
      final p = mapOf(v['partner']);
      final pt = _point(p);
      if (pt == null) continue;
      final color = visitStateColor(strOf(v['state']));
      markers.add(Marker(
        point: pt,
        width: 34,
        height: 34,
        child: GestureDetector(
          onTap: () => _showCustomer(p, visit: v),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4)],
            ),
            child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
        ),
      ));
    }
    if (me != null) {
      markers.add(Marker(
        point: LatLng(me.latitude, me.longitude),
        width: 26,
        height: 26,
        child: Container(
          decoration: BoxDecoration(
            color: HootColors.blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
            boxShadow: const [BoxShadow(color: Color(0x662458BF), blurRadius: 12, spreadRadius: 4)],
          ),
        ),
      ));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('الخريطة', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)), const WdsBadge()],
      ),
      body: Stack(children: [
        FlutterMap(
          mapController: _ctrl,
          options: MapOptions(
            initialCenter: me != null ? LatLng(me.latitude, me.longitude) : LatLng(31.9539, 35.9106),
            initialZoom: 13,
            onMapReady: () => _ready = true,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.alhoot.hoot_field_force',
            ),
            MarkerLayer(markers: markers),
            RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        Positioned(
          left: 12,
          bottom: 16,
          child: FloatingActionButton.small(
            heroTag: 'me',
            onPressed: () async {
              try {
                final p = await tracker.currentPosition();
                _ctrl.move(LatLng(p.latitude, p.longitude), 16);
                setState(() {});
              } catch (e) {
                if (context.mounted) toast(context, errText(e), error: true);
              }
            },
            child: const Icon(Icons.my_location_rounded),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: ListenableBuilder(
              listenable: app,
              builder: (_, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                _legend(HootColors.muted, 'مخططة'),
                _legend(HootColors.greenDark, 'منجزة'),
                _legend(HootColors.danger, 'فائتة'),
                _legend(HootColors.blue, 'جارية / موقعي'),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _legend(Color c, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(t, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
        ]),
      );
}
