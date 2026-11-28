import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api.dart';
import 'screens/login.dart';
import 'screens/pin.dart';
import 'screens/shell.dart';
import 'state.dart';
import 'theme.dart';
import 'tracker.dart';
import 'widgets.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load();
  await tracker.loadQueue();
  final hasSession = await api.restore();
  runApp(FieldForceApp(hasSession: hasSession));
}

class FieldForceApp extends StatelessWidget {
  const FieldForceApp({super.key, required this.hasSession});
  final bool hasSession;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hoot Field Force',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(),
      home: hasSession ? const Gate() : const LoginScreen(),
    );
  }
}

/// Decides where to go with a saved session: work screens, PIN, or login.
class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    setState(() => _error = null);
    try {
      await app.bootstrap();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const Shell()));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.needsPin) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PinScreen()));
      } else if (e.needsLogin) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
      } else {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const HootLogo(height: 150),
            const SizedBox(height: 24),
            if (_error == null)
              const CircularProgressIndicator()
            else ...[
              ErrorRetry(_error!, _go),
              TextButton(
                onPressed: () async {
                  await api.logout();
                  if (!context.mounted) return;
                  Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
                },
                child: const Text('تسجيل الدخول من جديد'),
              ),
            ],
          ]),
        ),
      );
}

/// Sends the user back to login (session expired) from anywhere.
void goToLogin() {
  navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}

void goToPin() {
  navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const PinScreen()),
    (_) => false,
  );
}

/// Common handling of API errors on screens: session / PIN problems redirect.
bool handleAuthError(Object e) {
  if (e is ApiException) {
    if (e.needsLogin) {
      goToLogin();
      return true;
    }
    if (e.needsPin) {
      goToPin();
      return true;
    }
  }
  return false;
}
