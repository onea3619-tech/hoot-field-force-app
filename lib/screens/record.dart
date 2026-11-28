import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../api.dart';
import '../main.dart';
import '../photo.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';
import 'chatter.dart';

/// Any Odoo document (sale order, payment, PDC, credit note, customer card)
/// shown with the same fields, rules and buttons as its Odoo form, read from
/// the server for the logged-in user.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.model, this.id, this.context = const {}, this.title, this.wizard = false});
  final String model;
  final int? id;
  final Map<String, dynamic> context;
  final String? title;
  final bool wizard;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  int? _id;
  String _title = '';
  String _name = '';
  Map<String, dynamic> _layout = {};
  Map<String, dynamic> _values = {};
  Map<String, dynamic> _mods = {};
  List<String> _visibleButtons = [];
  bool _canWrite = true;
  bool _loading = true;
  bool _busy = false;
  bool _dirty = false;
  String? _error;
  int _onchangeSeq = 0;

  bool get _isNew => _id == null;
  List<Map<String, dynamic>> get _sections => listOf(_layout['sections']);

  @override
  void initState() {
    super.initState();
    _id = widget.id;
    _title = widget.title ?? '';
    _load();
  }

  void _apply(Map<String, dynamic> res) {
    if (res['layout'] != null) _layout = mapOf(res['layout']);
    _values = mapOf(res['values']);
    _mods = mapOf(res['modifiers']);
    _visibleButtons = [for (final b in (res['buttons'] as List? ?? const [])) b.toString()];
    _canWrite = res['can_write'] != false;
    if (res['id'] != null && res['id'] != false) _id = intOf(res['id']);
    if (res['title'] != null && widget.title == null) _title = strOf(res['title']);
    if (res['name'] != null) _name = strOf(res['name']);
    final warning = strOf(res['warning']);
    if (warning.isNotEmpty && mounted) {
      showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(content: Text(warning), actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
              ]));
    }
    final note = strOf(res['note']);
    if (note.isNotEmpty && mounted) toast(context, note);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await api.rpc('rec/load', {'model': widget.model, if (_id != null) 'id': _id, 'context': widget.context});
      _apply(res);
      _dirty = false;
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  // ───────────── modifiers
  Map<String, dynamic> _mod(String field) => mapOf(_mods[field]);
  bool _invisible(String f) => _mod(f)['invisible'] == true;
  bool _readonly(String f) => !_canWrite || _mod(f)['readonly'] == true;
  bool _required(String f) => _mod(f)['required'] == true;

  Map<String, dynamic> _lineMod(String parent, int index, String f) {
    final lines = _mod(parent)['lines'];
    if (lines is List && index < lines.length) return mapOf(mapOf(lines[index])[f]);
    return {};
  }

  // ───────────── server round trips
  Future<void> _onchange(String field) async {
    final seq = ++_onchangeSeq;
    try {
      final res = await api.rpc('rec/onchange', {
        'model': widget.model,
        if (_id != null) 'id': _id,
        'values': _values,
        'field': field,
        'context': widget.context,
      });
      if (seq != _onchangeSeq || !mounted) return;
      setState(() => _apply(res));
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _lineOnchange(String parent, int index, String field) async {
    final seq = ++_onchangeSeq;
    try {
      final res = await api.rpc('rec/line_onchange', {
        'model': widget.model,
        if (_id != null) 'id': _id,
        'values': _values,
        'parent_field': parent,
        'line_index': index,
        'field': field,
        'context': widget.context,
      });
      if (seq != _onchangeSeq || !mounted) return;
      setState(() => _apply(res));
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  void _set(String field, dynamic value, {bool onchange = true}) {
    setState(() {
      _values[field] = value;
      _dirty = true;
    });
    if (onchange) _onchange(field);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final res = await api.rpc('rec/save', {
        'model': widget.model,
        if (_id != null) 'id': _id,
        'values': _values,
        'context': widget.context,
      });
      setState(() {
        _apply(res);
        _dirty = false;
      });
      app.touch();
      if (mounted) toast(context, 'تم الحفظ ✔');
    } catch (e) {
      if (handleAuthError(e)) return;
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _button(Map<String, dynamic> b) async {
    if (_dirty) await _save();
    if (_dirty || _id == null || !mounted) return;
    final confirmText = strOf(b['confirm']);
    if (confirmText.isNotEmpty && !await confirm(context, strOf(b['string']), confirmText)) return;
    setState(() => _busy = true);
    try {
      final res = await api.rpc('rec/button', {'model': widget.model, 'id': _id, 'button': b['name'], 'context': widget.context});
      setState(() => _apply(res));
      app.touch();
      final handled = await _afterAction(res);
      if (mounted && !handled && strOf(res['note']).isEmpty) toast(context, 'تم: ${strOf(b['string'])}');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// PDF to print, wizard to fill or document to open, as returned by an Odoo button.
  Future<bool> _afterAction(Map<String, dynamic> res) async {
    if (!mounted) return false;
    if (strOf(res['pdf']).isNotEmpty) {
      await Printing.layoutPdf(onLayout: (_) async => base64Decode(strOf(res['pdf'])), name: strOf(res['filename']));
      return true;
    }
    final wiz = mapOf(res['wizard']);
    if (wiz.isNotEmpty) {
      final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => RecordScreen(
                model: strOf(wiz['model']),
                title: strOf(wiz['title']).isEmpty ? null : strOf(wiz['title']),
                context: mapOf(wiz['context']),
                wizard: true,
              )));
      if (done == true && _id != null) await _load();
      return true;
    }
    final open = mapOf(res['open']);
    if (open.isNotEmpty) {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RecordScreen(model: strOf(open['model']), id: intOf(open['id']))));
      return true;
    }
    return false;
  }

  Future<void> _wizardButton(Map<String, dynamic> b) async {
    setState(() => _busy = true);
    try {
      final res = await api.rpc('rec/wizard_run',
          {'model': widget.model, 'values': _values, 'button': b['name'], 'context': widget.context});
      if (!mounted) return;
      await _afterAction(res);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _print() async {
    try {
      final res = await api.rpc('rec/reports', {'model': widget.model});
      final reports = listOf(res['reports']);
      if (!mounted) return;
      if (reports.isEmpty) {
        toast(context, 'ما في تقارير طباعة متاحة', error: true);
        return;
      }
      final pick = reports.length == 1
          ? reports.first
          : await showModalBottomSheet<Map<String, dynamic>>(
              context: context,
              showDragHandle: true,
              builder: (ctx) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('اختر المطبوعة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  ),
                  for (final r in reports)
                    ListTile(
                      leading: const Icon(Icons.picture_as_pdf_rounded, color: HootColors.danger),
                      title: Text(strOf(r['name'])),
                      onTap: () => Navigator.pop(ctx, r),
                    ),
                ]),
              ),
            );
      if (pick == null || !mounted) return;
      await printReport(context, intOf(pick['id']), _id!);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  // ───────────── UI
  @override
  Widget build(BuildContext context) {
    final status = mapOf(_layout['statusbar']);
    return PopScope(
      canPop: !_dirty || widget.wizard,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(context, 'تغييرات غير محفوظة', 'بدك تطلع بدون حفظ؟', ok: 'خروج بدون حفظ');
        if (leave && context.mounted) {
          _dirty = false;
          Navigator.of(context).pop(_id != null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title, style: const TextStyle(fontWeight: FontWeight.w900)),
            if (_name.isNotEmpty && !_isNew)
              Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: HootColors.muted)),
          ]),
          actions: [
            if (!_isNew && !widget.wizard) ...[
              IconButton(tooltip: 'طباعة', onPressed: _print, icon: const Icon(Icons.print_rounded)),
              IconButton(
                tooltip: 'الملاحظات والأنشطة',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ChatterScreen(model: widget.model, id: _id!, title: _name.isEmpty ? _title : _name))),
                icon: const Icon(Icons.forum_rounded),
              ),
            ], const WdsBadge()],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ErrorRetry(_error!, _load)
                : RefreshIndicator(
                    onRefresh: () async {
                      if (!_dirty) await _load();
                    },
                    child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: [
                      if (status.isNotEmpty) _statusBar(status),
                      if (!_canWrite) const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Pill('للعرض فقط — ما عندك صلاحية تعديل', color: HootColors.muted, icon: Icons.lock_rounded),
                      ),
                      for (final s in _sections) _section(s),
                    ]),
                  ),
        bottomNavigationBar: _loading || _error != null ? null : _bottomBar(),
      ),
    );
  }

  Widget _statusBar(Map<String, dynamic> status) {
    final current = strOf(_values[strOf(status['name'])]);
    final visible = [for (final x in (status['visible'] as List? ?? const [])) x.toString()].where((x) => x.isNotEmpty).toSet();
    final options = [
      for (final o in (status['selection'] as List? ?? const []))
        if (o is List && o.length >= 2 && (visible.isEmpty || visible.contains(o[0].toString()) || o[0].toString() == current))
          [o[0].toString(), o[1].toString()]
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final o in options)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Pill(o[1], color: o[0] == current ? HootColors.blue : HootColors.muted, filled: o[0] == current),
            ),
        ]),
      ),
    );
  }

  Widget _section(Map<String, dynamic> s) {
    final fields = listOf(s['fields']).where((f) => !_invisible(strOf(f['name']))).toList();
    if (fields.isEmpty) return const SizedBox.shrink();
    final title = strOf(s['title']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CardBox(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, color: HootColors.blue)),
            ),
          for (final f in fields) _field(f),
        ]),
      ),
    );
  }

  Widget _field(Map<String, dynamic> f) {
    final name = strOf(f['name']);
    final type = strOf(f['type']);
    if (type == 'one2many') return _one2many(f);
    return FieldEditor(
      key: ValueKey('$name-${_id ?? 'new'}'),
      field: f,
      value: _values[name],
      readonly: _readonly(name),
      required: _required(name),
      onChanged: (v, {bool onchange = true}) => _set(name, v, onchange: onchange),
      search: (q) => _search(name, q),
    );
  }

  Future<List<Map<String, dynamic>>> _search(String field, String q, {String? parent, int? line}) async {
    final res = await api.rpc('rec/search', {
      'model': widget.model,
      if (_id != null) 'id': _id,
      'field': field,
      if (parent != null) 'parent_field': parent,
      'values': _values,
      if (parent != null && line != null) 'line': listOf(_values[parent])[line],
      'q': q,
      'context': widget.context,
    });
    return listOf(res['results']);
  }

  // ───────────── one2many (order lines, invoice lines...)
  Widget _one2many(Map<String, dynamic> f) {
    final name = strOf(f['name']);
    final subs = listOf(f['subfields']);
    final lines = listOf(_values[name]);
    final ro = _readonly(name);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(strOf(f['string']), style: const TextStyle(fontWeight: FontWeight.w800))),
          Pill('${lines.length}'),
        ]),
        const SizedBox(height: 6),
        if (subs.isEmpty)
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                const Icon(Icons.chevron_left_rounded, size: 18, color: HootColors.muted),
                Expanded(child: Text(strOf(l['display_name']), style: const TextStyle(fontWeight: FontWeight.w700))),
              ]),
            )
        else
          for (var i = 0; i < lines.length; i++) _lineTile(name, subs, lines[i], i, ro),
        if (!ro && subs.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () async {
              final list = listOf(_values[name]);
              list.add({'id': 'new_${DateTime.now().microsecondsSinceEpoch}'});
              setState(() {
                _values[name] = list;
                _dirty = true;
              });
              await _editLine(name, subs, list.length - 1, isNew: true);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('إضافة سطر'),
          ),
      ]),
    );
  }

  Widget _lineTile(String parent, List<Map<String, dynamic>> subs, Map<String, dynamic> line, int i, bool ro) {
    final visible = subs.where((s) => _lineMod(parent, i, strOf(s['name']))['invisible'] != true).toList();
    final title = visible.isEmpty ? '' : displayValue(visible.first, line[strOf(visible.first['name'])]);
    final details = visible.skip(1).where((s) {
      final v = line[strOf(s['name'])];
      return v != null && v != false && v != '' && !(v is List && v.isEmpty) && strOf(s['type']) != 'text';
    }).take(6).map((s) => '${strOf(s['string'])}: ${displayValue(s, line[strOf(s['name'])])}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: HootColors.bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _editLine(parent, subs, i),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title.isEmpty ? 'سطر جديد' : title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (details.isNotEmpty)
                    Text(details.join(' · '), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                ]),
              ),
              if (!ro)
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: HootColors.danger),
                  onPressed: () {
                    final list = listOf(_values[parent])..removeAt(i);
                    _set(parent, list);
                  },
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _editLine(String parent, List<Map<String, dynamic>> subs, int index, {bool isNew = false}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final lines = listOf(_values[parent]);
        if (index >= lines.length) return const SizedBox.shrink();
        final line = lines[index];
        final parentRo = _readonly(parent);
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.75,
            child: ListView(children: [
              Text(isNew ? 'سطر جديد' : 'تعديل السطر', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              for (final s in subs)
                if (_lineMod(parent, index, strOf(s['name']))['invisible'] != true)
                  FieldEditor(
                    key: ValueKey('$parent-${line['id']}-${s['name']}-${line[strOf(s['name'])] is Map ? mapOf(line[strOf(s['name'])])['id'] : ''}'),
                    field: s,
                    value: line[strOf(s['name'])],
                    readonly: parentRo || !_canWrite || _lineMod(parent, index, strOf(s['name']))['readonly'] == true,
                    required: _lineMod(parent, index, strOf(s['name']))['required'] == true,
                    search: (q) => _search(strOf(s['name']), q, parent: parent, line: index),
                    onChanged: (v, {bool onchange = true}) async {
                      final list = listOf(_values[parent]);
                      list[index][strOf(s['name'])] = v;
                      setState(() {
                        _values[parent] = list;
                        _dirty = true;
                      });
                      if (onchange) {
                        await _lineOnchange(parent, index, strOf(s['name']));
                      }
                      setSheet(() {});
                    },
                  ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
            ]),
          ),
        );
      }),
    );
    if (mounted) setState(() {});
  }

  Widget _bottomBar() {
    final buttons = listOf(_layout['buttons']).where((b) => _visibleButtons.contains(strOf(b['name']))).toList();
    if (widget.wizard) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: _busy
              ? const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()))
              : Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                  for (final b in buttons)
                    FilledButton(onPressed: () => _wizardButton(b), child: Text(strOf(b['string']))),
                  OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('إلغاء')),
                ]),
        ),
      );
    }
    final canSave = _canWrite && (_dirty || _isNew);
    if (!canSave && buttons.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10)]),
        child: _busy
            ? const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (canSave)
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_rounded),
                    label: Text(_isNew ? 'حفظ' : 'حفظ التعديلات'),
                  ),
                if (buttons.isNotEmpty && !_isNew) ...[
                  if (canSave) const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                    for (final b in buttons)
                      b['primary'] == true
                          ? FilledButton.tonal(onPressed: () => _button(b), child: Text(strOf(b['string'])))
                          : OutlinedButton(onPressed: () => _button(b), child: Text(strOf(b['string']))),
                  ]),
                ],
              ]),
      ),
    );
  }
}

