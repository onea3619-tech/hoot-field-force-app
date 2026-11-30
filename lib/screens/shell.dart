import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../state.dart';
import '../theme.dart';
import '../tracker.dart';
import '../update.dart';
import '../visit_flow.dart';
import 'customers.dart';
import 'home.dart';
import 'map.dart';
import 'me.dart';
import 'tasks.dart';

final shellTab = ValueNotifier<int>(0);

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? _conn;
  bool _offline = false;

  static const _pages = [HomeScreen(), CustomersScreen(), TasksScreen(), MapScreen(), MeScreen()];

  @override
  void initState() {
    super.initState();
    shellTab.value = 0;
    WidgetsBinding.instance.addObserver(this);
    Connectivity().checkConnectivity().then(_onConn);
    _conn = Connectivity().onConnectivityChanged.listen(_onConn);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForUpdate(context);
    });
  }

  void _onConn(List<ConnectivityResult> r) {
    final off = r.isEmpty || r.every((e) => e == ConnectivityResult.none);
    if (off != _offline && mounted) setState(() => _offline = off);
    if (!off) tracker.flush();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      tracker.flush();
      _refresh();
    }
  }

  Future<void> _refresh() async {
    try {
      await app.bootstrap();
    } catch (e) {
      handleAuthError(e);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _conn?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: shellTab,
      builder: (context, tab, _) => Scaffold(
        body: Column(children: [
          if (_offline)
            Container(
              width: double.infinity,
              color: HootColors.danger,
              padding: EdgeInsets.fromLTRB(12, MediaQuery.of(context).padding.top + 6, 12, 6),
              child: const Text('ما في إنترنت — المواقع بتنحفظ على الموبايل وبتنبعث لما يرجع الاتصال',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: _offline,
              child: IndexedStack(index: tab, children: _pages),
            ),
          ),
          const _CurrentVisitBar(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => shellTab.value = i,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today_rounded), label: 'يومي'),
            NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront_rounded), label: 'العملاء'),
            NavigationDestination(icon: Icon(Icons.task_alt_outlined), selectedIcon: Icon(Icons.task_alt_rounded), label: 'المهام'),
            NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map_rounded), label: 'الخريطة'),
            NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights_rounded), label: 'أدائي'),
          ],
        ),
      ),
    );
  }
}

/// Always-visible bar while a visit is running.
class _CurrentVisitBar extends StatelessWidget {
  const _CurrentVisitBar();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final v = app.currentVisit;
        if (v == null) return const SizedBox.shrink();
        final since = utc(v['checkin']);
        return Material(
          color: HootColors.blue,
          child: InkWell(
            onTap: () => openVisit(context, intOf(v['id'])),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                const Icon(Icons.storefront_rounded, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('زيارة جارية: ${strOf(mapOf(v['partner'])['name'])}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    if (since != null)
                      Text('من ${hhmm(since)} — اضغط للمتابعة والإنهاء',
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
                const Icon(Icons.chevron_left_rounded, color: Colors.white),
              ]),
            ),
          ),
        );
      },
    );
  }
}
