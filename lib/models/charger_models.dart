import 'dart:convert';

enum PortKind {
  c1(1, 'Cổng C1', 'C1', 120),
  c2(2, 'Cổng C2', 'C2', 120),
  c3(3, 'Cổng C3', 'C3', 44),
  a(4, 'Cổng A', 'A', 33);

  const PortKind(this.piid, this.displayName, this.shortLabel, this.maxWatt);

  final int piid;
  final String displayName;
  final String shortLabel;
  final int maxWatt;

  int get bitIndex => piid - 1;

  static PortKind fromPiid(int piid) {
    return PortKind.values.firstWhere(
      (p) => p.piid == piid,
      orElse: () => PortKind.c1,
    );
  }
}

enum SceneMode {
  ai(1, 'Tự động', 'Tự chia công suất, dùng hằng ngày.'),
  apple(2, 'Ưu tiên Apple', 'Hợp iPhone, iPad, Mac.'),
  single(3, 'Ưu tiên 1 cổng', 'Sạc nhanh 1 máy hoặc laptop.'),
  balance(4, 'Cân bằng', 'Chia đều, sạc nhiều máy.');

  const SceneMode(this.code, this.title, this.subtitle);

  final int code;
  final String title;
  final String subtitle;

  static SceneMode fromCode(int code) {
    return SceneMode.values.firstWhere(
      (m) => m.code == code,
      orElse: () => SceneMode.ai,
    );
  }
}

enum ScreenTimeoutOption {
  oneMin(5, '1 phút'),
  fiveMin(1, '5 phút'),
  tenMin(2, '10 phút'),
  thirtyMin(3, '30 phút'),
  alwaysOn(4, 'Luôn sáng');

  const ScreenTimeoutOption(this.piidValue, this.label);

  final int piidValue;
  final String label;

  static ScreenTimeoutOption fromPiidValue(int v) {
    return ScreenTimeoutOption.values.firstWhere(
      (e) => e.piidValue == v,
      orElse: () => ScreenTimeoutOption.fiveMin,
    );
  }
}

enum ChargeLimitMode {
  once('once', '1 lần'),
  always('always', 'Mỗi lần sạc');

  const ChargeLimitMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ChargeLimitMode fromString(String? raw) {
    return raw == 'always' ? ChargeLimitMode.always : ChargeLimitMode.once;
  }
}

class PortStateModel {
  const PortStateModel({
    required this.port,
    this.voltage = 0.0,
    this.current = 0.0,
    this.power = 0.0,
    this.active = false,
    this.enabled = true,
    this.protocol = 'idle',
    this.hwProtocolCode,
    this.pdoMaxPowerW,
    this.countdownMinutes = 0,
    this.countdownRemainingSeconds = 0,
    this.sessionWh = 0.0,
    this.limitWh = 0.0,
    this.limitMode = ChargeLimitMode.once,
    this.limitTriggered = false,
    this.permanentPowerMode = false,
  });

  final PortKind port;
  final double voltage;
  final double current;
  final double power;
  final bool active;
  final bool enabled;
  final String protocol;
  final int? hwProtocolCode;
  final int? pdoMaxPowerW;
  final int countdownMinutes;
  final int countdownRemainingSeconds;
  final double sessionWh;
  final double limitWh;
  final ChargeLimitMode limitMode;
  final bool limitTriggered;
  final bool permanentPowerMode;

  bool get isCharging => enabled && (active || power >= 0.2 || current >= 0.05);

