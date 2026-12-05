import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';
import '../data/db/app_database.dart';
import '../domain/models/baseline_state.dart';

class DemoSeedSummary {
  const DemoSeedSummary({
    required this.segmentCount,
    required this.coveredDays,
    required this.correctionCount,
    required this.recoveryCount,
    required this.notificationCount,
    required this.earliest,
    required this.latest,
  });

  final int segmentCount;
  final int coveredDays;
  final int correctionCount;
  final int recoveryCount;
  final int notificationCount;
  final DateTime earliest;
  final DateTime latest;
}

/// 生成用于竞赛演示的 28 天本地模拟数据。
///
/// 所有写入记录都带 `data_source = simulated`，并使用 `demo_` 前缀，
/// 因此可以单独清理，不会删除用户正常使用产生的业务记录。
class DemoDataSeeder {
  DemoDataSeeder(this._database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final DateTime Function() _clock;

  static const String demoPrefix = 'demo_';

  static const List<Quadrant> _quadrantDistribution = [
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.flow,
    Quadrant.challenge,
    Quadrant.challenge,
    Quadrant.challenge,
    Quadrant.challenge,
    Quadrant.challenge,
    Quadrant.challenge,
    Quadrant.idle,
    Quadrant.idle,
    Quadrant.idle,
    Quadrant.idle,
    Quadrant.struggle,
    Quadrant.struggle,
    Quadrant.struggle,
    Quadrant.struggle,
    Quadrant.fuzzy,
    Quadrant.fuzzy,
  ];

  Future<DemoSeedSummary> seed28Days() async {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day, 6);
    final database = await _database.database;

    await database.transaction((transaction) async {
      await _deleteDemoRows(transaction);
      final baselineJson = jsonEncode(BaselineState.initial(now).toJson());

      for (var index = 0; index < _quadrantDistribution.length; index++) {
        final quadrant = _quadrantDistribution[index];
        final daysAgo = 27 - index;
        final startedAt = today.subtract(Duration(days: daysAgo));
        final endedAt = startedAt.add(const Duration(minutes: 20));
        final sessionId = '${demoPrefix}session_$index';
        final snapshotId = '${demoPrefix}snapshot_$index';
        final segmentId = '${demoPrefix}segment_$index';
        final scores = _scoresFor(quadrant);

        await transaction.insert('scene_session', {
          'id': sessionId,
          'scene': SceneType.study.name,
          'started_at': startedAt.millisecondsSinceEpoch,
          'ended_at': endedAt.millisecondsSinceEpoch,
          'end_reason': SceneEndReason.manualStop.value,
          'data_source': 'simulated',
        });
        await transaction.insert('state_snapshot', {
          'id': snapshotId,
          'scene_session_id': sessionId,
          'calculated_at': endedAt.millisecondsSinceEpoch,
          'investment': scores.$1,
          'depletion': scores.$2,
          'confidence': 0.86,
          'quadrant': quadrant.name,
          'ambiguity_reason': quadrant == Quadrant.fuzzy
              ? AmbiguityReason.featureConflict.name
              : null,
          'evidence_json': jsonEncode({
            'sampleCount': 12,
            'hasCompleteData': true,
            'dataset': 'demo_28_days',
          }),
          'template_text': '${quadrant.label}演示片段',
          'display_text': '28 天演示数据：${quadrant.label}',
          'corrected': index < 3 ? 1 : 0,
          'model_version': 'beta-v0.1',
          'data_source': 'simulated',
        });
        await transaction.insert('study_segment', {
          'id': segmentId,
          'scene_session_id': sessionId,
          'started_at': startedAt.millisecondsSinceEpoch,
          'ended_at': endedAt.millisecondsSinceEpoch,
          'scene': SceneType.study.name,
          'sample_weight': 1.0,
          'label': quadrant.name,
          'feature_json': jsonEncode(
            _featureJson(
              startedAt: startedAt,
              index: index,
              quadrant: quadrant,
            ),
          ),
          'included_in_training': 1,
          'data_source': 'simulated',
        });

        if (index < 3) {
          await transaction.insert('correction', {
            'id': '${demoPrefix}correction_$index',
            'snapshot_id': snapshotId,
            'reason': CorrectionReason.wrongState.name,
            'old_investment': scores.$1,
            'old_depletion': scores.$2,
            'new_investment': (scores.$1 - 0.12).clamp(0.0, 1.0),
            'new_depletion': (scores.$2 + 0.08).clamp(0.0, 1.0),
            'old_quadrant': quadrant.name,
            'new_quadrant': Quadrant.challenge.name,
            'before_baseline_json': baselineJson,
            'after_baseline_json': baselineJson,
            'affected_segment_id': segmentId,
            'before_segment_weight': 1.0,
            'created_at': endedAt.millisecondsSinceEpoch,
            'data_source': 'simulated',
          });
        }
      }

      for (var index = 0; index < 4; index++) {
        final createdAt = today
            .subtract(Duration(days: 3 - index))
            .add(const Duration(hours: 3));
        await transaction.insert('notification_decision', {
          'id': '${demoPrefix}notification_$index',
          'created_at': createdAt.millisecondsSinceEpoch,
          'snapshot_id': '${demoPrefix}snapshot_${27 - index}',
          'level': NotificationLevel.l2.name,
          'cost': 0.38 + index * 0.04,
          'value': 0.82,
          'budget_remaining': 3 - index,
          'queued': 0,
          'reason': '28 天演示数据：价值高于打扰代价',
          'state_code': index.isEven ? 'flow' : 'challenge',
          'delivered_at': createdAt.millisecondsSinceEpoch,
          'data_source': 'simulated',
        });
      }

      final recoveryDefinitions = [
        ('stand_stretch_1m', true, 22.0, 42.0, 1),
        ('close_eyes_2m', true, 18.0, 35.0, 2),
        ('short_walk_3m', false, 24.0, 27.0, 4),
      ];
      for (var index = 0; index < recoveryDefinitions.length; index++) {
        final definition = recoveryDefinitions[index];
        final startedAt = today
            .subtract(Duration(days: definition.$5))
            .add(const Duration(hours: 5));
        await transaction.insert('recovery_attempt', {
          'id': '${demoPrefix}recovery_$index',
          'activity_id': definition.$1,
          'started_at': startedAt.millisecondsSinceEpoch,
          'completed_at': startedAt
              .add(const Duration(minutes: 2))
              .millisecondsSinceEpoch,
          'before_score': definition.$3,
          'after_score': definition.$4,
          'succeeded': definition.$2 ? 1 : 0,
          'data_source': 'simulated',
        });
      }
    });

    final earliest = today.subtract(const Duration(days: 27));
    return DemoSeedSummary(
      segmentCount: _quadrantDistribution.length,
      coveredDays: 28,
      correctionCount: 3,
      recoveryCount: 3,
      notificationCount: 4,
      earliest: earliest,
      latest: today,
    );
  }

