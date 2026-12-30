import 'dart:typed_data';

class Fe95Advertisement {
  const Fe95Advertisement({
    required this.frameCtrl,
    required this.productId,
    required this.frameCounter,
    this.embeddedMac,
    required this.isCuktech10Ultra,
  });

  final int frameCtrl;
  final int productId;
  final int frameCounter;
  final String? embeddedMac;
  final bool isCuktech10Ultra;
}

class DecodedMiotFrame {
  const DecodedMiotFrame({
    required this.seq,
    required this.opcode,
    required this.siid,
    required this.piid,
    required this.errorCode,
    required this.intValue,
    required this.plaintext,
  });

  final int seq;
  final int opcode; // 0x01=SET ACK, 0x03=GET Reply, 0x04=Push / SET Result
  final int siid;
  final int piid;
  final int errorCode;
  final int? intValue;
  final Uint8List plaintext;
}

class DecodedPortTelemetry {
  const DecodedPortTelemetry({
    required this.voltage,
    required this.current,
    required this.power,
    required this.active,
    required this.statusRaw,
    required this.code,
    required this.protocol,
  });

  final double voltage;
  final double current;
  final double power;
  final bool active;
  final int statusRaw;
  final int code;
  final String protocol;
}

class PdoPortCapability {
  const PdoPortCapability({
    this.protoCode,
    this.powerW,
  });

  final int? protoCode;
  final int? powerW;
}

/// Complete MiOT BLE v5 + CUKTECH Extended v2 protocol specification for
/// CUKTECH 10 GaN Charger Ultra (`njcuk.fitting.ad1204`, Product ID `0x660E`).
class CuktechProtocol {
  static const int productIdCuktech10Ultra = 0x660E; // 26126

  // Service & Characteristic UUIDs under Xiaomi 0xFE95
  static const String uuidServiceFe95 = '0000fe95-0000-1000-8000-00805f9b34fb';
  static const String uuidCharFwVersion = '00000004-0000-1000-8000-00805f9b34fb';
  static const String uuidCharAuthCtrl = '00000010-0000-1000-8000-00805f9b34fb';
  static const String uuidCharAuthData = '00000019-0000-1000-8000-00805f9b34fb';
  static const String uuidCharCmdSend = '0000001a-0000-1000-8000-00805f9b34fb';
  static const String uuidCharCmdRecv = '0000001b-0000-1000-8000-00805f9b34fb';
  static const String uuidCharDeviceInfo = '0000001c-0000-1000-8000-00805f9b34fb';

  // Control commands & flow-control packets
  static final Uint8List cmdInitA4 = Uint8List.fromList([0xA4]);
  static final Uint8List cmdLogin = Uint8List.fromList([0x24, 0x00, 0x00, 0x00]);
  static final Uint8List cmdSendKey = Uint8List.fromList([0x00, 0x00, 0x00, 0x0B, 0x01, 0x00]);
  static final Uint8List cmdSendInfo = Uint8List.fromList([0x00, 0x00, 0x00, 0x0A, 0x01, 0x00]);
  static final Uint8List cmdWriteHeader1Frame =
      Uint8List.fromList([0x00, 0x00, 0x00, 0x00, 0x01, 0x00]);
  static final Uint8List rcvRdy = Uint8List.fromList([0x00, 0x00, 0x01, 0x01]);
  static final Uint8List rcvOk = Uint8List.fromList([0x00, 0x00, 0x01, 0x00]);
  static final Uint8List rcvAck = Uint8List.fromList([0x00, 0x00, 0x03, 0x00]);
  static final Uint8List keepalivePayload = Uint8List.fromList([0x00, 0x00, 0x00, 0x00]);

  // MiOT Service & Property IDs (SIID = 2)
  static const int siidCharger = 2;
  static const int piidPortC1 = 1;
  static const int piidPortC2 = 2;
  static const int piidPortC3 = 3;
  static const int piidPortA = 4;
  static const int piidSceneMode = 5;
  static const int piidScreenTimeout = 6;
  static const int piidProtocolCtl = 7;
  static const int piidCountdownSetting = 8;
  static const int piidCountdownC1 = 9;
  static const int piidCountdownC2 = 10;
  static const int piidCountdownC3 = 11;
  static const int piidCountdownA = 12;
  static const int piidLanguage = 13;
  static const int piidEnterScreen = 14;
  static const int piidUsbAAlwaysOn = 15;
  static const int piidPortCtl = 16;
  static const int piidC1C2Protocol = 17;
  static const int piidC3AProtocol = 18;
  static const int piidScreenOffIdle = 19;
  static const int piidScreenDirLock = 20;
  static const int piidProtocolExtend = 21;

