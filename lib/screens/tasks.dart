import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../photo.dart';
import '../state.dart';
import '../theme.dart';
import '../visit_flow.dart';
import '../widgets.dart';
import '../wds.dart';
import 'customers.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _state = 'open';
  List<Map<String, dynamic>> _tasks = [];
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
      final res = await api.rpc('tasks', {'state': _state});
      _tasks = listOf(res['tasks']);
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  static const _prio = {'0': 'عادية', '1': 'مهمة', '2': 'عاجلة'};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()], title: const Text('المهام', style: TextStyle(fontWeight: FontWeight.w900))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'open', label: Text('مفتوحة')),
              ButtonSegment(value: 'closed', label: Text('منجزة (30 يوم)')),
            ],
            selected: {_state},
            onSelectionChanged: (s) {
              setState(() {
                _state = s.first;
                _loading = true;
              });
              _load();
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(16), children: [
                    if (_error != null) ErrorRetry(_error!, _load),
                    if (_error == null && _tasks.isEmpty)
                      EmptyState(_state == 'open' ? 'ما عندك مهام مفتوحة 👌' : 'لا يوجد', icon: Icons.task_alt_rounded),
                    for (final t in _tasks) _tile(t),
                  ]),
          ),
        ),
      ]),
    );
  }

  Widget _tile(Map<String, dynamic> t) {
    final prio = strOf(t['priority']);
    final overdue = t['overdue'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        onTap: () => _open(t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(strOf(t['name']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
            if (prio != '0') Pill(_prio[prio] ?? '', color: prio == '2' ? HootColors.danger : const Color(0xFFE08A00)),
          ]),
          if (strOf(t['description']).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(strOf(t['description']), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: HootColors.muted)),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (strOf(t['partner']).isNotEmpty) Pill(strOf(t['partner']), icon: Icons.storefront_rounded),
            if (strOf(t['type']).isNotEmpty) Pill(strOf(t['type']), color: HootColors.navy),
            if (t['deadline'] != null)
              Pill('حتى ${dmy(t['deadline'])}', color: overdue ? HootColors.danger : HootColors.muted, icon: Icons.event_rounded),
            if (t['state'] == 'in_progress') const Pill('قيد التنفيذ', color: HootColors.blue),
            if (t['state'] == 'done') const Pill('منجزة', color: HootColors.greenDark),
            if (t['require_photo'] == true) const Pill('بدها صورة', color: HootColors.muted, icon: Icons.photo_camera_rounded),
          ]),
        ]),
      ),
    );
  }

  Future<void> _open(Map<String, dynamic> t) async {
    final open = t['state'] == 'new' || t['state'] == 'in_progress';
    final cv = app.currentVisit;
    final partnerId = t['partner_id'];
    final needVisit = t['require_visit'] == true && partnerId != null;
    final inRightVisit = cv != null && intOf(mapOf(cv['partner'])['id']) == intOf(partnerId);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(strOf(t['name']), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (strOf(t['description']).isNotEmpty) Text(strOf(t['description'])),
          const SizedBox(height: 10),
          if (strOf(t['assigned_by']).isNotEmpty)
            Text('كلّفك فيها: ${strOf(t['assigned_by'])}', style: const TextStyle(color: HootColors.muted)),
          if (strOf(t['result']).isNotEmpty) Text('النتيجة: ${strOf(t['result'])}'),
          const SizedBox(height: 16),
          if (open && needVisit && !inRightVisit) ...[
            Text('هذه المهمة بتنعمل من داخل زيارة لـ ${strOf(t['partner'])}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFE08A00))),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => CustomerScreen(partner: {'id': partnerId, 'name': t['partner']})));
              },
              icon: const Icon(Icons.storefront_rounded),
              label: const Text('افتح العميل وابدأ الزيارة'),
            ),
          ],
          if (open && (!needVisit || inRightVisit)) ...[
            if (t['state'] == 'new')
              OutlinedButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _update(t, 'in_progress');
                },
                child: const Text('بدأت فيها'),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                final result = await askText(context, title: 'نتيجة المهمة', hint: 'شو صار؟', quick: const ['تم', 'تم جزئياً', 'تعذّر']);
                if (result == null) return;
                String? img;
                if (t['require_photo'] == true) {
                  img = await takePhoto();
                  if (img == null) return;
                }
                await _update(t, 'done', result: result, image: img, visitId: inRightVisit ? intOf(cv?['id']) : null);
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('تم الإنجاز'),
            ),
            if (inRightVisit)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  openVisit(context, intOf(cv?['id']));
                },
                child: const Text('فتح الزيارة الجارية'),
              ),
          ],
        ]),
      ),
    );
  }

  Future<void> _update(Map<String, dynamic> t, String state, {String? result, String? image, int? visitId}) async {
    try {
      await api.rpc('task/update', {
        'id': t['id'],
        'state': state,
        if (result != null) 'result': result,
        if (image != null) 'image': image,
        if (visitId != null) 'visit_id': visitId,
      });
      if (mounted) toast(context, state == 'done' ? 'تم إنجاز المهمة 👍' : 'تم');
      app.touch();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }
}
