import 'package:flutter/material.dart';

import '../api.dart';
import '../photo.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../wds.dart';

/// Cash / cheque / transfer collected in the field. Accounting receives it in
/// Odoo and turns it into a customer payment.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key, required this.partner, this.visitId});
  final Map<String, dynamic> partner;
  final int? visitId;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  final _amount = TextEditingController();
  final _chequeNo = TextEditingController();
  final _bank = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';
  DateTime? _chequeDate;
  String? _image;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _chequeNo.dispose();
    _bank.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    if (amount <= 0) {
      setState(() => _error = 'اكتب المبلغ');
      return;
    }
    if (_method == 'cheque' && _chequeNo.text.trim().isEmpty) {
      setState(() => _error = 'اكتب رقم الشيك');
      return;
    }
    final ok = await confirm(context, 'تأكيد التحصيل',
        'استلمت ${money(amount)} ${app.currency} من ${strOf(widget.partner['name'])}؟', ok: 'تأكيد');
    if (!ok) return;
    try {
      final res = await api.rpc('collection', {
        'partner_id': widget.partner['id'],
        if (widget.visitId != null) 'visit_id': widget.visitId,
        'amount': amount,
        'method': _method,
        if (_method == 'cheque') 'cheque_number': _chequeNo.text.trim(),
        if (_method == 'cheque' && _chequeDate != null) 'cheque_date': ymd(_chequeDate!),
        if (_method == 'cheque') 'cheque_bank': _bank.text.trim(),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        if (_image != null) 'image': _image,
      });
      final c = mapOf(res['collection']);
      if (!mounted) return;
      toast(context, 'تم تسجيل التحصيل ${strOf(c['name'])}');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [WdsBadge()],
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تحصيل', style: TextStyle(fontWeight: FontWeight.w900)),
          Text(strOf(widget.partner['name']), style: const TextStyle(fontSize: 12, color: HootColors.muted)),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          decoration: InputDecoration(labelText: 'المبلغ', suffixText: app.currency),
        ),
        const SizedBox(height: 14),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'cash', label: Text('نقدي'), icon: Icon(Icons.payments_rounded)),
            ButtonSegment(value: 'cheque', label: Text('شيك'), icon: Icon(Icons.description_rounded)),
            ButtonSegment(value: 'transfer', label: Text('تحويل'), icon: Icon(Icons.swap_horiz_rounded)),
          ],
          selected: {_method},
          onSelectionChanged: (s) => setState(() => _method = s.first),
        ),
        if (_method == 'cheque') ...[
          const SizedBox(height: 14),
          TextField(controller: _chequeNo, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'رقم الشيك')),
          const SizedBox(height: 10),
          TextField(controller: _bank, decoration: const InputDecoration(labelText: 'البنك')),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                firstDate: now.subtract(const Duration(days: 30)),
                lastDate: now.add(const Duration(days: 365)),
                initialDate: now,
              );
              if (d != null) setState(() => _chequeDate = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_chequeDate == null ? 'تاريخ استحقاق الشيك' : 'الاستحقاق: ${dmy(_chequeDate)}'),
          ),
        ],
        const SizedBox(height: 14),
        TextField(controller: _note, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final img = await takePhoto();
            if (img != null) setState(() => _image = img);
          },
          icon: Icon(_image == null ? Icons.photo_camera_rounded : Icons.check_circle_rounded,
              color: _image == null ? null : HootColors.greenDark),
          label: Text(_image == null
              ? (_method == 'cheque' ? 'صوّر الشيك' : 'صورة الإيصال (اختياري)')
              : 'تم التصوير (إعادة)'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!,
                textAlign: TextAlign.center, style: const TextStyle(color: HootColors.danger, fontWeight: FontWeight.w800)),
          ),
        const SizedBox(height: 18),
        BusyButton(label: 'حفظ التحصيل', icon: Icons.check_rounded, color: HootColors.greenDark, onPressed: _submit),
        const SizedBox(height: 10),
        const Text('التحصيل بينزل للمحاسبة "بانتظار الاستلام" لحد ما تسلّم المبلغ.',
            textAlign: TextAlign.center, style: TextStyle(color: HootColors.muted, fontSize: 12.5)),
      ]),
    );
  }
}
