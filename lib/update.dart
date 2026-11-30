import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

/// Build number of this APK (set by the build: --dart-define=APP_BUILD=<run number>).
const int kAppBuild = int.fromEnvironment('APP_BUILD', defaultValue: 0);
const String kUpdateInfoUrl =
    'https://github.com/onea3619-tech/hoot-field-force-app/releases/latest/download/version.json';

bool _checkedThisRun = false;

/// Looks for a newer APK; if there is one, offers to download and install it.
Future<void> checkForUpdate(BuildContext context, {bool force = false}) async {
  if (kAppBuild == 0 || (_checkedThisRun && !force)) return;
  _checkedThisRun = true;
  try {
    final r = await http.get(Uri.parse(kUpdateInfoUrl)).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final latest = (j['build'] as num?)?.toInt() ?? 0;
    if (latest <= kAppBuild || !context.mounted) return;
    final url = (j['url'] ?? '').toString();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded, color: HootColors.blue, size: 40),
        title: const Text('في تحديث جديد للتطبيق', textAlign: TextAlign.center),
        content: Text(
          'النسخة ${j['version'] ?? ''} صارت جاهزة.\nاكبس "تحديث الآن"، ولما يخلص التنزيل افتح الملف واكبس "تحديث".\nبياناتك بتضل متل ما هي.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('لاحقاً')),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.download_rounded),
            label: const Text('تحديث الآن'),
          ),
        ],
      ),
    );
  } catch (_) {
    // no internet / GitHub unreachable: try again next launch
  }
}
