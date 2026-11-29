import 'package:flutter/material.dart';

import '../../core/constants.dart';

class CorrectionSheetResult {
  // 4.2.4：面板只把用户意图交回首页，真正的数据库写入由 Controller 完成。
  const CorrectionSheetResult({required this.reason, this.correctedScene});

  // 三选一原因决定后续基线调整和片段降权方式。
  final CorrectionReason reason;
  // 只有选择“场景标签错了”时才需要该段。
  final SceneType? correctedScene;
}

/// 4.2.3～4.2.4：拖动结束后的三个纠正原因选择面板。
class CorrectionSheet extends StatefulWidget {
  const CorrectionSheet({
    super.key,
    required this.oldInvestment,
    required this.oldDepletion,
    required this.newInvestment,
    required this.newDepletion,
    required this.currentScene,
  });

  final double oldInvestment;
  final double oldDepletion;
  final double newInvestment;
  final double newDepletion;
  final SceneType currentScene;

  @override
  State<CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<CorrectionSheet> {
  // 当前选择的纠正原因；初始为空，确保用户必须主动做决定。
  CorrectionReason? _reason;
  // 场景错误时，用户选择的新场景。
  SceneType? _correctedScene;

  @override
  Widget build(BuildContext context) {
    // 4.2.4：确认按钮只在原因合法时启用。
    // 如果选择场景错误，还必须选择一个与当前场景不同的新场景。
    final canSubmit =
        _reason != null &&
        (_reason != CorrectionReason.wrongScene ||
            (_correctedScene != null &&
                _correctedScene != widget.currentScene));

    return SafeArea(
      top: false,
      child: Padding(
        // 4.2.3：底部面板随键盘上移，避免输入区被软键盘遮挡。
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('这次哪里不对？', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                // 明确展示拖动前后的坐标，让用户知道本次纠正改了什么。
                '原坐标 投入 ${(widget.oldInvestment * 100).round()} / '
                '消耗 ${(widget.oldDepletion * 100).round()}  →  '
                '新坐标 投入 ${(widget.newInvestment * 100).round()} / '
                '消耗 ${(widget.newDepletion * 100).round()}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              _ReasonTile(
                // 4.2.4 选项一：问题在状态判断，后续轻推象限阈值。
                value: CorrectionReason.wrongState,
                groupValue: _reason,
                title: '不是这个状态',
                subtitle: '轻微移动象限边界，并降低相关样本权重',
                onChanged: (value) => setState(() {
                  _reason = value;
                  _correctedScene = null;
                }),
              ),
              _ReasonTile(
                // 4.2.4 选项二：问题在场景标签，后续只更正场景并降权样本。
                value: CorrectionReason.wrongScene,
                groupValue: _reason,
                title: '场景标签错了',
                subtitle: '更正当前场景，并把相关样本权重乘以 0.5',
                onChanged: (value) => setState(() => _reason = value),
              ),
              _ReasonTile(
                // 4.2.4 选项三：问题在传感器数据，后续对基线做 EWMA 修正。
                value: CorrectionReason.inaccurateData,
                groupValue: _reason,
                title: '数据不准',
                subtitle: '用一次小步长 EWMA 更新基线，并降低样本权重',
                onChanged: (value) => setState(() {
                  _reason = value;
                  _correctedScene = null;
                }),
              ),
              if (_reason == CorrectionReason.wrongScene) ...[
                // 选择场景错误后展开正确场景下拉框。
                const SizedBox(height: 8),
                DropdownButtonFormField<SceneType>(
                  initialValue: _correctedScene,
                  decoration: const InputDecoration(
                    labelText: '正确场景',
                    border: OutlineInputBorder(),
                  ),
                  items: SceneType.values
                      .where((scene) => scene != widget.currentScene)
                      .map(
                        (scene) => DropdownMenuItem(
                          value: scene,
                          child: Text(scene.label),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) => setState(() => _correctedScene = value),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      // 取消时返回 null，地图组件会丢弃预览并恢复原坐标。
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      // 确认时返回结构化结果，不在这里直接写数据库。
                      onPressed: canSubmit
                          ? () => Navigator.of(context).pop(
                              CorrectionSheetResult(
                                reason: _reason!,
                                correctedScene: _correctedScene,
                              ),
                            )
                          : null,
                      child: const Text('确认纠正'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonTile extends StatelessWidget {
  const _ReasonTile({
    required this.value,
    required this.groupValue,
    required this.title,
    required this.subtitle,
    required this.onChanged,
  });

  final CorrectionReason value;
  final CorrectionReason? groupValue;
  final String title;
  final String subtitle;
  final ValueChanged<CorrectionReason> onChanged;

  @override
  Widget build(BuildContext context) {
    // 4.2.4：三个单选项共用同一个组件，避免重复 UI 代码。
    final selected = groupValue == value;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => onChanged(value),
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}
