import '../models/study_segment.dart';

/// 把多条本地学习片段转换成 TFLite 需要的固定12维特征。
class FingerprintFeatureBuilder {
  const FingerprintFeatureBuilder();

  static const List<String> featureNames = [
    'timeSin',
    'timeCos',
    'isStudy',
    'isClass',
    'durationNorm',
    'hasSmallGoal',
    'walkedBefore',
    'coffeeBefore',
    'musicBefore',
    'alone',
    'lowFrequencyNoise',
    'taskTypeCode',
  ];

  List<double> build(List<StudySegment> segments) {
    if (segments.isEmpty) {
      return List<double>.filled(featureNames.length, 0);
    }

    final totals = List<double>.filled(featureNames.length, 0);
    for (final segment in segments) {
      final features = segment.features;
      totals[0] += _number(features['timeSin']);
      totals[1] += _number(features['timeCos']);
      totals[2] += segment.scene.name == 'study' ? 1 : 0;
      totals[3] += segment.scene.name == 'classSession' ? 1 : 0;
      totals[4] += _number(features['durationMinutes']) / 20;
      totals[5] += _bool(features['hasSmallGoal']);
      totals[6] += _bool(features['walkedBefore']);
      totals[7] += _bool(features['coffeeBefore']);
      totals[8] += _bool(features['musicBefore']);
      totals[9] += _bool(features['alone']);
      totals[10] += _bool(features['lowFrequencyNoise']);
      totals[11] += _taskTypeCode(features['taskType']);
    }

    return totals
        .map((value) => (value / segments.length).clamp(0.0, 1.0).toDouble())
        .toList(growable: false);
  }

  double _number(Object? value) {
    return value is num ? value.toDouble() : 0;
  }

  double _bool(Object? value) {
    return value == true ? 1 : 0;
  }

  double _taskTypeCode(Object? value) {
    return switch (value) {
      'practice' => 0.25,
      'reading' => 0.5,
      'writing' => 0.75,
      'review' => 1.0,
      _ => 0.0,
    };
  }
}

// 总结：这个文件把不同片段的scene、时间、目标和任务类型取平均，整理成模型固定12维输入。
