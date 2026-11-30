import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/models/recovery_activity.dart';

/// 从打包进APK的本地JSON读取恢复活动池，不需要联网。
class RecoveryActivityLoader {
  const RecoveryActivityLoader();

  static const String assetPath = 'assets/data/recovery_activities.json';

  Future<List<RecoveryActivity>> load() async {
    final raw = await rootBundle.loadString(assetPath);
    final items = jsonDecode(raw) as List;
    return items
        .map((item) => RecoveryActivity.fromJson(item as Map<String, Object?>))
        .toList(growable: false);
  }
}

// 总结：这个文件只读取本地恢复活动JSON，并把内容转换成RecoveryActivity列表。
