import 'package:sqflite/sqflite.dart';

import '../../core/constants.dart';
import '../../core/time_utils.dart';
import '../../data/db/app_database.dart';

/// 设置页展示的调度配置快照。
class InterruptSettingsSnapshot {
  const InterruptSettingsSnapshot({
    required this.dailyBudget,
    required this.usedToday,
    required this.remainingToday,
    required this.schedulerEnabled,
    required this.nextResetAt,
  });

  final int dailyBudget;
  final int usedToday;
  final int remainingToday;
  final bool schedulerEnabled;
  final DateTime nextResetAt;
}

/// 4.4.2～4.4.3：管理每日主动打扰预算，只有 L2 会调用 consume。
class BudgetManager {
  BudgetManager(this._database);

  final AppDatabase _database;

  Future<int> configuredBudget() async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['daily_interrupt_budget'],
      limit: 1,
    );
    return rows.isEmpty
        ? defaultDailyInterruptBudget
        : int.tryParse(rows.first['value']! as String) ??
              defaultDailyInterruptBudget;
  }

  Future<int> usedToday({DateTime? now}) async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_usedKey(now ?? DateTime.now())],
      limit: 1,
    );
    return rows.isEmpty ? 0 : int.tryParse(rows.first['value']! as String) ?? 0;
  }

  Future<int> remainingToday({DateTime? now}) async {
    final budget = await configuredBudget();
    final used = await usedToday(now: now);
    return (budget - used).clamp(0, budget);
  }

  Future<bool> canUseActiveInterrupt({DateTime? now}) async {
    return await remainingToday(now: now) > 0;
  }

  /// 原子占用一次 L2 预算，避免并发状态刷新重复消耗。
  Future<bool> consumeActiveInterrupt({DateTime? now}) async {
    final db = await _database.database;
    final effectiveNow = now ?? DateTime.now();
    final key = _usedKey(effectiveNow);
    final budget = await configuredBudget();
    return db.transaction((transaction) async {
      final rows = await transaction.query(
        'settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      final used = rows.isEmpty
          ? 0
          : int.tryParse(rows.first['value']! as String) ?? 0;
      if (used >= budget) {
        return false;
      }
      await transaction.insert('settings', {
        'key': key,
        'value': '${used + 1}',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });
  }

  Future<DateTime> nextResetAt({DateTime? now}) async {
    return nextLocalMidnight(now ?? DateTime.now());
  }

  Future<InterruptSettingsSnapshot> loadSettings({DateTime? now}) async {
    final effectiveNow = now ?? DateTime.now();
    return InterruptSettingsSnapshot(
      dailyBudget: await configuredBudget(),
      usedToday: await usedToday(now: effectiveNow),
      remainingToday: await remainingToday(now: effectiveNow),
      schedulerEnabled: await schedulerEnabled(),
      nextResetAt: await nextResetAt(now: effectiveNow),
    );
  }

  /// 调度总开关。关闭后所有自动判断返回 L0，用户主动交互仍可按 L3 记录。
  Future<bool> schedulerEnabled() async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['scheduler_enabled'],
      limit: 1,
    );
    if (rows.isEmpty) {
      return true;
    }
    return (rows.first['value']! as String) != 'false';
  }

  /// 修改每日预算。下一次首页刷新会立即读取新值，无需重启应用。
  Future<void> setDailyBudget(int value) async {
    final normalized = value.clamp(0, 10);
    final db = await _database.database;
    await db.insert('settings', {
      'key': 'daily_interrupt_budget',
      'value': '$normalized',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> setSchedulerEnabled(bool value) async {
    final db = await _database.database;
    await db.insert('settings', {
      'key': 'scheduler_enabled',
      'value': '$value',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  String _usedKey(DateTime now) => 'interrupt_budget_used_${localDayKey(now)}';
}


///代码完成了 主动打扰预算的配置、查询、消耗、每日统计、调度开关控制和设置页快照组装，
///是调度系统中控制“每天最多主动打扰几次”的核心服务。

