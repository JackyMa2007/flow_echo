import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../domain/models/task_item.dart';
import '../../providers/app_providers.dart';

class TaskPage extends ConsumerStatefulWidget {
  const TaskPage({super.key});

  @override
  ConsumerState<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends ConsumerState<TaskPage> {
  // 4.2.7：页面首次进入时读取全部任务，FutureBuilder 负责加载和错误状态。
  late Future<List<TaskItem>> _tasks;

  @override
  void initState() {
    super.initState();
    _tasks = ref.read(taskRepositoryProvider).allTasks();
  }

  Future<void> _setEnabled(TaskItem task, bool enabled) async {
    // 4.2.7：开关只控制任务是否进入推荐，不删除任务数据。
    await ref.read(taskRepositoryProvider).setEnabled(task.id, enabled);
    if (!mounted) {
      return;
    }
    setState(() {
      // 写入成功后重新查询数据库，确保页面展示的是真实持久化状态。
      _tasks = ref.read(taskRepositoryProvider).allTasks();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('任务库')),
      body: FutureBuilder<List<TaskItem>>(
        future: _tasks,
        builder: (context, snapshot) {
          // 数据尚未加载完成时显示进度条。
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            // 数据库读取失败时展示具体错误，避免显示空白页面。
            return Center(child: Text('任务读取失败：${snapshot.error}'));
          }
          final tasks = snapshot.data ?? const <TaskItem>[];
          if (tasks.isEmpty) {
            return const Center(child: Text('任务库为空'));
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            itemCount: tasks.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              // 第一条固定为简介，其余条目对应数据库中的任务。
              if (index == 0) {
                return const _TaskPageIntro();
              }
              final task = tasks[index - 1];
              return _TaskListTile(
                task: task,
                onChanged: (enabled) => _setEnabled(task, enabled),
              );
            },
          );
        },
      ),
    );
  }
}

class _TaskPageIntro extends StatelessWidget {
  const _TaskPageIntro();

  @override
  Widget build(BuildContext context) {
    return Text(
      '任务库只保存学习任务与认知负荷标签。关闭某条任务后，它不会进入首页推荐。',
      style: Theme.of(context).textTheme.bodyMedium,
    );
  }
}

class _TaskListTile extends StatelessWidget {
  const _TaskListTile({required this.task, required this.onChanged});

  final TaskItem task;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // 4.2.7：不同认知负荷用不同颜色，但文字标签仍然保留。
    final color = _loadColor(task.cognitiveLoad);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(task.title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    // 认知负荷、预计时长、适用象限三个标签会一起展示。
                    _Tag(label: task.cognitiveLoad.label, color: color),
                    _Tag(
                      label: '${task.estimatedMinutes} 分钟',
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    _Tag(
                      label: task.suitableQuadrants
                          .map((quadrant) => quadrant.label)
                          .join(' / '),
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Semantics(
            // 4.2.7：为开关补充可读名称，说明它控制的是推荐参与状态。
            label: '${task.title}是否参与推荐',
            child: Switch(value: task.enabled, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // 通用小标签组件，颜色由外部传入，避免每个标签重复写样式。
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

Color _loadColor(CognitiveLoad load) {
  // 高负荷红、中负荷橙、低负荷绿，与心流状态颜色保持一致。
  return switch (load) {
    CognitiveLoad.high => const Color(0xFFA64545),
    CognitiveLoad.medium => const Color(0xFFA96B1F),
    CognitiveLoad.low => const Color(0xFF2F6D5A),
  };
}