/// Opens a new Odoo document for a customer (optionally linked to the running visit).
Future<bool?> newDocument(BuildContext context, String model, Map<String, dynamic> partner, {int? visitId, String? title}) {
  return Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => RecordScreen(
            model: model,
            title: title,
            context: {
              'default_partner_id': partner['id'],
              if (visitId != null) 'hff_visit_id': visitId,
            },
          )));
}

/// Shows a field value as text (lists, read-only fields).
String displayValue(Map<String, dynamic> f, dynamic v) {
  final type = strOf(f['type']);
  if (v == null || v == false) return type == 'boolean' ? '✗' : '';
  switch (type) {
    case 'many2one':
      return v is Map ? strOf(v['display_name']) : '';
    case 'many2many':
    case 'one2many':
      return v is List ? v.map((x) => x is Map ? strOf(x['display_name']) : '').where((x) => x.isNotEmpty).join('، ') : '';
    case 'selection':
      for (final o in (f['selection'] as List? ?? const [])) {
        if (o is List && o.isNotEmpty && o[0].toString() == v.toString()) return o[1].toString();
      }
      return v.toString();
    case 'boolean':
      return v == true ? '✓' : '✗';
    case 'monetary':
    case 'float':
      return money(v);
    case 'date':
      return dmy(v);
    case 'datetime':
      final d = utc(v);
      return d == null ? '' : '${dmy(d)} ${hhmm(d)}';
    case 'html':
      return strOf(v).replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    default:
      return v.toString();
  }
}

