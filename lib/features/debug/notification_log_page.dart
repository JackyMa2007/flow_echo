import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/notification_decision.dart';
import '../../providers/app_providers.dart';

/// 4.4.5：仅测试构建可见的通知触发日志页。
class NotificationLogPage extends ConsumerWidget {
  const NotificationLogPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(notificationLogProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('通知触发日志'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(notificationLogProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: logs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('日志读取失败：$error')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('最近 7 天还没有调度记录'));
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) => _LogCard(decision: items[index]),
          );
        },
      ),
    );
  }
}

class _LogCard extends StatelessWidget {
  const _LogCard({required this.decision});

  final NotificationDecision decision;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(decision.level.name.toUpperCase()),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _stateLabel(decision.stateCode),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Text(_formatTime(decision.createdAt)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Text('代价 ${decision.cost.toStringAsFixed(2)}'),
              Text('价值 ${decision.value.toStringAsFixed(2)}'),
              Text('预算剩余 ${decision.budgetRemaining}'),
              Text(
                decision.queued
                    ? '入队'
                    : decision.deliveredAt == null
                    ? '不投递'
                    : '已发送',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(decision.reason, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  String _stateLabel(String? code) {
    return switch (code) {
      'flow' => '顺流',
      'challenge' => '攻坚',
      'idle' => '空转',
      'struggle' => '苦撑',
      'fuzzy' => '模糊',
      _ => '未知状态',
    };
  }

  String _formatTime(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }
}

// 总结：日志页展示 L0～L3、状态、代价、价值、预算、发送/入队和原因。
