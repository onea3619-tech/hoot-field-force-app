import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';

/// Odoo chatter of a document in the app style: notes / messages with
/// @mentions of users and employees, and activities (schedule, mark done).
class ChatterScreen extends StatefulWidget {
  const ChatterScreen({super.key, required this.model, required this.id, required this.title});
  final String model;
  final int id;
  final String title;

  @override
  State<ChatterScreen> createState() => _ChatterScreenState();
}

class _ChatterScreenState extends State<ChatterScreen> {
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _activities = [];
  bool _loading = true;
  final _text = TextEditingController();
  final List<Map<String, dynamic>> _mentions = [];
  bool _note = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply(Map<String, dynamic> res) {
    _messages = listOf(res['messages']);
    _activities = listOf(res['activities']);
  }

  Future<void> _load() async {
    try {
      _apply(await api.rpc('rec/chatter', {'model': widget.model, 'id': widget.id}));
    } catch (e) {
      if (handleAuthError(e)) return;
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<Map<String, dynamic>?> _pickPerson({bool needUser = false}) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PeopleSheet(needUser: needUser),
    );
  }

  String _prevText = '';
  bool _picking = false;

  /// Typing "@" opens the people list (employees of the shared users), like Odoo.
  Future<void> _onTextChanged(String t) async {
    final typedAt = t.length == _prevText.length + 1 && t.endsWith('@');
    _prevText = t;
    if (!typedAt || _picking) return;
    _picking = true;
    final p = await _pickPerson();
    _picking = false;
    final cur = _text.text;
    final base = cur.endsWith('@') ? cur.substring(0, cur.length - 1) : cur;
    if (p == null) return;
    _mentions.add(p);
    _text.text = '$base@${strOf(p['name'])} ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _prevText = _text.text;
    setState(() {});
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final seen = <String>{};
      final ments = [
        for (final m in _mentions)
          if (body.contains('@${strOf(m['name'])}') && seen.add('${m['kind']}${m['id']}'))
            {'kind': m['kind'], 'id': m['id'], 'partner_id': m['partner_id']}
      ];
      _apply(await api.rpc('rec/post', {'model': widget.model, 'id': widget.id, 'body': body, 'mentions': ments, 'note': _note}));
      _text.clear();
      _prevText = '';
      _mentions.clear();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _newActivity() async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ActivitySheet(model: widget.model, id: widget.id, pickPerson: () => _pickPerson(needUser: true)),
    );
    if (res == true) _load();
  }

  Future<void> _done(Map<String, dynamic> a) async {
    final fb = await askText(context, title: 'تم إنجاز النشاط', hint: 'ملاحظة (اختياري)', quick: const ['تم']);
    if (fb == null) return;
    try {
      _apply(await api.rpc('rec/activity_done', {'activity_id': a['id'], 'feedback': fb}));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'نشاط جديد', onPressed: _newActivity, icon: const Icon(Icons.add_alarm_rounded)), const WdsBadge()],
      ),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), children: [
                    if (_activities.isNotEmpty) ...[
                      const SectionTitle('الأنشطة'),
                      for (final a in _activities) _activityTile(a),
                    ],
                    const SectionTitle('السجل'),
                    if (_messages.isEmpty) const EmptyState('ما في ملاحظات بعد', icon: Icons.forum_outlined),
                    for (final m in _messages) _messageTile(m),
                  ]),
                ),
        ),
        _composer(),
      ]),
    );
  }

  Widget _activityTile(Map<String, dynamic> a) {
    final state = strOf(a['state']);
    final color = state == 'overdue' ? HootColors.danger : state == 'today' ? const Color(0xFFE08A00) : HootColors.greenDark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Row(children: [
          Icon(Icons.schedule_rounded, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${strOf(a['type'])}${strOf(a['summary']).isEmpty ? '' : ' — ${strOf(a['summary'])}'}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${strOf(a['user'])} · ${dmy(a['deadline'])}', style: TextStyle(fontSize: 12, color: color)),
              if (strOf(a['note']).isNotEmpty) Text(strOf(a['note']), style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
          IconButton(tooltip: 'تم', onPressed: () => _done(a), icon: const Icon(Icons.check_circle_outline_rounded, color: HootColors.greenDark)),
        ]),
      ),
    );
  }

  Widget _messageTile(Map<String, dynamic> m) {
    final isNote = m['is_note'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(strOf(m['author']).isEmpty ? '؟' : strOf(m['author']), size: 34),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isNote ? const Color(0xFFFFF8E6) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: HootColors.line),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(strOf(m['author']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                Text('${dmy(utc(m['date']))} ${hhmm(m['date'])}', style: const TextStyle(fontSize: 11, color: HootColors.muted)),
              ]),
              const SizedBox(height: 4),
              Text(strOf(m['body'])),
              for (final att in listOf(m['attachments']))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    const Icon(Icons.attach_file_rounded, size: 16, color: HootColors.muted),
                    Expanded(child: Text(strOf(att['name']), style: const TextStyle(fontSize: 12, color: HootColors.muted))),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _composer() => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10)]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              ChoiceChip(label: const Text('ملاحظة داخلية'), selected: _note, onSelected: (_) => setState(() => _note = true)),
              const SizedBox(width: 6),
              ChoiceChip(label: const Text('رسالة'), selected: !_note, onSelected: (_) => setState(() => _note = false)),
            ]),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  onChanged: _onTextChanged,
                  decoration: const InputDecoration(hintText: 'اكتب ملاحظة… استخدم @ لتذكر موظف', isDense: true),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ]),
          ]),
        ),
      );
}

