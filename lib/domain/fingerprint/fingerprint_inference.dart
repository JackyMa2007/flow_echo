import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// 加载本地TFLite心流指纹模型并执行推理。
class FingerprintInference {
  Interpreter? _interpreter;
  int _featureCount = 0;

  int get featureCount => _featureCount;

  Future<void> load() async {
    final metaRaw = await rootBundle.loadString(
      'assets/models/flow_fingerprint_meta.json',
    );
    final meta = jsonDecode(metaRaw) as Map<String, dynamic>;
    _featureCount = meta['featureCount']! as int;

    _interpreter = await Interpreter.fromAsset(
      'assets/models/flow_fingerprint.tflite',
    );
    final inputShape = _interpreter!.getInputTensor(0).shape;
    if (inputShape.length != 2 || inputShape.last != _featureCount) {
      throw StateError('TFLite输入形状与meta不一致：$inputShape');
    }
  }

  Future<double> predict(List<double> features) async {
    final interpreter = _interpreter;
    if (interpreter == null) {
      throw StateError('TFLite模型尚未加载');
    }
    if (features.length != _featureCount) {
      throw ArgumentError.value(
        features.length,
        'features',
        '期望$_featureCount维特征',
      );
    }

    final input = [features];
    final output = [List<double>.filled(1, 0)];
    interpreter.run(input, output);
    return output.first.first.clamp(0.0, 1.0).toDouble();
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
  }
}

// 总结：这个文件只负责加载本地TFLite模型，传入12维特征并返回0到1之间的顺流概率。
