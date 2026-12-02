import 'package:sqflite/sqflite.dart';

import '../../core/constants.dart';
import '../../core/time_utils.dart';
import '../../domain/models/study_segment.dart';
import '../../domain/models/weekly_review.dart';
import '../db/app_database.dart';

/// 4.4.9～4.4.10：聚合最近 7 天数据并生成固定三条结论和一条微尝试。
///
/// 所有 SQL 都集中在这里，页面只消费 WeeklyReviewData，不重复计算统计值。
class WeeklyReviewRepository {
  WeeklyReviewRepository(this._database);

  final AppDatabase _database;

  Future<WeeklyReviewData> buildWeeklyReview(
    DateTime now, {
    Map<String, String> recoveryActivityNames = const {},
  }) async {
    final db = await _database.database;
    final from = localDayStart(now)
        .subtract(const Duration(days: weeklyReviewDays - 1));
    final to = now;
    final fromMs = from.millisecondsSinceEpoch;
    final toMs = to.millisecondsSinceEpoch;

    // 覆盖天数取四类业务数据中出现过的本地日期并集。
    // 日期去重放在 Dart 中完成，始终使用项目统一的 localDayKey，
    // 避免不同 SQLite 构建对 localtime 的处理产生时区差异。
    final dataDays = <String>{};
    for (final source in const [
      ('state_snapshot', 'calculated_at'),
      ('study_segment', 'started_at'),
      ('recovery_attempt', 'started_at'),
      ('notification_decision', 'created_at'),
    ]) {
      final rows = await db.query(
        source.$1,
        columns: [source.$2],
        where: '${source.$2} BETWEEN ? AND ?',
        whereArgs: [fromMs, toMs],
      );
      for (final row in rows) {
        final milliseconds = row[source.$2]! as int;
        dataDays.add(
          localDayKey(DateTime.fromMillisecondsSinceEpoch(milliseconds)),
        );
      }
    }
    final dataDayCount = dataDays.length;

    final segmentRows = await db.query(
      'study_segment',
      where: 'started_at >= ? AND started_at <= ?',
      whereArgs: [fromMs, toMs],
      orderBy: 'started_at ASC',
    );
    final segments = segmentRows
        .map(StudySegment.fromMap)
        .where(
          (segment) =>
              segment.scene == SceneType.study ||
              segment.scene == SceneType.classSession,
        )
        .toList(growable: false);

    final segmentCounts = <Quadrant, int>{
      for (final quadrant in Quadrant.values) quadrant: 0,
    };
    final periodCounts = <String, int>{};
    for (final segment in segments) {
      final quadrant = _segmentQuadrant(segment);
      segmentCounts[quadrant] = (segmentCounts[quadrant] ?? 0) + 1;
      if (quadrant == Quadrant.flow) {
        final period = _periodLabel(segment.startedAt.hour);
        periodCounts[period] = (periodCounts[period] ?? 0) + 1;
      }
    }

    final sessionRows = await db.query(
      'scene_session',
      where: "scene IN ('study', 'classSession') AND started_at <= ?",
      whereArgs: [toMs],
    );
    var totalStudyMinutes = 0;
    for (final row in sessionRows) {
      final startedAt = DateTime.fromMillisecondsSinceEpoch(
        row['started_at']! as int,
      );
      final rawEnd = row['ended_at'] as int?;
      final endedAt = rawEnd == null
          ? to
          : DateTime.fromMillisecondsSinceEpoch(rawEnd);
      final overlapStart = startedAt.isBefore(from) ? from : startedAt;
      final overlapEnd = endedAt.isAfter(to) ? to : endedAt;
      if (overlapEnd.isAfter(overlapStart)) {
        totalStudyMinutes += overlapEnd.difference(overlapStart).inMinutes;
      }
    }

    final correctionRows = await db.rawQuery(
      '''
      SELECT COUNT(*) AS correction_count
      FROM correction
      WHERE created_at BETWEEN ? AND ? AND undone_at IS NULL
      ''',
      [fromMs, toMs],
    );
    final correctionCount =
        (correctionRows.first['correction_count'] as int?) ?? 0;

    final notificationRows = await db.rawQuery(
      '''
      SELECT
        SUM(
          CASE WHEN level = 'l2' AND delivered_at IS NOT NULL THEN 1 ELSE 0 END
        ) AS active_count
      FROM notification_decision
      WHERE created_at BETWEEN ? AND ?
      ''',
      [fromMs, toMs],
    );
    final activeInterruptCount =
        (notificationRows.first['active_count'] as num?)?.toInt() ?? 0;

    final budget = await _dailyBudget(db);
    final budgetCapacity = budget * (dataDayCount == 0 ? 1 : dataDayCount);
    final budgetUsageRate = budgetCapacity == 0
        ? 0.0
        : (activeInterruptCount / budgetCapacity).clamp(0.0, 1.0).toDouble();

    final recoveryRows = await db.rawQuery(
      '''
      SELECT activity_id,
             COUNT(*) AS completed_count,
             SUM(CASE WHEN succeeded = 1 THEN 1 ELSE 0 END) AS success_count,
             AVG(COALESCE(after_score, 0) - COALESCE(before_score, 0)) AS gain
      FROM recovery_attempt
      WHERE started_at BETWEEN ? AND ? AND succeeded IS NOT NULL
      GROUP BY activity_id
      ORDER BY gain DESC, success_count DESC
      LIMIT 1
      ''',
      [fromMs, toMs],
    );
    final bestRecoveryId = recoveryRows.isEmpty
        ? null
        : recoveryRows.first['activity_id'] as String?;
    final bestRecoveryActivity = bestRecoveryId == null
        ? null
        : recoveryActivityNames[bestRecoveryId] ?? bestRecoveryId;

    final mostFrequentFlowPeriod = periodCounts.isEmpty
        ? null
        : periodCounts.entries
              .reduce((best, item) => item.value > best.value ? item : best)
              .key;
    final studySegmentCount = segments.length;
    final idleCount = segmentCounts[Quadrant.idle] ?? 0;
    final idleShare = studySegmentCount == 0
        ? 0
        : (idleCount / studySegmentCount * 100).round();

    final conclusions = <String>[
      if ((segmentCounts[Quadrant.flow] ?? 0) > 0)
        '结论 1：你有 ${segmentCounts[Quadrant.flow]} 个学习片段进入顺流，'
            '集中在$mostFrequentFlowPeriod。'
      else
        '结论 1：最近 7 天还没有判定为顺流的完整学习片段。',
      if (studySegmentCount > 0)
        '结论 2：空转片段有 $idleCount 个，占学习片段的 $idleShare%。'
      else
        '结论 2：当前还没有完整学习片段，暂时无法比较空转占比。',
      if (bestRecoveryActivity != null)
        '结论 3：$bestRecoveryActivity在你的历史记录中恢复增益最高；'
            '本期纠正 $correctionCount 次，主动打扰 $activeInterruptCount 次。'
      else
        '结论 3：本期纠正 $correctionCount 次，主动打扰 $activeInterruptCount 次，'
            '尚无已完成的恢复记录。',
    ];

    final microAction = _hasChallenge(segmentCounts)
        ? '微尝试：下次攻坚超过 50 分钟后，尝试 2 分钟闭眼休息。'
        : (segmentCounts[Quadrant.flow] ?? 0) > 0
        ? '微尝试：在你最容易进入顺流的$mostFrequentFlowPeriod，继续保留一段不被打扰的专注。'
        : '微尝试：下次开始学习前，先整理桌面并写下第一小步，连续尝试 5 分钟。';

    return WeeklyReviewData(
      from: from,
      to: to,
      dataDayCount: dataDayCount,
      totalStudyMinutes: totalStudyMinutes,
      segmentCounts: segmentCounts,
      mostFrequentFlowPeriod: mostFrequentFlowPeriod,
      bestRecoveryActivity: bestRecoveryActivity,
      correctionCount: correctionCount,
      activeInterruptCount: activeInterruptCount,
      budgetUsageRate: budgetUsageRate,
      conclusions: conclusions,
      microAction: microAction,
    );
  }

