import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../domain/models/correction.dart';
import '../../domain/models/baseline_state.dart';
import '../db/app_database.dart';

/// Correction数据仓库
/// 封装correction表的数据库操作：新增修正记录、按起始时间查询历史修正记录
class CorrectionRepository {
  CorrectionRepository(this._database);
  final AppDatabase _database;
  final Uuid _uuid = const Uuid();

  /// 插入一条用户手动修正快照的记录
  Future<void> insertCorrection(Correction correction) async {
    final db = await _database.database;
    await db.insert('correction', correction.toMap());
  }

  Future<Correction?> findById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'correction',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return Correction.fromMap(rows.first);
  }

  /// 查询指定时间之后所有修正记录，按时间倒序
  Future<List<Correction>> correctionsSince(DateTime from) async {
    final db = await _database.database;
    final rows = await db.query(
      'correction',
      where: 'created_at >= ?',
      whereArgs: [from.millisecondsSinceEpoch],
      orderBy: 'created_at DESC',
    );
    return rows.map(Correction.fromMap).toList(growable: false);
  }

  /// 4.2.5：应用一次纠错。
  ///
  /// 纠正记录、临时基线、快照标记、片段降权和场景更正必须一起成功，
  /// 任何一步失败都整体回滚。
  Future<Correction> applyCorrection(CorrectionDraft draft) async {
    final db = await _database.database;
    // 事务保证“纠正记录、基线、快照、场景、片段权重”不会只写成功一半。
    return db.transaction((transaction) async {
      final now = draft.createdAt ?? DateTime.now();
      // 先保存纠错前基线，撤销时依靠它恢复原始判断尺度。
      final beforeBaseline = await _activeBaseline(transaction, now);
      // 根据三选一原因计算一个新的 7 天临时基线。
      final afterBaseline = _nextTemporaryBaseline(beforeBaseline, draft, now);

      // 4.2.5：若本次纠正关联学习片段，先记录原权重，之后才能精确撤销。
      double? beforeSegmentWeight;
      if (draft.affectedSegmentId != null) {
        final rows = await transaction.query(
          'study_segment',
          columns: ['sample_weight'],
          where: 'id = ?',
          whereArgs: [draft.affectedSegmentId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          beforeSegmentWeight = (rows.first['sample_weight']! as num)
              .toDouble();
        }
      }

      final correction = Correction(
        // 纠正记录保留改前改后坐标、象限、两条基线和原因，形成可审计日志。
        id: _uuid.v4(),
        snapshotId: draft.snapshotId,
        reason: draft.reason,
        oldInvestment: draft.oldInvestment.clamp(0.0, 1.0).toDouble(),
        oldDepletion: draft.oldDepletion.clamp(0.0, 1.0).toDouble(),
        newInvestment: draft.newInvestment.clamp(0.0, 1.0).toDouble(),
        newDepletion: draft.newDepletion.clamp(0.0, 1.0).toDouble(),
        oldQuadrant: draft.oldQuadrant,
        newQuadrant: draft.newQuadrant,
        beforeBaseline: beforeBaseline.toMap(),
        afterBaseline: afterBaseline.toMap(),
        affectedSegmentId: draft.affectedSegmentId,
        beforeSegmentWeight: beforeSegmentWeight,
        createdAt: now,
      );

      // 4.2.5：以下写入全部处于同一个事务中。
      await transaction.insert('correction', correction.toMap());
      // 同一时刻只保留一条有效基线：先停用旧基线。
      await transaction.update('baseline_state', {
        'is_active': 0,
      }, where: 'is_active = 1');
      await transaction.insert(
        // 再插入新临时基线，作为接下来 7 天的判断参数。
        'baseline_state',
        afterBaseline.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await transaction.update(
        // 快照标记为已纠正，首页可显示“已纠正”状态。
        'state_snapshot',
        {'corrected': 1},
        where: 'id = ?',
        whereArgs: [draft.snapshotId],
      );

      if (draft.correctedScene != null) {
        // “场景标签错了”需要同步修正当前未结束会话的场景。
        await transaction.update(
          'scene_session',
          {'scene': draft.correctedScene!.name},
          where:
              'id = (SELECT id FROM scene_session '
              'WHERE ended_at IS NULL ORDER BY started_at DESC LIMIT 1)',
        );
      }

      if (draft.affectedSegmentId != null && beforeSegmentWeight != null) {
        // 不同纠正原因使用不同降权系数，降低被否定样本对后续训练的影响。
        final multiplier = _segmentMultiplier(draft.reason);
        await transaction.update(
          'study_segment',
          {'sample_weight': beforeSegmentWeight * multiplier},
          where: 'id = ?',
          whereArgs: [draft.affectedSegmentId],
        );
      }

      return correction;
    });
  }

  /// 4.2.5：撤销一次纠错。
  ///
  /// 不删除 correction 记录，而是写入 undone_at 并恢复旧状态，保留审计链。
  Future<Correction> undoCorrection(String correctionId) async {
    final db = await _database.database;
    return db.transaction((transaction) async {
      final rows = await transaction.query(
        'correction',
        where: 'id = ?',
        whereArgs: [correctionId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('纠正记录不存在');
      }

      final correction = Correction.fromMap(rows.first);
      // 已撤销的记录直接返回，避免重复恢复导致状态漂移。
      if (correction.undoneAt != null) {
        return correction;
      }

      final now = DateTime.now();
      // 从纠错记录中反序列化改前基线。
      final before = BaselineState.fromMap(correction.beforeBaseline);
      // 停用当前临时基线，重新激活纠正前基线。
      await transaction.update('baseline_state', {
        'is_active': 0,
      }, where: 'is_active = 1');
      await transaction.insert(
        'baseline_state',
        before.copyWith(isActive: true).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await transaction.update(
        // 取消快照上的“已纠正”标记。
        'state_snapshot',
        {'corrected': 0},
        where: 'id = ?',
        whereArgs: [correction.snapshotId],
      );
      if (correction.affectedSegmentId != null &&
          correction.beforeSegmentWeight != null) {
        // 恢复保存的精确原权重，而不是用乘法猜测。
        await transaction.update(
          'study_segment',
          {'sample_weight': correction.beforeSegmentWeight},
          where: 'id = ?',
          whereArgs: [correction.affectedSegmentId],
        );
      }
      await transaction.update(
        // 保留记录并写入撤销时间，便于内测分析。
        'correction',
        {'undone_at': now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [correctionId],
      );
      return correction.copyWith(undoneAt: now);
    });
  }

  /// 4.2.6：最近一段时间的纠正次数和校准集一致率。
  Future<CalibrationSummary> calibrationSummary(DateTime from) async {
    // 只统计尚未撤销的纠正，否则用户撤销后仍会被错误计入。
    final corrections = (await correctionsSince(from))
        .where((item) => item.undoneAt == null)
        .toList(growable: false);
    if (corrections.isEmpty) {
      return CalibrationSummary.empty();
    }

    final db = await _database.database;
    // 当前一致率使用最新有效基线重新判断。
    final baselineRows = await db.query(
      'baseline_state',
      where: 'is_active = 1',
      orderBy: 'effective_at DESC',
      limit: 1,
    );
    final currentBaseline = baselineRows.isEmpty
        ? null
        : BaselineState.fromMap(baselineRows.first);

    var validSamples = 0;
    // previousMatches 代表改前基线；currentMatches 代表当前基线。
    var previousMatches = 0;
    var currentMatches = 0;
    for (final correction in corrections) {
      // 旧版本或异常 JSON 可能无法还原，跳过这类无效样本。
      final before = _tryBaseline(correction.beforeBaseline);
      final after = currentBaseline ?? _tryBaseline(correction.afterBaseline);
      if (before == null || after == null) {
        continue;
      }
      validSamples++;
      // 用同一组“用户修正后的坐标”，分别代入改前基线和当前基线。
      if (_quadrantAt(
            correction.newInvestment,
            correction.newDepletion,
            before,
          ) ==
          correction.newQuadrant) {
        previousMatches++;
      }
      if (_quadrantAt(
            correction.newInvestment,
            correction.newDepletion,
            after,
          ) ==
          correction.newQuadrant) {
        currentMatches++;
      }
    }

    return CalibrationSummary(
      correctionCount: corrections.length,
      sampleCount: validSamples,
      previousConsistencyRate: validSamples == 0
          ? 0
          : previousMatches / validSamples,
      currentConsistencyRate: validSamples == 0
          ? 0
          : currentMatches / validSamples,
    );
  }

  Future<BaselineState> _activeBaseline(
    Transaction transaction,
    DateTime now,
  ) async {
    // 查询有效且未过期的基线；临时基线超过 7 天后会自然失效。
    final rows = await transaction.query(
      'baseline_state',
      where: 'is_active = 1 AND (expires_at IS NULL OR expires_at > ?)',
      whereArgs: [now.millisecondsSinceEpoch],
      orderBy: 'effective_at DESC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return BaselineState.fromMap(rows.first);
    }

    // 首次纠错前若还没有基线，就在事务内创建默认基线。
    final initial = BaselineState.initial(now);
    await transaction.insert(
      'baseline_state',
      initial.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return initial;
  }

  BaselineState _nextTemporaryBaseline(
    BaselineState current,
    CorrectionDraft draft,
    DateTime now,
  ) {
    // 四个可变值代表本次纠错允许轻量调整的基线参数。
    var investmentThreshold = current.investmentThreshold;
    var depletionThreshold = current.depletionThreshold;
    var heartRate = current.heartRate;
    var hrv = current.hrv;
    var inputActivity = current.inputActivity;

    switch (draft.reason) {
      case CorrectionReason.wrongState:
        // 4.2.5：不是这个状态——阈值向用户修正方向移动 0.02。
        final targetHighInvestment = draft.newInvestment >= 0.5;
        if (targetHighInvestment && draft.newInvestment < investmentThreshold) {
          investmentThreshold = (investmentThreshold - correctedBoundaryStep)
              .clamp(0.0, 1.0)
              .toDouble();
        } else if (!targetHighInvestment &&
            draft.newInvestment >= investmentThreshold) {
          investmentThreshold = (investmentThreshold + correctedBoundaryStep)
              .clamp(0.0, 1.0)
              .toDouble();
        }

        final targetHighDepletion = draft.newDepletion >= 0.5;
        if (targetHighDepletion && draft.newDepletion < depletionThreshold) {
          depletionThreshold = (depletionThreshold - correctedBoundaryStep)
              .clamp(0.0, 1.0)
              .toDouble();
        } else if (!targetHighDepletion &&
            draft.newDepletion >= depletionThreshold) {
          depletionThreshold = (depletionThreshold + correctedBoundaryStep)
              .clamp(0.0, 1.0)
              .toDouble();
        }
      case CorrectionReason.wrongScene:
        // 场景标签错误不调整数值阈值，只更正场景标签。
        break;
      case CorrectionReason.inaccurateData:
        // 4.2.5：数据不准——对关键原始字段做小步长 EWMA。
        final currentHeartRate = _number(draft.evidence['heartRate']);
        final currentHrv = _number(draft.evidence['hrv']);
        final currentInput = _number(draft.evidence['inputActivity']);
        if (currentHeartRate != null) {
          heartRate = _ewma(heartRate, currentHeartRate);
        }
        if (currentHrv != null) {
          hrv = _ewma(hrv, currentHrv);
        }
        if (currentInput != null) {
          inputActivity = _ewma(inputActivity, currentInput);
        }
    }

    return current.copyWith(
      // 所有纠错都会生成新的 temporary 基线，并在 7 天后过期。
      id: 'baseline-temp-${_uuid.v4()}',
      kind: 'temporary',
      effectiveAt: now,
      expiresAt: now.add(temporaryBaselineValidity),
      heartRate: heartRate,
      hrv: hrv,
      inputActivity: inputActivity,
      investmentThreshold: investmentThreshold,
      depletionThreshold: depletionThreshold,
      source: 'user',
      isActive: true,
    );
  }

  double _segmentMultiplier(CorrectionReason reason) {
    // 4.2.5：不同原因对训练样本的可信度影响不同。
    return switch (reason) {
      CorrectionReason.wrongState => wrongStateSegmentMultiplier,
      CorrectionReason.wrongScene => wrongSceneSegmentMultiplier,
      CorrectionReason.inaccurateData => inaccurateDataSegmentMultiplier,
    };
  }

  double _ewma(double oldValue, double currentValue) {
    // 85% 保留旧基线，15% 吸收当前值，避免一次误报导致基线大跳。
    return (1 - inaccurateDataEwmaAlpha) * oldValue +
        inaccurateDataEwmaAlpha * currentValue;
  }

  double? _number(Object? value) {
    return value is num ? value.toDouble() : null;
  }

  BaselineState? _tryBaseline(Map<String, Object?> map) {
    try {
      return BaselineState.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  Quadrant _quadrantAt(
    double investment,
    double depletion,
    BaselineState baseline,
  ) {
    // 4.2.6：与状态引擎相同的坐标规则，用于比较基线上的校准一致率。
    if ((investment >= fuzzyLower && investment <= fuzzyUpper) ||
        (depletion >= fuzzyLower && depletion <= fuzzyUpper)) {
      return Quadrant.fuzzy;
    }
    final highInvestment = investment >= baseline.investmentThreshold;
    final highDepletion = depletion >= baseline.depletionThreshold;
    if (highInvestment && !highDepletion) {
      return Quadrant.flow;
    }
    if (highInvestment && highDepletion) {
      return Quadrant.challenge;
    }
    if (!highInvestment && highDepletion) {
      return Quadrant.struggle;
    }
    return Quadrant.fuzzy;
  }
}

///专门封装 correction 表的新增和按时间查询操作，隔离业务代码和 SQL。
