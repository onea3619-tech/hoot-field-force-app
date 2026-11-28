import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';

/// Quick order from inside the visit: search items, set quantities, send as a
/// quotation (draft sale order) in Odoo with the customer's pricelist.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.partner, this.visitId});
  final Map<String, dynamic> partner;
  final int? visitId;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  final _q = TextEditingController();
  final _note = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  final Map<int, Map<String, dynamic>> _products = {};
  final Map<int, double> _cart = {};
  String _pricelist = '';
  bool _loading = false;
  bool _hasMore = false;
  String? _error;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    final req = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await api.rpc('products', {
        'q': _q.text.trim(),
        'partner_id': widget.partner['id'],
        'offset': reset ? 0 : _items.length,
        'limit': 30,
      });
      if (req != _req) return;
      final list = listOf(res['products']);
      for (final p in list) {
        _products[intOf(p['id'])] = p;
      }
      _items = reset ? list : [..._items, ...list];
      _hasMore = res['has_more'] == true;
      _pricelist = strOf(res['pricelist']);
    } catch (e) {
      if (handleAuthError(e)) return;
      if (req == _req) _error = errText(e);
    }
    if (mounted && req == _req) setState(() => _loading = false);
  }

  double get _total {
    var t = 0.0;
    _cart.forEach((id, q) => t += numOf(_products[id]?['price']) * q);
    return t;
  }

  void _setQty(int id, double q) => setState(() {
        if (q <= 0) {
          _cart.remove(id);
        } else {
          _cart[id] = q;
        }
      });

  Future<void> _editQty(Map<String, dynamic> p) async {
    final id = intOf(p['id']);
    final ctrl = TextEditingController(text: _cart[id] == null ? '' : _fmtQty(_cart[id]!));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strOf(p['name'])),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'الكمية'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim()) ?? 0), child: const Text('حفظ')),
        ],
      ),
    );
    if (v != null) _setQty(id, v);
  }

  String _fmtQty(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toString();

  Future<void> _submit() async {
    if (_cart.isEmpty) return;
    final ok = await confirm(context, 'إرسال الطلبية',
        '${_cart.length} صنف بقيمة تقريبية ${money(_total)} ${app.currency} لـ ${strOf(widget.partner['name'])}.\nبتنزل بالأودو كعرض سعر (مسودة).',
        ok: 'إرسال');
    if (!ok) return;
    try {
      final res = await api.rpc('order', {
        'partner_id': widget.partner['id'],
        if (widget.visitId != null) 'visit_id': widget.visitId,
        'lines': [
          for (final e in _cart.entries) {'product_id': e.key, 'qty': e.value}
        ],
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      });
      final o = mapOf(res['order']);
      if (!mounted) return;
      toast(context, 'تم إرسال الطلبية ${strOf(o['name'])} بقيمة ${money(o['amount'])} ${app.currency}');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()],
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('طلبية جديدة', style: TextStyle(fontWeight: FontWeight.w900)),
          Text('${strOf(widget.partner['name'])}${_pricelist.isEmpty ? '' : ' · $_pricelist'}',
              style: const TextStyle(fontSize: 12, color: HootColors.muted)),
        ]),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _q,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 450), () => _load(reset: true));
            },
            decoration: const InputDecoration(hintText: 'ابحث عن صنف بالاسم أو الكود أو الباركود', prefixIcon: Icon(Icons.search_rounded)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: _items.length + 1,
            itemBuilder: (context, i) {
              if (i < _items.length) return _row(_items[i]);
              if (_loading) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              if (_error != null) return ErrorRetry(_error!, () => _load(reset: true));
              if (_items.isEmpty) return const EmptyState('ما في أصناف مطابقة');
              if (_hasMore) return TextButton(onPressed: () => _load(), child: const Text('عرض المزيد'));
              return const SizedBox.shrink();
            },
          ),
        ),
      ]),
      bottomNavigationBar: _cart.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10)]),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: _note,
                    decoration: const InputDecoration(hintText: 'ملاحظة على الطلبية (اختياري)', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${_cart.length} صنف', style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700)),
                        Text('${money(_total)} ${app.currency}',
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: HootColors.blue)),
                      ]),
                    ),
                    BusyButton(label: 'إرسال الطلبية', icon: Icons.send_rounded, onPressed: _submit),
                  ]),
                ]),
              ),
            ),
    );
  }

  Widget _row(Map<String, dynamic> p) {
    final id = intOf(p['id']);
    final q = _cart[id] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        color: q > 0 ? const Color(0xFFEEF4FF) : null,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(strOf(p['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Row(children: [
                Text('${money(p['price'])} ${app.currency}',
                    style: const TextStyle(fontWeight: FontWeight.w900, color: HootColors.blue)),
                const SizedBox(width: 8),
                Pill(p['available'] == true ? 'متوفر' : 'غير متوفر',
                    color: p['available'] == true ? HootColors.greenDark : HootColors.danger),
              ]),
            ]),
          ),
          if (q == 0)
            IconButton.filled(onPressed: () => _setQty(id, 1), icon: const Icon(Icons.add_rounded))
          else
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: () => _setQty(id, q - 1), icon: const Icon(Icons.remove_circle_outline_rounded)),
              InkWell(
                onTap: () => _editQty(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(_fmtQty(q), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                ),
              ),
              IconButton(onPressed: () => _setQty(id, q + 1), icon: const Icon(Icons.add_circle_rounded, color: HootColors.blue)),
            ]),
        ]),
      ),
    );
  }
}
