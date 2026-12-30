import 'package:material_ui/material_ui.dart';

import '../../models/charger_models.dart';
import '../../state/charger_provider.dart';
import '../theme/app_themes.dart';
import 'formatters.dart';

Future<void> showPortDetailSheet({
  required BuildContext context,
  required ChargerProvider provider,
  required PortKind port,
  required Color portColor,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PortControlSheet(
      provider: provider,
      port: port,
      portColor: portColor,
    ),
  );
}

class _PortControlSheet extends StatefulWidget {
  const _PortControlSheet({
    required this.provider,
    required this.port,
    required this.portColor,
  });

  final ChargerProvider provider;
  final PortKind port;
  final Color portColor;

  @override
  State<_PortControlSheet> createState() => _PortControlSheetState();
}

class _PortControlSheetState extends State<_PortControlSheet> {
  late int _timerMinutes;
  late double _limitWh;
  late ChargeLimitMode _limitMode;

  @override
  void initState() {
    super.initState();
    final p = widget.provider.ports[widget.port.piid]!;
    _timerMinutes = p.countdownMinutes;
    _limitWh = p.limitWh;
    _limitMode = p.limitMode;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.forPreset(widget.provider.themePreset);
    final portModel = widget.provider.ports[widget.port.piid]!;

    return Container(
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: widget.portColor.withValues(alpha: 0.6), width: 1.5)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: widget.portColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: widget.portColor.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    widget.port.displayName,
                    style: TextStyle(
                      color: widget.portColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Tối đa ${widget.port.maxWatt} W',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const Spacer(),
                Text(
                  '${formatCommaDecimal(portModel.power)} W',
                  style: TextStyle(
                    color: widget.portColor,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.bgElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _miniStat('Điện áp', '${formatCommaDecimal(portModel.voltage)} V'),
                  _miniStat('Dòng điện', '${formatCommaDecimal(portModel.current)} A'),
                  _miniStat(
                    'Đã sạc',
                    '${formatCommaDecimal(portModel.sessionWh, decimals: 2)} Wh',
                  ),
                  _miniStat(
                    'Giao thức',
                    portModel.active ? portModel.protocol : 'Chờ',
                  ),
                ],
              ),
            ),
            if (widget.provider.isDemoMode) ...[
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                tileColor: colors.bgElevated,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                title: const Text(
                  'Mô phỏng đang cắm thiết bị (Demo)',
                  style: TextStyle(fontSize: 13.5, color: Colors.white),
                ),
                subtitle: const Text(
                  'Bật/tắt để giả lập cắm hoặc rút dây sạc ở cổng này',
                  style: TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
                value: portModel.active,
                activeThumbColor: widget.portColor,
                onChanged: (v) async {
                  await widget.provider.setDemoPortPlugged(widget.port, v);
                  if (mounted) setState(() {});
                },
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(Icons.timer_outlined, size: 18, color: widget.portColor),
                const SizedBox(width: 8),
                const Text(
                  'Hẹn giờ tự ngắt cổng',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  _timerMinutes == 0 ? 'Không hẹn' : '$_timerMinutes phút',
                  style: TextStyle(
                    color: widget.portColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mins in [0, 15, 30, 60, 120, 240, 480])
                  ChoiceChip(
                    label: Text(
                      mins == 0
                          ? 'Tắt'
                          : (mins < 60 ? '${mins}p' : '${mins ~/ 60} giờ'),
                    ),
                    selected: _timerMinutes == mins,
                    selectedColor: widget.portColor.withValues(alpha: 0.25),
                    labelStyle: TextStyle(
                      color: _timerMinutes == mins ? widget.portColor : Colors.white70,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                    side: BorderSide(
                      color: _timerMinutes == mins ? widget.portColor : colors.borderSubtle,
                    ),
                    onSelected: (_) => setState(() => _timerMinutes = mins),
                  ),
              ],
            ),
            Slider(
              value: _timerMinutes.toDouble(),
              min: 0,
              max: 600,
              divisions: 40,
              activeColor: widget.portColor,
              label: '$_timerMinutes phút',
              onChanged: (v) => setState(() => _timerMinutes = v.round()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.bolt_rounded, size: 18, color: widget.portColor),
                const SizedBox(width: 8),
                const Text(
                  'Giới hạn điện năng tự ngắt (Wh)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  _limitWh <= 0 ? 'Tắt' : '${_limitWh.toStringAsFixed(0)} Wh',
                  style: TextStyle(
                    color: widget.portColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final wh in [0.0, 10.0, 25.0, 50.0, 80.0, 100.0])
                  ChoiceChip(
                    label: Text(wh == 0 ? 'Tắt' : '${wh.toInt()} Wh'),
                    selected: (_limitWh - wh).abs() < 0.5,
                    selectedColor: widget.portColor.withValues(alpha: 0.25),
                    labelStyle: TextStyle(
                      color: (_limitWh - wh).abs() < 0.5
                          ? widget.portColor
                          : Colors.white70,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                    side: BorderSide(
                      color: (_limitWh - wh).abs() < 0.5
                          ? widget.portColor
                          : colors.borderSubtle,
                    ),
                    onSelected: (_) => setState(() => _limitWh = wh),
                  ),
              ],
            ),
            Slider(
              value: _limitWh.clamp(0, 200),
              min: 0,
              max: 200,
              divisions: 40,
              activeColor: widget.portColor,
              label: '${_limitWh.round()} Wh',
              onChanged: (v) => setState(() => _limitWh = v.roundToDouble()),
            ),
            if (_limitWh > 0)
              Row(
                children: [
                  const Text('Chế độ áp dụng:', style: TextStyle(color: Colors.white70)),
                  const SizedBox(width: 12),
                  SegmentedButton<ChargeLimitMode>(
                    segments: const [
                      ButtonSegment(
                        value: ChargeLimitMode.once,
                        label: Text('1 lần'),
                      ),
                      ButtonSegment(
                        value: ChargeLimitMode.always,
                        label: Text('Mỗi lần sạc'),
                      ),
                    ],
                    selected: {_limitMode},
                    onSelectionChanged: (s) => setState(() => _limitMode = s.first),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: widget.portColor,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  await widget.provider.setCountdown(widget.port, _timerMinutes);
                  await widget.provider.setChargeLimit(widget.port, _limitWh, _limitMode);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text(
                  'Áp dụng cho cổng',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String label, String val) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 4),
        Text(
          val,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}
