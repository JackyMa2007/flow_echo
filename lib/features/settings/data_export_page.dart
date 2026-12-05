import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../services/csv_export_service.dart';

/// 第五周：用户主动导出五类本地数据。
class DataExportPage extends ConsumerStatefulWidget {
  const DataExportPage({super.key});

  @override
  ConsumerState<DataExportPage> createState() => _DataExportPageState();
}

class _DataExportPageState extends ConsumerState<DataExportPage> {
  bool _isExporting = false;
  CsvExportResult? _lastResult;

  Future<void> _export() async {
    setState(() => _isExporting = true);
    try {
      final result = await ref.read(csvExportServiceProvider).exportAndShare();
      if (!mounted) {
        return;
      }
      setState(() => _lastResult = result);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导出完成，共 ${result.totalRows} 行数据')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$error')));
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _lastResult;
    return Scaffold(
      appBar: AppBar(title: const Text('导出本地数据')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text('导出内容', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          const _ExportCard(
            child: Text(
              '将生成五类 UTF-8 CSV：状态快照、学习片段、纠正记录、'
              '通知决策和恢复尝试。字段名与数据库列名保持一致。',
            ),
          ),
          const SizedBox(height: 18),
          Text('隐私说明', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          const _ExportCard(
            child: Text(
              '只有点击“导出并分享”后才会读取本机数据库。数据不会自动上传，'
              '最终由你在系统分享面板中选择保存位置或发送方式。',
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: _isExporting ? null : _export,
            icon: _isExporting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_outlined),
            label: Text(_isExporting ? '正在导出...' : '导出并分享'),
          ),
          if (result != null) ...[
            const SizedBox(height: 22),
            Text('最近一次导出', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _ExportCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('共 ${result.totalRows} 行'),
                  const SizedBox(height: 8),
                  for (final file in result.files)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('${file.fileName}：${file.rowCount} 行'),
                    ),
                  const SizedBox(height: 8),
                  SelectableText(
                    result.directoryPath,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  const _ExportCard({required this.child});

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

// 总结：页面说明导出范围与隐私边界，只在按钮点击后生成 CSV 并打开系统分享。
