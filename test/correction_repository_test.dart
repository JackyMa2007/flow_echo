import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/data/db/app_database.dart';
import 'package:flow_echo/data/repositories/baseline_repository.dart';
import 'package:flow_echo/data/repositories/correction_repository.dart';
import 'package:flow_echo/data/repositories/segment_repository.dart';
import 'package:flow_echo/data/repositories/state_repository.dart';
import 'package:flow_echo/domain/models/correction.dart';
import 'package:flow_echo/domain/models/state_snapshot.dart';
import 'package:flow_echo/domain/models/study_segment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late BaselineRepository baselineRepository;
  late CorrectionRepository correctionRepository;
  late SegmentRepository segmentRepository;
  late StateRepository stateRepository;

  final now = DateTime(2026, 11, 28, 9);

  setUp(() {
    database = AppDatabase(
      factory: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
    baselineRepository = BaselineRepository(database);
    correctionRepository = CorrectionRepository(database);
    segmentRepository = SegmentRepository(database);
    stateRepository = StateRepository(database);
  });

  tearDown(() => database.close());

  test('纠正事务更新快照、临时基线和片段权重，撤销后完整恢复', () async {
    await baselineRepository.getActive(now: now);
    await stateRepository.insertSnapshot(
      StateSnapshot(
        id: 'snapshot-correction',
        sceneSessionId: 'session-correction',
        calculatedAt: now,
        investment: 0.4,
        depletion: 0.7,
        confidence: 0.8,
        quadrant: Quadrant.struggle,
        evidence: const {'heartRate': 80, 'hrv': 45, 'inputActivity': 0.35},
        templateText: '苦撑',
        displayText: '苦撑',
      ),
    );
    await segmentRepository.insertSegments([
      StudySegment(
        id: 'segment-correction',
        sceneSessionId: 'session-correction',
        startedAt: now,
        endedAt: now.add(const Duration(minutes: 20)),
        scene: SceneType.study,
      ),
    ]);

    final correction = await correctionRepository.applyCorrection(
      CorrectionDraft(
        snapshotId: 'snapshot-correction',
        reason: CorrectionReason.wrongState,
        oldInvestment: 0.4,
        oldDepletion: 0.7,
        newInvestment: 0.65,
        newDepletion: 0.35,
        oldQuadrant: Quadrant.struggle,
        newQuadrant: Quadrant.flow,
        evidence: const {'heartRate': 80, 'hrv': 45, 'inputActivity': 0.35},
        affectedSegmentId: 'segment-correction',
        createdAt: now,
      ),
    );

    final active = await baselineRepository.getActive(now: now);
    final correctedSnapshot = await stateRepository.findById(
      'snapshot-correction',
    );
    final correctedSegment = await segmentRepository.findById(
      'segment-correction',
    );
    final summary = await correctionRepository.calibrationSummary(
      now.subtract(const Duration(days: 7)),
    );

    expect(active.kind, 'temporary');
    expect(active.expiresAt, isNotNull);
    expect(correctedSnapshot!.corrected, isTrue);
    expect(correctedSegment!.sampleWeight, closeTo(0.6, 0.0001));
    expect(summary.correctionCount, 1);
    expect(summary.currentConsistencyRate, 1);

    await correctionRepository.undoCorrection(correction.id);
    final restoredBaseline = await baselineRepository.getActive(now: now);
    final restoredSnapshot = await stateRepository.findById(
      'snapshot-correction',
    );
    final restoredSegment = await segmentRepository.findById(
      'segment-correction',
    );
    final restoredCorrection = await correctionRepository.findById(
      correction.id,
    );

    expect(restoredBaseline.id, 'baseline-default');
    expect(restoredBaseline.kind, 'default');
    expect(restoredSnapshot!.corrected, isFalse);
    expect(restoredSegment!.sampleWeight, closeTo(1, 0.0001));
    expect(restoredCorrection!.undoneAt, isNotNull);
  });
}
