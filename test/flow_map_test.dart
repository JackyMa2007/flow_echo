import 'dart:ui';

import 'package:flow_echo/core/constants.dart';
import 'package:flow_echo/features/home/widgets/flow_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const chart = Rect.fromLTRB(10, 20, 210, 220);

  test('心流地图四个角映射正确', () {
    expect(FlowMapPainter.mapPointToCanvas(0, 0, chart), const Offset(10, 220));
    expect(
      FlowMapPainter.mapPointToCanvas(1, 0, chart),
      const Offset(210, 220),
    );
    expect(FlowMapPainter.mapPointToCanvas(0, 1, chart), const Offset(10, 20));
    expect(FlowMapPainter.mapPointToCanvas(1, 1, chart), const Offset(210, 20));
  });

  test('坐标超出 0 到 1 时会被限制在地图内', () {
    expect(
      FlowMapPainter.mapPointToCanvas(-0.5, -1, chart),
      const Offset(10, 220),
    );
    expect(
      FlowMapPainter.mapPointToCanvas(1.5, 2, chart),
      const Offset(210, 20),
    );
  });

  test('拖拽反算坐标同样限制在 0 到 1', () {
    expect(FlowMapPainter.canvasPointToMap(const Offset(-100, 500), chart), (
      0.0,
      0.0,
    ));
    expect(FlowMapPainter.canvasPointToMap(const Offset(500, -100), chart), (
      1.0,
      1.0,
    ));
    expect(FlowMapPainter.canvasPointToMap(const Offset(110, 120), chart), (
      0.5,
      0.5,
    ));
  });

  testWidgets('拖动结束时只提交一次预览坐标', (tester) async {
    final calls = <(double, double)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 343,
              child: FlowMap(
                investment: 0.7,
                depletion: 0.3,
                confidence: 0.8,
                quadrant: Quadrant.flow,
                onCorrectionRequested: (investment, depletion) async {
                  calls.add((investment, depletion));
                  return false;
                },
              ),
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(FlowMap));
    await tester.dragFrom(rect.center, const Offset(120, -80));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single.$1, inInclusiveRange(0, 1));
    expect(calls.single.$2, inInclusiveRange(0, 1));
  });
}
