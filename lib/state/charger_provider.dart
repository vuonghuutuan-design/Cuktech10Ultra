import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/charger_models.dart';
import '../protocol/cuktech_protocol.dart';
import '../services/ble_controller.dart';
import '../services/energy_storage_service.dart';
import '../services/xiaomi_cloud_service.dart';
import '../ui/theme/app_themes.dart';

class ChargerProvider extends ChangeNotifier {
  ChargerProvider() {
    _bleController = CuktechBleController(
      onPortUpdate: _handleBlePortUpdate,
      onHwProtocolUpdate: _handleBleHwProtocolUpdate,
      onSettingsRead: _handleBleSettingsRead,
      onConnectionChanged: _handleBleConnectionChanged,
      onQualityUpdated: _handleBleQualityUpdated,
      onLog: addLog,
    );
  }

  static const _kPrefDevices = 'saved_devices_v1';
  static const _kPrefActiveDeviceId = 'active_device_id_v1';
  static const _kPrefThemePreset = 'theme_preset_v1';
  static const _kPrefBrandTitle = 'brand_title_v1';
  static const _kPrefContactSubtitle = 'contact_subtitle_v1';
  static const _kPrefAutoReconnect = 'auto_reconnect_v1';
  static const _kPrefLimitsPrefix = 'port_limit_v1_';

  final EnergyStorageService _storage = EnergyStorageService();
  final XiaomiCloudService cloudService = XiaomiCloudService();
  late final CuktechBleController _bleController;

  SharedPreferences? _prefs;
  Timer? _tickTimer;
  Timer? _autoReconnectTimer;
  final _rnd = Random();

  bool _initialized = false;
  bool _isDemoMode = true;
  bool _isConnecting = false;
  bool _autoReconnect = true;
  String _connectionStatusText = 'Chế độ Xem thử (Demo)';

  AppThemePreset _themePreset = AppThemePreset.cuktechNeon;
  String _brandTitle = 'CUKTECH 10 ULTRA';
  String _contactSubtitle = 'Điều khiển BLE & Theo dõi công suất';

  List<ChargerDeviceCredential> _devices = [];
  String? _activeDeviceId;

  ChargerSettingsModel _settings = const ChargerSettingsModel();
  final Map<int, PortStateModel> _ports = {
    1: const PortStateModel(port: PortKind.c1),
    2: const PortStateModel(port: PortKind.c2),
    3: const PortStateModel(port: PortKind.c3),
    4: const PortStateModel(port: PortKind.a),
  };

  final Map<int, TrapezoidalEnergyIntegrator> _integrators = {
    1: TrapezoidalEnergyIntegrator(),
    2: TrapezoidalEnergyIntegrator(),
    3: TrapezoidalEnergyIntegrator(),
    4: TrapezoidalEnergyIntegrator(),
  };

  final Map<int, ChargingSessionRecord?> _activeSessions = {
    1: null,
    2: null,
    3: null,
    4: null,
  };

  final ListQueue<PowerSamplePoint> _powerHistory = ListQueue<PowerSamplePoint>();
  static const int maxChartPoints = 120; // 60-120s rolling window

  List<ChargingSessionRecord> _sessionHistory = [];
  List<DailyEnergyStat> _dailyHeatmap = [];
  BleQualityMetrics _quality = const BleQualityMetrics();
  final ListQueue<ConsoleLogEntry> _logs = ListQueue<ConsoleLogEntry>();

  double _peakTotalW = 60.3;
  int? _countdownTargetEpochMs(int portId) => _countdownEndsAtMs[portId];
  final Map<int, int> _countdownEndsAtMs = {};
  final Map<int, bool> _limitFired = {};

  // Getters
  bool get initialized => _initialized;
  bool get isDemoMode => _isDemoMode;
  bool get isConnecting => _isConnecting;
  bool get autoReconnect => _autoReconnect;
  String get connectionStatusText => _connectionStatusText;
  AppThemePreset get themePreset => _themePreset;
  String get brandTitle => _brandTitle;
  String get contactSubtitle => _contactSubtitle;
  List<ChargerDeviceCredential> get devices => List.unmodifiable(_devices);
  ChargerDeviceCredential? get activeDevice {
    if (_devices.isEmpty) return null;
    return _devices.where((d) => d.id == _activeDeviceId).firstOrNull ?? _devices.first;
  }

  ChargerSettingsModel get settings => _settings;
  Map<int, PortStateModel> get ports => Map.unmodifiable(_ports);
  List<PowerSamplePoint> get powerHistory => List.unmodifiable(_powerHistory);
  List<ChargingSessionRecord> get sessionHistory => List.unmodifiable(_sessionHistory);
  List<DailyEnergyStat> get dailyHeatmap => List.unmodifiable(_dailyHeatmap);
  BleQualityMetrics get quality => _quality;
  List<ConsoleLogEntry> get logs => List.unmodifiable(_logs);
  double get peakTotalW => _peakTotalW;

