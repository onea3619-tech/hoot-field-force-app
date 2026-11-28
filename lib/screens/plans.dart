import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../widgets.dart';
import '../wds.dart';

const planStateLabels = {
  'draft': 'مسودة',
  'submitted': 'بانتظار الاعتماد',
  'approved': 'معتمدة',
  'rejected': 'مرجعة للتعديل',
  'cancelled': 'ملغاة',
};
const planPeriodLabels = {'day': 'يومية', 'week': 'أسبوعية', 'month': 'شهرية'};
const _weekdays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];

String dayName(DateTime d) => _weekdays[d.weekday - 1];

Color planStateColor(String s) => switch (s) {
      'approved' => HootColors.greenDark,
      'submitted' => HootColors.blue,
      'rejected' => HootColors.danger,
      _ => HootColors.muted,
    };

/// Same rule as the server: day = 1 day, week = 7 days, month = one month from the start.
DateTime planEnd(String period, DateTime start) {
  if (period == 'day') return start;
  if (period == 'week') return start.add(const Duration(days: 6));
  final y = start.month == 12 ? start.year + 1 : start.year;
  final m = start.month == 12 ? 1 : start.month + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, start.day > last ? last : start.day).subtract(const Duration(days: 1));
}

/// "خططي": the visit plans I proposed and their approval status.
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  List<Map<String, dynamic>> _plans = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await api.rpc('plans');
      _plans = listOf(res['plans']);
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open([int? id]) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => PlanEditScreen(planId: id)));
    if (changed == true) {
      app.touch();
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()], title: const Text('خططي للزيارات', style: TextStyle(fontWeight: FontWeight.w900))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('خطة جديدة'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 90), children: [
                if (_error != null) ErrorRetry(_error!, _load),
                if (_error == null && _plans.isEmpty)
                  const EmptyState('ما عندك خطط بعد.\nاعمل خطتك (يومية أو أسبوعية أو شهرية) وابعثها لمديرك ليعتمدها.',
                      icon: Icons.event_note_rounded),
                for (final p in _plans)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: CardBox(
                      onTap: () => _open(intOf(p['id'])),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(
                            child: Text('خطة ${planPeriodLabels[strOf(p['period'])] ?? ''}',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                          ),
                          Pill(planStateLabels[strOf(p['state'])] ?? '', color: planStateColor(strOf(p['state']))),
                        ]),
                        const SizedBox(height: 4),
                        Text('${dmy(p['date_from'])} ← ${dmy(p['date_to'])} · ${intOf(p['visit_count'])} زيارة لـ ${intOf(p['customer_count'])} عميل',
                            style: const TextStyle(color: HootColors.muted)),
                        if (strOf(p['manager_note']).isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('ملاحظة المدير: ${strOf(p['manager_note'])}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p['state'] == 'rejected' ? HootColors.danger : HootColors.navy)),
                        ],
                      ]),
                    ),
                  ),
              ]),
      ),
    );
  }
}

/// Create / edit a plan: type, start date, the visits per day, then send for approval.
class PlanEditScreen extends StatefulWidget {
  const PlanEditScreen({super.key, this.planId});
  final int? planId;

  @override
  State<PlanEditScreen> createState() => _PlanEditScreenState();
}

class _PlanEditScreenState extends State<PlanEditScreen> {
  int? _id;
  String _period = 'week';
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  String _state = 'draft';
  String _managerNote = '';
  final _note = TextEditingController();
  List<Map<String, dynamic>> _lines = [];
  bool _loading = false;
  bool _dirty = false;

  bool get _editable => _state == 'draft' || _state == 'rejected' || _state == 'submitted';
  DateTime get _end => planEnd(_period, _start);

  List<DateTime> get _days {
    final out = <DateTime>[];
    var d = DateTime(_start.year, _start.month, _start.day);
    while (!d.isAfter(_end)) {
      out.add(d);
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _id = widget.planId;
    if (_id != null) _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await api.rpc('plan/get', {'id': _id});
      final p = mapOf(res['plan']);
      _period = strOf(p['period']);
      _start = DateTime.tryParse(strOf(p['date_from'])) ?? _start;
      _state = strOf(p['state']);
      _managerNote = strOf(p['manager_note']);
      _note.text = strOf(p['rep_note']);
      _lines = listOf(p['lines']);
    } catch (e) {
      if (handleAuthError(e)) return;
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _changeRange({String? period, DateTime? start}) {
    setState(() {
      if (period != null) _period = period;
      if (start != null) _start = start;
      final first = DateTime(_start.year, _start.month, _start.day);
      // drop visits that fall outside the new range
      _lines = _lines.where((l) {
        final d = DateTime.tryParse(strOf(l['date']));
        return d != null && !d.isBefore(first) && !d.isAfter(_end);
      }).toList();
      _dirty = true;
    });
  }

  Future<void> _addVisit(DateTime day) async {
    final partner = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => const CustomerPicker()));
    if (partner == null) return;
    final date = ymd(day);
    final dup = _lines.any((l) => strOf(l['date']) == date && intOf(l['partner_id']) == intOf(partner['id']));
    if (dup) {
      if (mounted) toast(context, 'العميل موجود بنفس اليوم', error: true);
      return;
    }
    final line = {'date': date, 'partner_id': partner['id'], 'partner': partner['name'], 'city': partner['city']};
    if (!mounted) return;
    final ok = await _lineDetails(line);
    if (!ok) return;
    setState(() {
      _lines.add(line);
      _dirty = true;
    });
  }

