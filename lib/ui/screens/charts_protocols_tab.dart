import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../models/charger_models.dart';
import '../../state/charger_provider.dart';
import '../theme/app_themes.dart';
import '../widgets/formatters.dart';
import '../widgets/port_timer_limit_sheet.dart';

class ChartsProtocolsTab extends StatefulWidget {
  const ChartsProtocolsTab({super.key, required this.provider});

  final ChargerProvider provider;

  @override
  State<ChartsProtocolsTab> createState() => _ChartsProtocolsTabState();
}

class _ChartsProtocolsTabState extends State<ChartsProtocolsTab> {
  bool _showTotal = true;
  bool _showC1 = true;
  bool _showC2 = true;
  bool _showC3 = true;
  bool _showA = true;

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final colors = AppColors.forPreset(p.themePreset);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _buildRealtimePowerChart(p, colors),
          const SizedBox(height: 14),
          _buildFaceplateVisual(context, p, colors),
          const SizedBox(height: 14),
          _buildProportionCard(p, colors),
          const SizedBox(height: 14),
          _buildProtocolSwitchesCard(p, colors),
        ],
      ),
    );
  }

  Widget _buildRealtimePowerChart(ChargerProvider p, AppColors colors) {
    final points = p.powerHistory;
    final maxW = points.isEmpty
        ? 60.0
        : max(
            30.0,
            points
                    .map((pt) => [
                          if (_showTotal) pt.totalW,
                          if (_showC1) pt.c1W,
                          if (_showC2) pt.c2W,
                          if (_showC3) pt.c3W,
                          if (_showA) pt.aW,
                        ].fold(0.0, max))
                    .fold(0.0, max) *
                1.18,
          );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.show_chart_rounded, color: colors.accentCyan, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Biểu đồ công suất thời gian thực',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                '${formatCommaDecimal(p.totalPowerW)} W',
                style: TextStyle(
                  color: colors.accentCyan,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _legendToggle('Tổng', colors.accentCyan, _showTotal,
                  (v) => setState(() => _showTotal = v)),
              _legendToggle(
                  'C1', colors.c1Color, _showC1, (v) => setState(() => _showC1 = v)),
              _legendToggle(
                  'C2', colors.c2Color, _showC2, (v) => setState(() => _showC2 = v)),
              _legendToggle(
                  'C3', colors.c3Color, _showC3, (v) => setState(() => _showC3 = v)),
              _legendToggle(
                  'A', colors.aColor, _showA, (v) => setState(() => _showA = v)),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 195,
            width: double.infinity,
            child: CustomPaint(
              painter: _LivePowerChartPainter(
                points: points,
                maxY: maxW,
                colors: colors,
                showTotal: _showTotal,
                showC1: _showC1,
                showC2: _showC2,
                showC3: _showC3,
                showA: _showA,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendToggle(
    String label,
    Color color,
    bool active,
    ValueChanged<bool> onTap,
  ) {
    return GestureDetector(
      onTap: () => onTap(!active),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? color : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? color : Colors.white24,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? color : Colors.white38,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaceplateVisual(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.charging_station_rounded, size: 19, color: Colors.white70),
              SizedBox(width: 8),
              Text(
                'Mặt cổng vật lý CUKTECH 10 Ultra',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              Spacer(),
              Text(
                'Chạm cổng để cài đặt',
                style: TextStyle(fontSize: 11.5, color: Colors.white54),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF141820), Color(0xFF0A0D13)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(
              children: [
                _faceplatePort(context, p, p.ports[1]!, colors.c1Color, isUsbA: false),
                const SizedBox(width: 8),
                _faceplatePort(context, p, p.ports[2]!, colors.c2Color, isUsbA: false),
                const SizedBox(width: 8),
                _faceplatePort(context, p, p.ports[3]!, colors.c3Color, isUsbA: false),
                const SizedBox(width: 8),
                _faceplatePort(context, p, p.ports[4]!, colors.aColor, isUsbA: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _faceplatePort(
    BuildContext context,
    ChargerProvider p,
    PortStateModel port,
    Color color, {
    required bool isUsbA,
  }) {
    final active = port.isCharging;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showPortDetailSheet(
          context: context,
          provider: p,
          port: port.port,
          portColor: color,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.14) : Colors.black38,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? color : Colors.white12,
            ),
          ),
          child: Column(
            children: [
              // Port physical slot icon
              Container(
                width: isUsbA ? 34 : 28,
                height: isUsbA ? 13 : 11,
                decoration: BoxDecoration(
                  color: const Color(0xFF05070B),
                  borderRadius: BorderRadius.circular(isUsbA ? 3 : 6),
                  border: Border.all(
                    color: port.enabled ? color.withValues(alpha: 0.75) : Colors.white24,
                    width: 1.4,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: isUsbA ? 24 : 16,
                    height: 3,
                    decoration: BoxDecoration(
                      color: active ? color : Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                port.port.shortLabel,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${formatCommaDecimal(port.enabled ? port.power : 0)}W',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Max ${port.port.maxWatt}W',
                style: const TextStyle(color: Colors.white38, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProportionCard(ChargerProvider p, AppColors colors) {
    final total = max(120.0, p.totalPowerW);
    final c1 = p.ports[1]!.enabled ? p.ports[1]!.power : 0.0;
    final c2 = p.ports[2]!.enabled ? p.ports[2]!.power : 0.0;
    final c3 = p.ports[3]!.enabled ? p.ports[3]!.power : 0.0;
    final a = p.ports[4]!.enabled ? p.ports[4]!.power : 0.0;
    final idle = max(0.0, total - (c1 + c2 + c3 + a));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Tỷ trọng tải trên tổng 120 W',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                '${((p.totalPowerW / 120.0) * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  color: colors.accentCyan,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 14,
              child: Row(
                children: [
                  if (c1 > 0)
                    Expanded(
                      flex: max(1, (c1 * 10).round()),
                      child: Container(color: colors.c1Color),
                    ),
                  if (c2 > 0)
                    Expanded(
                      flex: max(1, (c2 * 10).round()),
                      child: Container(color: colors.c2Color),
                    ),
                  if (c3 > 0)
                    Expanded(
                      flex: max(1, (c3 * 10).round()),
                      child: Container(color: colors.c3Color),
                    ),
                  if (a > 0)
                    Expanded(
                      flex: max(1, (a * 10).round()),
                      child: Container(color: colors.aColor),
                    ),
                  if (idle > 0)
                    Expanded(
                      flex: max(1, (idle * 10).round()),
                      child: Container(color: Colors.white10),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _miniBarLabel('C1', c1, colors.c1Color),
              _miniBarLabel('C2', c2, colors.c2Color),
              _miniBarLabel('C3', c3, colors.c3Color),
              _miniBarLabel('A', a, colors.aColor),
              _miniBarLabel('Dư', idle, Colors.white38),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniBarLabel(String label, double w, Color c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          '$label ${formatCommaDecimal(w)}W',
          style: const TextStyle(fontSize: 11.2, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildProtocolSwitchesCard(ChargerProvider p, AppColors colors) {
    final sw = p.settings.protocolSwitches;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.tune_rounded, size: 19, color: Colors.white70),
              SizedBox(width: 8),
              Text(
                'Công tắc giao thức sạc nhanh (PIID 21)',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Bật/tắt độc lập PD, PPS, UFCS, SCP cho từng cổng trên phần cứng',
            style: TextStyle(fontSize: 11.8, color: Colors.white54),
          ),
          const SizedBox(height: 12),
          _portProtocolRow(
            'Cổng C1',
            colors.c1Color,
            [
              _ProtoFlag('PD', sw.c1Pd,
                  (v) => p.setProtocolSwitches(sw.copyWith(c1Pd: v))),
              _ProtoFlag('PPS', sw.c1Pps,
                  (v) => p.setProtocolSwitches(sw.copyWith(c1Pps: v))),
              _ProtoFlag('UFCS', sw.c1Ufcs,
                  (v) => p.setProtocolSwitches(sw.copyWith(c1Ufcs: v))),
            ],
          ),
          const SizedBox(height: 8),
          _portProtocolRow(
            'Cổng C2',
            colors.c2Color,
            [
              _ProtoFlag('PD', sw.c2Pd,
                  (v) => p.setProtocolSwitches(sw.copyWith(c2Pd: v))),
              _ProtoFlag('PPS', sw.c2Pps,
                  (v) => p.setProtocolSwitches(sw.copyWith(c2Pps: v))),
              _ProtoFlag('UFCS', sw.c2Ufcs,
                  (v) => p.setProtocolSwitches(sw.copyWith(c2Ufcs: v))),
            ],
          ),
          const SizedBox(height: 8),
          _portProtocolRow(
            'Cổng C3',
            colors.c3Color,
            [
              _ProtoFlag('UFCS', sw.c3Ufcs,
                  (v) => p.setProtocolSwitches(sw.copyWith(c3Ufcs: v))),
              _ProtoFlag('SCP', sw.c3Scp,
                  (v) => p.setProtocolSwitches(sw.copyWith(c3Scp: v))),
            ],
          ),
          const SizedBox(height: 8),
          _portProtocolRow(
            'Cổng A',
            colors.aColor,
            [
              _ProtoFlag('UFCS', sw.aUfcs,
                  (v) => p.setProtocolSwitches(sw.copyWith(aUfcs: v))),
              _ProtoFlag('SCP', sw.aScp,
                  (v) => p.setProtocolSwitches(sw.copyWith(aScp: v))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _portProtocolRow(
    String portLabel,
    Color color,
    List<_ProtoFlag> flags,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(
              portLabel,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final f in flags)
                  FilterChip(
                    label: Text(f.label),
                    selected: f.enabled,
                    selectedColor: color.withValues(alpha: 0.25),
                    checkmarkColor: color,
                    labelStyle: TextStyle(
                      color: f.enabled ? color : Colors.white54,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                    side: BorderSide(
                      color: f.enabled ? color : Colors.white24,
                    ),
                    onSelected: f.onChanged,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProtoFlag {
  const _ProtoFlag(this.label, this.enabled, this.onChanged);
  final String label;
  final bool enabled;
  final ValueChanged<bool> onChanged;
}

class _LivePowerChartPainter extends CustomPainter {
  const _LivePowerChartPainter({
    required this.points,
    required this.maxY,
    required this.colors,
    required this.showTotal,
    required this.showC1,
    required this.showC2,
    required this.showC3,
    required this.showA,
  });

  final List<PowerSamplePoint> points;
  final double maxY;
  final AppColors colors;
  final bool showTotal;
  final bool showC1;
  final bool showC2;
  final bool showC3;
  final bool showA;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const bottomPad = 18.0;
    final chartW = size.width - leftPad;
    final chartH = size.height - bottomPad;

    // Grid lines & Y axis labels
    final gridPaint = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;
    const steps = 4;
    for (var i = 0; i <= steps; i++) {
      final y = chartH * (i / steps);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width, y), gridPaint);
      final val = maxY * (1 - i / steps);
      final tp = TextPainter(
        text: TextSpan(
          text: '${val.round()}W',
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, (y - tp.height / 2).clamp(0, chartH - tp.height)));
    }

    if (points.length < 2) return;

    void drawSeries(List<double> values, Color color, {bool fillArea = false}) {
      final path = Path();
      final fillPath = Path();
      for (var i = 0; i < values.length; i++) {
        final x = leftPad + (i / (values.length - 1)) * chartW;
        final y = chartH - (values[i] / maxY).clamp(0.0, 1.0) * chartH;
        if (i == 0) {
          path.moveTo(x, y);
          fillPath.moveTo(x, chartH);
          fillPath.lineTo(x, y);
        } else {
          final prevX = leftPad + ((i - 1) / (values.length - 1)) * chartW;
          final prevY = chartH - (values[i - 1] / maxY).clamp(0.0, 1.0) * chartH;
          final ctrlX = (prevX + x) / 2;
          path.cubicTo(ctrlX, prevY, ctrlX, y, x, y);
          fillPath.cubicTo(ctrlX, prevY, ctrlX, y, x, y);
        }
        if (i == values.length - 1) {
          fillPath.lineTo(x, chartH);
          fillPath.close();
        }
      }

      if (fillArea) {
        final areaPaint = Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: 0.28),
              color.withValues(alpha: 0.0),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(Rect.fromLTWH(leftPad, 0, chartW, chartH));
        canvas.drawPath(fillPath, areaPaint);
      }

      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, linePaint);
    }

    if (showTotal) {
      drawSeries(points.map((e) => e.totalW).toList(), colors.accentCyan,
          fillArea: true);
    }
    if (showC1) {
      drawSeries(points.map((e) => e.c1W).toList(), colors.c1Color);
    }
    if (showC2) {
      drawSeries(points.map((e) => e.c2W).toList(), colors.c2Color);
    }
    if (showC3) {
      drawSeries(points.map((e) => e.c3W).toList(), colors.c3Color);
    }
    if (showA) {
      drawSeries(points.map((e) => e.aW).toList(), colors.aColor);
    }

    // Time labels
    final startTs = points.first.timestampMs;
    final endTs = points.last.timestampMs;
    final startTp = TextPainter(
      text: TextSpan(
        text: formatClockTime(startTs),
        style: const TextStyle(color: Colors.white38, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    startTp.paint(canvas, Offset(leftPad, chartH + 4));

    final endTp = TextPainter(
      text: TextSpan(
        text: formatClockTime(endTs),
        style: const TextStyle(color: Colors.white38, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    endTp.paint(canvas, Offset(size.width - endTp.width, chartH + 4));
  }

  @override
  bool shouldRepaint(covariant _LivePowerChartPainter oldDelegate) => true;
}
