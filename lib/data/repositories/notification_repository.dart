import 'package:sqflite/sqflite.dart';

import '../../domain/models/notification_decision.dart';
import '../db/app_database.dart';

/// 提醒决策数据仓库
/// 封装notification_decision表操作：保存提醒决策、按时间区间查询提醒记录
class NotificationRepository {
  NotificationRepository(this._database);
  final AppDatabase _database;

  /// 保存一条提醒决策记录，主键冲突时覆盖旧记录
  Future<void> saveDecision(NotificationDecision decision) async {
    final db = await _database.database;
    await db.insert(
      'notification_decision',
      decision.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<NotificationDecision?> findById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'notification_decision',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return NotificationDecision.fromMap(rows.first);
  }

  /// 查询起止时间范围内所有提醒决策，按时间倒序返回
  Future<List<NotificationDecision>> decisionsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final db = await _database.database;
    final rows = await db.query(
      'notification_decision',
      where: 'created_at >= ? AND created_at <= ?',
      whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
      orderBy: 'created_at DESC',
    );
    return rows.map(NotificationDecision.fromMap).toList(growable: false);
  }

  /// 返回最近一条决策，首页可用它恢复“刚才是否提醒/入队”的状态。
  Future<NotificationDecision?> latestDecision() async {
    final db = await _database.database;
    final rows = await db.query(
      'notification_decision',
      orderBy: 'created_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : NotificationDecision.fromMap(rows.first);
  }

  /// 4.4.4：读取仍等待自然间隙投递的提醒。
  Future<List<NotificationDecision>> queuedDecisions() async {
    final db = await _database.database;
    final rows = await db.query(
      'notification_decision',
      where: 'queued = 1 AND delivered_at IS NULL',
      orderBy: 'created_at ASC',
    );
    return rows.map(NotificationDecision.fromMap).toList(growable: false);
  }

  /// 投递一条排队提醒，同时从延迟队列移除。
  Future<void> markDelivered(String id, {DateTime? deliveredAt}) async {
    final db = await _database.database;
    await db.update(
      'notification_decision',
      {
        'queued': 0,
        'delivered_at': (deliveredAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 队列中未胜出的记录不直接打扰用户，但保留在周回顾素材中。
  Future<void> markMerged(String id, {required String note}) async {
    final db = await _database.database;
    final decision = await findById(id);
    if (decision == null) {
      return;
    }
    await db.update(
      'notification_decision',
      {'queued': 0, 'reason': '${decision.reason}；$note'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> clearQueue() async {
    final db = await _database.database;
    await db.update('notification_decision', {
      'queued': 0,
    }, where: 'queued = 1');
  }
}

///负责提醒决策表的写入和时间段查询，用来管控每日提醒额度、查看历史提醒。