  /// What the rep plans to do at this pharmacy (purpose + details).
  Future<bool> _lineDetails(Map<String, dynamic> line) async {
    final note = TextEditingController(text: strOf(line['note']));
    int? purpose = line['purpose_id'] == null ? null : intOf(line['purpose_id']);
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(strOf(line['partner']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('شو بدك تعمل بهاي الزيارة؟', style: TextStyle(color: HootColors.muted)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final p in app.purposes)
                ChoiceChip(
                  label: Text(strOf(p['name'])),
                  selected: purpose == intOf(p['id']),
                  onSelected: (_) => setSheet(() => purpose = intOf(p['id'])),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: note,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'التفاصيل (مثلاً: تحصيل الشيك، عرض منتج، متابعة طلبية)'),
            ),
            const SizedBox(height: 14),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تم')),
          ]),
        ),
      ),
    );
    if (res != true) return false;
    line['purpose_id'] = purpose;
    line['purpose'] = purpose == null
        ? ''
        : strOf(app.purposes.firstWhere((p) => intOf(p['id']) == purpose, orElse: () => <String, dynamic>{})['name']);
    line['note'] = note.text.trim();
    return true;
  }

  Future<void> _save({bool submit = false}) async {
    if (submit && _lines.isEmpty) {
      toast(context, 'أضف زيارة واحدة على الأقل', error: true);
      return;
    }
    if (submit) {
      final ok = await confirm(context, 'إرسال الخطة',
          '${_lines.length} زيارة من ${dmy(_start)} إلى ${dmy(_end)}.\nبعد الإرسال ما بتقدر تعدلها إلا إذا رجّعها مديرك.',
          ok: 'إرسال للاعتماد');
      if (!ok) return;
    }
    try {
      final res = await api.rpc('plan/save', {
        if (_id != null) 'id': _id,
        'period': _period,
        'date_from': ymd(_start),
        'rep_note': _note.text.trim(),
        'lines': [
          for (final l in _lines) {'partner_id': l['partner_id'], 'date': l['date'], 'note': l['note'], 'purpose_id': l['purpose_id']}
        ],
        'submit': submit,
      });
      final p = mapOf(res['plan']);
      _id = intOf(p['id']);
      _state = strOf(p['state']);
      _dirty = false;
      if (!mounted) return;
      toast(context, submit ? 'تم إرسال الخطة لمديرك 👍' : (_state == 'submitted' ? 'تم حفظ التعديلات، والخطة بانتظار الاعتماد' : 'تم حفظ الخطة'));
      if (submit) Navigator.of(context).pop(true);
      setState(() {});
    } catch (e) {
      if (handleAuthError(e)) return;
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'حذف الخطة', 'متأكد بدك تحذف هذه الخطة؟', ok: 'حذف');
    if (!ok) return;
    try {
      await api.rpc('plan/delete', {'id': _id});
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(context, 'تغييرات غير محفوظة', 'بدك تطلع بدون حفظ؟', ok: 'خروج');
        if (leave && context.mounted) {
          _dirty = false;
          Navigator.of(context).pop(_id != null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_id == null ? 'خطة جديدة' : 'خطة ${planPeriodLabels[_period] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w900)),
          actions: [
            if (_id != null && _editable) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)), const WdsBadge()],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                if (_id != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(children: [
                      Pill(planStateLabels[_state] ?? '', color: planStateColor(_state)),
                    ]),
                  ),
                if (_managerNote.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CardBox(
                      color: _state == 'rejected' ? const Color(0xFFFDECEC) : const Color(0xFFEEF4FF),
                      child: Text('ملاحظة المدير: $_managerNote', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'day', label: Text('يومية')),
                    ButtonSegment(value: 'week', label: Text('أسبوعية')),
                    ButtonSegment(value: 'month', label: Text('شهرية')),
                  ],
                  selected: {_period},
                  onSelectionChanged: _editable ? (s) => _changeRange(period: s.first) : null,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: !_editable
                      ? null
                      : () async {
                          final now = DateTime.now();
                          final d = await showDatePicker(
                            context: context,
                            firstDate: DateTime(now.year, now.month, now.day),
                            lastDate: now.add(const Duration(days: 120)),
                            initialDate: _start.isBefore(now) ? now : _start,
                          );
                          if (d != null) _changeRange(start: d);
                        },
                  icon: const Icon(Icons.event_rounded),
                  label: Text(_period == 'day'
                      ? 'يوم ${dayName(_start)} ${dmy(_start)}'
                      : 'من ${dayName(_start)} ${dmy(_start)} إلى ${dmy(_end)}'),
                ),
                const SizedBox(height: 6),
                Text('${_lines.length} زيارة لـ ${_lines.map((l) => intOf(l['partner_id'])).toSet().length} عميل',
                    textAlign: TextAlign.center, style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700)),
                for (final day in days) _dayBlock(day),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  enabled: _editable,
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => _dirty = true,
                  decoration: const InputDecoration(labelText: 'ملاحظة لمديرك (اختياري)'),
                ),
                const SizedBox(height: 16),
                if (_editable && _state == 'submitted') ...[
                  const Text('الخطة عند مديرك بانتظار الاعتماد، وبتقدر تعدّلها لحد ما يعتمدها.',
                      textAlign: TextAlign.center, style: TextStyle(color: HootColors.muted)),
                  const SizedBox(height: 8),
                  BusyButton(label: 'حفظ التعديلات', icon: Icons.save_rounded, onPressed: () => _save()),
                ] else if (_editable) ...[
                  BusyButton(label: 'إرسال للاعتماد', icon: Icons.send_rounded, onPressed: () => _save(submit: true)),
                  const SizedBox(height: 8),
                  BusyButton(label: 'حفظ كمسودة', icon: Icons.save_rounded, outlined: true, onPressed: () => _save()),
                ],
              ]),
      ),
    );
  }

  Widget _dayBlock(DateTime day) {
    final date = ymd(day);
    final lines = [for (var i = 0; i < _lines.length; i++) if (strOf(_lines[i]['date']) == date) i];
    if (!_editable && lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: CardBox(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text('${dayName(day)} ${dmy(day)}',
                  style: const TextStyle(fontWeight: FontWeight.w900, color: HootColors.blue)),
            ),
            if (lines.isNotEmpty) Pill('${lines.length}', color: HootColors.blue),
            if (_editable)
              IconButton(
                tooltip: 'إضافة عميل',
                onPressed: () => _addVisit(day),
                icon: const Icon(Icons.add_circle_rounded, color: HootColors.greenDark),
              ),
          ]),
          for (final i in lines)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.local_pharmacy_rounded, color: HootColors.blue),
              title: Text(strOf(_lines[i]['partner']), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: _editable
                  ? () async {
                      final l = Map<String, dynamic>.from(_lines[i]);
                      if (await _lineDetails(l)) {
                        setState(() {
                          _lines[i] = l;
                          _dirty = true;
                        });
                      }
                    }
                  : null,
              subtitle: Text(
                  [strOf(_lines[i]['purpose']), strOf(_lines[i]['note']), strOf(_lines[i]['city'])]
                      .where((x) => x.isNotEmpty)
                      .join(' · '),
                  style: const TextStyle(fontSize: 12.5)),
              trailing: _editable
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, color: HootColors.danger),
                      onPressed: () => setState(() {
                        _lines.removeAt(i);
                        _dirty = true;
                      }),
                    )
                  : (_lines[i]['visit_state'] != null
                      ? Text(strOf(_lines[i]['visit_state']) == 'done' ? '✔ تمت' : '',
                          style: const TextStyle(color: HootColors.greenDark, fontWeight: FontWeight.w800))
                      : null),
            ),
        ]),
      ),
    );
  }
}

