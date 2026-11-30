import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/fingerprint/fingerprint_gate.dart';
import '../../domain/fingerprint/fingerprint_statement.dart';
import '../../providers/app_providers.dart';

class FingerprintPage extends ConsumerWidget {
  const FingerprintPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(fingerprintReportProvider);
    final inference = ref.watch(fingerprintInferenceProvider);

    return status.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('指纹状态读取失败：$error')),
      data: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          Text('心流指纹', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            '本地推理。样本达到门槛前只显示观察进度。',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          _GateCard(
            result: report.gate,
            modelReady: inference.hasValue,
            modelError: inference.error?.toString(),
          ),
          if (report.statement != null) ...[
            const SizedBox(height: 18),
            _StatementCard(report: report),
          ],
        ],
      ),
    );
  }
}

class _StatementCard extends StatelessWidget {
  const _StatementCard({required this.report});

  final FingerprintReport report;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('你的心流指纹', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(report.statement!),
          const SizedBox(height: 10),
          Text(
            '模型概率 ${((report.probability ?? 0) * 100).round()}%',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _GateCard extends StatelessWidget {
  const _GateCard({
    required this.result,
    required this.modelReady,
    this.modelError,
  });

  final FingerprintGateResult result;
  final bool modelReady;
  final String? modelError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            result.canInfer ? '可以推理' : '观察中',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(result.reason),
          const SizedBox(height: 18),
          _ProgressRow(
            label: '样本数量',
            current: result.sampleCount,
            required: result.requiredSamples,
          ),
          const SizedBox(height: 14),
          _ProgressRow(
            label: '覆盖天数',
            current: result.coveredDays,
            required: result.requiredDays,
          ),
          if (!result.canInfer) ...[
            const SizedBox(height: 18),
            Text(
              '还需 ${result.remainingSamples} 条样本、'
              '${result.remainingDays} 天数据。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 14),
          Text(
            modelReady
                ? '本地TFLite模型已就绪'
                : modelError == null
                ? '正在检查本地TFLite模型'
                : '本地模型加载失败：$modelError',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.current,
    required this.required,
  });

  final String label;
  final int current;
  final int required;

  @override
  Widget build(BuildContext context) {
    final value = required == 0
        ? 1.0
        : (current / required).clamp(0.0, 1.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('$current / $required'),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: value,
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}

// 总结：指纹页读取本地片段统计，用两个进度条展示样本数和覆盖天数；
// 未达标时明确显示观察中和还差多少，达标后加载本地TFLite并展示带支持样本数的指纹陈述。
