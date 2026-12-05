import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../debug/demo_data_page.dart';
import 'data_export_page.dart';

/// 4.4.2～4.4.5：预算、重置时间和调度总开关。
///
/// 修改后会立即失效设置快照并刷新首页，不需要重启应用。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(interruptSettingsProvider);
    final copyService = ref.watch(copyServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('设置读取失败：$error')),
        data: (value) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text('提醒节奏', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _SettingsCard(
              child: Column(
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: value.dailyBudget,
                    decoration: const InputDecoration(
                      labelText: '每日主动打扰预算',
                      helperText: '只有 L2 轻询问消耗预算，次日 00:00 重置',
                      helperMaxLines: 2,
                    ),
                    items: [
                      for (var count = 0; count <= 5; count++)
                        DropdownMenuItem(value: count, child: Text('$count 次')),
                    ],
                    onChanged: (next) async {
                      if (next == null || next == value.dailyBudget) {
                        return;
                      }
                      await ref
                          .read(budgetManagerProvider)
                          .setDailyBudget(next);
                      ref.invalidate(interruptSettingsProvider);
                      await ref
                          .read(homeLiveControllerProvider)
                          .refreshSettings();
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用主动打扰调度'),
                    subtitle: const Text('关闭后自动提醒保持 L0 静默；用户主动交互仍可记录。'),
                    value: value.schedulerEnabled,
                    onChanged: (enabled) async {
                      await ref
                          .read(budgetManagerProvider)
                          .setSchedulerEnabled(enabled);
                      ref.invalidate(interruptSettingsProvider);
                      await ref
                          .read(homeLiveControllerProvider)
                          .refreshSettings();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('今日额度', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _SettingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('已使用 ${value.usedToday} 次，剩余 ${value.remainingToday} 次'),
                  const SizedBox(height: 6),
                  Text(
                    '预算将在 ${_formatTime(value.nextResetAt)} 自动重置。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('文案通路', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _SettingsCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.cloud_off_outlined),
                  const SizedBox(width: 10),
                  Expanded(child: Text(copyService.cloudStatusText)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('隐私与数据', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _SettingsCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.table_view_outlined),
                title: const Text('导出本地数据'),
                subtitle: const Text('由你主动导出五类 CSV，不会自动上传'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DataExportPage(),
                    ),
                  );
                },
              ),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: 18),
              Text('测试工具', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              _SettingsCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.science_outlined),
                  title: const Text('演示剧本与数据'),
                  subtitle: const Text('切换五种状态并生成 28 天演示记录'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DemoDataPage(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: child,
    );
  }
}

// 总结：设置页管理调度配置并提供用户主动触发的本地数据导出入口。
