import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../domain/models/weekly_review.dart';
import '../../providers/app_providers.dart';

/// 4.4.9～4.4.10：最近 7 天周回顾页。
class WeeklyReviewPage extends ConsumerWidget {
  const WeeklyReviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final review = ref.watch(weeklyReviewProvider);

    return review.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('周回顾读取失败：$error')),
      data: (data) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(weeklyReviewProvider),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          children: [
            Text('最近 7 天', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: data.hasFullCoverage
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    data.hasFullCoverage
                        ? Icons.verified_outlined
                        : Icons.info_outline,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(data.coverageMessage)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _OverviewCard(data: data),
            const SizedBox(height: 18),
            Text('三条结论', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            for (var index = 0; index < data.conclusions.length; index++) ...[
              _ConclusionCard(index: index + 1, text: data.conclusions[index]),
              if (index != data.conclusions.length - 1)
                const SizedBox(height: 10),
            ],
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                data.microAction,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.data});

  final WeeklyReviewData data;

  @override
  Widget build(BuildContext context) {
    final segments = data.segmentCounts;
    final totalSegments = segments.values.fold<int>(
      0,
      (sum, value) => sum + value,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('学习概览', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 14),
          _MetricRow(label: '学习总时长', value: '${data.totalStudyMinutes} 分钟'),
          _MetricRow(label: '学习片段', value: '$totalSegments 个'),
          _MetricRow(
            label: '顺流 / 攻坚',
            value:
                '${segments[Quadrant.flow] ?? 0} / '
                '${segments[Quadrant.challenge] ?? 0}',
          ),
          _MetricRow(
            label: '空转 / 苦撑',
            value:
                '${segments[Quadrant.idle] ?? 0} / '
                '${segments[Quadrant.struggle] ?? 0}',
          ),
          _MetricRow(
            label: '主动打扰',
            value:
                '${data.activeInterruptCount} 次，预算使用率 '
                '${(data.budgetUsageRate * 100).round()}%',
          ),
          _MetricRow(label: '纠正次数', value: '${data.correctionCount} 次'),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ConclusionCard extends StatelessWidget {
  const _ConclusionCard({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 14, child: Text('$index')),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

// 总结：周回顾页先显示真实数据覆盖天数，再展示客观统计、三条结论和一条微尝试。
