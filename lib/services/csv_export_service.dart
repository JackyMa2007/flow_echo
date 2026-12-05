import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db/app_database.dart';

/// 单个 CSV 文件的导出结果。
class CsvExportFile {
  const CsvExportFile({
    required this.tableName,
    required this.fileName,
    required this.filePath,
    required this.rowCount,
  });

  final String tableName;
  final String fileName;
  final String filePath;
  final int rowCount;
}

/// 一次用户主动导出产生的全部文件。
class CsvExportResult {
  const CsvExportResult({required this.directoryPath, required this.files});

  final String directoryPath;
  final List<CsvExportFile> files;

  int get totalRows => files.fold(0, (total, file) => total + file.rowCount);
}

typedef DocumentsDirectoryProvider = Future<Directory> Function();
typedef CsvShareHandler = Future<void> Function(
  List<XFile> files,
  String shareText,
);

/// 查询本地数据库并导出五类业务数据。
///
/// 页面打开时不会读取或生成任何文件；只有用户点击导出按钮后才会调用
/// [exportAndShare]。CSV 使用 UTF-8 BOM，确保 Excel 正确显示中文。
class CsvExportService {
  CsvExportService(
    this._database, {
    this._documentsDirectoryProvider,
    this._shareHandler,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final DocumentsDirectoryProvider? _documentsDirectoryProvider;
  final CsvShareHandler? _shareHandler;
  final DateTime Function() _clock;

  static const List<String> tableNames = [
    'state_snapshot',
    'study_segment',
    'correction',
    'notification_decision',
    'recovery_attempt',
  ];

  static const Map<String, String> _orderBy = {
    'state_snapshot': 'calculated_at DESC',
    'study_segment': 'started_at DESC',
    'correction': 'created_at DESC',
    'notification_decision': 'created_at DESC',
    'recovery_attempt': 'started_at DESC',
  };

  static const Map<String, String> _fileNameByTable = {
    'state_snapshot': 'state_snapshots.csv',
    'study_segment': 'study_segments.csv',
    'correction': 'corrections.csv',
    'notification_decision': 'notification_decisions.csv',
    'recovery_attempt': 'recovery_attempts.csv',
  };

  /// 创建导出目录、写入 CSV，然后打开系统分享面板。
  Future<CsvExportResult> exportAndShare() async {
    final documentsDirectory =
        await (_documentsDirectoryProvider ??
            getApplicationDocumentsDirectory)();
    final exportDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'flow_echo_exports',
        'export_${_formatTimestamp(_clock())}',
      ),
    );
    final result = await exportToDirectory(exportDirectory);
    final shareFiles = result.files
        .map((file) => XFile(file.filePath, mimeType: 'text/csv'))
        .toList(growable: false);
    await (_shareHandler ?? _shareFiles)(
      shareFiles,
      '心流回响本地数据导出，共 ${result.totalRows} 行',
    );
    return result;
  }

  /// 把五张表写入指定目录，便于测试，也避免测试弹出系统分享面板。
  Future<CsvExportResult> exportToDirectory(Directory directory) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final database = await _database.database;
    final tables = await database.transaction((transaction) async {
      final exports = <_TableExportData>[];
      for (final tableName in tableNames) {
        final tableInfo = await transaction.rawQuery(
          'PRAGMA table_info($tableName)',
        );
        final columns = tableInfo
            .map((row) => row['name']! as String)
            .toList(growable: false);
        final rows = await transaction.query(
          tableName,
          orderBy: _orderBy[tableName],
        );
        exports.add(
          _TableExportData(tableName: tableName, columns: columns, rows: rows),
        );
      }
      return exports;
    });

    final files = <CsvExportFile>[];
    for (final table in tables) {
      final fileName = _fileNameByTable[table.tableName]!;
      final file = File(path.join(directory.path, fileName));
      final csvText = _encodeCsv(table.columns, table.rows);
      await file.writeAsBytes(utf8.encode('\uFEFF$csvText'), flush: true);
      files.add(
        CsvExportFile(
          tableName: table.tableName,
          fileName: fileName,
          filePath: file.path,
          rowCount: table.rows.length,
        ),
      );
    }

    return CsvExportResult(directoryPath: directory.path, files: files);
  }

  String _encodeCsv(List<String> columns, List<Map<String, Object?>> rows) {
    final buffer = StringBuffer();
    buffer.write(columns.map(_escapeCell).join(','));
    buffer.write('\r\n');
    for (final row in rows) {
      buffer.write(columns.map((column) => _escapeCell(row[column])).join(','));
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  String _escapeCell(Object? value) {
    if (value == null) {
      return '';
    }
    final text = value.toString();
    final escaped = text.replaceAll('"', '""');
    if (text.contains(',') ||
        text.contains('"') ||
        text.contains('\r') ||
        text.contains('\n')) {
      return '"$escaped"';
    }
    return escaped;
  }

  Future<void> _shareFiles(List<XFile> files, String shareText) async {
    await SharePlus.instance.share(
      ShareParams(files: files, text: shareText, subject: '心流回响 CSV 导出'),
    );
  }

  String _formatTimestamp(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}'
        '${twoDigits(value.month)}'
        '${twoDigits(value.day)}_'
        '${twoDigits(value.hour)}'
        '${twoDigits(value.minute)}'
        '${twoDigits(value.second)}';
  }
}

class _TableExportData {
  const _TableExportData({
    required this.tableName,
    required this.columns,
    required this.rows,
  });

  final String tableName;
  final List<String> columns;
  final List<Map<String, Object?>> rows;
}

// 总结：这个服务把五类本地业务表导出为 UTF-8 CSV，
// 只有用户点击按钮时才查询数据库，并通过系统分享面板交给用户处理。
