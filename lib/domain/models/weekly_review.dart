import '../../core/constants.dart';

/// 4.4.9：最近 7 天周回顾聚合结果。
///
/// 页面只展示这里已经整理好的三类数据：
/// - 数据覆盖情况；
/// - 客观统计值；
/// - 固定三条结论和一条微尝试。
class WeeklyReviewData {
  const WeeklyReviewData({
    required this.from,
    required this.to,
    required this.dataDayCount,
    required this.totalStudyMinutes,
    required this.segmentCounts,
    required this.mostFrequentFlowPeriod,
    required this.bestRecoveryActivity,
    required this.correctionCount,
    required this.activeInterruptCount,
    required this.budgetUsageRate,
    required this.conclusions,
    required this.microAction,
  });

  final DateTime from;
  final DateTime to;
  final int dataDayCount;
  final int totalStudyMinutes;
  final Map<Quadrant, int> segmentCounts;
  final String? mostFrequentFlowPeriod;
  final String? bestRecoveryActivity;
  final int correctionCount;
  final int activeInterruptCount;
  final double budgetUsageRate;
  final List<String> conclusions;
  final String microAction;

  bool get hasFullCoverage => dataDayCount >= weeklyReviewDays;

  /// 4.4.10：少于 7 天时必须明确告知样本覆盖不足。
  String get coverageMessage => hasFullCoverage
      ? '当前统计覆盖完整 7 天。'
      : '当前仅统计 $dataDayCount 天数据，结论会随样本增加而变化。';
}

// 总结：这个模型固定承载周回顾的覆盖天数、统计值、三条结论和微尝试，
// 页面不负责计算，只负责展示。
