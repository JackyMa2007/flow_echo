import '../../core/constants.dart';
import '../../core/json_utils.dart';

/// 用户手动修正记录模型
/// 记录用户在【心流地图】拖拽修改投入度/消耗度坐标的操作，用于校准基线、留存修正日志
class Correction {
  const Correction({
    required this.id,
    required this.snapshotId,
    required this.reason,
    required this.oldInvestment,
    required this.oldDepletion,
    required this.newInvestment,
    required this.newDepletion,
    required this.oldQuadrant,
    required this.newQuadrant,
    required this.beforeBaseline,
    required this.afterBaseline,
    required this.createdAt,
    this.affectedSegmentId,
    this.beforeSegmentWeight, //[new]
    this.undoneAt,
  });

  /// 本条修正记录唯一ID
  final String id;

  /// 对应当时生理快照的id
  final String snapshotId;

  /// 修正原因：状态错 / 场景错 / 数据不准
  final CorrectionReason reason;

  /// 修改前投入度
  final double oldInvestment;

  /// 修改前消耗度
  final double oldDepletion;

  /// 修改后投入度
  final double newInvestment;

  /// 修改后消耗度
  final double newDepletion;

  /// 修改前象限
  final Quadrant oldQuadrant;

  /// 修改后象限
  final Quadrant newQuadrant;

  /// 修正操作之前的基线快照
  final Map<String, Object?> beforeBaseline;

  /// 修正操作生成的新基线
  final Map<String, Object?> afterBaseline;

  /// 本次修正影响的学习片段id（可选）
  final String? affectedSegmentId;

  /// 修正前的片段权重，用于精确撤销。//[new]
  final double? beforeSegmentWeight;

  /// 修正创建时间
  final DateTime createdAt;

  /// 撤销时间；不为空代表这条修正已经被撤销
  final DateTime? undoneAt;
  //[new]
  Correction copyWith({DateTime? undoneAt}) {
    return Correction(
      id: id,
      snapshotId: snapshotId,
      reason: reason,
      oldInvestment: oldInvestment,
      oldDepletion: oldDepletion,
      newInvestment: newInvestment,
      newDepletion: newDepletion,
      oldQuadrant: oldQuadrant,
      newQuadrant: newQuadrant,
      beforeBaseline: beforeBaseline,
      afterBaseline: afterBaseline,
      affectedSegmentId: affectedSegmentId,
      beforeSegmentWeight: beforeSegmentWeight,
      createdAt: createdAt,
      undoneAt: undoneAt ?? this.undoneAt,
    );
  }

  ///转为数据库存储Map
  Map<String, Object?> toMap() {
    return {
      'id': id,
      'snapshot_id': snapshotId,
      'reason': reason.name,
      'old_investment': oldInvestment,
      'old_depletion': oldDepletion,
      'new_investment': newInvestment,
      'new_depletion': newDepletion,
      'old_quadrant': oldQuadrant.name,
      'new_quadrant': newQuadrant.name,
      'before_baseline_json': encodeObjectMap(beforeBaseline),
      'after_baseline_json': encodeObjectMap(afterBaseline),
      'affected_segment_id': affectedSegmentId,
      'before_segment_weight': beforeSegmentWeight,
      'created_at': createdAt.millisecondsSinceEpoch,
      'undone_at': undoneAt?.millisecondsSinceEpoch,
    };
  }

  ///从数据库Map还原Correction对象
  factory Correction.fromMap(Map<String, Object?> map) {
    final undoneAt = map['undone_at'] as int?;
    return Correction(
      id: map['id']! as String,
      snapshotId: map['snapshot_id']! as String,
      reason: CorrectionReason.values.byName(map['reason']! as String),
      oldInvestment: (map['old_investment']! as num).toDouble(),
      oldDepletion: (map['old_depletion']! as num).toDouble(),
      newInvestment: (map['new_investment']! as num).toDouble(),
      newDepletion: (map['new_depletion']! as num).toDouble(),
      oldQuadrant: Quadrant.values.byName(map['old_quadrant']! as String),
      newQuadrant: Quadrant.values.byName(map['new_quadrant']! as String),
      beforeBaseline: decodeObjectMap(map['before_baseline_json']),
      afterBaseline: decodeObjectMap(map['after_baseline_json']),
      affectedSegmentId: map['affected_segment_id'] as String?,
      beforeSegmentWeight: (map['before_segment_weight'] as num?)?.toDouble(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
      undoneAt: undoneAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(undoneAt),
    );
  }
}

///[new]
/// 4.2.3～4.2.5：页面提交给纠正仓库的不可变草稿。
///
/// 拖拽只负责产生新坐标和用户选择的原因；写入快照、更新基线、
/// 降低片段权重以及撤销都由 CorrectionRepository 在同一事务中完成。
class CorrectionDraft {
  const CorrectionDraft({
    required this.snapshotId,
    required this.reason,
    required this.oldInvestment,
    required this.oldDepletion,
    required this.newInvestment,
    required this.newDepletion,
    required this.oldQuadrant,
    required this.newQuadrant,
    required this.evidence,
    this.affectedSegmentId,
    this.correctedScene,
    this.createdAt,
  });

  final String snapshotId;
  // 4.2.4：用户在纠正面板中选择的三选一原因。
  final CorrectionReason reason;
  // 保存改前和改后坐标，既用于审计，也用于撤销时恢复现场。
  final double oldInvestment;
  final double oldDepletion;
  final double newInvestment;
  final double newDepletion;
  // 保存象限标签，避免以后根据新阈值重新推导时丢失当时的判断。
  final Quadrant oldQuadrant;
  final Quadrant newQuadrant;
  // 写入 correction 表时一起保存的生理证据快照。
  final Map<String, Object?> evidence;
  // 第 3 周产生学习片段后，会把需要降权的片段 ID 放在这里。
  final String? affectedSegmentId;
  // “场景标签错了”时希望更正成的新场景。
  final SceneType? correctedScene;
  final DateTime? createdAt;
}

/// 4.2.6：最近 7 天校准集的透明摘要。
///
/// 样本少于 5 条时仍展示纠正次数，但不在页面上宣称一致率变化。
class CalibrationSummary {
  const CalibrationSummary({
    required this.correctionCount,
    required this.sampleCount,
    required this.previousConsistencyRate,
    required this.currentConsistencyRate,
  });

  factory CalibrationSummary.empty() {
    // 首次启动或近 7 天没有纠正时，用全零结果避免页面出现 null 分支。
    return const CalibrationSummary(
      correctionCount: 0,
      sampleCount: 0,
      previousConsistencyRate: 0,
      currentConsistencyRate: 0,
    );
  }

  final int correctionCount;
  // sampleCount 只统计基线格式仍然有效的纠正样本，避免坏数据拉低比例。
  final int sampleCount;
  // previous 使用纠正前基线，current 使用当前有效基线。
  final double previousConsistencyRate;
  final double currentConsistencyRate;

  // 少于 5 条时只显示“样本不足”，不展示带误导性的变化率。
  bool get hasEnoughSamples => sampleCount >= calibrationMinimumSamples;

  double get consistencyDelta =>
      currentConsistencyRate - previousConsistencyRate;
}

///用户拖拽心流地图改坐标时，存一条修正记录，同时保存改之前、改之后的基线，
///支持撤销修正，也是个人校准数据集来源。
