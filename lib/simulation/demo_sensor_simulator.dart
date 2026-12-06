import 'dart:math';

import 'package:uuid/uuid.dart';

import '../core/constants.dart';
import '../domain/models/baseline_state.dart';
import '../domain/models/sensor_window.dart';
import 'sensor_simulator.dart';
import 'simulation_profiles.dart';
import 'simulation_scenario.dart';

/// 在正式模拟器基础上，为五种演示剧本提供更明确的初始状态。
class DemoSensorSimulator extends SensorSimulator {
  DemoSensorSimulator({
    super.seed,
    super.scenario,
    super.scene,
    BaselineState? baseline,
    DateTime Function()? clock,
  }) : _random = Random(seed),
       _scenario = scenario,
       _scene = scene,
       super(baseline: baseline, clock: clock) {
    _baseline = baseline ?? BaselineState.initial((clock ?? DateTime.now)());
    _heartRate = _baseline.heartRate;
    _hrv = _baseline.hrv;
    _inputActivity = _baseline.inputActivity;
    _sedentaryMinutes = switch (_scenario) {
      SimulationScenario.flow => 5,
      SimulationScenario.challenge => 30,
      SimulationScenario.idle => idleSedentaryMinutes,
      SimulationScenario.struggle => 30,
      SimulationScenario.fuzzy => 45,
    };
    _unlockCount = _baseline.unlockPer10Min;
    _appSwitchCount = 2;
  }

  final Random _random;
  final Uuid _uuid = const Uuid();

  late final BaselineState _baseline;
  late double _heartRate;
  late double _hrv;
  late double _inputActivity;
  late double _sedentaryMinutes;
  late double _unlockCount;
  late double _appSwitchCount;

  SimulationScenario _scenario;
  SceneType _scene;
  DateTime? _lastCapturedAt;

  @override
  void setScenario(SimulationScenario scenario) {
    _scenario = scenario;
    if (scenario == SimulationScenario.idle) {
      _sedentaryMinutes = max(_sedentaryMinutes, idleSedentaryMinutes);
    }
  }

  @override
  void setScene(SceneType scene) {
    _scene = scene;
  }

  @override
  SensorWindow next({DateTime? now, String dataSource = 'simulated'}) {
    final profile = _demoProfile(_scenario);
    final capturedAt =
        now ??
        _lastCapturedAt?.add(SensorSimulator.sampleInterval) ??
        DateTime.now();
    final targetHeartRate =
        _baseline.heartRate + profile.heartRateOffset.sample(_random);
    final targetHrv = _baseline.hrv * profile.hrvMultiplier.sample(_random);
    final targetInput = profile.inputActivity.sample(_random);
    final targetSedentary = profile.sedentaryMinutes.sample(_random);
    final targetUnlock = profile.unlockCount.sample(_random).toDouble();
    final targetSwitch = profile.appSwitchCount.sample(_random).toDouble();

    _heartRate = _drift(_heartRate, targetHeartRate, 4);
    _hrv = _drift(_hrv, targetHrv, 6);
    _inputActivity = _drift(_inputActivity, targetInput, 0.15);
    _sedentaryMinutes = _drift(_sedentaryMinutes, targetSedentary, 5);
    _unlockCount = _drift(_unlockCount, targetUnlock, 2);
    _appSwitchCount = _drift(_appSwitchCount, targetSwitch, 2);
    _lastCapturedAt = capturedAt;

    return SensorWindow(
      id: _uuid.v4(),
      capturedAt: capturedAt,
      scene: _scene,
      heartRate: _heartRate,
      hrv: _hrv,
      sedentaryMinutes: _sedentaryMinutes,
      unlockCount: _unlockCount.round(),
      inputActivity: _inputActivity,
      appSwitchCount: _appSwitchCount.round(),
      dataSource: dataSource,
    );
  }

  SimulationProfile _demoProfile(SimulationScenario scenario) {
    final base = simulationProfiles[scenario]!;
    return switch (scenario) {
      SimulationScenario.challenge => SimulationProfile(
        heartRateOffset: const DoubleRange(25, 35),
        hrvMultiplier: const DoubleRange(0.10, 0.20),
        inputActivity: base.inputActivity,
        unlockCount: base.unlockCount,
        appSwitchCount: base.appSwitchCount,
        sedentaryMinutes: const DoubleRange(20, 35),
      ),
      SimulationScenario.struggle => SimulationProfile(
        heartRateOffset: const DoubleRange(25, 38),
        hrvMultiplier: const DoubleRange(0.08, 0.18),
        inputActivity: const DoubleRange(0.00, 0.12),
        unlockCount: const IntRange(9, 12),
        appSwitchCount: const IntRange(9, 12),
        sedentaryMinutes: const DoubleRange(20, 35),
      ),
      SimulationScenario.fuzzy => SimulationProfile(
        heartRateOffset: const DoubleRange(20, 30),
        hrvMultiplier: const DoubleRange(0.50, 0.70),
        inputActivity: base.inputActivity,
        unlockCount: base.unlockCount,
        appSwitchCount: base.appSwitchCount,
        sedentaryMinutes: const DoubleRange(45, 60),
      ),
      _ => base,
    };
  }

  static double _drift(double current, double target, double step) {
    if ((target - current).abs() <= step) {
      return target;
    }
    return current + (target > current ? step : -step);
  }
}

// 总结：这个模拟器让演示模式开始时即处于对应场景，避免等待数十分钟才看到目标象限。
