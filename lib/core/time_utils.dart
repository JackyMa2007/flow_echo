/// 返回本地时区当天 00:00。
///
/// 每日打扰预算必须按本地日期重置，不能直接使用 UTC 日期。
DateTime localDayStart(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// 生成稳定的本地日期键，例如 `2026-12-02`。
String localDayKey(DateTime value) {
  final start = localDayStart(value);
  final month = start.month.toString().padLeft(2, '0');
  final day = start.day.toString().padLeft(2, '0');
  return '${start.year}-$month-$day';
}

/// 下一个本地 00:00，用于向用户解释预算何时恢复。
DateTime nextLocalMidnight(DateTime value) {
  final start = localDayStart(value);
  return start.add(const Duration(days: 1));
}
