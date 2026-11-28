import 'package:flutter/material.dart';

import 'api.dart';
import 'main.dart';
import 'screens/visit.dart';
import 'state.dart';
import 'theme.dart';
import 'tracker.dart';
import 'widgets.dart';

/// Check-in at a customer: starts the day if needed, reads an accurate GPS
/// fix, handles fake GPS and out-of-zone (asks for the reason), then opens the
/// visit screen.
Future<void> startVisit(BuildContext context, Map<String, dynamic> partner, {int? visitId}) async {
  if (app.currentVisit != null) {
    final cv = app.currentVisit!;
    if (intOf(mapOf(cv['partner'])['id']) == intOf(partner['id'])) {
      await openVisit(context, intOf(cv['id']));
      return;
    }
    toast(context, 'عندك زيارة جارية عند ${strOf(mapOf(cv['partner'])['name'])}، سكّرها أولاً', error: true);
    return;
  }
  final nav = Navigator.of(context);
  if (!app.dayOpen) {
    final ok = await confirm(context, 'يوم العمل مش مبدوء', 'لازم تبدأ يوم العمل قبل أول زيارة. نبدأه الآن؟',
        ok: 'ابدأ اليوم');
    if (!ok) return;
    try {
      await app.startDay();
    } catch (e) {
      if (context.mounted) toast(context, errText(e), error: true);
      return;
    }
  }
  if (!context.mounted) return;
  _showProgress(context, 'جاري تحديد موقعك…');
  try {
    final pos = await tracker.currentPosition();
    final params = <String, dynamic>{
      'partner_id': partner['id'],
      'lat': pos.latitude,
      'lng': pos.longitude,
      'acc': pos.accuracy,
      'mock': pos.isMocked,
      if (visitId != null) 'visit_id': visitId,
    };
    Map<String, dynamic> res;
    try {
      res = await api.rpc('visit/checkin', params);
    } on ApiException catch (e) {
      if (e.code != 'out_of_zone') rethrow;
      nav.pop(); // progress
      if (!context.mounted) return;
      final reason = await askText(
        context,
        title: 'أنت بعيد عن ${strOf(partner['name'])}',
        body: 'المسافة بينك وبين الصيدلية ${distanceText(e.data['distance'])}. إذا الموقع المسجل للصيدلية غلط أو في سبب ثاني، اكتبه وبتنحسب الزيارة "خارج النطاق".',
        hint: 'سبب الدخول من خارج النطاق',
        quick: const ['موقع الصيدلية المسجل غلط', 'الصيدلية انتقلت لمكان جديد', 'لقاء خارج الصيدلية', 'ضعف GPS'],
      );
      if (reason == null || !context.mounted) return;
      _showProgress(context, 'جاري بدء الزيارة…');
      res = await api.rpc('visit/checkin', {...params, 'reason': reason});
    }
    nav.pop(); // progress
    final visit = mapOf(res['visit']);
    app.setVisit(visit);
    if (!context.mounted) return;
    toast(context, 'بدأت الزيارة عند ${strOf(partner['name'])}');
    await openVisit(context, intOf(visit['id']));
  } catch (e) {
    if (nav.canPop()) nav.pop();
    if (handleAuthError(e)) return;
    if (context.mounted) toast(context, errText(e), error: true);
  }
}

Future<void> openVisit(BuildContext context, int visitId) async {
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => VisitScreen(visitId: visitId)));
  app.touch();
}

void _showProgress(BuildContext context, String text) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 16),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, color: HootColors.navy))),
        ]),
      ),
    ),
  );
}
