import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../photo.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../widgets.dart';
import '../wds.dart';
import 'chatter.dart';
import 'record.dart';

/// The running (or finished) visit: purpose, checklist, tasks of the
/// customer, photos, order, collection, notes, and check-out.
class VisitScreen extends StatefulWidget {
  const VisitScreen({super.key, required this.visitId});
  final int visitId;

  @override
  State<VisitScreen> createState() => _VisitScreenState();
}

class _VisitScreenState extends State<VisitScreen> {
  Map<String, dynamic>? _v;
  String? _error;
  Timer? _ticker;
  final Map<int, String> _answers = {};
  final Map<int, String> _answerPhotos = {};
  bool _answersDirty = false;
  final _note = TextEditingController();

  bool get _running => _v != null && _v!['state'] == 'in_progress';

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _running) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await api.rpc('visit/get', {'id': widget.visitId});
      _apply(mapOf(res['visit']));
      _error = null;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() {});
  }

  void _apply(Map<String, dynamic> v) {
    _v = v;
    if (_note.text.isEmpty) _note.text = strOf(v['note']);
    for (final q in listOf(v['checklist'])) {
      final id = intOf(q['id']);
      if (!_answers.containsKey(id) && q['value'] != null) _answers[id] = strOf(q['value']);
    }
    app.setVisit(v);
  }

  Future<void> _saveAnswers() async {
    final answers = <Map<String, dynamic>>[];
    for (final q in listOf(_v!['checklist'])) {
      final id = intOf(q['id']);
      if (_answers.containsKey(id) || _answerPhotos.containsKey(id)) {
        answers.add({
          'question_id': id,
          'value': _answers[id],
          if (_answerPhotos.containsKey(id)) 'image': _answerPhotos[id],
        });
      }
    }
    final res = await api.rpc('visit/answers', {'visit_id': widget.visitId, 'answers': answers});
    _answerPhotos.clear();
    _answersDirty = false;
    _apply(mapOf(res['visit']));
    if (mounted) setState(() {});
  }

  Future<void> _photo() async {
    try {
      final img = await takePhoto();
      if (img == null) return;
      final res = await api.rpc('visit/photo', {'visit_id': widget.visitId, 'image': img});
      _v!['photo_count'] = res['photo_count'];
      if (mounted) {
        setState(() {});
        toast(context, 'تم حفظ الصورة');
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _saveNote() async {
    try {
      final res = await api.rpc('visit/update', {'visit_id': widget.visitId, 'note': _note.text});
      _apply(mapOf(res['visit']));
      if (mounted) toast(context, 'تم حفظ الملاحظة');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _setPurpose(int? id) async {
    try {
      final res = await api.rpc('visit/update', {'visit_id': widget.visitId, 'purpose_id': id ?? 0});
      _apply(mapOf(res['visit']));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _doTask(Map<String, dynamic> t) async {
    final result = await askText(context,
        title: strOf(t['name']), body: strOf(t['description']), hint: 'شو صار؟ (النتيجة)',
        quick: const ['تم', 'تم بشكل جزئي', 'العميل رفض', 'تأجلت']);
    if (result == null) return;
    String? img;
    if (t['require_photo'] == true) {
      if (!mounted) return;
      toast(context, 'هذه المهمة بدها صورة');
      img = await takePhoto();
      if (img == null) return;
    }
    try {
      await api.rpc('task/update', {
        'id': t['id'],
        'state': 'done',
        'result': result,
        'visit_id': widget.visitId,
        if (img != null) 'image': img,
      });
      if (mounted) toast(context, 'تم إنجاز المهمة');
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _abort() async {
    final ok = await confirm(context, 'دخلت بالغلط؟', 'بنلغي الدخول لهذه الزيارة (مسموح خلال أول 5 دقائق وبدون تسجيل أي شي).',
        ok: 'إلغاء الدخول');
    if (!ok) return;
    try {
      await api.rpc('visit/abort', {'visit_id': widget.visitId});
      app.setVisit(null);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _checkout() async {
    if (_answersDirty) {
      try {
        await _saveAnswers();
      } catch (e) {
        if (mounted) toast(context, errText(e), error: true);
        return;
      }
    }
    if (!mounted) return;
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CheckoutSheet(visit: _v!, note: _note.text),
    );
    if (done == true && mounted) {
      toast(context, 'تم إنهاء الزيارة 👍');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Scaffold(
      appBar: AppBar(
        title: Text(v == null ? 'الزيارة' : strOf(mapOf(v['partner'])['name']), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_running)
            PopupMenuButton<String>(
              onSelected: (s) => s == 'abort' ? _abort() : null,
              itemBuilder: (_) => const [PopupMenuItem(value: 'abort', child: Text('دخلت بالغلط (إلغاء الدخول)'))],
            ), const WdsBadge()],
      ),
      body: v == null
          ? (_error != null ? ErrorRetry(_error!, _load) : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(onRefresh: _load, child: _body(v)),
      bottomNavigationBar: _running
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: HootColors.greenDark),
                  onPressed: _checkout,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('إنهاء الزيارة (Check-out)'),
                ),
              ),
            )
          : null,
    );
  }

  Widget _body(Map<String, dynamic> v) {
    final since = utc(v['checkin']);
    final minutes = since == null ? 0 : DateTime.now().difference(since).inMinutes;
    final checklist = listOf(v['checklist']);
    final tasks = listOf(v['tasks']);
    final partner = mapOf(v['partner']);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(gradient: HootColors.heroGradient, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(strOf(partner['name']),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: Text(visitStateLabels[strOf(v['state'])] ?? '',
                  style: TextStyle(color: visitStateColor(strOf(v['state'])), fontWeight: FontWeight.w900)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            _running
                ? 'بدأت ${hhmm(since)} · صار لك $minutes دقيقة'
                : '${hhmm(v['checkin'])} – ${hhmm(v['checkout'])} · ${numOf(v['duration']).round()} دقيقة',
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (v['zone'] != null)
              DecoratedBox(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: zonePill(strOf(v['zone']), v['distance']),
              ),
            if (v['planned'] != true)
              const Pill('خارج الخطة', color: Colors.white, filled: false),
          ]),
        ]),
      ),
      if (strOf(v['plan_note']).isNotEmpty) ...[
        const SizedBox(height: 10),
        CardBox(
          color: const Color(0xFFEEF4FF),
          child: Row(children: [
            const Icon(Icons.event_note_rounded, color: HootColors.blue),
            const SizedBox(width: 10),
            Expanded(child: Text('المخطط: ${strOf(v['plan_note'])}', style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
        ),
      ],
      if (_running) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: v['purpose_id'] == null ? null : intOf(v['purpose_id']),
          decoration: const InputDecoration(labelText: 'غرض الزيارة', prefixIcon: Icon(Icons.flag_rounded)),
          items: [
            for (final p in app.purposes) DropdownMenuItem(value: intOf(p['id']), child: Text(strOf(p['name']))),
          ],
          onChanged: _setPurpose,
        ),
        const SectionTitle('شو بدك تعمل؟'),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.95,
          children: [
            if (app.orderAllowed)
              _action(Icons.add_shopping_cart_rounded, 'طلبية', HootColors.blue, () => _newDoc('sale.order', 'طلبية جديدة', partner)),
            if (app.collectionAllowed) ...[
              _action(Icons.payments_rounded, 'سند قبض', HootColors.greenDark, () => _newDoc('account.payment', 'سند قبض نقدي', partner)),
              _action(Icons.description_rounded, 'شيك PDC', const Color(0xFF0B8F8F), () => _newDoc('pdc.wizard', 'شيك آجل PDC', partner)),
            ],
            _action(Icons.assignment_return_rounded, 'مرتجع', HootColors.danger, () => _newDoc('account.move', 'مرتجع (إشعار دائن)', partner)),
            _action(Icons.photo_camera_rounded, 'صورة (${intOf(v['photo_count'])})', HootColors.navy, _photo),
            _action(Icons.edit_note_rounded, 'ملاحظة', const Color(0xFFE08A00), () async {
              final t = await askText(context, title: 'ملاحظات الزيارة', hint: 'اكتب ملاحظتك');
              if (t == null) return;
              _note.text = _note.text.isEmpty ? t : '${_note.text}\n$t';
              await _saveNote();
              if (mounted) setState(() {});
            }),
            _action(Icons.badge_rounded, 'بطاقة العميل', const Color(0xFF7B5CC4), () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => RecordScreen(model: 'res.partner', id: intOf(partner['id']))));
            }),
            _action(Icons.forum_rounded, 'منشن / نشاط', HootColors.muted, () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ChatterScreen(model: 'hff.visit', id: widget.visitId, title: strOf(partner['name']))));
            }),
          ],
        ),
      ],
      if (tasks.isNotEmpty) ...[
        const SectionTitle('مهامك عند هذا العميل'),
        for (final t in tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CardBox(
              color: t['state'] == 'done' ? const Color(0xFFF1F8E6) : const Color(0xFFFFF6E5),
              child: Row(children: [
                Icon(t['state'] == 'done' ? Icons.check_circle_rounded : Icons.task_alt_rounded,
                    color: t['state'] == 'done' ? HootColors.greenDark : const Color(0xFFE08A00)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(strOf(t['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (strOf(t['description']).isNotEmpty)
                      Text(strOf(t['description']), style: const TextStyle(fontSize: 12.5, color: HootColors.muted)),
                    if (t['state'] == 'done' && strOf(t['result']).isNotEmpty)
                      Text('النتيجة: ${strOf(t['result'])}', style: const TextStyle(fontSize: 12.5)),
                  ]),
                ),
                if (_running && t['state'] != 'done')
                  FilledButton(
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), minimumSize: Size.zero),
                    onPressed: () => _doTask(t),
                    child: const Text('تم'),
                  ),
              ]),
            ),
          ),
      ],
      if (checklist.isNotEmpty) ...[
        SectionTitle('الاستبيان',
            trailing: _running && _answersDirty
                ? TextButton.icon(
                    onPressed: () async {
                      try {
                        await _saveAnswers();
                        if (mounted) toast(context, 'تم حفظ الإجابات');
                      } catch (e) {
                        if (mounted) toast(context, errText(e), error: true);
                      }
                    },
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('حفظ'))
                : null),
        for (final q in checklist) _question(q),
      ],
      if (listOf(v['orders']).isNotEmpty || listOf(v['collections']).isNotEmpty || listOf(v['docs']).isNotEmpty) ...[
        const SectionTitle('المسجّل بالزيارة'),
        for (final o in listOf(v['orders']))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordScreen(model: 'sale.order', id: intOf(o['id']))));
              _load();
            },
            leading: const Icon(Icons.receipt_long_rounded, color: HootColors.blue),
            title: Text('طلبية ${strOf(o['name'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: Text('${money(o['amount'])} ${app.currency}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        for (final d in listOf(v['docs']))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => RecordScreen(model: strOf(d['model']), id: intOf(d['res_id']))));
              _load();
            },
            leading: Icon(
                const {'payment': Icons.payments_rounded, 'pdc': Icons.description_rounded, 'refund': Icons.assignment_return_rounded}[
                        strOf(d['kind'])] ??
                    Icons.insert_drive_file_rounded,
                color: strOf(d['kind']) == 'refund' ? HootColors.danger : HootColors.greenDark),
            title: Text(strOf(d['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: Text('${money(d['amount'])} ${app.currency}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        for (final c in listOf(v['collections']))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.payments_rounded, color: HootColors.greenDark),
            title: Text('تحصيل ${strOf(c['name'])} (${_method(strOf(c['method']))})',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: Text('${money(c['amount'])} ${app.currency}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
      ],
      if (_note.text.isNotEmpty) ...[
        const SectionTitle('الملاحظات'),
        CardBox(child: Text(_note.text)),
      ],
      if (!_running && strOf(v['outcome']).isNotEmpty) ...[
        const SectionTitle('النتيجة'),
        CardBox(child: Text(strOf(v['outcome']), style: const TextStyle(fontWeight: FontWeight.w800))),
      ],
    ]);
  }

  Future<void> _newDoc(String model, String title, Map<String, dynamic> partner) async {
    await newDocument(context, model, partner, visitId: widget.visitId, title: title);
    _load();
  }

  String _method(String m) => const {'cash': 'نقدي', 'cheque': 'شيك', 'transfer': 'تحويل'}[m] ?? m;

  Widget _action(IconData icon, String label, Color color, Future<void> Function() onTap) => Material(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 6),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
        ),
      );

  Widget _question(Map<String, dynamic> q) {
    final id = intOf(q['id']);
    final type = strOf(q['type']);
    final value = _answers[id];
    final enabled = _running;
    void set(String? val) => setState(() {
          if (val == null) {
            _answers.remove(id);
          } else {
            _answers[id] = val;
          }
          _answersDirty = true;
        });
    Widget input;
    switch (type) {
      case 'yes_no':
        input = Wrap(spacing: 8, children: [
          for (final o in const ['نعم', 'لا'])
            ChoiceChip(label: Text(o), selected: value == o, onSelected: enabled ? (_) => set(o) : null),
        ]);
      case 'selection':
        input = Wrap(spacing: 8, runSpacing: 6, children: [
          for (final o in [for (final x in (q['options'] as List? ?? const [])) x.toString()])
            ChoiceChip(label: Text(o), selected: value == o, onSelected: enabled ? (_) => set(o) : null),
        ]);
      case 'photo':
        final has = q['has_photo'] == true || _answerPhotos.containsKey(id);
        input = OutlinedButton.icon(
          onPressed: !enabled
              ? null
              : () async {
                  final img = await takePhoto();
                  if (img == null) return;
                  setState(() {
                    _answerPhotos[id] = img;
                    _answers[id] = 'صورة';
                    _answersDirty = true;
                  });
                },
          icon: Icon(has ? Icons.check_circle_rounded : Icons.photo_camera_rounded,
              color: has ? HootColors.greenDark : null),
          label: Text(has ? 'تم التصوير (إعادة)' : 'التقط صورة'),
        );
      case 'number':
        input = TextFormField(
          initialValue: value ?? (q['number'] != null && numOf(q['number']) != 0 ? '${q['number']}' : ''),
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (t) => set(t.trim().isEmpty ? null : t.trim()),
        );
      default:
        input = TextFormField(
          initialValue: value ?? '',
          enabled: enabled,
          minLines: 1,
          maxLines: 3,
          onChanged: (t) => set(t.trim().isEmpty ? null : t.trim()),
        );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: strOf(q['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
            if (q['required'] == true)
              const TextSpan(text: ' *', style: TextStyle(color: HootColors.danger, fontWeight: FontWeight.w900)),
          ])),
          const SizedBox(height: 8),
          input,
        ]),
      ),
    );
  }
}