class _PeopleSheet extends StatefulWidget {
  const _PeopleSheet({this.needUser = false});
  final bool needUser;

  @override
  State<_PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends State<_PeopleSheet> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> _people = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _loading = true);
    try {
      final r = await api.rpc('rec/people', {'q': _q.text.trim()});
      _people = listOf(r['people']).where((p) => !widget.needUser || p['user_id'] != false).toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _q,
                autofocus: true,
                onChanged: (_) => _run(),
                decoration: const InputDecoration(hintText: 'ابحث عن موظف أو مستخدم', prefixIcon: Icon(Icons.search_rounded)),
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView(children: [
                for (final p in _people)
                  ListTile(
                    leading: Avatar(strOf(p['name']), size: 36),
                    title: Text(strOf(p['name'])),
                    subtitle: Text([strOf(p['job']), if (strOf(p['via']).isNotEmpty) 'على ${strOf(p['via'])}']
                        .where((x) => x.isNotEmpty)
                        .join(' · ')),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ]),
            ),
          ]),
        ),
      );
}

class _ActivitySheet extends StatefulWidget {
  const _ActivitySheet({required this.model, required this.id, required this.pickPerson});
  final String model;
  final int id;
  final Future<Map<String, dynamic>?> Function() pickPerson;

  @override
  State<_ActivitySheet> createState() => _ActivitySheetState();
}

class _ActivitySheetState extends State<_ActivitySheet> {
  List<Map<String, dynamic>> _types = [];
  int? _type;
  Map<String, dynamic>? _person;
  DateTime _deadline = DateTime.now();
  final _summary = TextEditingController();
  final _note = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTypes();
  }

  Future<void> _loadTypes() async {
    try {
      final r = await api.rpc('rec/activity_types', {'model': widget.model});
      _types = listOf(r['types']);
      if (_types.isNotEmpty) _type = intOf(_types.first['id']);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _summary.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_person == null) {
      setState(() => _error = 'اختر الموظف المسؤول');
      return;
    }
    try {
      await api.rpc('rec/activity', {
        'model': widget.model,
        'id': widget.id,
        'type_id': _type,
        'user_id': _person!['user_id'],
        'employee_id': _person!['id'],
        'deadline': ymd(_deadline),
        'summary': _summary.text.trim(),
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('نشاط جديد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in _types)
                ChoiceChip(
                  label: Text(strOf(t['name'])),
                  selected: _type == intOf(t['id']),
                  onSelected: (_) => setState(() => _type = intOf(t['id'])),
                ),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final p = await widget.pickPerson();
                if (p != null) setState(() => _person = p);
              },
              icon: const Icon(Icons.person_search_rounded),
              label: Text(_person == null ? 'كلّف موظف' : 'المسؤول: ${strOf(_person!['name'])}'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                    context: context, firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 365)),
                    initialDate: _deadline);
                if (d != null) setState(() => _deadline = d);
              },
              icon: const Icon(Icons.event_rounded),
              label: Text('الموعد: ${dmy(_deadline)}'),
            ),
            const SizedBox(height: 8),
            TextField(controller: _summary, decoration: const InputDecoration(labelText: 'الملخص')),
            const SizedBox(height: 8),
            TextField(controller: _note, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'التفاصيل')),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: HootColors.danger, fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 12),
            BusyButton(label: 'حفظ النشاط', icon: Icons.check_rounded, onPressed: _submit),
          ]),
        ),
      );
}