  Quadrant _segmentQuadrant(StudySegment segment) {
    final value = segment.features['dominantQuadrant'];
    if (value is String) {
      return Quadrant.values
              .where((quadrant) => quadrant.name == value)
              .firstOrNull ??
          _quadrantFromLegacyLabel(segment.label);
    }
    return _quadrantFromLegacyLabel(segment.label);
  }

  Quadrant _quadrantFromLegacyLabel(String? label) {
    return switch (label) {
      'flow' => Quadrant.flow,
      'challenge' => Quadrant.challenge,
      'idle' => Quadrant.idle,
      'struggle' => Quadrant.struggle,
      _ => Quadrant.fuzzy,
    };
  }

  String _periodLabel(int hour) {
    if (hour >= 5 && hour < 12) {
      return '上午';
    }
    if (hour >= 12 && hour < 18) {
      return '下午';
    }
    if (hour >= 18) {
      return '晚间';
    }
    return '深夜';
  }

  bool _hasChallenge(Map<Quadrant, int> counts) {
    return (counts[Quadrant.challenge] ?? 0) > 0;
  }

  Future<int> _dailyBudget(Database db) async {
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
}

// 总结：周回顾仓库读取最近 7 天的片段、场景、纠正、恢复和提醒记录，
// 输出覆盖天数、客观统计、三条固定结论和一条可执行微尝试。
