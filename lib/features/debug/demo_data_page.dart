import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../services/demo_data_seeder.dart';
import '../../simulation/simulation_scenario.dart';

/// 测试构建专用：切换五种演示剧本并生成或清理 28 天演示数据。
class DemoDataPage extends ConsumerStatefulWidget {
  const DemoDataPage({super.key});

  @override
  ConsumerState<DemoDataPage> createState() => _DemoDataPageState();
}

class _DemoDataPageState extends ConsumerState<DemoDataPage> {
  bool _busy = false;
  DemoSeedSummary? _summary;

  Future<void> _seed() async {
    final confirmed = await _confirm(
      title: '生成 28 天演示数据',
      message:
          '将写入 28 条学习片段、3 次纠正、3 次恢复记录和 4 次 L2 通知。'
          '只会写入或替换 demo_ 前缀的演示记录。',
      confirmLabel: '生成',
    );
    if (!confirmed) {
      return;
    }
    await _run(() async {
      final summary = await ref.read(demoDataSeederProvider).seed28Days();
      _refreshDataProviders();
      return summary;
    });
  }

  Future<void> _clear() async {
    final confirmed = await _confirm(
      title: '清理演示数据',
      message: '将删除全部 demo_ 前缀的演示记录，不会删除用户正常使用产生的数据。',
      confirmLabel: '清理',
    );
    if (!confirmed) {
      return;
    }
    await _run(() async {
      await ref.read(demoDataSeederProvider).clearDemoData();
      _refreshDataProviders();
      return null;
    });
  }

  Future<void> _run(Future<DemoSeedSummary?> Function() action) async {
    setState(() => _busy = true);
    try {
      final summary = await action();
      if (!mounted) {
        return;
      }
      setState(() => _summary = summary);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(summary == null ? '演示数据已清理' : '28 天演示数据已生成')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _refreshDataProviders() {
    ref.invalidate(homeLiveControllerProvider);
    ref.invalidate(fingerprintStatusProvider);
    ref.invalidate(fingerprintReportProvider);
    ref.invalidate(weeklyReviewProvider);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(simulationScenarioProvider);
    final summary = _summary;
    return Scaffold(
      appBar: AppBar(title: const Text('演示剧本与数据')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text('五种演示剧本', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('切换后首页会使用新的模拟参数重新计算状态。'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final scenario in SimulationScenario.values)
                ChoiceChip(
                  label: Text(scenario.label),
                  selected: selected == scenario,
                  onSelected: _busy
                      ? null
                      : (_) {
                          ref
                              .read(simulationScenarioProvider.notifier)
                              .select(scenario);
                        },
                ),
            ],
          ),
          const SizedBox(height: 12),
          _DebugCard(
            child: Text('${selected.label}：${_scenarioDescription(selected)}'),
          ),
          const SizedBox(height: 22),
          Text('28 天演示数据', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '生成 28 条学习片段，覆盖五种状态，并包含纠正、恢复和通知记录。'
            '完成后指纹页面和周回顾会刷新。',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _seed,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.dataset_outlined),
            label: Text(_busy ? '正在处理...' : '生成 28 天演示记录'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('清理演示记录'),
          ),
          if (summary != null) ...[
            const SizedBox(height: 20),
            Text('最近生成结果', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _DebugCard(
              child: Text(
                '${summary.segmentCount} 条学习片段，覆盖 ${summary.coveredDays} 天；'
                '${summary.correctionCount} 次纠正、'
                '${summary.recoveryCount} 次恢复、'
                '${summary.notificationCount} 次 L2 通知。',
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _scenarioDescription(SimulationScenario scenario) {
    return switch (scenario) {
      SimulationScenario.flow => '高投入、低消耗，预期判定为顺流。',
      SimulationScenario.challenge => '高投入、高消耗，预期判定为攻坚。',
      SimulationScenario.idle => '低输入、久坐且心率偏高，预期判定为空转。',
      SimulationScenario.struggle => '低投入、高消耗，预期判定为苦撑。',
      SimulationScenario.fuzzy => '特征接近边界或相互冲突，预期返回模糊原因。',
    };
  }
}

class _DebugCard extends StatelessWidget {
  const _DebugCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: child,
    );
  }
}

// 总结：页面提供五剧本切换和 28 天演示数据生成/清理，
// 让比赛现场无需重新编译或手工等待数周即可展示完整功能。
