// ignore_for_file: prefer_initializing_formals

import '../domain/engine/state_evaluation.dart';
import '../domain/models/recovery_activity.dart';
import '../domain/recommendation/cloud_polisher.dart';
import '../domain/recommendation/copy_template.dart';
import '../domain/recommendation/task_matcher.dart';

/// 编排“本地模板优先、云端可选润色”的双通路文案服务。
class CopyService {
  const CopyService({
    required CloudPolisher polisher,
    CopyTemplate template = const CopyTemplate(),
  }) : _polisher = polisher,
       _template = template;

  final CloudPolisher _polisher;
  final CopyTemplate _template;

  bool get cloudEnabled => _polisher.enabled;

  /// 同步生成本地文案，保证页面永远能立即显示内容。
  StateCopy buildLocal({
    required StateEvaluation state,
    required int budgetRemaining,
    TaskRecommendation? task,
    RecoveryRecommendation? recovery,
  }) {
    return _template.build(
      state: state,
      budgetRemaining: budgetRemaining,
      task: task,
      recovery: recovery,
    );
  }

  /// 在后台尝试云端润色；失败、超时或语义校验不通过时原样返回本地版本。
  Future<StateCopy> polishOrLocal({
    required StateCopy local,
    required StateEvaluation state,
  }) async {
    final polished = await _polisher.polish(
      stateCode: state.quadrant.name,
      investment: state.investment,
      depletion: state.depletion,
      confidence: state.confidence,
      templateText: local.body,
    );
    if (polished == null) {
      return local;
    }
    return local.copyWith(body: polished, source: CopySource.cloud);
  }

  void dispose() => _polisher.dispose();

  /// 设置页只需要展示“是否启用”，不暴露接口地址和任何密钥。
  String get cloudStatusText =>
      cloudEnabled ? '云端润色已配置，失败时自动使用本地模板' : '云端润色未启用，当前完全使用本地模板';
}

// 总结：这个服务先同步生成可靠的本地文案，再按需尝试云端润色；
// 页面拿到最终 StateCopy 即可展示，无需自行处理网络异常。