  static const List<int> readableSettingsPiids = [
    5, 6, 8, 9, 10, 11, 12, 13, 15, 16, 17, 18, 19, 20, 21,
  ];

  static const Map<int, int> timerPiidByPort = {
    1: piidCountdownC1,
    2: piidCountdownC2,
    3: piidCountdownC3,
    4: piidCountdownA,
  };

  /// Mijia protocol IDs from `state_protocol_v2.py::MIJIA_PROTOCOLS`.
  static const Map<int, String> mijiaProtocolNames = {
    0: 'idle',
    1: '5V',
    2: '5V',
    3: 'QC',
    4: 'AFC',
    5: 'FCP',
    6: 'SCP',
    7: 'PD Fixed',
    8: 'PD PPS',
    9: 'PD PPS',
    10: 'UFCS',
  };

  static const List<double> pdFixedVoltages = [5.0, 9.0, 12.0, 15.0, 20.0];

  /// Parses Xiaomi 0xFE95 MiBeacon service data.
  static Fe95Advertisement? parseFe95Advertisement(List<int>? serviceData) {
    if (serviceData == null || serviceData.length < 5) return null;
    final frameCtrl = (serviceData[0] & 0xFF) | ((serviceData[1] & 0xFF) << 8);
    final productId = (serviceData[2] & 0xFF) | ((serviceData[3] & 0xFF) << 8);
    final frameCounter = serviceData[4] & 0xFF;
    final hasMac = (frameCtrl & 0x0010) != 0;
    String? macStr;
    if (hasMac && serviceData.length >= 11) {
      final macBytes = serviceData.sublist(5, 11).reversed.toList();
      macStr = macBytes
          .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(':');
    } else if (serviceData.length >= 11 && productId == productIdCuktech10Ultra) {
      // Fallback: reversed trailing 6 bytes as used on macOS/iOS CoreBluetooth lookup
      final macBytes = serviceData.sublist(serviceData.length - 6).reversed.toList();
      macStr = macBytes
          .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(':');
    }
    return Fe95Advertisement(
      frameCtrl: frameCtrl,
      productId: productId,
      frameCounter: frameCounter,
      embeddedMac: macStr,
      isCuktech10Ultra: productId == productIdCuktech10Ultra,
    );
  }

  /// Builds standard MiOT TLV plaintext command (matching `controller.py::_build_miot_tlv`).
  ///
  /// Layout:
  /// `[total_len:1B][0x20:1B][seq:1B][0x00:1B][opcode:1B][0x01:1B][siid:1B][piid:2B LE][tl:2B LE][value:NB]`
  /// `tl = (type_id << 12) | byte_length`, `type_id = 1` (UINT8) or `5` (UINT32).
  static Uint8List buildMiotTlv({
    required int seq,
    required int siid,
    required int piid,
    int? value,
  }) {
    final int opcode;
    final int typeId;
    final List<int> valueBytes;

    if (value != null) {
      opcode = 0x00; // SET
      if (value >= 0 && value <= 0xFF) {
        typeId = 1; // UINT8
        valueBytes = [value & 0xFF];
      } else {
        typeId = 5; // UINT32 LE
        valueBytes = [
          value & 0xFF,
          (value >> 8) & 0xFF,
          (value >> 16) & 0xFF,
          (value >> 24) & 0xFF,
        ];
      }
    } else {
      opcode = 0x02; // GET
      typeId = 1;
      valueBytes = [0x00];
    }

    final byteLen = valueBytes.length;
    final tl = (typeId << 12) | byteLen;
    final totalLen = 11 + byteLen;

    return Uint8List.fromList([
      totalLen & 0xFF,
      0x20,
      seq & 0xFF,
      0x00,
      opcode,
      0x01,
      siid & 0xFF,
      piid & 0xFF,
      (piid >> 8) & 0xFF,
      tl & 0xFF,
      (tl >> 8) & 0xFF,
      ...valueBytes,
    ]);
  }

