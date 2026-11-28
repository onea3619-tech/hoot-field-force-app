import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';
import 'record.dart';

/// كشف حساب العميل with running balance, printable as PDF.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key, required this.partner});
  final Map<String, dynamic> partner;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  late DateTime _from = DateTime(DateTime.now().year, 1, 1);
  DateTime _to = DateTime.now();
  Map<String, dynamic> _data = {};
  bool _loading = true;
  String? _error;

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
      _data = await api.rpc('rec/ledger', {'partner_id': widget.partner['id'], 'date_from': ymd(_from), 'date_to': ymd(_to)});
    } catch (e) {
      if (handleAuthError(e)) return;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _print() async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(children: [
          SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          SizedBox(width: 14),
          Text('جاري تجهيز كشف الحساب…'),
        ]),
      ),
    );
    try {
      final res = await api.rpc('rec/print', {
        'report_xmlid': 'flex_hoot_field_force.action_report_partner_statement',
        'res_id': widget.partner['id'],
        'date_from': ymd(_from),
        'date_to': ymd(_to),
      });
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      final bytes = base64Decode(strOf(res['pdf']));
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: strOf(res['filename']));
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        toast(context, errText(e), error: true);
      }
    }
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2018),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (r == null) return;
    _from = r.start;
    _to = r.end;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final lines = listOf(_data['lines']);
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('كشف الحساب', style: TextStyle(fontWeight: FontWeight.w900)),
          Text(strOf(widget.partner['name']), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
        ]),
        actions: [IconButton(tooltip: 'طباعة', onPressed: _print, icon: const Icon(Icons.print_rounded)), const WdsBadge()],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: [
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range_rounded),
            label: Text('من ${dmy(_from)} إلى ${dmy(_to)}'),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            ErrorRetry(_error!, _load)
          else ...[
            Row(children: [
              Expanded(child: KpiTile(money(_data['opening']), 'الرصيد الافتتاحي', icon: Icons.login_rounded, color: HootColors.navy)),
              const SizedBox(width: 8),
              Expanded(
                child: KpiTile(money(_data['closing']), 'الرصيد الحالي ${app.currency}',
                    icon: Icons.account_balance_wallet_rounded,
                    color: numOf(_data['closing']) > 0 ? HootColors.danger : HootColors.greenDark),
              ),
            ]),
            const SizedBox(height: 10),
            if (lines.isEmpty) const EmptyState('ما في حركات بهذه الفترة', icon: Icons.receipt_long_rounded),
            for (final l in lines.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: CardBox(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(strOf(l['ref']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${dmy(l['date'])}${strOf(l['label']).isEmpty || strOf(l['label']) == strOf(l['ref']) ? '' : ' · ${strOf(l['label'])}'}',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(numOf(l['debit']) > 0 ? '+${money(l['debit'])}' : '-${money(l['credit'])}',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, color: numOf(l['debit']) > 0 ? HootColors.danger : HootColors.greenDark)),
                      Text('الرصيد ${money(l['balance'])}', style: const TextStyle(fontSize: 11.5, color: HootColors.muted)),
                    ]),
                  ]),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

const docKinds = [
  ['orders', 'الطلبيات', 'sale.order'],
  ['invoices', 'الفواتير', 'account.move'],
  ['payments', 'سندات القبض', 'account.payment'],
  ['pdc', 'الشيكات', 'pdc.wizard'],
  ['refunds', 'المرتجعات', 'account.move'],
];

/// The customer's documents in Odoo: orders, invoices, payments, cheques, credit notes.
class DocsScreen extends StatefulWidget {
  const DocsScreen({super.key, required this.partner, this.initial = 0});
  final Map<String, dynamic> partner;
  final int initial;

  @override
  State<DocsScreen> createState() => _DocsScreenState();
}

class _DocsScreenState extends State<DocsScreen> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: docKinds.length,
      initialIndex: widget.initial,
      child: Scaffold(
        appBar: AppBar(actions: const [WdsBadge()],
          title: Text(strOf(widget.partner['name']), maxLines: 1, overflow: TextOverflow.ellipsis),
          bottom: TabBar(isScrollable: true, tabs: [for (final k in docKinds) Tab(text: k[1])]),
        ),
        body: TabBarView(children: [for (final k in docKinds) _DocList(kind: k[0], model: k[2], partner: widget.partner)]),
      ),
    );
  }
}

class _DocList extends StatefulWidget {
  const _DocList({required this.kind, required this.model, required this.partner});
  final String kind;
  final String model;
  final Map<String, dynamic> partner;

  @override
  State<_DocList> createState() => _DocListState();
}

class _DocListState extends State<_DocList> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _available = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await api.rpc('rec/list', {'kind': widget.kind, 'partner_id': widget.partner['id'], 'limit': 50});
      _items = listOf(r['items']);
      _available = r['available'] != false;
      _error = null;
    } catch (e) {
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  String _title(Map<String, dynamic> d) => strOf(d['name']).isEmpty ? strOf(d['display_name']) : strOf(d['name']);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorRetry(_error!, _load);
    if (!_available) return const EmptyState('هذا النوع غير متاح على السيرفر');
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(14), children: [
        if (_items.isEmpty) const EmptyState('لا يوجد'),
        for (final d in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CardBox(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RecordScreen(model: strOf(d['model']), id: intOf(d['id']))));
                _load();
              },
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_title(d), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        [
                          dmy(d['date_order'] ?? d['invoice_date'] ?? d['date'] ?? d['payment_date']),
                          if (d['due_date'] != null) 'استحقاق ${dmy(d['due_date'])}',
                          if (strOf(d['payment_state_label']).isNotEmpty) strOf(d['payment_state_label']),
                        ].where((x) => x.isNotEmpty && x != '-').join(' · '),
                        style: const TextStyle(fontSize: 12, color: HootColors.muted)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(d['amount_total'] ?? d['amount'] ?? d['payment_amount']),
                      style: const TextStyle(fontWeight: FontWeight.w900, color: HootColors.blue)),
                  if (strOf(d['state_label']).isNotEmpty) Pill(strOf(d['state_label']), color: HootColors.muted),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}
