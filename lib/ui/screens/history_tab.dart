import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/charger_models.dart';
import '../../services/energy_storage_service.dart';
import '../../state/charger_provider.dart';
import '../theme/app_themes.dart';
import '../widgets/formatters.dart';

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key, required this.provider});

  final ChargerProvider provider;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  int? _filterPort; // null = all

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final colors = AppColors.forPreset(p.themePreset);
    final sessions = _filterPort == null
        ? p.sessionHistory
        : p.sessionHistory.where((s) => s.portId == _filterPort).toList();

    final totalWh = sessions.fold(0.0, (s, r) => s + r.energyWh) + p.totalSessionWh;
    final maxPeak = sessions.isEmpty
        ? p.peakTotalW
        : sessions.map((e) => e.peakPowerW).fold(p.peakTotalW, max);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _buildSummaryRow(sessions.length, totalWh, maxPeak, colors),
          const SizedBox(height: 14),
          _buildHeatmapCard(p.dailyHeatmap, colors),
          const SizedBox(height: 14),
          _buildProtocolBreakdownCard(p.sessionHistory, colors),
          const SizedBox(height: 14),
          _buildSessionsHeader(context, p, colors),
          const SizedBox(height: 8),
          if (sessions.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.bgCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: const Text(
                'Chưa có phiên sạc nào được ghi nhận.',
                style: TextStyle(color: Colors.white54),
              ),
            )
          else
            for (final s in sessions.take(60))
              _buildSessionTile(context, s, colors),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(
    int count,
    double totalWh,
    double peakW,
    AppColors colors,
  ) {
    return Row(
      children: [
        Expanded(
          child: _kpiCard('Tổng Wh', '${formatCommaDecimal(totalWh)} Wh',
              Icons.battery_charging_full_rounded, colors.c1Color, colors),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _kpiCard('Số phiên', '$count', Icons.history_rounded,
              colors.c2Color, colors),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _kpiCard('Đỉnh cao nhất', '${formatCommaDecimal(peakW)} W',
              Icons.flash_on_rounded, colors.c3Color, colors),
        ),
      ],
    );
  }

  Widget _kpiCard(
    String label,
    String val,
    IconData icon,
    Color accent,
    AppColors colors,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: accent),
          const SizedBox(height: 6),
          Text(
            val,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _buildHeatmapCard(List<DailyEnergyStat> stats, AppColors colors) {
    final map = {for (final s in stats) s.dateKey: s.energyWh};
    final totalDaysActive = stats.where((s) => s.energyWh > 0).length;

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
              Icon(Icons.calendar_month_rounded, size: 19, color: colors.c1Color),
              const SizedBox(width: 8),
              const Text(
                'Bản đồ nhiệt điện năng (90 ngày)',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                '$totalDaysActive ngày có sạc',
                style: const TextStyle(fontSize: 11.5, color: Colors.white54),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 98,
            width: double.infinity,
            child: CustomPaint(
              painter: _HeatmapPainter(
                energyByDate: map,
                accent: colors.c1Color,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const Text('Ít', style: TextStyle(fontSize: 10.5, color: Colors.white38)),
              const SizedBox(width: 6),
              for (final alpha in [0.08, 0.28, 0.52, 0.78, 1.0])
                Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: alpha < 0.1
                        ? Colors.white10
                        : colors.c1Color.withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              const SizedBox(width: 6),
              const Text('Nhiều', style: TextStyle(fontSize: 10.5, color: Colors.white38)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProtocolBreakdownCard(
    List<ChargingSessionRecord> sessions,
    AppColors colors,
  ) {
    final byProto = <String, (double wh, int count)>{};
    for (final s in sessions) {
      final prev = byProto[s.protocol] ?? (0.0, 0);
      byProto[s.protocol] = (prev.$1 + s.energyWh, prev.$2 + 1);
    }
    final entries = byProto.entries.toList()
      ..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    final totalWh = entries.fold(0.0, (s, e) => s + e.value.$1);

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
          const Text(
            'Thống kê theo giao thức sạc nhanh',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          if (entries.isEmpty)
            const Text('Chưa có dữ liệu giao thức.',
                style: TextStyle(color: Colors.white54, fontSize: 12.5))
          else
            for (final e in entries) ...[
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      e.key,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: totalWh > 0 ? (e.value.$1 / totalWh).clamp(0.0, 1.0) : 0.0,
                        minHeight: 8,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation(colors.accentCyan),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${formatCommaDecimal(e.value.$1)} Wh (${e.value.$2})',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  Widget _buildSessionsHeader(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Lịch sử phiên sạc',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Xuất CSV',
              icon: Icon(Icons.ios_share_rounded, color: colors.accentCyan, size: 20),
              onPressed: () => _exportCsv(context, p),
            ),
            IconButton(
              tooltip: 'Xóa lịch sử',
              icon: const Icon(Icons.delete_sweep_outlined,
                  color: Colors.redAccent, size: 21),
              onPressed: () => _confirmClear(context, p),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('Tất cả', null, colors.accentCyan),
              const SizedBox(width: 6),
              _filterChip('Cổng C1', 1, colors.c1Color),
              const SizedBox(width: 6),
              _filterChip('Cổng C2', 2, colors.c2Color),
              const SizedBox(width: 6),
              _filterChip('Cổng C3', 3, colors.c3Color),
              const SizedBox(width: 6),
              _filterChip('Cổng A', 4, colors.aColor),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, int? portId, Color color) {
    final selected = _filterPort == portId;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: color.withValues(alpha: 0.22),
      labelStyle: TextStyle(
        color: selected ? color : Colors.white70,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(color: selected ? color : Colors.white12),
      onSelected: (_) => setState(() => _filterPort = portId),
    );
  }

  Widget _buildSessionTile(
    BuildContext context,
    ChargingSessionRecord s,
    AppColors colors,
  ) {
    final portColor = switch (s.portId) {
      1 => colors.c1Color,
      2 => colors.c2Color,
      3 => colors.c3Color,
      _ => colors.aColor,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: ListTile(
        onTap: () => _showSessionDetail(context, s, portColor),
        leading: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: portColor.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: portColor.withValues(alpha: 0.5)),
          ),
          child: Text(
            s.port.shortLabel,
            style: TextStyle(
              color: portColor,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
        title: Row(
          children: [
            Text(
              '${formatCommaDecimal(s.energyWh, decimals: 2)} Wh',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: portColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                s.protocol,
                style: TextStyle(
                  color: portColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          '${formatDateShort(s.startMs)} · ${formatDurationShort(s.duration)} · Đỉnh ${formatCommaDecimal(s.peakPowerW)}W',
          style: const TextStyle(color: Colors.white60, fontSize: 11.8),
        ),
        trailing: const Icon(Icons.chevron_right, color: Colors.white38),
      ),
    );
  }

  void _showSessionDetail(
    BuildContext context,
    ChargingSessionRecord s,
    Color color,
  ) {
    final reasonLabel = switch (s.endReason) {
      'full' => 'Sạc đầy tự ngắt',
      'limit_wh' => 'Đạt ngưỡng Wh tự ngắt',
      'user_off' => 'Người dùng tắt cổng',
      'unplug' => 'Đã rút cáp',
      'active' => 'Đang sạc',
      _ => 'Hoàn thành',
    };
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.bolt_rounded, color: color),
            const SizedBox(width: 8),
            Text('Chi tiết phiên ${s.port.displayName}'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _detailRow('Bắt đầu', formatDateShort(s.startMs)),
            _detailRow('Thời lượng', formatDurationShort(s.duration)),
            _detailRow('Năng lượng', '${formatCommaDecimal(s.energyWh, decimals: 3)} Wh'),
            _detailRow('Công suất đỉnh', '${formatCommaDecimal(s.peakPowerW)} W'),
            _detailRow('Điện áp TB', '${formatCommaDecimal(s.avgVoltageV)} V'),
            _detailRow('Dòng điện TB', '${formatCommaDecimal(s.avgCurrentA)} A'),
            _detailRow('Giao thức', s.protocol),
            _detailRow('Trạng thái kết thúc', reasonLabel),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(k, style: const TextStyle(color: Colors.white60, fontSize: 13)),
          const Spacer(),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context, ChargerProvider p) async {
    final csv = p.exportSessionsCsv();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xuất dữ liệu CSV'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              csv,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: csv));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Đã sao chép CSV vào Clipboard!')),
              );
            },
            child: const Text('Sao chép'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await SharePlus.instance.share(
                ShareParams(text: csv, subject: 'CUKTECH 10 Ultra History CSV'),
              );
            },
            icon: const Icon(Icons.share_rounded, size: 17),
            label: const Text('Chia sẻ'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context, ChargerProvider p) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa dữ liệu lịch sử?'),
        content: const Text(
          'Bạn muốn chỉ xóa các phiên đã hoàn thành hay xóa toàn bộ cả bản đồ nhiệt điện năng?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () async {
              await p.clearCompletedHistory();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Chỉ xóa phiên xong'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              await p.clearAllHistory();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Xóa toàn bộ'),
          ),
        ],
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  const _HeatmapPainter({
    required this.energyByDate,
    required this.accent,
  });

  final Map<String, double> energyByDate;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const rows = 7;
    const cols = 13; // ~91 days
    const gap = 3.0;
    final cellW = ((size.width - (cols - 1) * gap) / cols).clamp(6.0, 18.0);
    final cellH = ((size.height - (rows - 1) * gap) / rows).clamp(6.0, 14.0);
    final cell = min(cellW, cellH);

    final today = DateTime.now();
    final maxWh = energyByDate.values.isEmpty
        ? 100.0
        : max(40.0, energyByDate.values.fold(0.0, max));

    final startOffsetX = (size.width - cols * (cell + gap)) / 2;

    for (var col = 0; col < cols; col++) {
      for (var row = 0; row < rows; row++) {
        final daysAgo = (cols - 1 - col) * rows + (rows - 1 - row);
        final dt = today.subtract(Duration(days: daysAgo));
        final key = EnergyStorageService.formatDateKey(dt);
        final wh = energyByDate[key] ?? 0.0;

        final Color fill;
        if (wh <= 0.01) {
          fill = Colors.white10;
        } else {
          final ratio = (wh / maxWh).clamp(0.15, 1.0);
          fill = accent.withValues(alpha: 0.2 + ratio * 0.8);
        }

        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            startOffsetX + col * (cell + gap),
            row * (cell + gap),
            cell,
            cell,
          ),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, Paint()..color = fill);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter oldDelegate) => true;
}
