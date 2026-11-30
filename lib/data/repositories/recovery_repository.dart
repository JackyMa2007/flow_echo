import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/recovery_activity.dart';
import '../db/app_database.dart';

/// 保存恢复尝试的开始、完成和成功失败结果。
class RecoveryRepository {
  RecoveryRepository(this._database);

  final AppDatabase _database;
  final Uuid _uuid = const Uuid();

  Future<String> startAttempt({
    required String activityId,
    required DateTime startedAt,
    required double beforeScore,
  }) async {
    final db = await _database.database;
    final id = _uuid.v4();
    await db.insert('recovery_attempt', {
      'id': id,
      'activity_id': activityId,
      'started_at': startedAt.millisecondsSinceEpoch,
      'before_score': beforeScore,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return id;
  }

  Future<void> completeAttempt({
    required String attemptId,
    required DateTime completedAt,
    required double afterScore,
    required bool succeeded,
  }) async {
    final db = await _database.database;
    await db.update(
      'recovery_attempt',
      {
        'completed_at': completedAt.millisecondsSinceEpoch,
        'after_score': afterScore,
        'succeeded': succeeded ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [attemptId],
    );
  }

  Future<Map<String, RecoveryActivityStats>> statsByActivity({
    DateTime? from,
  }) async {
    final db = await _database.database;
    final rows = await db.rawQuery('''
      SELECT activity_id,
             SUM(CASE WHEN succeeded = 1 THEN 1 ELSE 0 END) AS success_count,
             SUM(CASE WHEN succeeded = 0 THEN 1 ELSE 0 END) AS failure_count
      FROM recovery_attempt
      WHERE succeeded IS NOT NULL
        ${from == null ? '' : 'AND started_at >= ?'}
      GROUP BY activity_id
      ''', from == null ? null : [from.millisecondsSinceEpoch]);
    return {
      for (final row in rows)
        row['activity_id']! as String: RecoveryActivityStats(
          successCount: (row['success_count'] as num?)?.toInt() ?? 0,
          failureCount: (row['failure_count'] as num?)?.toInt() ?? 0,
        ),
    };
  }
}

// 总结：恢复记录仓库负责开始一次活动、写入完成结果，并按活动聚合成功失败次数。
