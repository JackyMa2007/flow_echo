import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/services/csv_export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
  });

  tearDown(() => database.close());

  test('导出五张表、UTF-8 中文内容和标准 CSV 转义', () async {
    await _seedRows(database);
    final directory = await Directory.systemTemp.createTemp(
      'flow_echo_csv_export_',
    );
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    final service = CsvExportService(
      database,
      clock: () => DateTime(2026, 12, 4, 9, 8, 7),
    );
    final result = await service.exportToDirectory(directory);

    expect(result.files, hasLength(5));
    expect(result.totalRows, 5);
    expect(
      result.files.map((file) => file.fileName),
      containsAll([
        'state_snapshots.csv',
        'study_segments.csv',
        'corrections.csv',
        'notification_decisions.csv',
        'recovery_attempts.csv',
      ]),
    );
    for (final file in result.files) {
      final bytes = await File(file.filePath).readAsBytes();
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.skip(3).toList());
      expect(text, contains('id'));
      expect(text, contains('\r\n'));
    }

    final stateCsv = await File('${directory.path}/state_snapshots.csv')
        .readAsString(encoding: utf8);
    expect(stateCsv, contains('顺流，学习'));
    expect(stateCsv, contains('"包含逗号,和引号""的文本"'));
    expect(stateCsv, contains('data_source'));
  });

  test('用户调用导出时才分享五个文件', () async {
    await _seedRows(database);
    final directory = await Directory.systemTemp.createTemp(
      'flow_echo_csv_share_',
    );
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    List<XFile>? sharedFiles;
    String? sharedText;
    final service = CsvExportService(
      database,
      documentsDirectoryProvider: () async => directory,
      shareHandler: (files, text) async {
        sharedFiles = files;
        sharedText = text;
      },
      clock: () => DateTime(2026, 12, 4, 9, 8, 7),
    );

    final result = await service.exportAndShare();

    expect(result.files, hasLength(5));
    expect(sharedFiles, hasLength(5));
    expect(sharedText, contains('共 5 行'));
  });
}

Future<void> _seedRows(AppDatabase database) async {
  final db = await database.database;
  const now = 1790000000000;
  await db.insert('state_snapshot', {
    'id': 'snapshot-1',
    'scene_session_id': 'session-1',
    'calculated_at': now,
    'investment': 0.7,
    'depletion': 0.3,
    'confidence': 0.8,
    'quadrant': 'flow',
    'evidence_json': '{}',
    'template_text': '顺流，学习',
    'display_text': '包含逗号,和引号"的文本',
  });
  await db.insert('study_segment', {
    'id': 'segment-1',
    'scene_session_id': 'session-1',
    'started_at': now,
    'ended_at': now + 1200000,
    'scene': 'study',
    'feature_json': '{}',
  });
  await db.insert('correction', {
    'id': 'correction-1',
    'snapshot_id': 'snapshot-1',
    'reason': 'wrong_state',
    'old_investment': 0.7,
    'old_depletion': 0.3,
    'new_investment': 0.8,
    'new_depletion': 0.2,
    'old_quadrant': 'flow',
    'new_quadrant': 'challenge',
    'before_baseline_json': '{}',
    'after_baseline_json': '{}',
    'created_at': now,
  });
  await db.insert('notification_decision', {
    'id': 'notification-1',
    'created_at': now,
    'snapshot_id': 'snapshot-1',
    'level': 'l2',
    'cost': 0.4,
    'value': 0.8,
    'budget_remaining': 2,
    'queued': 0,
    'reason': '测试导出',
    'state_code': 'flow',
  });
  await db.insert('recovery_attempt', {
    'id': 'recovery-1',
    'activity_id': 'stand_stretch_1m',
    'started_at': now,
    'completed_at': now + 60000,
    'before_score': 20,
    'after_score': 40,
    'succeeded': 1,
  });
}

// 总结：测试覆盖五张表、UTF-8 BOM、中文、逗号和引号转义，
// 并验证只有调用导出方法时才生成并分享五个 CSV 文件。