  /// Parses decrypted MiOT plaintext frame from `CHAR_CMD_RECV`.
  static DecodedMiotFrame? parseMiotFrame(Uint8List pt) {
    if (pt.length < 8) return null;
    final seq = pt[2] & 0xFF;
    final opcode = pt[4] & 0xFF;
    final siid = pt[6] & 0xFF;
    final piid = pt.length > 8
        ? (pt[7] & 0xFF) | ((pt[8] & 0xFF) << 8)
        : (pt[7] & 0xFF);
    final errCode = pt.length > 10 ? ((pt[9] & 0xFF) | ((pt[10] & 0xFF) << 8)) : 0;

    int? intValue;
    if (opcode == 0x03 && errCode == 0 && pt.length >= 14) {
      final vLen = pt[11] & 0xFF;
      if (vLen >= 4 && pt.length >= 17) {
        intValue = (pt[13] & 0xFF) |
            ((pt[14] & 0xFF) << 8) |
            ((pt[15] & 0xFF) << 16) |
            ((pt[16] & 0xFF) << 24);
      } else {
        intValue = pt[13] & 0xFF;
      }
    } else if (opcode == 0x04) {
      // Push frame or SET result
      if (piid == piidC1C2Protocol || piid == piidC3AProtocol) {
        if (pt.length >= 16) {
          intValue = (pt[12] & 0xFF) |
              ((pt[13] & 0xFF) << 8) |
              ((pt[14] & 0xFF) << 16) |
              ((pt[15] & 0xFF) << 24);
        }
      } else if (pt.length >= 14) {
        final vLen = pt[11] & 0xFF;
        if (vLen >= 4 && pt.length >= 17) {
          intValue = (pt[13] & 0xFF) |
              ((pt[14] & 0xFF) << 8) |
              ((pt[15] & 0xFF) << 16) |
              ((pt[16] & 0xFF) << 24);
        } else {
          intValue = pt[13] & 0xFF;
        }
      }
    }

    return DecodedMiotFrame(
      seq: seq,
      opcode: opcode,
      siid: siid,
      piid: piid,
      errorCode: errCode,
      intValue: intValue,
      plaintext: pt,
    );
  }

  /// Decodes PIID 1..4 native CUKTECH 10 Ultra telemetry (`state_protocol_v2.py::RawPortData`).
  ///
  /// Plaintext must be >= 12 bytes; last 4 bytes are `[in_use/status_raw, code, current*10, voltage*10]`.
  static DecodedPortTelemetry? decodePortTelemetry(
    int portId,
    Uint8List plaintext, {
    int? hwProtocol,
  }) {
    if (plaintext.length < 12) return null;
    final off = plaintext.length - 4;
    final statusRaw = plaintext[off] & 0xFF;
    final code = plaintext[off + 1] & 0xFF;
    final currentRaw = plaintext[off + 2] & 0xFF;
    final voltageRaw = plaintext[off + 3] & 0xFF;

    final inUse = statusRaw != 0;
    final voltage = (voltageRaw / 10.0);
    final current = (currentRaw / 10.0);
    final power = ((voltage * current) * 10).round() / 10.0;
    final isActive = inUse || voltage > 0 || current > 0;

    final String protocol;
    if (!isActive) {
      protocol = 'idle';
    } else {
      final protoNum = _estimateProtocolNumber(portId, voltage, hwProtocol);
      protocol = mijiaProtocolNames[protoNum] ?? 'PD';
    }

    return DecodedPortTelemetry(
      voltage: (voltage * 10).round() / 10.0,
      current: (current * 10).round() / 10.0,
      power: power,
      active: isActive,
      statusRaw: statusRaw,
      code: code,
      protocol: protocol,
    );
  }

  static int _estimateProtocolNumber(int piid, double voltage, int? hwProtocol) {
    if (hwProtocol != null && hwProtocol > 0) {
      if (hwProtocol <= 10) return hwProtocol;
      if (hwProtocol == 0x70) return 3; // QC
      if (hwProtocol == 0x80) return 7; // PD
    }
    return _fallbackByVoltage(piid, voltage);
  }

  static int _fallbackByVoltage(int piid, double voltage) {
    if (piid == 4) {
      return voltage > 5.5 ? 3 : 1;
    }
    if (piid == 3) {
      if (voltage >= 15.0) return 7;
      return voltage >= 8.5 ? 3 : 1;
    }
    if (voltage <= 5.5) return 1;
    for (final v in pdFixedVoltages) {
      if ((voltage - v).abs() < 0.25) return 7; // PD Fixed
    }
    return 8; // PD PPS
  }

  /// Decodes PIID 17/18 uint32: `[hi_proto][hi_power_w][lo_proto][lo_power_w]`.
  static Map<int, PdoPortCapability> decodePdoCaps(
    int value,
    int highPortPiid,
    int lowPortPiid,
  ) {
    final highHalf = (value >> 16) & 0xFFFF;
    final lowHalf = value & 0xFFFF;
    PdoPortCapability parseHalf(int half) {
      final proto = (half >> 8) & 0xFF;
      final power = half & 0xFF;
      return PdoPortCapability(
        protoCode: proto > 0 ? proto : null,
        powerW: power > 0 ? power : null,
      );
    }

    return {
      highPortPiid: parseHalf(highHalf),
      lowPortPiid: parseHalf(lowHalf),
    };
  }
}
