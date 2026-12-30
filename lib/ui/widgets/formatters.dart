String formatCommaDecimal(double value, {int decimals = 1}) {
  return value.toStringAsFixed(decimals).replaceAll('.', ',');
}

String formatCountdownText(int remainingSeconds, int configuredMinutes) {
  if (remainingSeconds <= 0 && configuredMinutes <= 0) {
    return 'Hẹn giờ';
  }
  final secs = remainingSeconds > 0 ? remainingSeconds : configuredMinutes * 60;
  final h = secs ~/ 3600;
  final m = (secs % 3600) ~/ 60;
  final s = secs % 60;
  if (h > 0) {
    if (s == 0 && remainingSeconds == configuredMinutes * 60) {
      return 'Tắt sau $h giờ $m phút';
    }
    return 'Tắt sau ${h}g ${m.toString().padLeft(2, '0')}p ${s.toString().padLeft(2, '0')}s';
  }
  if (m > 0) {
    return 'Tắt sau $m phút ${s.toString().padLeft(2, '0')}s';
  }
  return 'Tắt sau ${s}s';
}

String formatDurationShort(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0) return '${h}g ${m}p';
  if (m > 0) return '${m}p ${s}s';
  return '${s}s';
}

String formatClockTime(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

String formatDateShort(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final dd = dt.day.toString().padLeft(2, '0');
  final mm = dt.month.toString().padLeft(2, '0');
  return '$dd/$mm ${formatClockTime(epochMs)}';
}
