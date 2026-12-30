import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/charger_models.dart';

/// Trapezoidal Wh energy integrator matching `energy.py::AdaptiveEnergyIntegrator`.
class TrapezoidalEnergyIntegrator {
  static const double maxGapSec = 30.0;

  double totalWh = 0.0;
  double sessionWh = 0.0;
  double peakPowerW = 0.0;
  double weightedVoltageSum = 0.0;
  double weightedCurrentSum = 0.0;
  double totalWeightSec = 0.0;
  double? _lastPowerW;
  int? _lastTimestampMs;

  void resetSession() {
    sessionWh = 0.0;
    peakPowerW = 0.0;
    weightedVoltageSum = 0.0;
    weightedCurrentSum = 0.0;
    totalWeightSec = 0.0;
    _lastPowerW = null;
    _lastTimestampMs = null;
  }

  /// Integrates energy delta in Wh since last sample and returns incremental Wh added.
  double update({
    required double voltage,
    required double current,
    required int timestampMs,
  }) {
    final power = max(0.0, voltage * current);
    if (power > peakPowerW) peakPowerW = power;

    if (_lastTimestampMs == null || _lastPowerW == null) {
      _lastTimestampMs = timestampMs;
      _lastPowerW = power;
      return 0.0;
    }

    final dtSec = (timestampMs - _lastTimestampMs!) / 1000.0;
    if (dtSec <= 0 || dtSec > maxGapSec) {
      _lastTimestampMs = timestampMs;
      _lastPowerW = power;
      return 0.0;
    }

    final deltaWh = ((_lastPowerW! + power) / 2.0) * (dtSec / 3600.0);
    totalWh += deltaWh;
    sessionWh += deltaWh;
    weightedVoltageSum += voltage * dtSec;
    weightedCurrentSum += current * dtSec;
    totalWeightSec += dtSec;

    _lastTimestampMs = timestampMs;
    _lastPowerW = power;
    return deltaWh;
  }

  double get avgVoltage =>
      totalWeightSec > 0 ? weightedVoltageSum / totalWeightSec : 0.0;
  double get avgCurrent =>
      totalWeightSec > 0 ? weightedCurrentSum / totalWeightSec : 0.0;
}