/// Outcome, no-order reason, note and next visit date, then check-out.
class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({super.key, required this.visit, required this.note});
  final Map<String, dynamic> visit;
  final String note;

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  int? _outcome;
  int? _reason;
  DateTime? _next;
  late final TextEditingController _note = TextEditingController(text: widget.note);
  String? _error;

  Map<String, dynamic>? get _o {
    for (final o in app.outcomes) {
      if (intOf(o['id']) == _outcome) return o;
    }
    return null;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final o = _o;
    if (o == null) {
      setState(() => _error = 'اختر نتيجة الزيارة');
      return;
    }
    if (o['requires_reason'] == true && _reason == null) {
      setState(() => _error = 'اختر سبب عدم الطلب');
      return;
    }
    if (o['requires_note'] == true && _note.text.trim().isEmpty) {
      setState(() => _error = 'اكتب ملاحظة');
      return;
    }
    setState(() => _error = null);
    double lat = 0, lng = 0;
    try {
      final pos = await tracker.currentPosition();
      lat = pos.latitude;
      lng = pos.longitude;
    } catch (_) {}
    try {
      await api.rpc('visit/checkout', {
        'visit_id': widget.visit['id'],
        'lat': lat,
        'lng': lng,
        'outcome_id': _outcome,
        if (_reason != null) 'no_order_reason_id': _reason,
        'note': _note.text.trim(),
        if (_next != null) 'next_visit_date': ymd(_next!),
      });
      app.setVisit(null);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('نتيجة الزيارة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in app.outcomes)
              ChoiceChip(
                label: Text(strOf(x['name'])),
                selected: _outcome == intOf(x['id']),
                selectedColor: (x['success'] == true ? HootColors.green : HootColors.blueLight).withOpacity(0.3),
                onSelected: (_) => setState(() {
                  _outcome = intOf(x['id']);
                  _error = null;
                }),
              ),
          ]),
          if (o != null && o['requires_reason'] == true) ...[
            const SizedBox(height: 16),
            const Text('ليش ما طلب؟', style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in app.noOrderReasons)
                ChoiceChip(
                  label: Text(strOf(r['name'])),
                  selected: _reason == intOf(r['id']),
                  onSelected: (_) => setState(() => _reason = intOf(r['id'])),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
                labelText: o != null && o['requires_note'] == true ? 'ملاحظة (إجبارية)' : 'ملاحظة (اختياري)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                firstDate: now,
                lastDate: now.add(const Duration(days: 90)),
                initialDate: now.add(const Duration(days: 7)),
              );
              if (d != null) setState(() => _next = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_next == null ? 'موعد الزيارة القادمة (اختياري)' : 'الزيارة القادمة: ${dmy(_next)}'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: HootColors.danger, fontWeight: FontWeight.w800)),
            ),
          const SizedBox(height: 14),
          BusyButton(label: 'إنهاء الزيارة', icon: Icons.check_rounded, color: HootColors.greenDark, onPressed: _submit),
        ]),
      ),
    );
  }
}

