import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants.dart';

/// 4.4.8：拒绝状态与关键数字被改变的云端文案。
///
/// 校验只关心“语义一致性”，不做主观文风判断：
/// 1. 返回状态码必须与本地一致；
/// 2. 云端文本不能出现本地模板之外的数值；
/// 3. 云端文本不能夹带其他象限名称。
class SemanticConsistencyValidator {
  const SemanticConsistencyValidator();

  String? validate({
    required String expectedStateCode,
    required String returnedStateCode,
    required String templateText,
    required String polishedText,
  }) {
    if (returnedStateCode != expectedStateCode) {
      return '状态码被云端改变';
    }
    if (polishedText.trim().isEmpty) {
      return '云端返回空文本';
    }

    final templateNumbers = _numbers(templateText);
    final polishedNumbers = _numbers(polishedText).toList(growable: true);
    for (final number in templateNumbers) {
      if (!polishedNumbers.remove(number)) {
        return '关键数字被云端改变';
      }
    }
    if (polishedNumbers.isNotEmpty) {
      return '云端新增了本地模板之外的数值';
    }

    final expectedLabel = _labelFor(expectedStateCode);
    for (final entry in _stateLabels.entries) {
      if (entry.key == expectedLabel) {
        continue;
      }
      if (polishedText.contains(entry.key) &&
          templateText.contains(entry.key)) {
        continue;
      }
      if (polishedText.contains(entry.key)) {
        return '云端把状态改写成了${entry.key}';
      }
    }
    return null;
  }

  List<String> _numbers(String text) {
    return RegExp(r'\d+(?:\.\d+)?')
        .allMatches(text)
        .map((match) => match.group(0)!)
        .toList(growable: false);
  }

  String _labelFor(String stateCode) {
    return switch (stateCode) {
      'flow' => Quadrant.flow.label,
      'challenge' => Quadrant.challenge.label,
      'idle' => Quadrant.idle.label,
      'struggle' => Quadrant.struggle.label,
      'fuzzy' => Quadrant.fuzzy.label,
      _ => stateCode,
    };
  }

  static const Map<String, String> _stateLabels = {
    '顺流': 'flow',
    '攻坚': 'challenge',
    '空转': 'idle',
    '苦撑': 'struggle',
    '模糊': 'fuzzy',
  };
}

/// 4.4.7：可选的云端润色客户端。
///
/// 只有构建时配置了 `CLOUD_POLISH_ENDPOINT` 才会发请求。接口不可用、
/// 超过 3 秒或返回内容未通过一致性校验时，统一返回 null，由调用方
/// 使用本地模板，绝不阻塞状态卡显示。
class CloudPolisher {
  CloudPolisher({
    http.Client? client,
    String? endpoint,
    this.validator = const SemanticConsistencyValidator(),
  }) : _client = client ?? http.Client(),
       _endpoint =
           endpoint ?? const String.fromEnvironment('CLOUD_POLISH_ENDPOINT');

  final http.Client _client;
  final String _endpoint;
  final SemanticConsistencyValidator validator;

  bool get enabled => _endpoint.trim().isNotEmpty;

  Future<String?> polish({
    required String stateCode,
    required double investment,
    required double depletion,
    required double confidence,
    required String templateText,
  }) async {
    if (!enabled) {
      return null;
    }

    try {
      final response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'stateCode': stateCode,
              'investment': investment,
              'depletion': depletion,
              'confidence': confidence,
              'templateText': templateText,
              'forbiddenChanges': const ['stateCode', 'numbers'],
            }),
          )
          .timeout(cloudPolishTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (payload is! Map<String, Object?>) {
        return null;
      }
      final returnedStateCode = payload['stateCode'];
      final polishedText = payload['polishedText'];
      if (returnedStateCode is! String || polishedText is! String) {
        return null;
      }
      final error = validator.validate(
        expectedStateCode: stateCode,
        returnedStateCode: returnedStateCode,
        templateText: templateText,
        polishedText: polishedText,
      );
      return error == null ? polishedText : null;
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  void dispose() => _client.close();
}

// 总结：这个文件实现可选的云端润色请求与严格语义校验；
// 网络失败或超时不会抛到页面，调用方始终可以继续使用本地模板。