  PortStateModel copyWith({
    double? voltage,
    double? current,
    double? power,
    bool? active,
    bool? enabled,
    String? protocol,
    int? hwProtocolCode,
    bool clearHwProtocol = false,
    int? pdoMaxPowerW,
    int? countdownMinutes,
    int? countdownRemainingSeconds,
    double? sessionWh,
    double? limitWh,
    ChargeLimitMode? limitMode,
    bool? limitTriggered,
    bool? permanentPowerMode,
  }) {
    return PortStateModel(
      port: port,
      voltage: voltage ?? this.voltage,
      current: current ?? this.current,
      power: power ?? this.power,
      active: active ?? this.active,
      enabled: enabled ?? this.enabled,
      protocol: protocol ?? this.protocol,
      hwProtocolCode: clearHwProtocol ? null : (hwProtocolCode ?? this.hwProtocolCode),
      pdoMaxPowerW: pdoMaxPowerW ?? this.pdoMaxPowerW,
      countdownMinutes: countdownMinutes ?? this.countdownMinutes,
      countdownRemainingSeconds:
          countdownRemainingSeconds ?? this.countdownRemainingSeconds,
      sessionWh: sessionWh ?? this.sessionWh,
      limitWh: limitWh ?? this.limitWh,
      limitMode: limitMode ?? this.limitMode,
      limitTriggered: limitTriggered ?? this.limitTriggered,
      permanentPowerMode: permanentPowerMode ?? this.permanentPowerMode,
    );
  }
}

class ProtocolSwitches {
  const ProtocolSwitches({
    this.c1Pd = true,
    this.c1Pps = true,
    this.c1Ufcs = true,
    this.c2Pd = true,
    this.c2Pps = true,
    this.c2Ufcs = true,
    this.c3Ufcs = true,
    this.c3Scp = true,
    this.aUfcs = true,
    this.aScp = true,
  });

  final bool c1Pd;
  final bool c1Pps;
  final bool c1Ufcs;
  final bool c2Pd;
  final bool c2Pps;
  final bool c2Ufcs;
  final bool c3Ufcs;
  final bool c3Scp;
  final bool aUfcs;
  final bool aScp;

  factory ProtocolSwitches.fromPiid21(int v) {
    return ProtocolSwitches(
      c1Pd: (v & (1 << 0)) != 0,
      c1Pps: (v & (1 << 1)) != 0,
      c1Ufcs: (v & (1 << 2)) != 0,
      c2Pd: (v & (1 << 8)) != 0,
      c2Pps: (v & (1 << 9)) != 0,
      c2Ufcs: (v & (1 << 10)) != 0,
      c3Ufcs: (v & (1 << 16)) != 0,
      c3Scp: (v & (1 << 17)) != 0,
      aUfcs: (v & (1 << 24)) != 0,
      aScp: (v & (1 << 25)) != 0,
    );
  }

  /// Exact match with `state.py::ChargerState.encode_protocol_extend`.
  int toPiid21() {
    var c1 = 0x08; // bit 3 reserved = 1
    if (c1Pd) c1 |= 0x01;
    if (c1Pps) c1 |= 0x02;
    if (c1Ufcs) c1 |= 0x04;

    var c2 = 0x08; // bit 3 reserved = 1
    if (c2Pd) c2 |= 0x01;
    if (c2Pps) c2 |= 0x02;
    if (c2Ufcs) c2 |= 0x04;

    var c3 = 0x00;
    if (c3Ufcs) c3 |= 0x01;
    if (c3Scp) c3 |= 0x02;

    var a = 0x00;
    if (aUfcs) a |= 0x01;
    if (aScp) a |= 0x02;

    return (a << 24) | (c3 << 16) | (c2 << 8) | c1;
  }

  ProtocolSwitches copyWith({
    bool? c1Pd,
    bool? c1Pps,
    bool? c1Ufcs,
    bool? c2Pd,
    bool? c2Pps,
    bool? c2Ufcs,
    bool? c3Ufcs,
    bool? c3Scp,
    bool? aUfcs,
    bool? aScp,
  }) {
    return ProtocolSwitches(
      c1Pd: c1Pd ?? this.c1Pd,
      c1Pps: c1Pps ?? this.c1Pps,
      c1Ufcs: c1Ufcs ?? this.c1Ufcs,
      c2Pd: c2Pd ?? this.c2Pd,
      c2Pps: c2Pps ?? this.c2Pps,
      c2Ufcs: c2Ufcs ?? this.c2Ufcs,
      c3Ufcs: c3Ufcs ?? this.c3Ufcs,
      c3Scp: c3Scp ?? this.c3Scp,
      aUfcs: aUfcs ?? this.aUfcs,
      aScp: aScp ?? this.aScp,
    );
  }
}

