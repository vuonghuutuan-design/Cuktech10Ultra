import 'package:material_ui/material_ui.dart';

import 'state/charger_provider.dart';
import 'ui/screens/charts_protocols_tab.dart';
import 'ui/screens/dashboard_tab.dart';
import 'ui/screens/devices_token_tab.dart';
import 'ui/screens/history_tab.dart';
import 'ui/theme/app_themes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CuktechUltraApp());
}

class CuktechUltraApp extends StatefulWidget {
  const CuktechUltraApp({super.key});

  @override
  State<CuktechUltraApp> createState() => _CuktechUltraAppState();
}

class _CuktechUltraAppState extends State<CuktechUltraApp> {
  final ChargerProvider _provider = ChargerProvider();

  @override
  void initState() {
    super.initState();
    _provider.init();
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _provider,
      builder: (context, _) {
        return MaterialApp(
          title: 'CUKTECH 10 Ultra',
          debugShowCheckedModeBanner: false,
          theme: AppColors.buildThemeData(_provider.themePreset),
          home: _MainShell(provider: _provider),
        );
      },
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.provider});
  final ChargerProvider provider;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final colors = AppColors.forPreset(p.themePreset);

    if (!p.initialized) {
      return Scaffold(
        backgroundColor: colors.bgPrimary,
        body: Center(
          child: CircularProgressIndicator(color: colors.accentCyan),
        ),
      );
    }

    final screens = [
      DashboardTab(
        provider: p,
        onNavigateToDevices: () => setState(() => _tabIndex = 3),
      ),
      ChartsProtocolsTab(provider: p),
      HistoryTab(provider: p),
      DevicesTokenTab(provider: p),
    ];

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      body: IndexedStack(
        index: _tabIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: colors.bgCard,
        indicatorColor: colors.accentCyan.withValues(alpha: 0.2),
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.bolt_outlined),
            selectedIcon: Icon(Icons.bolt_rounded, color: colors.accentCyan),
            label: 'Tổng quan',
          ),
          NavigationDestination(
            icon: const Icon(Icons.show_chart_outlined),
            selectedIcon:
                Icon(Icons.show_chart_rounded, color: colors.accentCyan),
            label: 'Biểu đồ & PD',
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded, color: colors.accentCyan),
            label: 'Lịch sử Wh',
          ),
          NavigationDestination(
            icon: const Icon(Icons.bluetooth_outlined),
            selectedIcon:
                Icon(Icons.bluetooth_connected_rounded, color: colors.accentCyan),
            label: 'BLE & Token',
          ),
        ],
      ),
    );
  }
}
