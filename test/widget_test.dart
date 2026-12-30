import 'dart:typed_data';

import 'package:cuktech_ultra_app/models/charger_models.dart';
import 'package:cuktech_ultra_app/protocol/cuktech_protocol.dart';
import 'package:cuktech_ultra_app/protocol/miot_crypto.dart';
import 'package:cuktech_ultra_app/services/energy_storage_service.dart';
import 'package:cuktech_ultra_app/services/xiaomi_cloud_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MiotCrypto', () {
    test('HKDF + AES-128-CCM round-trip matches MiOT framing', () {
      final token = MiotCrypto.hexToBytes('00112233445566778899aabb');
      final appRand = MiotCrypto.hexToBytes('0102030405060708090a0b0c0d0e0f10');
      final devRand = MiotCrypto.hexToBytes('100f0e0d0c0b0a090807060504030201');

      final keys = MiotCrypto.deriveSessionKeys(
        token: token,
        appRandom: appRand,
        devRandom: devRand,
      );
      expect(keys.devKey.length, 16);
      expect(keys.appKey.length, 16);
      expect(keys.devIv.length, 4);
      expect(keys.appIv.length, 4);

      final tlv = CuktechProtocol.buildMiotTlv(seq: 1, siid: 2, piid: 16, value: 0x0F);
      final nonce = MiotCrypto.buildNonce(keys.appIv, 0);
      final ct = MiotCrypto.aesCcmEncrypt(
        key: keys.appKey,
        nonce: nonce,
        plaintext: tlv,
        tagLen: 4,
      );
      expect(ct.length, tlv.length + 4);

      final pt = MiotCrypto.aesCcmDecrypt(
        key: keys.appKey,
        nonce: nonce,
        ciphertextWithTag: ct,
        tagLen: 4,
      );
      expect(pt, orderedEquals(tlv));

      // Tampering must fail authentication tag check
      final tampered = Uint8List.fromList(ct);
      tampered[0] ^= 0xFF;
      expect(
        () => MiotCrypto.aesCcmDecrypt(
          key: keys.appKey,
          nonce: nonce,
          ciphertextWithTag: tampered,
          tagLen: 4,
        ),
        throwsFormatException,
      );
    });

    test('RC4-drop[1024] round-trip is symmetric', () {
      final key = MiotCrypto.hexToBytes('00112233445566778899aabbccddeeff');
      final plain = Uint8List.fromList('{"did":"blt.123"}'.codeUnits);
      final enc = MiotCrypto.rc4Drop1024(key, plain);
      expect(enc, isNot(orderedEquals(plain)));
      final dec = MiotCrypto.rc4Drop1024(key, enc);
      expect(dec, orderedEquals(plain));
    });
  });

  group('CuktechProtocol', () {
    test('parses 0xFE95 advertisement with Product ID 0x660E and LE MAC', () {
      // frameCtrl=0x5830 (hasMac bit 0x0010 set), productId=0x660E, counter=0x04, MAC=AA:BB:CC:DD:EE:FF (LE)
      final advBytes = [
        0x30, 0x58, // frameCtrl
        0x0E, 0x66, // productId 0x660E
        0x04, // counter
        0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, // reversed MAC
      ];
      final parsed = CuktechProtocol.parseFe95Advertisement(advBytes);
      expect(parsed, isNotNull);
      expect(parsed!.isCuktech10Ultra, isTrue);
      expect(parsed.productId, 0x660E);
      expect(parsed.embeddedMac, 'AA:BB:CC:DD:EE:FF');
    });

    test('decodes native port telemetry for C1/C2/C3/A', () {
      // Simulated push frame matching charger_sim.py:
      // [16, 0x20, 0, 0, 0x04, 0x01, 2, piid, 0, 0, 0, 0] + [in_use, code, A*10, V*10]
      final c1Plain = Uint8List.fromList([
        16, 0x20, 0x00, 0x00, 0x04, 0x01, 2, 1, 0, 0, 0, 0,
        1, 0x07, 18, 200, // 1.8A, 20.0V -> 36.0W
      ]);
      final d1 = CuktechProtocol.decodePortTelemetry(1, c1Plain, hwProtocol: 7);
      expect(d1, isNotNull);
      expect(d1!.voltage, 20.0);
      expect(d1.current, 1.8);
      expect(d1.power, 36.0);
      expect(d1.protocol, 'PD Fixed');
      expect(d1.active, isTrue);

      final c2Plain = Uint8List.fromList([
        16, 0x20, 0x00, 0x00, 0x04, 0x01, 2, 2, 0, 0, 0, 0,
        1, 0x08, 20, 90, // 2.0A, 9.0V -> 18.0W
      ]);
      final d2 = CuktechProtocol.decodePortTelemetry(2, c2Plain, hwProtocol: 8);
      expect(d2!.power, 18.0);
      expect(d2.protocol, 'PD PPS');

      final c3Plain = Uint8List.fromList([
        16, 0x20, 0x00, 0x00, 0x04, 0x01, 2, 3, 0, 0, 0, 0,
        1, 0x0A, 7, 90, // 0.7A, 9.0V -> 6.3W
      ]);
      final d3 = CuktechProtocol.decodePortTelemetry(3, c3Plain, hwProtocol: 10);
      expect(d3!.power, 6.3);
      expect(d3.protocol, 'UFCS');
    });

    test('builds MiOT TLV GET and SET uint8/uint32 packets accurately', () {
      final getTlv = CuktechProtocol.buildMiotTlv(seq: 5, siid: 2, piid: 16);
      expect(getTlv, orderedEquals([12, 0x20, 5, 0, 0x02, 1, 2, 16, 0, 1, 0x10, 0]));

      final setU32 = CuktechProtocol.buildMiotTlv(
        seq: 6,
        siid: 2,
        piid: 21,
        value: 0x03030F0F,
      );
      expect(
        setU32,
        orderedEquals([15, 0x20, 6, 0, 0x00, 1, 2, 21, 0, 4, 0x50, 0x0F, 0x0F, 0x03, 0x03]),
      );
    });

    test('ProtocolSwitches PIID 21 bitmask encodes and decodes cleanly', () {
      const sw = ProtocolSwitches(
        c1Pd: true,
        c1Pps: false,
        c1Ufcs: true,
        c2Pd: true,
        c2Pps: true,
        c2Ufcs: false,
        c3Ufcs: true,
        c3Scp: false,
        aUfcs: false,
        aScp: true,
      );
      final encoded = sw.toPiid21();
      final decoded = ProtocolSwitches.fromPiid21(encoded);
      expect(decoded.c1Pd, isTrue);
      expect(decoded.c1Pps, isFalse);
      expect(decoded.c1Ufcs, isTrue);
      expect(decoded.c2Pd, isTrue);
      expect(decoded.c2Pps, isTrue);
      expect(decoded.c2Ufcs, isFalse);
      expect(decoded.c3Ufcs, isTrue);
      expect(decoded.c3Scp, isFalse);
      expect(decoded.aUfcs, isFalse);
      expect(decoded.aScp, isTrue);
    });
  });

  group('Energy & Token Import', () {
    test('TrapezoidalEnergyIntegrator computes exact Wh for steady load', () {
      final integ = TrapezoidalEnergyIntegrator();
      // 36W for 10 seconds -> 36 * (10 / 3600) = 0.1 Wh
      integ.update(voltage: 20.0, current: 1.8, timestampMs: 1000000);
      final delta = integ.update(voltage: 20.0, current: 1.8, timestampMs: 1010000);
      expect(delta, closeTo(0.1, 1e-6));
      expect(integ.sessionWh, closeTo(0.1, 1e-6));
      expect(integ.avgVoltage, closeTo(20.0, 1e-6));
    });

    test('XiaomiCloudService parses token extractor JSON', () {
      const sampleJson = '''
      [
        {
          "server": "cn",
          "homes": [
            {
              "devices": [
                {
                  "name": "CUKTECH 10 Ultra",
                  "did": "blt.3.abc",
                  "mac": "AA:BB:CC:11:22:33",
                  "token": "00112233445566778899aabb",
                  "model": "njcuk.fitting.ad1204",
                  "BLE_DATA": {"beaconkey": "00112233445566778899aabbccddeeff"}
                }
              ]
            }
          ]
        }
      ]
      ''';
      final creds = XiaomiCloudService.parseImportedJsonOrText(sampleJson);
      expect(creds.length, 1);
      expect(creds.first.normalizedMac, 'AA:BB:CC:11:22:33');
      expect(creds.first.hasValidToken, isTrue);
      expect(creds.first.bleKeyHex, '00112233445566778899aabbccddeeff');
    });
  });
}