class ChargerSettingsModel {
  const ChargerSettingsModel({
    this.sceneMode = SceneMode.ai,
    this.screenTimeout = ScreenTimeoutOption.fiveMin,
    this.idleScreenOff = false,
    this.screenDirLock = false,
    this.deviceLanguage = 0,
    this.usbALowCurrent = false,
    this.activeLcdPage = 1,
    this.portBitmap = 0x0F,
    this.protocolSwitches = const ProtocolSwitches(),
    this.deviceModel = 'njcuk.fitting.ad1204',
    this.firmwareVersion = '2.1.2_0073',
  });

  final SceneMode sceneMode;
  final ScreenTimeoutOption screenTimeout;
  final bool idleScreenOff;
  final bool screenDirLock;
  final int deviceLanguage; // 0 = English, 1 = 中文
  final bool usbALowCurrent;
  final int activeLcdPage; // 1..5
  final int portBitmap;
  final ProtocolSwitches protocolSwitches;
  final String deviceModel;
  final String firmwareVersion;

  ChargerSettingsModel copyWith({
    SceneMode? sceneMode,
    ScreenTimeoutOption? screenTimeout,
    bool? idleScreenOff,
    bool? screenDirLock,
    int? deviceLanguage,
    bool? usbALowCurrent,
    int? activeLcdPage,
    int? portBitmap,
    ProtocolSwitches? protocolSwitches,
    String? deviceModel,
    String? firmwareVersion,
  }) {
    return ChargerSettingsModel(
      sceneMode: sceneMode ?? this.sceneMode,
      screenTimeout: screenTimeout ?? this.screenTimeout,
      idleScreenOff: idleScreenOff ?? this.idleScreenOff,
      screenDirLock: screenDirLock ?? this.screenDirLock,
      deviceLanguage: deviceLanguage ?? this.deviceLanguage,
      usbALowCurrent: usbALowCurrent ?? this.usbALowCurrent,
      activeLcdPage: activeLcdPage ?? this.activeLcdPage,
      portBitmap: portBitmap ?? this.portBitmap,
      protocolSwitches: protocolSwitches ?? this.protocolSwitches,
      deviceModel: deviceModel ?? this.deviceModel,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
    );
  }
}

class ChargerDeviceCredential {
  const ChargerDeviceCredential({
    required this.id,
    required this.name,
    required this.mac,
    required this.tokenHex,
    this.bleKeyHex = '',
    this.did = '',
    this.model = 'njcuk.fitting.ad1204',
    this.region = 'cn',
    this.platformRemoteId = '',
  });

  final String id;
  final String name;
  final String mac;
  final String tokenHex; // 24 hex chars (12 bytes) for MiOT BLE auth
  final String bleKeyHex; // 32 hex chars (16 bytes) beaconkey
  final String did;
  final String model;
  final String region;
  final String platformRemoteId; // CoreBluetooth UUID on iOS/macOS if cached

  String get normalizedMac => formatMac(mac);
  String get normalizedToken => tokenHex.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  bool get hasValidToken =>
      RegExp(r'^[0-9a-f]{24}$').hasMatch(normalizedToken) ||
      RegExp(r'^[0-9a-f]{32}$').hasMatch(normalizedToken);
  String get effective12ByteTokenHex =>
      normalizedToken.length >= 24 ? normalizedToken.substring(0, 24) : normalizedToken;

