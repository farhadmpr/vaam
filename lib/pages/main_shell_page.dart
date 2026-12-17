import 'dart:async';

import 'package:flutter/material.dart';

import '../services/notification_service.dart';
import 'home_page.dart';
import 'paid_installments_page.dart';
import 'statistics_page.dart';

/// پوسته اصلی برنامه با نوار ناوبری پایین (اقساط، آمار و پرداخت‌شده‌ها)
class MainShellPage extends StatefulWidget {
  const MainShellPage({super.key});

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage>
    with WidgetsBindingObserver {
  static const int _homeIndex = 0;
  static const int _statisticsIndex = 1;
  static const int _paidIndex = 2;

  int _index = _homeIndex;
  final _homeKey = GlobalKey<HomePageState>();
  final _paidKey = GlobalKey<PaidInstallmentsPageState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // با بازگشت به برنامه، نوتیفیکیشن اقساط پرداخت‌نشده‌ای که کاربر حذف کرده
    // دوباره (بی‌صدا) نمایش داده می‌شود
    if (state == AppLifecycleState.resumed) {
      unawaited(NotificationService.instance.rescheduleAll());
    }
  }

  /// صفحه آمار فقط از اولین انتخاب به بعد ساخته می‌شود
  bool _statisticsVisited = false;

  /// با هر ورود به تب آمار، صفحه از نو ساخته می‌شود تا آمار تازه محاسبه شود
  int _statisticsGeneration = 0;

  /// صفحه اقساط پرداخت‌شده فقط از اولین انتخاب به بعد ساخته می‌شود
  bool _paidVisited = false;

  void _onDestinationSelected(int index) {
    if (index == _index) return;
    final previous = _index;
    setState(() {
      _index = index;
      if (index == _statisticsIndex) {
        _statisticsVisited = true;
        _statisticsGeneration++;
      }
      if (index == _paidIndex) _paidVisited = true;
    });
    // با تغییر وضعیت پرداخت در یک تب، لیست تب دیگر هم تازه‌سازی می‌شود
    if (index == _homeIndex && previous != _homeIndex) {
      unawaited(_homeKey.currentState?.refresh());
    }
    if (index == _paidIndex && previous != _paidIndex) {
      unawaited(_paidKey.currentState?.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomePage(key: _homeKey),
          if (_statisticsVisited)
            StatisticsPage(key: ValueKey(_statisticsGeneration))
          else
            const SizedBox.shrink(),
          if (_paidVisited)
            PaidInstallmentsPage(key: _paidKey)
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _onDestinationSelected,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'اقساط',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'آمار',
          ),
          NavigationDestination(
            icon: Icon(Icons.check_circle_outline),
            selectedIcon: Icon(Icons.check_circle),
            label: 'پرداخت‌شده',
          ),
        ],
      ),
    );
  }
}