typedef FieldChanged = void Function(dynamic value, {bool onchange});

/// Editor for one field, by Odoo field type.
class FieldEditor extends StatefulWidget {
  const FieldEditor({
    super.key,
    required this.field,
    required this.value,
    required this.readonly,
    required this.required,
    required this.onChanged,
    required this.search,
  });
  final Map<String, dynamic> field;
  final dynamic value;
  final bool readonly;
  final bool required;
  final FieldChanged onChanged;
  final Future<List<Map<String, dynamic>>> Function(String q) search;

  @override
  State<FieldEditor> createState() => _FieldEditorState();
}

class _FieldEditorState extends State<FieldEditor> {
  TextEditingController? _ctrl;
  final _focus = FocusNode();
  bool _editing = false;

  String get _type => strOf(widget.field['type']);
  String get _label => '${strOf(widget.field['string'])}${widget.required ? ' *' : ''}';
  bool get _isText => const {'char', 'text', 'html', 'integer', 'float', 'monetary'}.contains(_type);

  @override
  void initState() {
    super.initState();
    if (_isText) {
      _ctrl = TextEditingController(text: _textOf(widget.value));
      _focus.addListener(() {
        if (!_focus.hasFocus && _editing) {
          _editing = false;
          widget.onChanged(_parse(_ctrl!.text));
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant FieldEditor old) {
    super.didUpdateWidget(old);
    if (_ctrl != null && !_focus.hasFocus) {
      final t = _textOf(widget.value);
      if (t != _ctrl!.text) _ctrl!.text = t;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _textOf(dynamic v) {
    if (v == null || v == false) return '';
    // an empty box instead of 0 so the rep types the amount without mixing digits
    if (v is num && v == 0 && const {'integer', 'float', 'monetary'}.contains(_type)) return '';
    if (_type == 'html') return displayValue(widget.field, v);
    if (v is double && v == v.roundToDouble() && _type != 'monetary') return v.toInt().toString();
    return v.toString();
  }

  dynamic _parse(String t) {
    final s = t.trim().replaceAll(',', '');
    switch (_type) {
      case 'integer':
        return int.tryParse(s) ?? 0;
      case 'float':
      case 'monetary':
        return double.tryParse(s) ?? 0.0;
      default:
        return t.isEmpty ? false : t;
    }
  }

  Widget _wrap(Widget child) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: child);

  Widget _readonlyView() {
    final text = displayValue(widget.field, widget.value);
    return _wrap(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 120,
        child: Text(strOf(widget.field['string']), style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
      Expanded(
        child: Text(text.isEmpty ? '—' : text,
            style: TextStyle(fontWeight: FontWeight.w700, color: text.isEmpty ? HootColors.muted : HootColors.navy)),
      ),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.readonly) return _readonlyView();
    switch (_type) {
      case 'char':
      case 'text':
      case 'html':
      case 'integer':
      case 'float':
      case 'monetary':
        final numeric = const {'integer', 'float', 'monetary'}.contains(_type);
        final digits = intOf(widget.field['digits_len']);
        return _wrap(TextField(
          controller: _ctrl,
          focusNode: _focus,
          minLines: 1,
          maxLines: _type == 'char' || numeric ? 1 : 4,
          maxLength: digits > 0 ? digits : null,
          inputFormatters: digits > 0 ? [FilteringTextInputFormatter.digitsOnly] : null,
          keyboardType: digits > 0
              ? TextInputType.number
              : (numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text),
          onChanged: (_) => _editing = true,
          onSubmitted: (t) {
            _editing = false;
            widget.onChanged(_parse(t));
          },
          decoration: InputDecoration(
              labelText: _label, isDense: true, helperText: digits > 0 ? '$digits أرقام بالضبط' : null),
        ));
      case 'boolean':
        return _wrap(SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(_label, style: const TextStyle(fontWeight: FontWeight.w700)),
          value: widget.value == true,
          onChanged: (v) => widget.onChanged(v),
        ));
      case 'selection':
        return _wrap(_picker(
          text: displayValue(widget.field, widget.value),
          onTap: () async {
            final opts = [for (final o in (widget.field['selection'] as List? ?? const [])) if (o is List) o];
            final pick = await showModalBottomSheet<List>(
              context: context,
              showDragHandle: true,
              builder: (ctx) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
                  for (final o in opts)
                    ListTile(
                      title: Text(o[1].toString()),
                      trailing: o[0].toString() == strOf(widget.value) ? const Icon(Icons.check_rounded, color: HootColors.blue) : null,
                      onTap: () => Navigator.pop(ctx, o),
                    ),
                ]),
              ),
            );
            if (pick != null) widget.onChanged(pick[0]);
          },
          clear: widget.required ? null : () => widget.onChanged(false),
        ));
      case 'date':
      case 'datetime':
        return _wrap(_picker(
          text: displayValue(widget.field, widget.value),
          icon: Icons.event_rounded,
          onTap: () async {
            final current = _type == 'date' ? DateTime.tryParse(strOf(widget.value)) : utc(widget.value);
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              firstDate: DateTime(now.year - 5),
              lastDate: DateTime(now.year + 5),
              initialDate: current ?? now,
            );
            if (d == null) return;
            if (_type == 'date') {
              widget.onChanged(ymd(d));
              return;
            }
            if (!mounted) return;
            final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current ?? now));
            final dt = DateTime(d.year, d.month, d.day, t?.hour ?? 0, t?.minute ?? 0);
            widget.onChanged(odooUtc(dt));
          },
          clear: widget.required ? null : () => widget.onChanged(false),
        ));
      case 'many2one':
        return _wrap(_picker(
          text: displayValue(widget.field, widget.value),
          icon: Icons.search_rounded,
          onTap: () async {
            final pick = await showSearchSheet(context, _label, widget.search);
            if (pick != null) widget.onChanged(pick);
          },
          clear: widget.required ? null : () => widget.onChanged(false),
        ));
      case 'many2many':
        final tags = widget.value is List ? listOf(widget.value) : <Map<String, dynamic>>[];
        if (strOf(widget.field['attach_model']).isNotEmpty) return _files(tags);
        return _wrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_label, style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in tags)
              InputChip(
                label: Text(strOf(t['display_name'])),
                onDeleted: () => widget.onChanged(tags.where((x) => x['id'] != t['id']).toList()),
              ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('إضافة'),
              onPressed: () async {
                final pick = await showSearchSheet(context, _label, widget.search);
                if (pick != null && !tags.any((x) => x['id'] == pick['id'])) widget.onChanged([...tags, pick]);
              },
            ),
          ]),
        ]));
      default:
        return _readonlyView();
    }
  }

  /// many2many_binary (e.g. cheque image): take a photo or pick from the gallery.
  Widget _files(List<Map<String, dynamic>> files) {
    Future<void> add(bool gallery) async {
      final b64 = await takePhoto(gallery: gallery);
      if (b64 == null) return;
      try {
        final a = await api.rpc('rec/attach', {
          'model': widget.field['attach_model'],
          'name': '${strOf(widget.field['string'])} ${DateTime.now().millisecondsSinceEpoch}.jpg',
          'data': b64,
          'mimetype': 'image/jpeg',
        });
        widget.onChanged([...files, Map<String, dynamic>.from(a as Map)]);
      } catch (e) {
        if (mounted) toast(context, errText(e), error: true);
      }
    }

    return _wrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_label, style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700, fontSize: 13)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final f in files)
          InputChip(
            avatar: const Icon(Icons.image_rounded, size: 18),
            label: Text(strOf(f['display_name'])),
            onDeleted: () => widget.onChanged(files.where((x) => x['id'] != f['id']).toList()),
          ),
        ActionChip(
            avatar: const Icon(Icons.photo_camera_rounded, size: 18),
            label: const Text('تصوير'),
            onPressed: () => add(false)),
        ActionChip(
            avatar: const Icon(Icons.photo_library_rounded, size: 18),
            label: const Text('من المعرض'),
            onPressed: () => add(true)),
      ]),
    ]));
  }

  Widget _picker({required String text, required VoidCallback onTap, IconData icon = Icons.expand_more_rounded, VoidCallback? clear}) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: _label,
          isDense: true,
          suffixIcon: text.isNotEmpty && clear != null
              ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: clear)
              : Icon(icon),
        ),
        child: Text(text.isEmpty ? ' ' : text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// Search sheet for many2one / many2many choices.
Future<Map<String, dynamic>?> showSearchSheet(
    BuildContext context, String title, Future<List<Map<String, dynamic>>> Function(String q) search) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _SearchSheet(title: title, search: search),
  );
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.title, required this.search});
  final String title;
  final Future<List<Map<String, dynamic>>> Function(String q) search;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final req = ++_req;
    setState(() => _loading = true);
    try {
      final r = await widget.search(_q.text.trim());
      if (req == _req) _items = r;
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted && req == _req) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _q,
              autofocus: true,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), _run);
              },
              decoration: InputDecoration(hintText: 'ابحث: ${widget.title.replaceAll(' *', '')}', prefixIcon: const Icon(Icons.search_rounded)),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: ListView.builder(
              itemCount: _items.length,
              itemBuilder: (_, i) => ListTile(
                title: Text(strOf(_items[i]['display_name'])),
                onTap: () => Navigator.pop(context, _items[i]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Renders an Odoo PDF report and opens the phone's print / save / share dialog.
Future<void> printReport(BuildContext context, int reportId, int resId, {String? dateFrom, String? dateTo}) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [
        SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
        SizedBox(width: 14),
        Text('جاري تجهيز المطبوعة…'),
      ]),
    ),
  );
  try {
    final res = await api.rpc('rec/print', {
      'report_id': reportId,
      'res_id': resId,
      if (dateFrom != null) 'date_from': dateFrom,
      if (dateTo != null) 'date_to': dateTo,
    });
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    final bytes = base64Decode(strOf(res['pdf']));
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: strOf(res['filename']));
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).maybePop();
      toast(context, errText(e), error: true);
    }
  }
}