  static String formatMac(String raw) {
    final clean = raw.replaceAll(':', '').replaceAll('-', '').trim().toUpperCase();
    if (clean.length != 12) return raw.trim().toUpperCase();
    final parts = <String>[];
    for (var i = 0; i < 12; i += 2) {
      parts.add(clean.substring(i, i + 2));
    }
    return parts.join(':');
  }

  ChargerDeviceCredential copyWith({
    String? id,
    String? name,
    String? mac,
    String? tokenHex,
    String? bleKeyHex,
    String? did,
    String? model,
    String? region,
    String? platformRemoteId,
  }) {
    return ChargerDeviceCredential(
      id: id ?? this.id,
      name: name ?? this.name,
      mac: mac ?? this.mac,
      tokenHex: tokenHex ?? this.tokenHex,
      bleKeyHex: bleKeyHex ?? this.bleKeyHex,
      did: did ?? this.did,
      model: model ?? this.model,
      region: region ?? this.region,
      platformRemoteId: platformRemoteId ?? this.platformRemoteId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mac': normalizedMac,
        'tokenHex': normalizedToken,
        'bleKeyHex': bleKeyHex,
        'did': did,
        'model': model,
        'region': region,
        'platformRemoteId': platformRemoteId,
      };

  factory ChargerDeviceCredential.fromJson(Map<String, dynamic> json) {
    return ChargerDeviceCredential(
      id: (json['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: (json['name'] as String?) ?? 'CUKTECH 10 Ultra',
      mac: (json['mac'] as String?) ?? '',
      tokenHex: (json['tokenHex'] as String?) ?? '',
      bleKeyHex: (json['bleKeyHex'] as String?) ?? '',
      did: (json['did'] as String?) ?? '',
      model: (json['model'] as String?) ?? 'njcuk.fitting.ad1204',
      region: (json['region'] as String?) ?? 'cn',
      platformRemoteId: (json['platformRemoteId'] as String?) ?? '',
    );
  }

  static String encodeList(List<ChargerDeviceCredential> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<ChargerDeviceCredential> decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ChargerDeviceCredential.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

class PowerSamplePoint {
  const PowerSamplePoint({
    required this.timestampMs,
    required this.c1W,
    required this.c2W,
    required this.c3W,
    required this.aW,
  });

  final int timestampMs;
  final double c1W;
  final double c2W;
  final double c3W;
  final double aW;

  double get totalW => c1W + c2W + c3W + aW;
}

class ChargingSessionRecord {
  const ChargingSessionRecord({
    this.id,
    required this.deviceId,
    required this.portId,
    required this.startMs,
    this.endMs,
    required this.energyWh,
    required this.peakPowerW,
    required this.avgVoltageV,
    required this.avgCurrentA,
    required this.protocol,
    this.endReason = 'active',
  });

  final int? id;
  final String deviceId;
  final int portId;
  final int startMs;
  final int? endMs;
  final double energyWh;
  final double peakPowerW;
  final double avgVoltageV;
  final double avgCurrentA;
  final String protocol;
  final String endReason;

  bool get isActive => endMs == null;

  Duration get duration {
    final end = endMs ?? DateTime.now().millisecondsSinceEpoch;
    return Duration(milliseconds: (end - startMs).clamp(0, 1 << 50));
  }

  double get avgPowerW {
    final secs = duration.inSeconds;
    if (secs <= 0) return peakPowerW;
    return energyWh / (secs / 3600.0);
  }

  PortKind get port => PortKind.fromPiid(portId);

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'device_id': deviceId,
        'port_id': portId,
        'start_ms': startMs,
        'end_ms': endMs,
        'energy_wh': energyWh,
        'peak_power_w': peakPowerW,
        'avg_voltage_v': avgVoltageV,
        'avg_current_a': avgCurrentA,
        'protocol': protocol,
        'end_reason': endReason,
      };

  factory ChargingSessionRecord.fromMap(Map<String, dynamic> map) {
    return ChargingSessionRecord(
      id: map['id'] as int?,
      deviceId: (map['device_id'] as String?) ?? 'demo',
      portId: (map['port_id'] as int?) ?? 1,
      startMs: (map['start_ms'] as int?) ?? 0,
      endMs: map['end_ms'] as int?,
      energyWh: (map['energy_wh'] as num?)?.toDouble() ?? 0.0,
      peakPowerW: (map['peak_power_w'] as num?)?.toDouble() ?? 0.0,
      avgVoltageV: (map['avg_voltage_v'] as num?)?.toDouble() ?? 0.0,
      avgCurrentA: (map['avg_current_a'] as num?)?.toDouble() ?? 0.0,
      protocol: (map['protocol'] as String?) ?? 'PD Fixed',
      endReason: (map['end_reason'] as String?) ?? 'completed',
    );
  }
}

class DailyEnergyStat {
  const DailyEnergyStat({
    required this.dateKey,
    required this.energyWh,
    required this.sessionCount,
    required this.peakPowerW,
  });

  final String dateKey; // YYYY-MM-DD
  final double energyWh;
  final int sessionCount;
  final double peakPowerW;

  factory DailyEnergyStat.fromMap(Map<String, dynamic> map) {
    return DailyEnergyStat(
      dateKey: (map['date_key'] as String?) ?? '',
      energyWh: (map['energy_wh'] as num?)?.toDouble() ?? 0.0,
      sessionCount: (map['session_count'] as int?) ?? 0,
      peakPowerW: (map['peak_power_w'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class BleQualityMetrics {
  const BleQualityMetrics({
    this.connected = false,
    this.authenticated = false,
    this.rssi = -58,
    this.mtu = 247,
    this.decryptOkCount = 0,
    this.decryptFailCount = 0,
    this.connectedAtMs,
    this.lastPushMs,
    this.reconnectCount = 0,
    this.txCount = 0,
    this.rxCount = 0,
  });

  final bool connected;
  final bool authenticated;
  final int rssi;
  final int mtu;
  final int decryptOkCount;
  final int decryptFailCount;
  final int? connectedAtMs;
  final int? lastPushMs;
  final int reconnectCount;
  final int txCount;
  final int rxCount;

  int get qualityScore {
    if (!connected) return 0;
    var score = authenticated ? 100 : 40;
    final totalDecrypt = decryptOkCount + decryptFailCount;
    if (totalDecrypt > 0) {
      final failRate = decryptFailCount / totalDecrypt;
      score -= (failRate * 45).round();
    }
    if (rssi < -85) {
      score -= 18;
    } else if (rssi < -75) {
      score -= 8;
    }
    score -= (reconnectCount * 6).clamp(0, 25);
    return score.clamp(0, 100);
  }

  BleQualityMetrics copyWith({
    bool? connected,
    bool? authenticated,
    int? rssi,
    int? mtu,
    int? decryptOkCount,
    int? decryptFailCount,
    int? connectedAtMs,
    bool clearConnectedAt = false,
    int? lastPushMs,
    int? reconnectCount,
    int? txCount,
    int? rxCount,
  }) {
    return BleQualityMetrics(
      connected: connected ?? this.connected,
      authenticated: authenticated ?? this.authenticated,
      rssi: rssi ?? this.rssi,
      mtu: mtu ?? this.mtu,
      decryptOkCount: decryptOkCount ?? this.decryptOkCount,
      decryptFailCount: decryptFailCount ?? this.decryptFailCount,
      connectedAtMs: clearConnectedAt ? null : (connectedAtMs ?? this.connectedAtMs),
      lastPushMs: lastPushMs ?? this.lastPushMs,
      reconnectCount: reconnectCount ?? this.reconnectCount,
      txCount: txCount ?? this.txCount,
      rxCount: rxCount ?? this.rxCount,
    );
  }
}

class ConsoleLogEntry {
  const ConsoleLogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
  });

  final DateTime timestamp;
  final String level; // INFO, BLE, CRYPTO, WARN, ERR
  final String message;
}
