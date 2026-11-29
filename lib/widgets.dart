import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

void toast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
    content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
    backgroundColor: error ? HootColors.danger : HootColors.navy,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  ));
}

String errText(Object e) => e is ApiException ? e.message : 'تعذّر الاتصال، تأكد من الإنترنت';

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = HootColors.blue, this.icon, this.filled = false});
  final String text;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: filled ? color : color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: filled ? Colors.white : color), const SizedBox(width: 4)],
          Text(text,
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w800, color: filled ? Colors.white : color)),
        ]),
      );
}

const visitStateLabels = {
  'planned': 'مخططة',
  'in_progress': 'جارية',
  'done': 'منجزة',
  'missed': 'فائتة',
  'cancelled': 'ملغاة',
};

Color visitStateColor(String s) => switch (s) {
      'done' => HootColors.greenDark,
      'in_progress' => HootColors.blue,
      'missed' => HootColors.danger,
      _ => HootColors.muted,
    };

Widget visitStatePill(String s) => Pill(visitStateLabels[s] ?? s, color: visitStateColor(s));

Widget zonePill(String? zone, dynamic distance) {
  switch (zone) {
    case 'in':
      return const Pill('داخل النطاق', color: HootColors.greenDark, icon: Icons.verified_rounded);
    case 'out':
      return Pill('خارج النطاق ${distanceText(distance)}', color: HootColors.danger, icon: Icons.warning_rounded);
    case 'unknown':
      return const Pill('العميل بلا موقع', color: Color(0xFFE08A00), icon: Icons.location_off_rounded);
    default:
      return const SizedBox.shrink();
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 44, this.color = HootColors.blue});
  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final parts = personName(name).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = parts.take(2).map((w) => w.characters.first).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color, color.withOpacity(0.75)]),
        shape: BoxShape.circle,
      ),
      child: Text(initials,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * 0.36)),
    );
  }
}

Color hexColor(String hex, [Color fallback = HootColors.blue]) {
  final h = hex.replaceAll('#', '');
  if (h.length != 6) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

class CardBox extends StatelessWidget {
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.color});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: HootColors.line),
            ),
            child: child,
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900))),
          if (trailing != null) trailing!,
        ]),
      );
}

class KpiTile extends StatelessWidget {
  const KpiTile(this.value, this.label, {super.key, this.icon, this.color = HootColors.blue});
  final String value;
  final String label;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: HootColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (icon != null) Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: color)),
          ),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: HootColors.muted, fontWeight: FontWeight.w700)),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_rounded, this.action});
  final String text;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Column(children: [
          Icon(icon, size: 56, color: HootColors.muted.withOpacity(0.5)),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center,
              style: const TextStyle(color: HootColors.muted, fontWeight: FontWeight.w700)),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ]),
      );
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry(this.message, this.onRetry, {super.key});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
        message,
        icon: Icons.wifi_off_rounded,
        action: OutlinedButton.icon(
            onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('حاول مرة ثانية')),
      );
}

/// Button that shows a spinner while its async action runs.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.color, this.outlined = false});
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final Color? color;
  final bool outlined;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
            Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
          ]);
    if (widget.outlined) {
      return OutlinedButton(
        onPressed: widget.onPressed == null || _busy ? null : _run,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          foregroundColor: widget.color ?? HootColors.blue,
          side: BorderSide(color: (widget.color ?? HootColors.blue).withOpacity(0.5)),
        ),
        child: child,
      );
    }
    return FilledButton(
      onPressed: widget.onPressed == null || _busy ? null : _run,
      style: widget.color == null ? null : FilledButton.styleFrom(backgroundColor: widget.color),
      child: child,
    );
  }
}

/// Asks for a free-text answer (with optional quick choices).
Future<String?> askText(BuildContext context,
    {required String title, String? hint, List<String> quick = const [], String? body}) {
  final ctrl = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        if (body != null) ...[const SizedBox(height: 6), Text(body, style: const TextStyle(color: HootColors.muted))],
        const SizedBox(height: 12),
        if (quick.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in quick) ActionChip(label: Text(q), onPressed: () => ctrl.text = q),
          ]),
        const SizedBox(height: 10),
        TextField(controller: ctrl, autofocus: quick.isEmpty, maxLines: 3, minLines: 1,
            decoration: InputDecoration(hintText: hint)),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () {
            if (ctrl.text.trim().isEmpty) return;
            Navigator.pop(ctx, ctrl.text.trim());
          },
          child: const Text('تأكيد'),
        ),
      ]),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'نعم'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
      ],
    ),
  );
  return r == true;
}

class HootLogo extends StatelessWidget {
  const HootLogo({super.key, this.height = 120});
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset('assets/logo_full.png', height: height);
}

/// Employee name without the leading employee number (e.g. "392 مجدي ..." -> "مجدي ...").
String personName(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  while (parts.length > 1 && RegExp(r'^[\d\-_/.#()]+$').hasMatch(parts.first)) {
    parts.removeAt(0);
  }
  return parts.join(' ');
}
