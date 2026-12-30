import 'package:material_ui/material_ui.dart';

import '../../models/charger_models.dart';
import '../../state/charger_provider.dart';
import '../theme/app_themes.dart';
import '../widgets/formatters.dart';
import '../widgets/port_timer_limit_sheet.dart';

class DashboardTab extends StatefulWidget {
  const DashboardTab({
    super.key,
    required this.provider,
    required this.onNavigateToDevices,
  });

  final ChargerProvider provider;
  final VoidCallback onNavigateToDevices;

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  bool _displayExpanded = true;

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final colors = AppColors.forPreset(p.themePreset);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          if (!p.isDemoMode) {
            await p.connectActiveDevice();
          }
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
          children: [
            _buildHeader(context, p, colors),
            const SizedBox(height: 12),
            _buildTotalPowerBanner(p, colors),
            const SizedBox(height: 12),
            _buildPortsGrid(context, p, colors),
            const SizedBox(height: 14),
            _buildChargingModesCard(p, colors),
            const SizedBox(height: 14),
            _buildChargerDisplayCard(context, p, colors),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    final dev = p.activeDevice;
    final subtitleText = p.isDemoMode
        ? p.contactSubtitle
        : '${dev?.name ?? "Chưa chọn thiết bị"} · ${p.connectionStatusText}';

    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [Color(0xFFF59E0B), Color(0xFFEC4899), Color(0xFF8B5CF6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.brandTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.accentCyan,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFFACC15),
                  fontSize: 12.2,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _showModeQuickSwitch(context, p),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: p.isDemoMode
                  ? const Color(0xFF2D2205)
                  : (p.quality.authenticated
                      ? const Color(0xFF062C1E)
                      : const Color(0xFF1F2937)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: p.isDemoMode
                    ? const Color(0xFFEAB308)
                    : (p.quality.authenticated
                        ? colors.c1Color
                        : Colors.white30),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!p.isDemoMode) ...[
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.quality.authenticated
                          ? colors.c1Color
                          : (p.isConnecting ? Colors.amber : Colors.redAccent),
                    ),
                  ),
                ],
                Text(
                  p.isDemoMode
                      ? 'XEM THỬ'
                      : (p.quality.authenticated
                          ? 'BLE ${p.quality.qualityScore}%'
                          : (p.isConnecting ? 'ĐANG NỐI' : 'BLE THẬT')),
                  style: TextStyle(
                    color: p.isDemoMode
                        ? const Color(0xFFFACC15)
                        : (p.quality.authenticated ? colors.c1Color : Colors.white),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showModeQuickSwitch(BuildContext context, ChargerProvider p) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final colors = AppColors.forPreset(p.themePreset);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Nguồn dữ liệu củ sạc',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                tileColor: p.isDemoMode ? const Color(0xFF2B2106) : colors.bgElevated,
                leading: const Icon(Icons.play_circle_outline, color: Color(0xFFFACC15)),
                title: const Text('Chế độ Xem thử (Demo)'),
                subtitle: const Text('Mô phỏng trực quan C1/C2/C3/A, hẹn giờ, giới hạn Wh'),
                trailing: p.isDemoMode
                    ? const Icon(Icons.check_circle, color: Color(0xFFFACC15))
                    : null,
                onTap: () {
                  p.toggleDemoMode(true);
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                tileColor: !p.isDemoMode ? const Color(0xFF06271D) : colors.bgElevated,
                leading: Icon(Icons.bluetooth_connected, color: colors.c1Color),
                title: const Text('Kết nối BLE CUKTECH 10 Ultra thật'),
                subtitle: Text(
                  p.activeDevice != null
                      ? '${p.activeDevice!.name} (${p.activeDevice!.normalizedMac})'
                      : 'Chưa cấu hình MAC & Token — bấm để thiết lập',
                ),
                trailing: !p.isDemoMode
                    ? Icon(Icons.check_circle, color: colors.c1Color)
                    : const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(ctx);
                  if (p.activeDevice == null || !p.activeDevice!.hasValidToken) {
                    widget.onNavigateToDevices();
                  } else {
                    p.toggleDemoMode(false);
                  }
                },
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    widget.onNavigateToDevices();
                  },
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Quản lý thiết bị & Nhập / Sync Token Xiaomi'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTotalPowerBanner(ChargerProvider p, AppColors colors) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: colors.heroGradient,
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.heroGradient[1].withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TỔNG CÔNG SUẤT',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${p.activeChargingCount}/4 cổng đang sạc · ${p.settings.sceneMode.title}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    _heroChip('Đỉnh ${formatCommaDecimal(p.peakTotalW)} W'),
                    _heroChip('Phiên ${formatCommaDecimal(p.totalSessionWh, decimals: 1)} Wh'),
                    if (p.quality.connected)
                      _heroChip('${p.quality.rssi} dBm'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: formatCommaDecimal(p.totalPowerW),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const TextSpan(
                  text: ' W',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildPortsGrid(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    final portMeta = [
      (PortKind.c1, colors.c1Color, colors.c1Bg),
      (PortKind.c2, colors.c2Color, colors.c2Bg),
      (PortKind.c3, colors.c3Color, colors.c3Bg),
      (PortKind.a, colors.aColor, colors.aBg),
    ];

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildPortCard(
                context,
                p,
                p.ports[1]!,
                portMeta[0].$2,
                portMeta[0].$3,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPortCard(
                context,
                p,
                p.ports[2]!,
                portMeta[1].$2,
                portMeta[1].$3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildPortCard(
                context,
                p,
                p.ports[3]!,
                portMeta[2].$2,
                portMeta[2].$3,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPortCard(
                context,
                p,
                p.ports[4]!,
                portMeta[3].$2,
                portMeta[3].$3,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPortCard(
    BuildContext context,
    ChargerProvider p,
    PortStateModel portModel,
    Color accent,
    Color bgTint,
  ) {
    final isCharging = portModel.isCharging;
    final hasTimer = portModel.countdownRemainingSeconds > 0 || portModel.countdownMinutes > 0;

    return GestureDetector(
      onTap: () => showPortDetailSheet(
        context: context,
        provider: p,
        port: portModel.port,
        portColor: accent,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: portModel.enabled ? bgTint : const Color(0xFF0D111A),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: portModel.enabled
                ? accent.withValues(alpha: isCharging ? 0.92 : 0.6)
                : Colors.white12,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  portModel.port.displayName,
                  style: TextStyle(
                    color: portModel.enabled ? accent : Colors.white54,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                _buildPillSwitch(
                  value: portModel.enabled,
                  activeColor: accent,
                  onChanged: (v) => p.setPortEnabled(portModel.port, v),
                ),
              ],
            ),
            const SizedBox(height: 10),
            RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: formatCommaDecimal(portModel.enabled ? portModel.power : 0.0),
                    style: TextStyle(
                      color: portModel.enabled ? accent : Colors.white38,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      height: 1.05,
                    ),
                  ),
                  TextSpan(
                    text: ' W',
                    style: TextStyle(
                      color: portModel.enabled ? accent.withValues(alpha: 0.9) : Colors.white38,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isCharging
                  ? '${formatCommaDecimal(portModel.voltage)} V · ${formatCommaDecimal(portModel.current)} A'
                  : '– V · – A',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              !portModel.enabled
                  ? 'Đã tắt cổng'
                  : (isCharging
                      ? 'Đang sạc · ${portModel.protocol}'
                      : 'Chưa cắm'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.2,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.timer_outlined,
                  size: 14,
                  color: hasTimer ? accent : accent.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    formatCountdownText(
                      portModel.countdownRemainingSeconds,
                      portModel.countdownMinutes,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: hasTimer ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            if (portModel.limitWh > 0) ...[
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Ngắt ${portModel.limitWh.toInt()} Wh (${formatCommaDecimal(portModel.sessionWh)} Wh)',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPillSwitch({
    required bool value,
    required Color activeColor,
    required ValueChanged<bool> onChanged,
  }) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 48,
        height: 27,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: value ? activeColor : const Color(0xFF1F2937),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 21,
            height: 21,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChargingModesCard(ChargerProvider p, AppColors colors) {
    final modeStyles = {
      SceneMode.ai: (colors.c1Color, colors.c1Bg),
      SceneMode.apple: (colors.c2Color, colors.c2Bg),
      SceneMode.single: (colors.c3Color, colors.c3Bg),
      SceneMode.balance: (colors.aColor, colors.aBg),
    };

    Widget buildModeTile(SceneMode mode) {
      final selected = p.settings.sceneMode == mode;
      final style = modeStyles[mode]!;
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => p.setSceneMode(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? style.$2 : colors.bgPrimary.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? style.$1 : style.$1.withValues(alpha: 0.4),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mode.title,
                      style: TextStyle(
                        color: style.$1,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, size: 17, color: style.$1),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                mode.subtitle,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.8,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Chế độ sạc',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buildModeTile(SceneMode.ai)),
                const SizedBox(width: 10),
                Expanded(child: buildModeTile(SceneMode.apple)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buildModeTile(SceneMode.single)),
                const SizedBox(width: 10),
                Expanded(child: buildModeTile(SceneMode.balance)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChargerDisplayCard(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _displayExpanded = !_displayExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  const Text(
                    'Màn hình củ sạc',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    p.settings.screenTimeout.label,
                    style: TextStyle(
                      color: colors.accentCyan,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _displayExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: Colors.white70,
                  ),
                ],
              ),
            ),
          ),
          if (_displayExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  const Text(
                    'Thời gian tắt màn hình (PIID 6)',
                    style: TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in ScreenTimeoutOption.values)
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: p.settings.screenTimeout == opt,
                          selectedColor: colors.accentCyan.withValues(alpha: 0.22),
                          labelStyle: TextStyle(
                            color: p.settings.screenTimeout == opt
                                ? colors.accentCyan
                                : Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          side: BorderSide(
                            color: p.settings.screenTimeout == opt
                                ? colors.accentCyan
                                : colors.borderSubtle,
                          ),
                          onSelected: (_) => p.setScreenTimeout(opt),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Chuyển trang hiển thị LCD trên củ sạc (PIID 14)',
                    style: TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final entry in {
                        1: 'Tổng W',
                        2: 'ADC',
                        3: 'Nhiệt AI',
                        4: '4 Cổng',
                        5: 'Hệ thống',
                      }.entries)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2.5),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => p.gotoLcdPage(entry.key),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: p.settings.activeLcdPage == entry.key
                                      ? colors.accentCyan.withValues(alpha: 0.22)
                                      : colors.bgElevated,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: p.settings.activeLcdPage == entry.key
                                        ? colors.accentCyan
                                        : colors.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  entry.value,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.settings.activeLcdPage == entry.key
                                        ? colors.accentCyan
                                        : Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tự tắt màn hình khi rảnh (PIID 19)',
                      style: TextStyle(fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'Tắt LCD khi cả 4 cổng ở 0 W, sáng lại khi cắm sạc',
                      style: TextStyle(fontSize: 11.5, color: Colors.white54),
                    ),
                    value: p.settings.idleScreenOff,
                    activeThumbColor: colors.accentCyan,
                    onChanged: p.setIdleScreenOff,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Xoay / Khóa hướng màn hình 180° (PIID 20)',
                      style: TextStyle(fontSize: 13.5),
                    ),
                    value: p.settings.screenDirLock,
                    activeThumbColor: colors.accentCyan,
                    onChanged: p.setScreenDirLock,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'USB-A dòng nhỏ 4 giờ (PIID 15)',
                      style: TextStyle(fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'Giữ nguồn liên tục cho tai nghe, đồng hồ thông minh',
                      style: TextStyle(fontSize: 11.5, color: Colors.white54),
                    ),
                    value: p.settings.usbALowCurrent,
                    activeThumbColor: colors.aColor,
                    onChanged: p.setUsbALowCurrent,
                  ),
                  Row(
                    children: [
                      const Text(
                        'Ngôn ngữ LCD củ sạc:',
                        style: TextStyle(fontSize: 13, color: Colors.white70),
                      ),
                      const Spacer(),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('English')),
                          ButtonSegment(value: 1, label: Text('中文')),
                        ],
                        selected: {p.settings.deviceLanguage},
                        onSelectionChanged: (s) => p.setDeviceLanguage(s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.c3Color,
                        side: BorderSide(color: colors.c3Color.withValues(alpha: 0.6)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _confirmSoftReset(context, p),
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                      label: const Text(
                        'Reset mềm cổng · Tái đàm phán USB-PD/PPS',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmSoftReset(BuildContext context, ChargerProvider p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset mềm các cổng sạc?'),
        content: const Text(
          'Thao tác này sẽ tạm ngắt nguồn DC-DC khoảng 0,5 giây (PIID 16: 0x00 → 0x0F) để ép thiết bị đàm phán lại công suất USB-PD / PPS / UFCS mà không cần rút cáp.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Thực hiện'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final ok = await p.softResetPorts();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'Đã hoàn tất Reset mềm & tái đàm phán USB-PD!'
                  : 'Không thể gửi lệnh Reset mềm (kiểm tra kết nối BLE).',
            ),
          ),
        );
      }
    }
  }
}
