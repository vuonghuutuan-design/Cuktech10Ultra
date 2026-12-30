import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/charger_models.dart';
import '../../services/ble_controller.dart';
import '../../services/xiaomi_cloud_service.dart';
import '../../state/charger_provider.dart';
import '../theme/app_themes.dart';

class DevicesTokenTab extends StatefulWidget {
  const DevicesTokenTab({super.key, required this.provider});

  final ChargerProvider provider;

  @override
  State<DevicesTokenTab> createState() => _DevicesTokenTabState();
}

class _DevicesTokenTabState extends State<DevicesTokenTab> {
  StreamSubscription<List<ScannedBleCharger>>? _scanSub;
  bool _scanning = false;
  List<ScannedBleCharger> _scanned = [];

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }

  Future<void> _startScan() async {
    final p = widget.provider;
    final ok = await p.ensureBlePermissions();
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cần cấp quyền Bluetooth để quét củ sạc.')),
        );
      }
      return;
    }

    await _scanSub?.cancel();
    setState(() {
      _scanning = true;
      _scanned = [];
    });

    _scanSub = CuktechBleController.scanChargers(
      timeout: const Duration(seconds: 10),
    ).listen((list) {
      if (mounted) setState(() => _scanned = list);
    });

    Future.delayed(const Duration(seconds: 10), () {
      if (mounted && _scanning) setState(() => _scanning = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final colors = AppColors.forPreset(p.themePreset);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          _buildBleScannerCard(p, colors),
          const SizedBox(height: 14),
          _buildTokenActionsCard(context, p, colors),
          const SizedBox(height: 14),
          _buildSavedDevicesCard(context, p, colors),
          const SizedBox(height: 14),
          _buildDiagnosticsAndLogsCard(context, p, colors),
          const SizedBox(height: 14),
          _buildBrandingAndThemeCard(context, p, colors),
        ],
      ),
    );
  }

  Widget _buildBleScannerCard(ChargerProvider p, AppColors colors) {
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
              Icon(Icons.bluetooth_searching_rounded,
                  color: colors.accentCyan, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Quét củ sạc CUKTECH BLE (0xFE95)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accentCyan,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onPressed: _scanning
                    ? () async {
                        await CuktechBleController.stopScan();
                        setState(() => _scanning = false);
                      }
                    : _startScan,
                icon: Icon(_scanning ? Icons.stop_rounded : Icons.search_rounded,
                    size: 18),
                label: Text(_scanning ? 'Dừng' : 'Quét BLE',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Lưu ý: CUKTECH 10 Ultra phát quảng bá ẩn 0xFE95 (Product ID 0x660E), sẽ không hiện trong Cài đặt Bluetooth hệ thống — quét trực tiếp tại đây.',
            style: TextStyle(fontSize: 11.8, color: Colors.white54, height: 1.3),
          ),
          if (_scanning) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              color: colors.accentCyan,
              backgroundColor: Colors.white10,
            ),
          ],
          if (_scanned.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final d in _scanned)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: d.isCuktech10Ultra
                      ? colors.c1Bg
                      : colors.bgElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: d.isCuktech10Ultra
                        ? colors.c1Color.withValues(alpha: 0.65)
                        : colors.borderSubtle,
                  ),
                ),
                child: ListTile(
                  leading: Icon(
                    Icons.bolt_rounded,
                    color: d.isCuktech10Ultra ? colors.c1Color : Colors.white54,
                  ),
                  title: Text(
                    d.name,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: Text(
                    'MAC: ${d.displayMac} · ${d.rssi} dBm'
                    '${d.productId != null ? " · PID 0x${d.productId!.toRadixString(16).toUpperCase()}" : ""}',
                    style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                  ),
                  trailing: TextButton(
                    onPressed: () => _openManualTokenDialog(
                      context,
                      p,
                      initialMac: d.displayMac,
                      initialName: d.name,
                      platformRemoteId: d.remoteId,
                    ),
                    child: const Text('Chọn / Nhập Token'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildTokenActionsCard(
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
              Icon(Icons.vpn_key_rounded, size: 19, color: Color(0xFFFACC15)),
              SizedBox(width: 8),
              Text(
                'Đồng bộ / Nhập BLE Token Xiaomi',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Củ sạc cần thêm 1 lần trong app Xiaomi Mi Home (thường vùng Trung Quốc) để cấp 12-byte BLE Token. Chọn 1 trong 3 cách bên dưới:',
            style: TextStyle(fontSize: 11.8, color: Colors.white54, height: 1.3),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.c1Color,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => _openQrCloudSyncDialog(context, p),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text(
                'Sync Xiaomi Cloud bằng Mã QR (Khuyên dùng)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openPasswordCloudSyncDialog(context, p),
                  icon: const Icon(Icons.cloud_sync_outlined, size: 18),
                  label: const Text('Tài khoản & 2FA'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openManualTokenDialog(context, p),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: const Text('Nhập thủ công'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSavedDevicesCard(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    final activeId = p.activeDevice?.id;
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
                'Thiết bị đã lưu',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Tự kết nối lại',
                      style: TextStyle(fontSize: 12, color: Colors.white60)),
                  Switch.adaptive(
                    value: p.autoReconnect,
                    activeThumbColor: colors.accentCyan,
                    onChanged: p.setAutoReconnect,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (p.devices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Chưa lưu củ sạc nào. Hãy Sync Xiaomi Cloud hoặc Nhập thủ công MAC + Token ở trên.',
                style: TextStyle(color: Colors.white54, fontSize: 12.5),
              ),
            )
          else
            for (final dev in p.devices)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: dev.id == activeId ? colors.bgElevated : Colors.black26,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: dev.id == activeId
                        ? colors.accentCyan
                        : colors.borderSubtle,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.charging_station_rounded,
                            color: dev.id == activeId
                                ? colors.accentCyan
                                : Colors.white54,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              dev.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14.5),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () =>
                                _openManualTokenDialog(context, p, existing: dev),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: Colors.redAccent),
                            onPressed: () => p.removeDevice(dev.id),
                          ),
                        ],
                      ),
                      Text(
                        'MAC: ${dev.normalizedMac} · Region: ${dev.region.toUpperCase()}',
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      Text(
                        dev.hasValidToken
                            ? 'Token: ${dev.normalizedToken.substring(0, 6)}••••••${dev.normalizedToken.substring(dev.normalizedToken.length - 4)} (${dev.normalizedToken.length} hex)'
                            : 'Token chưa hợp lệ!',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: dev.hasValidToken ? colors.c1Color : Colors.redAccent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (dev.id != activeId)
                            OutlinedButton(
                              onPressed: () => p.selectActiveDevice(dev.id),
                              child: const Text('Đặt làm chính'),
                            ),
                          const Spacer(),
                          if (!p.isDemoMode &&
                              dev.id == activeId &&
                              p.quality.authenticated)
                            OutlinedButton.icon(
                              onPressed: p.disconnectBle,
                              icon: const Icon(Icons.link_off, size: 16),
                              label: const Text('Ngắt BLE'),
                            )
                          else
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.accentCyan,
                                foregroundColor: Colors.black,
                              ),
                              onPressed: p.isConnecting
                                  ? null
                                  : () async {
                                      await p.selectActiveDevice(dev.id);
                                      await p.connectActiveDevice();
                                    },
                              icon: const Icon(Icons.bluetooth_connected, size: 16),
                              label: Text(
                                p.isConnecting && dev.id == activeId
                                    ? 'Đang kết nối...'
                                    : 'Kết nối BLE ngay',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticsAndLogsCard(
    BuildContext context,
    ChargerProvider p,
    AppColors colors,
  ) {
    final q = p.quality;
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
              Icon(Icons.monitor_heart_outlined,
                  color: colors.c1Color, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Chất lượng BLE & Nhật ký giao thức',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.c1Color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${q.qualityScore}/100',
                  style: TextStyle(
                    color: colors.c1Color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Text('RSSI: ${q.rssi} dBm',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
              Text('MTU: ${q.mtu}',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
              Text('Giải mã OK: ${q.decryptOkCount}',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
              Text('Lỗi: ${q.decryptFailCount}',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
              Text('TX/RX: ${q.txCount}/${q.rxCount}',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 150,
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF04070D),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            child: p.logs.isEmpty
                ? const Center(
                    child: Text('Chưa có log.',
                        style: TextStyle(color: Colors.white38, fontSize: 12)),
                  )
                : ListView.builder(
                    itemCount: p.logs.length,
                    itemBuilder: (_, idx) {
                      final log = p.logs[idx];
                      final c = switch (log.level) {
                        'ERR' => Colors.redAccent,
                        'WARN' => Colors.amber,
                        'CRYPTO' => colors.aColor,
                        'BLE' => colors.accentCyan,
                        _ => Colors.white70,
                      };
                      final t =
                          '${log.timestamp.hour.toString().padLeft(2, '0')}:${log.timestamp.minute.toString().padLeft(2, '0')}:${log.timestamp.second.toString().padLeft(2, '0')}';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1.5),
                        child: Text(
                          '[$t][${log.level}] ${log.message}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: c,
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () {
                  final text = p.logs
                      .map((l) => '[${l.timestamp.toIso8601String()}][${l.level}] ${l.message}')
                      .join('\n');
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Đã copy log vào Clipboard')),
                  );
                },
                icon: const Icon(Icons.copy, size: 15),
                label: const Text('Copy Log'),
              ),
              TextButton.icon(
                onPressed: p.clearLogs,
                icon: const Icon(Icons.clear_all, size: 16),
                label: const Text('Xóa Log'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBrandingAndThemeCard(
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
          Row(
            children: [
              Icon(Icons.palette_outlined, color: colors.aColor, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Giao diện & Tên hiển thị',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _openBrandingDialog(context, p),
                icon: const Icon(Icons.edit, size: 16),
                label: const Text('Sửa tiêu đề'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in AppThemePreset.values)
                ChoiceChip(
                  label: Text(preset.title),
                  selected: p.themePreset == preset,
                  selectedColor: colors.accentCyan.withValues(alpha: 0.22),
                  labelStyle: TextStyle(
                    color: p.themePreset == preset
                        ? colors.accentCyan
                        : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide(
                    color: p.themePreset == preset
                        ? colors.accentCyan
                        : colors.borderSubtle,
                  ),
                  onSelected: (_) => p.setThemePreset(preset),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // DIALOGS: QR CLOUD SYNC, PASSWORD + 2FA CLOUD SYNC, MANUAL/JSON, BRANDING
  // =========================================================================

  Future<void> _openQrCloudSyncDialog(
    BuildContext context,
    ChargerProvider p,
  ) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _QrCloudSyncDialog(provider: p),
    );
  }

  Future<void> _openPasswordCloudSyncDialog(
    BuildContext context,
    ChargerProvider p,
  ) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordCloudSyncDialog(provider: p),
    );
  }

  Future<void> _openManualTokenDialog(
    BuildContext context,
    ChargerProvider p, {
    ChargerDeviceCredential? existing,
    String? initialMac,
    String? initialName,
    String? platformRemoteId,
  }) async {
    final nameCtrl = TextEditingController(
      text: existing?.name ?? initialName ?? 'CUKTECH 10 Ultra',
    );
    final macCtrl = TextEditingController(
      text: existing?.normalizedMac ?? initialMac ?? '',
    );
    final tokenCtrl = TextEditingController(text: existing?.tokenHex ?? '');
    final bleKeyCtrl = TextEditingController(text: existing?.bleKeyHex ?? '');
    final jsonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Thêm củ sạc / Nhập Token' : 'Sửa thông tin củ sạc'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên củ sạc',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: macCtrl,
                decoration: const InputDecoration(
                  labelText: 'Địa chỉ MAC (VD: AA:BB:CC:DD:EE:FF)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                decoration: const InputDecoration(
                  labelText: 'MiOT BLE Token (24 hoặc 32 ký tự hex)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bleKeyCtrl,
                decoration: const InputDecoration(
                  labelText: 'BLE Beacon Key (tùy chọn, 32 hex)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: jsonCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Hoặc dán JSON/Output từ token_extractor',
                  hintText: 'Dán kết quả từ Xiaomi-cloud-tokens-extractor...',
                  border: OutlineInputBorder(),
                ),
                onChanged: (txt) {
                  final parsed = XiaomiCloudService.parseImportedJsonOrText(txt);
                  if (parsed.isNotEmpty) {
                    final first = parsed.first;
                    if (first.name.isNotEmpty) nameCtrl.text = first.name;
                    if (first.mac.isNotEmpty) macCtrl.text = first.mac;
                    if (first.tokenHex.isNotEmpty) tokenCtrl.text = first.tokenHex;
                    if (first.bleKeyHex.isNotEmpty) bleKeyCtrl.text = first.bleKeyHex;
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              final cred = ChargerDeviceCredential(
                id: existing?.id ?? 'manual_${DateTime.now().millisecondsSinceEpoch}',
                name: nameCtrl.text.trim().isEmpty
                    ? 'CUKTECH 10 Ultra'
                    : nameCtrl.text.trim(),
                mac: ChargerDeviceCredential.formatMac(macCtrl.text),
                tokenHex: tokenCtrl.text.trim().toLowerCase(),
                bleKeyHex: bleKeyCtrl.text.trim().toLowerCase(),
                platformRemoteId:
                    platformRemoteId ?? existing?.platformRemoteId ?? '',
                model: existing?.model ?? 'njcuk.fitting.ad1204',
                region: existing?.region ?? 'cn',
              );
              await p.upsertDevice(cred, select: true);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Lưu thiết bị'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBrandingDialog(
    BuildContext context,
    ChargerProvider p,
  ) async {
    final titleCtrl = TextEditingController(text: p.brandTitle);
    final subCtrl = TextEditingController(text: p.contactSubtitle);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tùy chỉnh tiêu đề & liên hệ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Tiêu đề chính (Header)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: subCtrl,
              decoration: const InputDecoration(
                labelText: 'Dòng phụ / Thông tin liên hệ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              await p.setBranding(titleCtrl.text, subCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }
}

class _QrCloudSyncDialog extends StatefulWidget {
  const _QrCloudSyncDialog({required this.provider});
  final ChargerProvider provider;

  @override
  State<_QrCloudSyncDialog> createState() => _QrCloudSyncDialogState();
}

class _QrCloudSyncDialogState extends State<_QrCloudSyncDialog> {
  String _region = 'cn';
  QrLoginSession? _qr;
  String _status = 'Đang tạo phiên QR Xiaomi Cloud...';
  bool _loading = true;
  bool _disposed = false;
  List<CloudDiscoveredDevice> _devices = [];
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _initQr();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _initQr() async {
    setState(() {
      _loading = true;
      _status = 'Đang lấy mã QR từ Xiaomi Account...';
      _devices = [];
    });
    try {
      final session = await widget.provider.cloudService.startQrLogin();
      if (_disposed) return;
      setState(() {
        _qr = session;
        _loading = false;
        _status = 'Mở app Mi Home (Quét mã) trên máy khác hoặc copy link để đăng nhập...';
      });
      _pollLoop(session);
    } catch (e) {
      if (_disposed) return;
      setState(() {
        _loading = false;
        _status = 'Lỗi tạo QR: $e';
      });
    }
  }

  Future<void> _pollLoop(QrLoginSession session) async {
    while (!_disposed && _devices.isEmpty) {
      final res = await widget.provider.cloudService.pollQrLoginOnce(
        session,
        region: _region,
      );
      if (_disposed) return;
      if (res is QrPollWaiting) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      } else if (res is QrPollTimeout) {
        setState(() => _status = 'Mã QR hết hạn. Bấm "Tạo lại QR" để tiếp tục.');
        return;
      } else if (res is QrPollError) {
        setState(() => _status = res.message);
        return;
      } else if (res is QrPollRequires2FA) {
        setState(() => _status = 'Tài khoản yêu cầu 2FA — vui lòng dùng đăng nhập Tài khoản & 2FA.');
        return;
      } else if (res is QrPollSuccess) {
        setState(() {
          _loading = true;
          _status = 'Đăng nhập thành công! Đang tải danh sách thiết bị & BLE Token...';
        });
        try {
          final devs = await widget.provider.cloudService.fetchDevicesAndBleKeys(
            res.session,
          );
          if (_disposed) return;
          setState(() {
            _loading = false;
            _devices = devs;
            for (final d in devs) {
              if (d.isCuktech10Ultra && d.hasValidToken) {
                _selectedIds.add(d.did);
              }
            }
            if (_selectedIds.isEmpty && devs.isNotEmpty) {
              _selectedIds.add(devs.first.did);
            }
            _status = devs.isEmpty
                ? 'Không tìm thấy thiết bị nào trong tài khoản Xiaomi này.'
                : 'Tìm thấy ${devs.length} thiết bị. Chọn thiết bị để nhập:';
          });
        } catch (e) {
          if (_disposed) return;
          setState(() {
            _loading = false;
            _status = 'Lỗi tải danh sách thiết bị: $e';
          });
        }
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sync Xiaomi Cloud bằng QR'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Vùng Server:', style: TextStyle(fontSize: 13)),
                  const SizedBox(width: 10),
                  DropdownButton<String>(
                    value: _region,
                    items: [
                      for (final r in XiaomiCloudService.supportedRegions)
                        DropdownMenuItem(
                          value: r,
                          child: Text(r == 'cn' ? 'CN (Trung Quốc)' : r.toUpperCase()),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _region = v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(_status, style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                )
              else if (_devices.isNotEmpty)
                Column(
                  children: [
                    for (final d in _devices)
                      CheckboxListTile(
                        dense: true,
                        value: _selectedIds.contains(d.did),
                        title: Text(d.name,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          'MAC: ${d.mac}\nModel: ${d.model}\nToken: ${d.tokenHex.isNotEmpty ? "${d.tokenHex.substring(0, d.tokenHex.length.clamp(0, 8))}..." : "Không có"}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _selectedIds.add(d.did);
                            } else {
                              _selectedIds.remove(d.did);
                            }
                          });
                        },
                      ),
                  ],
                )
              else if (_qr != null) ...[
                if (_qr!.qrImageBytes != null)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Image.memory(
                      _qr!.qrImageBytes!,
                      width: 190,
                      height: 190,
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _qr!.loginUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã sao chép liên kết đăng nhập Xiaomi')),
                    );
                  },
                  icon: const Icon(Icons.link, size: 17),
                  label: const Text('Copy link đăng nhập'),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_devices.isEmpty)
          TextButton(
            onPressed: _initQr,
            child: const Text('Tạo lại QR'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        if (_devices.isNotEmpty)
          FilledButton(
            onPressed: _selectedIds.isEmpty
                ? null
                : () async {
                    for (final d in _devices) {
                      if (_selectedIds.contains(d.did)) {
                        await widget.provider.upsertDevice(
                          d.toCredential(),
                          select: d.isCuktech10Ultra || _selectedIds.length == 1,
                        );
                      }
                    }
                    if (context.mounted) Navigator.pop(context);
                  },
            child: Text('Nhập (${_selectedIds.length}) thiết bị'),
          ),
      ],
    );
  }
}

class _PasswordCloudSyncDialog extends StatefulWidget {
  const _PasswordCloudSyncDialog({required this.provider});
  final ChargerProvider provider;

  @override
  State<_PasswordCloudSyncDialog> createState() => _PasswordCloudSyncDialogState();
}

class _PasswordCloudSyncDialogState extends State<_PasswordCloudSyncDialog> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  String _region = 'cn';
  bool _loading = false;
  bool _useEmailOtp = false;
  String? _error;
  TwoFactorChallenge? _challenge;
  List<CloudDiscoveredDevice> _devices = [];
  final Set<String> _selectedIds = {};

  Future<void> _submitLogin() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.provider.cloudService.loginWithPassword(
      username: _userCtrl.text,
      password: _passCtrl.text,
      region: _region,
    );
    if (!mounted) return;
    if (res is PasswordLoginError) {
      setState(() {
        _loading = false;
        _error = res.message;
      });
    } else if (res is PasswordLoginRequires2FA) {
      setState(() {
        _loading = false;
        _challenge = res.challenge;
        _useEmailOtp = !res.challenge.hasPhone && res.challenge.hasEmail;
      });
    } else if (res is PasswordLoginSuccess) {
      await _loadDevices(res.session);
    }
  }

  Future<void> _sendOtp() async {
    final c = _challenge;
    if (c == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.provider.cloudService.send2faCode(c, useEmail: _useEmailOtp);
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _useEmailOtp ? 'Đã gửi mã OTP qua Email!' : 'Đã gửi mã OTP qua SMS!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _verifyOtp() async {
    final c = _challenge;
    if (c == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.provider.cloudService.verify2faCode(
      c,
      _otpCtrl.text,
      useEmail: _useEmailOtp,
    );
    if (!mounted) return;
    if (res is PasswordLoginError) {
      setState(() {
        _loading = false;
        _error = res.message;
      });
    } else if (res is PasswordLoginSuccess) {
      await _loadDevices(res.session);
    }
  }

  Future<void> _loadDevices(XiaomiAccountSession session) async {
    try {
      final devs = await widget.provider.cloudService.fetchDevicesAndBleKeys(session);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _devices = devs;
        for (final d in devs) {
          if (d.isCuktech10Ultra && d.hasValidToken) _selectedIds.add(d.did);
        }
        if (_selectedIds.isEmpty && devs.isNotEmpty) {
          _selectedIds.add(devs.first.did);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Lỗi lấy danh sách thiết bị: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sync Xiaomi Cloud (Tài khoản & 2FA)'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                  ),
                ),
              if (_devices.isNotEmpty)
                Column(
                  children: [
                    for (final d in _devices)
                      CheckboxListTile(
                        dense: true,
                        value: _selectedIds.contains(d.did),
                        title: Text(d.name,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('MAC: ${d.mac} · ${d.model}',
                            style: const TextStyle(fontSize: 11.5)),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _selectedIds.add(d.did);
                          } else {
                            _selectedIds.remove(d.did);
                          }
                        }),
                      ),
                  ],
                )
              else if (_challenge != null) ...[
                Text(
                  'Tài khoản yêu cầu xác minh 2 bước (2FA).',
                  style: TextStyle(color: Colors.amber.shade300, fontSize: 13),
                ),
                const SizedBox(height: 8),
                if (_challenge!.hasPhone && _challenge!.hasEmail)
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                          value: false,
                          label: Text('SMS ${_challenge!.maskedPhone}')),
                      ButtonSegment(
                          value: true,
                          label: Text('Email ${_challenge!.maskedEmail}')),
                    ],
                    selected: {_useEmailOtp},
                    onSelectionChanged: (s) =>
                        setState(() => _useEmailOtp = s.first),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _otpCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Mã OTP 6 số',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _loading ? null : _sendOtp,
                      child: const Text('Gửi mã'),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    const Text('Server Mi Home:', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 10),
                    DropdownButton<String>(
                      value: _region,
                      items: [
                        for (final r in XiaomiCloudService.supportedRegions)
                          DropdownMenuItem(
                            value: r,
                            child: Text(r == 'cn' ? 'CN (Trung Quốc)' : r.toUpperCase()),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _region = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Email / SĐT / Xiaomi ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu Xiaomi',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: CircularProgressIndicator(),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        if (_devices.isNotEmpty)
          FilledButton(
            onPressed: _selectedIds.isEmpty
                ? null
                : () async {
                    for (final d in _devices) {
                      if (_selectedIds.contains(d.did)) {
                        await widget.provider.upsertDevice(
                          d.toCredential(),
                          select: d.isCuktech10Ultra || _selectedIds.length == 1,
                        );
                      }
                    }
                    if (context.mounted) Navigator.pop(context);
                  },
            child: Text('Nhập (${_selectedIds.length}) thiết bị'),
          )
        else if (_challenge != null)
          FilledButton(
            onPressed: _loading ? null : _verifyOtp,
            child: const Text('Xác minh OTP'),
          )
        else
          FilledButton(
            onPressed: _loading ? null : _submitLogin,
            child: const Text('Đăng nhập'),
          ),
      ],
    );
  }
}