  Future<void> clearDemoData() async {
    final database = await _database.database;
    await database.transaction(_deleteDemoRows);
  }

  Future<void> _deleteDemoRows(DatabaseExecutor transaction) async {
    const tables = [
      'notification_decision',
      'recovery_attempt',
      'correction',
      'study_segment',
      'state_snapshot',
      'scene_session',
    ];
    for (final table in tables) {
      await transaction.delete(
        table,
        where: 'id LIKE ?',
        whereArgs: ['$demoPrefix%'],
      );
    }
  }

  (double, double) _scoresFor(Quadrant quadrant) {
    return switch (quadrant) {
      Quadrant.flow => (0.76, 0.30),
      Quadrant.challenge => (0.72, 0.72),
      Quadrant.idle => (0.28, 0.42),
      Quadrant.struggle => (0.30, 0.78),
      Quadrant.fuzzy => (0.51, 0.49),
    };
  }

  Map<String, Object?> _featureJson({
    required DateTime startedAt,
    required int index,
    required Quadrant quadrant,
  }) {
    final hourAngle = (startedAt.hour / 24) * 2 * pi;
    return {
      'dominantQuadrant': quadrant.name,
      'timeSin': (sin(hourAngle) + 1) / 2,
      'timeCos': (cos(hourAngle) + 1) / 2,
      'durationMinutes': 20,
      'hasSmallGoal': index.isEven,
      'walkedBefore': index % 3 == 0,
      'coffeeBefore': index % 4 == 1,
      'musicBefore': index % 5 == 2,
      'alone': true,
      'lowFrequencyNoise': index % 2 == 0,
      'taskType': switch (index % 4) {
        0 => 'practice',
        1 => 'reading',
        2 => 'writing',
        _ => 'review',
      },
    };
  }
}

// 总结：这个服务一键写入 28 天、28 条学习片段和五状态演示记录，
// 同时生成纠正、恢复与 L2 通知记录，并可只删除 demo_ 前缀数据。