/// Persistent SQLite history store for charging sessions, 365-day daily Wh heatmap,
/// and CSV export.
class EnergyStorageService {
  Database? _db;

  Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'cuktech_ultra_history.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE charge_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            device_id TEXT NOT NULL,
            port_id INTEGER NOT NULL,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER,
            energy_wh REAL NOT NULL,
            peak_power_w REAL NOT NULL,
            avg_voltage_v REAL NOT NULL,
            avg_current_a REAL NOT NULL,
            protocol TEXT NOT NULL,
            end_reason TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE daily_energy (
            date_key TEXT PRIMARY KEY,
            energy_wh REAL NOT NULL,
            session_count INTEGER NOT NULL,
            peak_power_w REAL NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<int> insertSession(ChargingSessionRecord record) async {
    final db = await _getDb();
    return db.insert('charge_sessions', record.toMap());
  }

  Future<void> updateSession(ChargingSessionRecord record) async {
    if (record.id == null) return;
    final db = await _getDb();
    await db.update(
      'charge_sessions',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  Future<List<ChargingSessionRecord>> getRecentSessions({int limit = 200}) async {
    final db = await _getDb();
    final rows = await db.query(
      'charge_sessions',
      orderBy: 'start_ms DESC',
      limit: limit,
    );
    return rows.map(ChargingSessionRecord.fromMap).toList();
  }

  Future<void> addDailyDelta({
    required String dateKey,
    required double deltaWh,
    required double currentPowerW,
    int incrementSessionCount = 0,
  }) async {
    final db = await _getDb();
    final existing = await db.query(
      'daily_energy',
      where: 'date_key = ?',
      whereArgs: [dateKey],
    );
    if (existing.isEmpty) {
      await db.insert('daily_energy', {
        'date_key': dateKey,
        'energy_wh': max(0.0, deltaWh),
        'session_count': incrementSessionCount,
        'peak_power_w': currentPowerW,
      });
    } else {
      final row = existing.first;
      final prevWh = (row['energy_wh'] as num).toDouble();
      final prevCount = row['session_count'] as int;
      final prevPeak = (row['peak_power_w'] as num).toDouble();
      await db.update(
        'daily_energy',
        {
          'energy_wh': prevWh + max(0.0, deltaWh),
          'session_count': prevCount + incrementSessionCount,
          'peak_power_w': max(prevPeak, currentPowerW),
        },
        where: 'date_key = ?',
        whereArgs: [dateKey],
      );
    }
  }

  Future<List<DailyEnergyStat>> getDailyHeatmap({int days = 365}) async {
    final db = await _getDb();
    final rows = await db.query(
      'daily_energy',
      orderBy: 'date_key DESC',
      limit: days,
    );
    return rows.map(DailyEnergyStat.fromMap).toList();
  }

  Future<void> clearCompletedSessions() async {
    final db = await _getDb();
    await db.delete('charge_sessions', where: 'end_ms IS NOT NULL');
  }

  Future<void> clearAllHistory() async {
    final db = await _getDb();
    await db.delete('charge_sessions');
    await db.delete('daily_energy');
  }

  Future<void> seedDemoHistoryIfEmpty() async {
    final existing = await getRecentSessions(limit: 1);
    if (existing.isNotEmpty) return;
    final now = DateTime.now();

    final samples = <ChargingSessionRecord>[
      ChargingSessionRecord(
        deviceId: 'demo',
        portId: 1,
        startMs: now.subtract(const Duration(hours: 3, minutes: 20)).millisecondsSinceEpoch,
        endMs: now.subtract(const Duration(hours: 2, minutes: 5)).millisecondsSinceEpoch,
        energyWh: 46.8,
        peakPowerW: 94.2,
        avgVoltageV: 20.0,
        avgCurrentA: 2.9,
        protocol: 'PD Fixed',
        endReason: 'full',
      ),
      ChargingSessionRecord(
        deviceId: 'demo',
        portId: 2,
        startMs: now.subtract(const Duration(hours: 5, minutes: 45)).millisecondsSinceEpoch,
        endMs: now.subtract(const Duration(hours: 4, minutes: 10)).millisecondsSinceEpoch,
        energyWh: 24.3,
        peakPowerW: 44.5,
        avgVoltageV: 9.2,
        avgCurrentA: 3.1,
        protocol: 'PD PPS',
        endReason: 'unplug',
      ),
      ChargingSessionRecord(
        deviceId: 'demo',
        portId: 3,
        startMs: now.subtract(const Duration(days: 1, hours: 2)).millisecondsSinceEpoch,
        endMs: now.subtract(const Duration(days: 1, hours: 1)).millisecondsSinceEpoch,
        energyWh: 18.7,
        peakPowerW: 32.4,
        avgVoltageV: 11.0,
        avgCurrentA: 2.2,
        protocol: 'UFCS',
        endReason: 'limit_wh',
      ),
      ChargingSessionRecord(
        deviceId: 'demo',
        portId: 4,
        startMs: now.subtract(const Duration(days: 2, hours: 4)).millisecondsSinceEpoch,
        endMs: now.subtract(const Duration(days: 2, hours: 2, minutes: 30)).millisecondsSinceEpoch,
        energyWh: 11.2,
        peakPowerW: 18.0,
        avgVoltageV: 9.0,
        avgCurrentA: 1.5,
        protocol: 'QC',
        endReason: 'unplug',
      ),
    ];

    for (final s in samples) {
      await insertSession(s);
    }

    // Seed 90 days of heatmap data for a vibrant GitHub-style energy calendar
    final rnd = Random(42);
    for (var i = 0; i < 90; i++) {
      final d = now.subtract(Duration(days: i));
      final key = formatDateKey(d);
      final activeDay = i == 0 || rnd.nextDouble() > 0.22;
      if (!activeDay) continue;
      final wh = i == 0 ? 71.1 : (8.0 + rnd.nextDouble() * 115.0);
      final count = 1 + rnd.nextInt(4);
      final peak = 18.0 + rnd.nextDouble() * 98.0;
      await addDailyDelta(
        dateKey: key,
        deltaWh: double.parse(wh.toStringAsFixed(2)),
        currentPowerW: double.parse(peak.toStringAsFixed(1)),
        incrementSessionCount: count,
      );
    }
  }

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String buildCsvExport(List<ChargingSessionRecord> sessions) {
    final sb = StringBuffer();
    sb.writeln('ID,Port,StartTime,EndTime,DurationSec,EnergyWh,PeakW,AvgV,AvgA,Protocol,EndReason');
    for (final s in sessions) {
      final start = DateTime.fromMillisecondsSinceEpoch(s.startMs).toIso8601String();
      final end = s.endMs != null
          ? DateTime.fromMillisecondsSinceEpoch(s.endMs!).toIso8601String()
          : 'ACTIVE';
      sb.writeln(
        '${s.id ?? ""},${s.port.shortLabel},$start,$end,${s.duration.inSeconds},'
        '${s.energyWh.toStringAsFixed(3)},${s.peakPowerW.toStringAsFixed(1)},'
        '${s.avgVoltageV.toStringAsFixed(2)},${s.avgCurrentA.toStringAsFixed(2)},'
        '"${s.protocol}",${s.endReason}',
      );
    }
    return sb.toString();
  }
}
