import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TFLite模型和meta资源已正确打包', () async {
    final model = await rootBundle.load(
      'assets/models/flow_fingerprint.tflite',
    );
    final rawMeta = await rootBundle.loadString(
      'assets/models/flow_fingerprint_meta.json',
    );
    final meta = jsonDecode(rawMeta) as Map<String, dynamic>;

    expect(model.lengthInBytes, greaterThan(0));
    expect(meta['featureCount'], 12);
    expect(meta['featureNames'], hasLength(12));
  });
}

// 总结：宿主测试检查模型文件和12维meta已经进入Flutter资源包，原生推理再由Android真机验证。