  double get totalPowerW =>
      _ports.values.fold(0.0, (sum, p) => sum + (p.enabled ? p.power : 0.0));

  int get activeChargingCount =>
      _ports.values.where((p) => p.isCharging).length;

  double get totalSessionWh =>
      _ports.values.fold(0.0, (sum, p) => sum + p.sessionWh);

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    _loadPreferences();
    await _storage.seedDemoHistoryIfEmpty();
    await reloadHistory();

    // Seed initial Demo state matching screenshot
    _loadDemoBaseline();
    _initialized = true;
    _startTicker();

    final dev = activeDevice;
    if (dev != null && dev.hasValidToken) {
      addLog('INFO', 'Đã tải thiết bị đã lưu: ${dev.name} (${dev.normalizedMac})');
    } else {
      addLog('INFO', 'Khởi động ở chế độ Xem thử. Vào tab Thiết bị & Token để kết nối BLE thật.');
    }
    notifyListeners();
  }

  void _loadPreferences() {
    final p = _prefs;
    if (p == null) return;

    final rawDevices = p.getString(_kPrefDevices);
    if (rawDevices != null && rawDevices.isNotEmpty) {
      _devices = ChargerDeviceCredential.decodeList(rawDevices);
    }
    _activeDeviceId = p.getString(_kPrefActiveDeviceId);

    final themeName = p.getString(_kPrefThemePreset);
    _themePreset = AppThemePreset.values
        .where((e) => e.name == themeName)
        .firstOrNull ??
        AppThemePreset.cuktechNeon;

    _brandTitle = p.getString(_kPrefBrandTitle) ?? 'CUKTECH 10 ULTRA';
    _contactSubtitle = p.getString(_kPrefContactSubtitle) ?? 'Điều khiển BLE & Theo dõi công suất';
    _autoReconnect = p.getBool(_kPrefAutoReconnect) ?? true;

    for (var id = 1; id <= 4; id++) {
      final limitWh = p.getDouble('$_kPrefLimitsPrefix${id}_wh') ?? 0.0;
      final modeStr = p.getString('$_kPrefLimitsPrefix${id}_mode');
      final perm = p.getBool('$_kPrefLimitsPrefix${id}_perm') ?? false;
      _ports[id] = _ports[id]!.copyWith(
        limitWh: limitWh,
        limitMode: ChargeLimitMode.fromString(modeStr),
        permanentPowerMode: perm,
      );
    }
  }

  void _loadDemoBaseline() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _ports[1] = _ports[1]!.copyWith(
      voltage: 20.0,
      current: 1.8,
      power: 36.0,
      active: true,
      enabled: true,
      protocol: 'PD Fixed',
      pdoMaxPowerW: 100,
      countdownMinutes: 0,
      countdownRemainingSeconds: 0,
      sessionWh: 14.2,
    );
    _ports[2] = _ports[2]!.copyWith(
      voltage: 9.0,
      current: 2.0,
      power: 18.0,
      active: true,
      enabled: true,
      protocol: 'PD PPS',
      pdoMaxPowerW: 45,
      countdownMinutes: 60,
      countdownRemainingSeconds: 3600,
      sessionWh: 7.4,
    );
    _countdownEndsAtMs[2] = now + 3600 * 1000;

    _ports[3] = _ports[3]!.copyWith(
      voltage: 9.0,
      current: 0.7,
      power: 6.3,
      active: true,
      enabled: true,
      protocol: 'UFCS',
      pdoMaxPowerW: 44,
      countdownMinutes: 0,
      countdownRemainingSeconds: 0,
      sessionWh: 2.1,
    );
    _ports[4] = _ports[4]!.copyWith(
      voltage: 0.0,
      current: 0.0,
      power: 0.0,
      active: false,
      enabled: true,
      protocol: 'idle',
      countdownMinutes: 0,
      countdownRemainingSeconds: 0,
      sessionWh: 0.0,
    );

    for (var id = 1; id <= 4; id++) {
      _integrators[id]!.resetSession();
      _integrators[id]!.sessionWh = _ports[id]!.sessionWh;
      _integrators[id]!.peakPowerW = _ports[id]!.power;
    }

    _settings = const ChargerSettingsModel(
      sceneMode: SceneMode.ai,
      screenTimeout: ScreenTimeoutOption.fiveMin,
      idleScreenOff: false,
      screenDirLock: false,
      deviceLanguage: 0,
      usbALowCurrent: false,
      activeLcdPage: 1,
      portBitmap: 0x0F,
    );
    _peakTotalW = 60.3;
    _quality = BleQualityMetrics(
      connected: true,
      authenticated: true,
      rssi: -54,
      mtu: 247,
      decryptOkCount: 128,
      decryptFailCount: 0,
      connectedAtMs: now - 180000,
      lastPushMs: now,
    );

    // Pre-fill 30s smooth chart points
    _powerHistory.clear();
    for (var i = 30; i >= 0; i--) {
      final ts = now - i * 1000;
      _powerHistory.addLast(
        PowerSamplePoint(
          timestampMs: ts,
          c1W: (36.0 + sin(i * 0.25) * 0.8).clamp(0, 120),
          c2W: (18.0 + cos(i * 0.2) * 0.5).clamp(0, 120),
          c3W: 6.3,
          aW: 0.0,
        ),
      );
    }
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onSecondTick());
  }

  Future<void> _onSecondTick() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // 1. Update live countdown tickers
    for (var id = 1; id <= 4; id++) {
      final p = _ports[id]!;
      final endAt = _countdownTargetEpochMs(id);
      if (endAt != null && p.countdownMinutes > 0) {
        final remSec = ((endAt - nowMs) / 1000).ceil().clamp(0, 86400);
        if (remSec != p.countdownRemainingSeconds) {
          _ports[id] = p.copyWith(countdownRemainingSeconds: remSec);
        }
        if (remSec == 0 && p.enabled) {
          _countdownEndsAtMs.remove(id);
          _ports[id] = _ports[id]!.copyWith(
            countdownMinutes: 0,
            countdownRemainingSeconds: 0,
          );
          if (_isDemoMode) {
            await setPortEnabled(PortKind.fromPiid(id), false);
            addLog('INFO', 'Hết giờ hẹn: tự tắt ${PortKind.fromPiid(id).displayName}');
          }
        }
      }
    }

    // 2. Demo live telemetry micro-oscillation & Wh integration
    if (_isDemoMode) {
      for (var id = 1; id <= 4; id++) {
        final p = _ports[id]!;
        if (p.enabled && p.active && p.voltage > 0) {
          final jitter = (_rnd.nextDouble() - 0.5) * 0.08;
          final baseCurrent = id == 1
              ? 1.8
              : (id == 2 ? 2.0 : (id == 3 ? 0.7 : 1.5));
          final cur = ((baseCurrent + jitter).clamp(0.1, 5.0) * 10).round() / 10.0;
          final pwr = ((p.voltage * cur) * 10).round() / 10.0;
          final deltaWh = _integrators[id]!.update(
            voltage: p.voltage,
            current: cur,
            timestampMs: nowMs,
          );
          final nextSessionWh = p.sessionWh + deltaWh;
          _ports[id] = p.copyWith(
            current: cur,
            power: pwr,
            sessionWh: nextSessionWh,
          );
          _checkWhLimit(id, nextSessionWh, nowMs);
        }
      }
    } else if (_bleController.isAuthenticated) {
      // Live BLE: also integrate steady ports between pushes
      for (var id = 1; id <= 4; id++) {
        final p = _ports[id]!;
        if (p.isCharging) {
          final deltaWh = _integrators[id]!.update(
            voltage: p.voltage,
            current: p.current,
            timestampMs: nowMs,
          );
          if (deltaWh > 0) {
            final nextWh = _integrators[id]!.sessionWh;
            _ports[id] = p.copyWith(sessionWh: nextWh);
            await _recordDailyEnergy(deltaWh, p.power);
            await _syncActiveSession(id, p, nowMs);
            _checkWhLimit(id, nextWh, nowMs);
          }
        }
      }
    }

    // 3. Append chart sample point
    final curTotal = totalPowerW;
    if (curTotal > _peakTotalW) _peakTotalW = curTotal;
    _powerHistory.addLast(
      PowerSamplePoint(
        timestampMs: nowMs,
        c1W: _ports[1]!.enabled ? _ports[1]!.power : 0.0,
        c2W: _ports[2]!.enabled ? _ports[2]!.power : 0.0,
        c3W: _ports[3]!.enabled ? _ports[3]!.power : 0.0,
        aW: _ports[4]!.enabled ? _ports[4]!.power : 0.0,
      ),
    );
    while (_powerHistory.length > maxChartPoints) {
      _powerHistory.removeFirst();
    }

    notifyListeners();
  }

  Future<void> _checkWhLimit(int portId, double sessionWh, int nowMs) async {
    final p = _ports[portId]!;
    if (p.permanentPowerMode || p.limitWh <= 0 || !p.enabled) return;
    if (_limitFired[portId] == true) return;
    if (sessionWh >= p.limitWh) {
      _limitFired[portId] = true;
      addLog(
        'INFO',
        '${p.port.displayName} đạt ngưỡng ${p.limitWh.toStringAsFixed(1)} Wh -> Tự động ngắt cổng!',
      );
      await setPortEnabled(p.port, false);
      if (p.limitMode == ChargeLimitMode.once) {
        await setChargeLimit(p.port, 0.0, ChargeLimitMode.once);
      }
    }
  }

  // =========================================================================
  // BLE CALLBACKS
  // =========================================================================

  Future<void> _handleBlePortUpdate(int portId, DecodedPortTelemetry data) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = _ports[portId]!;
    final deltaWh = _integrators[portId]!.update(
      voltage: data.voltage,
      current: data.current,
      timestampMs: nowMs,
    );

    final updated = current.copyWith(
      voltage: data.voltage,
      current: data.current,
      power: data.power,
      active: data.active,
      protocol: data.protocol,
      sessionWh: _integrators[portId]!.sessionWh,
    );
    _ports[portId] = updated;

    if (deltaWh > 0) {
      await _recordDailyEnergy(deltaWh, data.power);
    }
    await _syncActiveSession(portId, updated, nowMs);
    await _checkWhLimit(portId, updated.sessionWh, nowMs);
    notifyListeners();
  }

  void _handleBleHwProtocolUpdate(int portId, int hwProtoCode, int? pdoMaxW) {
    final current = _ports[portId]!;
    final protoName = CuktechProtocol.mijiaProtocolNames[hwProtoCode] ?? current.protocol;
    _ports[portId] = current.copyWith(
      hwProtocolCode: hwProtoCode,
      pdoMaxPowerW: pdoMaxW ?? current.pdoMaxPowerW,
      protocol: current.active ? protoName : current.protocol,
    );
    notifyListeners();
  }

  void _handleBleSettingsRead(
    Map<int, int> piids, {
    String? model,
    String? firmware,
  }) {
    var next = _settings.copyWith(
      deviceModel: model ?? _settings.deviceModel,
      firmwareVersion: firmware ?? _settings.firmwareVersion,
    );
    if (piids.containsKey(CuktechProtocol.piidSceneMode)) {
      next = next.copyWith(
        sceneMode: SceneMode.fromCode(piids[CuktechProtocol.piidSceneMode]!),
      );
    }
    if (piids.containsKey(CuktechProtocol.piidScreenTimeout)) {
      next = next.copyWith(
        screenTimeout:
            ScreenTimeoutOption.fromPiidValue(piids[CuktechProtocol.piidScreenTimeout]!),
      );
    }
    if (piids.containsKey(CuktechProtocol.piidLanguage)) {
      next = next.copyWith(deviceLanguage: piids[CuktechProtocol.piidLanguage]!);
    }
    if (piids.containsKey(CuktechProtocol.piidUsbAAlwaysOn)) {
      next = next.copyWith(
        usbALowCurrent: piids[CuktechProtocol.piidUsbAAlwaysOn]! != 0,
      );
    }
    if (piids.containsKey(CuktechProtocol.piidScreenOffIdle)) {
      next = next.copyWith(
        idleScreenOff: piids[CuktechProtocol.piidScreenOffIdle]! != 0,
      );
    }
    if (piids.containsKey(CuktechProtocol.piidScreenDirLock)) {
      next = next.copyWith(
        screenDirLock: piids[CuktechProtocol.piidScreenDirLock]! != 0,
      );
    }
    if (piids.containsKey(CuktechProtocol.piidPortCtl)) {
      final mask = piids[CuktechProtocol.piidPortCtl]!;
      next = next.copyWith(portBitmap: mask);
      for (var id = 1; id <= 4; id++) {
        final on = (mask & (1 << (id - 1))) != 0;
        _ports[id] = _ports[id]!.copyWith(enabled: on);
      }
    }
    if (piids.containsKey(CuktechProtocol.piidProtocolExtend)) {
      next = next.copyWith(
        protocolSwitches:
            ProtocolSwitches.fromPiid21(piids[CuktechProtocol.piidProtocolExtend]!),
      );
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final entry in CuktechProtocol.timerPiidByPort.entries) {
      final portId = entry.key;
      final piid = entry.value;
      if (piids.containsKey(piid)) {
        final mins = piids[piid]!;
        _ports[portId] = _ports[portId]!.copyWith(
          countdownMinutes: mins,
          countdownRemainingSeconds: mins * 60,
        );
        if (mins > 0) {
          _countdownEndsAtMs[portId] = nowMs + mins * 60 * 1000;
        } else {
          _countdownEndsAtMs.remove(portId);
        }
      }
    }
    _settings = next;
    notifyListeners();
  }

  void _handleBleConnectionChanged(
    bool connected,
    bool authenticated,
    String statusText,
  ) {
    _isConnecting = false;
    _connectionStatusText = statusText;
    if (!connected && !_isDemoMode && _autoReconnect && activeDevice != null) {
      _scheduleAutoReconnect();
    }
    notifyListeners();
  }

  void _handleBleQualityUpdated(BleQualityMetrics q) {
    if (!_isDemoMode) {
      _quality = q;
      notifyListeners();
    }
  }

  void _scheduleAutoReconnect() {
    _autoReconnectTimer?.cancel();
    _autoReconnectTimer = Timer(const Duration(seconds: 6), () {
      if (!_isDemoMode && !_bleController.isConnected && !_isConnecting) {
        final dev = activeDevice;
        if (dev != null && dev.hasValidToken) {
          connectActiveDevice();
        }
      }
    });
  }

  Future<void> _syncActiveSession(
    int portId,
    PortStateModel port,
    int nowMs,
  ) async {
    final activeRec = _activeSessions[portId];
    if (port.isCharging) {
      if (activeRec == null) {
        _integrators[portId]!.resetSession();
        final newRec = ChargingSessionRecord(
          deviceId: activeDevice?.id ?? 'live',
          portId: portId,
          startMs: nowMs,
          energyWh: 0.0,
          peakPowerW: port.power,
          avgVoltageV: port.voltage,
          avgCurrentA: port.current,
          protocol: port.protocol,
          endReason: 'active',
        );
        final rowId = await _storage.insertSession(newRec);
        _activeSessions[portId] = ChargingSessionRecord(
          id: rowId,
          deviceId: newRec.deviceId,
          portId: portId,
          startMs: nowMs,
          energyWh: 0.0,
          peakPowerW: port.power,
          avgVoltageV: port.voltage,
          avgCurrentA: port.current,
          protocol: port.protocol,
          endReason: 'active',
        );
        await _recordDailyEnergy(0.0, port.power, incSession: 1);
      } else {
        final updated = ChargingSessionRecord(
          id: activeRec.id,
          deviceId: activeRec.deviceId,
          portId: portId,
          startMs: activeRec.startMs,
          energyWh: _integrators[portId]!.sessionWh,
          peakPowerW: max(activeRec.peakPowerW, port.power),
          avgVoltageV: _integrators[portId]!.avgVoltage,
          avgCurrentA: _integrators[portId]!.avgCurrent,
          protocol: port.protocol != 'idle' ? port.protocol : activeRec.protocol,
          endReason: 'active',
        );
        _activeSessions[portId] = updated;
        await _storage.updateSession(updated);
      }
    } else if (activeRec != null) {
      final closed = ChargingSessionRecord(
        id: activeRec.id,
        deviceId: activeRec.deviceId,
        portId: portId,
        startMs: activeRec.startMs,
        endMs: nowMs,
        energyWh: _integrators[portId]!.sessionWh,
        peakPowerW: activeRec.peakPowerW,
        avgVoltageV: _integrators[portId]!.avgVoltage,
        avgCurrentA: _integrators[portId]!.avgCurrent,
        protocol: activeRec.protocol,
        endReason: port.enabled ? 'unplug' : 'user_off',
      );
      await _storage.updateSession(closed);
      _activeSessions[portId] = null;
      await reloadHistory();
    }
  }

  Future<void> _recordDailyEnergy(
    double deltaWh,
    double currentPowerW, {
    int incSession = 0,
  }) async {
    final key = EnergyStorageService.formatDateKey(DateTime.now());
    await _storage.addDailyDelta(
      dateKey: key,
      deltaWh: deltaWh,
      currentPowerW: currentPowerW,
      incrementSessionCount: incSession,
    );
  }

  // =========================================================================
  // USER ACTIONS (WORKS IN BOTH DEMO & LIVE BLE)
  // =========================================================================

  Future<void> toggleDemoMode(bool demo) async {
    _autoReconnectTimer?.cancel();
    if (demo == _isDemoMode) return;
    _isDemoMode = demo;
    if (demo) {
      await _bleController.disconnect(userInitiated: true);
      _loadDemoBaseline();
      _connectionStatusText = 'Chế độ Xem thử (Demo)';
      addLog('INFO', 'Đã chuyển sang chế độ Xem thử (Demo)');
      notifyListeners();
    } else {
      for (var id = 1; id <= 4; id++) {
        _ports[id] = PortStateModel(
          port: PortKind.fromPiid(id),
          limitWh: _ports[id]!.limitWh,
          limitMode: _ports[id]!.limitMode,
          permanentPowerMode: _ports[id]!.permanentPowerMode,
        );
        _integrators[id]!.resetSession();
      }
      _powerHistory.clear();
      _peakTotalW = 0.0;
      _quality = const BleQualityMetrics();
      _connectionStatusText = activeDevice == null
          ? 'Chưa chọn thiết bị BLE'
          : 'Sẵn sàng kết nối ${activeDevice!.name}';
      addLog('INFO', 'Đã chuyển sang chế độ BLE thật');
      notifyListeners();
      if (activeDevice != null && activeDevice!.hasValidToken) {
        await connectActiveDevice();
      }
    }
  }

  Future<bool> ensureBlePermissions() async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    if (Platform.isAndroid) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();
      final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? true;
      final connOk = statuses[Permission.bluetoothConnect]?.isGranted ?? true;
      return scanOk && connOk;
    }
    final bt = await Permission.bluetooth.request();
    return bt.isGranted || bt.isLimited;
  }

  Future<bool> connectActiveDevice() async {
    final dev = activeDevice;
    if (dev == null) {
      _connectionStatusText = 'Chưa có thiết bị được lưu';
      notifyListeners();
      return false;
    }
    if (!dev.hasValidToken) {
      _connectionStatusText = 'Thiết bị thiếu BLE Token (24 hex)';
      notifyListeners();
      return false;
    }
    final permOk = await ensureBlePermissions();
    if (!permOk) {
      _connectionStatusText = 'Chưa cấp quyền Bluetooth';
      addLog('ERR', 'Quyền Bluetooth Scan/Connect bị từ chối.');
      notifyListeners();
      return false;
    }
    _isDemoMode = false;
    _isConnecting = true;
    _autoReconnectTimer?.cancel();
    _connectionStatusText = 'Đang kết nối ${dev.name}...';
    notifyListeners();

    final ok = await _bleController.connectAndAuthenticate(dev);
    _isConnecting = false;
    notifyListeners();
    return ok;
  }

  Future<void> disconnectBle() async {
    _autoReconnectTimer?.cancel();
    await _bleController.disconnect(userInitiated: true);
    notifyListeners();
  }

  Future<void> setPortEnabled(PortKind port, bool enabled) async {
    final prev = _ports[port.piid]!;
    if (!enabled) {
      _limitFired[port.piid] = false;
    }
    if (_isDemoMode) {
      if (enabled) {
        final demoPresets = {
          1: (20.0, 1.8, 'PD Fixed'),
          2: (9.0, 2.0, 'PD PPS'),
          3: (9.0, 0.7, 'UFCS'),
          4: (5.0, 1.5, '5V'),
        };
        final preset = demoPresets[port.piid]!;
        final pwr = ((preset.$1 * preset.$2) * 10).round() / 10.0;
        _ports[port.piid] = prev.copyWith(
          enabled: true,
          active: port != PortKind.a,
          voltage: port != PortKind.a ? preset.$1 : 0.0,
          current: port != PortKind.a ? preset.$2 : 0.0,
          power: port != PortKind.a ? pwr : 0.0,
          protocol: port != PortKind.a ? preset.$3 : 'idle',
        );
      } else {
        _ports[port.piid] = prev.copyWith(
          enabled: false,
          active: false,
          voltage: 0.0,
          current: 0.0,
          power: 0.0,
          protocol: 'idle',
        );
      }
      addLog('INFO', '[Demo] ${port.displayName} -> ${enabled ? "BẬT" : "TẮT"}');
      notifyListeners();
      return;
    }

    final newMask = await _bleController.setPortEnabled(
      port.piid,
      enabled,
      _settings.portBitmap,
    );
    if (newMask != null) {
      _settings = _settings.copyWith(portBitmap: newMask);
      _ports[port.piid] = enabled
          ? prev.copyWith(enabled: true)
          : prev.copyWith(
              enabled: false,
              active: false,
              voltage: 0,
              current: 0,
              power: 0,
              protocol: 'idle',
            );
      addLog('BLE', '${port.displayName} -> ${enabled ? "BẬT" : "TẮT"}');
      notifyListeners();
    }
  }

  Future<void> setDemoPortPlugged(PortKind port, bool plugged) async {
    if (!_isDemoMode) return;
    final p = _ports[port.piid]!;
    if (!plugged) {
      _ports[port.piid] = p.copyWith(
        active: false,
        voltage: 0,
        current: 0,
        power: 0,
        protocol: 'idle',
      );
    } else {
      final presets = {
        1: (20.0, 2.4, 'PD Fixed'),
        2: (9.2, 2.2, 'PD PPS'),
        3: (11.0, 2.0, 'UFCS'),
        4: (9.0, 2.0, 'QC'),
      };
      final d = presets[port.piid]!;
      _ports[port.piid] = p.copyWith(
        enabled: true,
        active: true,
        voltage: d.$1,
        current: d.$2,
        power: ((d.$1 * d.$2) * 10).round() / 10.0,
        protocol: d.$3,
      );
    }
    notifyListeners();
  }

  Future<void> setSceneMode(SceneMode mode) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(sceneMode: mode);
      addLog('INFO', '[Demo] Đổi chế độ sạc -> ${mode.title}');
      notifyListeners();
      return;
    }
    final ok = await _bleController.setProperty(CuktechProtocol.piidSceneMode, mode.code);
    if (ok) {
      _settings = _settings.copyWith(sceneMode: mode);
      addLog('BLE', 'Đổi chế độ sạc -> ${mode.title}');
      notifyListeners();
    }
  }

  Future<void> setCountdown(PortKind port, int minutes) async {
    final clamped = minutes.clamp(0, 1440);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_isDemoMode) {
      _ports[port.piid] = _ports[port.piid]!.copyWith(
        countdownMinutes: clamped,
        countdownRemainingSeconds: clamped * 60,
      );
      if (clamped > 0) {
        _countdownEndsAtMs[port.piid] = nowMs + clamped * 60 * 1000;
      } else {
        _countdownEndsAtMs.remove(port.piid);
      }
      addLog('INFO', '[Demo] Hẹn giờ ${port.displayName}: ${clamped > 0 ? "$clamped phút" : "Tắt"}');
      notifyListeners();
      return;
    }
    final piid = CuktechProtocol.timerPiidByPort[port.piid]!;
    final ok = await _bleController.setProperty(piid, clamped);
    if (ok) {
      _ports[port.piid] = _ports[port.piid]!.copyWith(
        countdownMinutes: clamped,
        countdownRemainingSeconds: clamped * 60,
      );
      if (clamped > 0) {
        _countdownEndsAtMs[port.piid] = nowMs + clamped * 60 * 1000;
      } else {
        _countdownEndsAtMs.remove(port.piid);
      }
      addLog('BLE', 'Hẹn giờ ${port.displayName}: ${clamped > 0 ? "$clamped phút" : "Tắt"}');
      notifyListeners();
    }
  }

  Future<void> setChargeLimit(
    PortKind port,
    double limitWh,
    ChargeLimitMode mode,
  ) async {
    final cleanWh = limitWh.clamp(0.0, 1000.0);
    _limitFired[port.piid] = false;
    _ports[port.piid] = _ports[port.piid]!.copyWith(
      limitWh: cleanWh,
      limitMode: mode,
      permanentPowerMode: cleanWh > 0 ? false : _ports[port.piid]!.permanentPowerMode,
    );
    await _prefs?.setDouble('$_kPrefLimitsPrefix${port.piid}_wh', cleanWh);
    await _prefs?.setString('$_kPrefLimitsPrefix${port.piid}_mode', mode.wireValue);
    addLog(
      'INFO',
      cleanWh > 0
          ? 'Giới hạn ${port.displayName}: ${cleanWh.toStringAsFixed(1)} Wh (${mode.label})'
          : 'Tắt giới hạn Wh cho ${port.displayName}',
    );
    notifyListeners();
  }

  Future<void> setPermanentPowerMode(PortKind port, bool enabled) async {
    _ports[port.piid] = _ports[port.piid]!.copyWith(
      permanentPowerMode: enabled,
      limitWh: enabled ? 0.0 : _ports[port.piid]!.limitWh,
    );
    await _prefs?.setBool('$_kPrefLimitsPrefix${port.piid}_perm', enabled);
    if (enabled) {
      await _prefs?.setDouble('$_kPrefLimitsPrefix${port.piid}_wh', 0.0);
    }
    notifyListeners();
  }

  Future<void> setProtocolSwitches(ProtocolSwitches switches) async {
    final piid21Val = switches.toPiid21();
    if (_isDemoMode) {
      _settings = _settings.copyWith(protocolSwitches: switches);
      addLog('INFO', '[Demo] Cập nhật công tắc giao thức (PIID21=0x${piid21Val.toRadixString(16)})');
      notifyListeners();
      return;
    }
    final ok = await _bleController.setProperty(CuktechProtocol.piidProtocolExtend, piid21Val);
    if (ok) {
      _settings = _settings.copyWith(protocolSwitches: switches);
      addLog('BLE', 'Đã ghi PIID21=0x${piid21Val.toRadixString(16)}');
      notifyListeners();
    }
  }

  Future<void> setScreenTimeout(ScreenTimeoutOption option) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(screenTimeout: option);
      addLog('INFO', '[Demo] Thời gian tắt màn hình -> ${option.label}');
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(
      CuktechProtocol.piidScreenTimeout,
      option.piidValue,
    )) {
      _settings = _settings.copyWith(screenTimeout: option);
      notifyListeners();
    }
  }

  Future<void> setIdleScreenOff(bool enabled) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(idleScreenOff: enabled);
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(
      CuktechProtocol.piidScreenOffIdle,
      enabled ? 1 : 0,
    )) {
      _settings = _settings.copyWith(idleScreenOff: enabled);
      notifyListeners();
    }
  }

  Future<void> setScreenDirLock(bool enabled) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(screenDirLock: enabled);
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(
      CuktechProtocol.piidScreenDirLock,
      enabled ? 1 : 0,
    )) {
      _settings = _settings.copyWith(screenDirLock: enabled);
      notifyListeners();
    }
  }

  Future<void> setDeviceLanguage(int lang) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(deviceLanguage: lang);
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(CuktechProtocol.piidLanguage, lang)) {
      _settings = _settings.copyWith(deviceLanguage: lang);
      notifyListeners();
    }
  }

  Future<void> gotoLcdPage(int page) async {
    final p = page.clamp(1, 5);
    if (_isDemoMode) {
      _settings = _settings.copyWith(activeLcdPage: p);
      addLog('INFO', '[Demo] Chuyển màn hình củ sạc -> Trang $p');
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(CuktechProtocol.piidEnterScreen, p)) {
      _settings = _settings.copyWith(activeLcdPage: p);
      notifyListeners();
    }
  }

  Future<void> setUsbALowCurrent(bool enabled) async {
    if (_isDemoMode) {
      _settings = _settings.copyWith(usbALowCurrent: enabled);
      notifyListeners();
      return;
    }
    if (await _bleController.setProperty(
      CuktechProtocol.piidUsbAAlwaysOn,
      enabled ? 1 : 0,
    )) {
      _settings = _settings.copyWith(usbALowCurrent: enabled);
      notifyListeners();
    }
  }

  Future<bool> softResetPorts() async {
    if (_isDemoMode) {
      final prev = Map<int, PortStateModel>.from(_ports);
      for (var id = 1; id <= 4; id++) {
        _ports[id] = _ports[id]!.copyWith(
          enabled: false,
          active: false,
          voltage: 0,
          current: 0,
          power: 0,
        );
      }
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 550));
      for (var id = 1; id <= 4; id++) {
        _ports[id] = prev[id]!;
      }
      addLog('INFO', '[Demo] Hoàn tất Soft Reset cổng (tái đàm phán PD/PPS)');
      notifyListeners();
      return true;
    }
    final mask = _settings.portBitmap == 0 ? 0x0F : _settings.portBitmap;
    final ok = await _bleController.softResetPorts(restoreMask: mask);
    if (ok) {
      await _bleController.refreshAllSettings();
      for (var id = 1; id <= 4; id++) {
        await _bleController.verifyPort(id);
      }
    }
    return ok;
  }

  // =========================================================================
  // DEVICE CREDENTIALS, HISTORY, BRANDING & THEME
  // =========================================================================

  Future<void> upsertDevice(ChargerDeviceCredential cred, {bool select = true}) async {
    final normalizedMac = cred.normalizedMac;
    final idx = _devices.indexWhere(
      (d) =>
          (normalizedMac.isNotEmpty && d.normalizedMac == normalizedMac) ||
          d.id == cred.id,
    );
    if (idx >= 0) {
      _devices[idx] = cred.copyWith(id: _devices[idx].id);
      if (select) _activeDeviceId = _devices[idx].id;
    } else {
      _devices.add(cred);
      if (select || _activeDeviceId == null) _activeDeviceId = cred.id;
    }
    await _persistDevices();
    notifyListeners();
  }

  Future<void> selectActiveDevice(String id) async {
    _activeDeviceId = id;
    await _prefs?.setString(_kPrefActiveDeviceId, id);
    notifyListeners();
  }

  Future<void> removeDevice(String id) async {
    _devices.removeWhere((d) => d.id == id);
    if (_activeDeviceId == id) {
      _activeDeviceId = _devices.firstOrNull?.id;
    }
    await _persistDevices();
    notifyListeners();
  }

  Future<void> _persistDevices() async {
    await _prefs?.setString(
      _kPrefDevices,
      ChargerDeviceCredential.encodeList(_devices),
    );
    if (_activeDeviceId != null) {
      await _prefs?.setString(_kPrefActiveDeviceId, _activeDeviceId!);
    } else {
      await _prefs?.remove(_kPrefActiveDeviceId);
    }
  }

  Future<void> setThemePreset(AppThemePreset preset) async {
    _themePreset = preset;
    await _prefs?.setString(_kPrefThemePreset, preset.name);
    notifyListeners();
  }

  Future<void> setBranding(String title, String subtitle) async {
    _brandTitle = title.trim().isEmpty ? 'CUKTECH 10 ULTRA' : title.trim();
    _contactSubtitle = subtitle.trim();
    await _prefs?.setString(_kPrefBrandTitle, _brandTitle);
    await _prefs?.setString(_kPrefContactSubtitle, _contactSubtitle);
    notifyListeners();
  }

  Future<void> setAutoReconnect(bool value) async {
    _autoReconnect = value;
    await _prefs?.setBool(_kPrefAutoReconnect, value);
    notifyListeners();
  }

  Future<void> reloadHistory() async {
    _sessionHistory = await _storage.getRecentSessions(limit: 250);
    _dailyHeatmap = await _storage.getDailyHeatmap(days: 365);
    notifyListeners();
  }

  Future<void> clearCompletedHistory() async {
    await _storage.clearCompletedSessions();
    await reloadHistory();
  }

  Future<void> clearAllHistory() async {
    await _storage.clearAllHistory();
    await reloadHistory();
  }

  String exportSessionsCsv() =>
      EnergyStorageService.buildCsvExport(_sessionHistory);

  void addLog(String level, String message) {
    _logs.addFirst(
      ConsoleLogEntry(
        timestamp: DateTime.now(),
        level: level,
        message: message,
      ),
    );
    while (_logs.length > 300) {
      _logs.removeLast();
    }
    if (_initialized) {
      notifyListeners();
    }
  }

  void clearLogs() {
    _logs.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _autoReconnectTimer?.cancel();
    _bleController.disconnect(userInitiated: false);
    super.dispose();
  }
}