/// Search and pick a customer (my route first).
class CustomerPicker extends StatefulWidget {
  const CustomerPicker({super.key});

  @override
  State<CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<CustomerPicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  String _scope = 'route';
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final req = ++_req;
    setState(() => _loading = true);
    try {
      final pos = tracker.last;
      final res = await api.rpc('customers', {
        'q': _q.text.trim(),
        'scope': _scope,
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
        'limit': 60,
      });
      if (req == _req) _items = listOf(res['customers']);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted && req == _req) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()], title: const Text('اختر العميل')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _q,
            autofocus: true,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), _load);
            },
            decoration: const InputDecoration(hintText: 'ابحث بالاسم أو الرقم أو المدينة', prefixIcon: Icon(Icons.search_rounded)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'route', label: Text('خط سيري')),
              ButtonSegment(value: 'all', label: Text('كل العملاء')),
            ],
            selected: {_scope},
            onSelectionChanged: (s) {
              _scope = s.first;
              _load();
            },
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _items.isEmpty && !_loading
              ? const EmptyState('ما في نتائج')
              : ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (_, i) {
                    final c = _items[i];
                    return ListTile(
                      leading: const Icon(Icons.local_pharmacy_rounded, color: HootColors.blue),
                      title: Text(strOf(c['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([strOf(c['city']), if (c['last_visit'] != null) 'آخر زيارة ${dmy(utc(c['last_visit']))}']
                          .where((x) => x.isNotEmpty)
                          .join(' · ')),
                      onTap: () => Navigator.of(context).pop(c),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
