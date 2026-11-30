import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/services/recovery_activity_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('本地恢复活动JSON可以加载并按场景筛选', () async {
    final activities = await const RecoveryActivityLoader().load();

    expect(activities, hasLength(8));
    expect(
      activities.any((activity) => activity.scenes.contains(SceneType.study)),
      isTrue,
    );
    expect(
      activities.every((activity) => activity.baseRecoveryScore > 0),
      isTrue,
    );
  });
}

// 总结：这个测试确认APK中确实包含恢复活动JSON，且活动可以被解析并用于场景筛选。
