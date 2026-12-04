import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/plus_api.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/services/health_profile_store.dart';
import 'helpers/fakes.dart';

// A stored setting of the wrong type (a key an older build stored as another
// type, a damaged plist) counts as unset. It must not stop the launch load
// part way: the health profile has to be read and held, or the next health
// save writes the defaults over the stored profile.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  File healthFile() => File('${tempDir.path}/private/health_profile.json');

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('shb_prefs_wrong_type_');
    PathProviderPlatform.instance = FakePathProvider(tempDir.path);
    SharedPreferences.setMockInitialValues({});
    HealthProfileStore.debugResetForTest();
    Directory('${tempDir.path}/private').createSync(recursive: true);
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  WorkoutProvider make() =>
      WorkoutProvider(tts: FakeTtsService(), workout: FakeWorkoutService());

  Future<void> settle() async {
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('a setting of the wrong type does not let a later save wipe the profile',
      () async {
    SharedPreferences.setMockInitialValues({
      'announceInterval': 'x',
      'deltaThreshold': 15,
      'useImperial': false,
    });
    healthFile().writeAsStringSync(jsonEncode({
      'manualAge': 50,
      'manualSex': 'female',
      'manualHrv': 55.0,
    }));
    final p = make();
    await p.initialized;
    expect(p.announceIntervalSeconds, 60);
    expect(p.deltaThreshold, 15);
    expect(p.useImperial, false);
    expect(p.manualAge, 50);
    await p.setManualVo2Max(48);
    await settle();
    final stored =
        jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
    expect(stored['manualAge'], 50);
    expect(stored['manualSex'], 'female');
    expect(stored['manualVo2Max'], 48);
    p.dispose();
  });

  test('a store value of the wrong type counts as unset', () async {
    healthFile().writeAsStringSync(jsonEncode({
      'manualAge': 'fifty',
      'manualSex': 'female',
      'manualHrv': 55.0,
    }));
    final p = make();
    await p.initialized;
    expect(p.manualAge, isNull);
    expect(p.manualSex, 'female');
    expect(p.manualHrvMs, 55.0);
    p.dispose();
  });

  test('store values of the wrong type in double and string fields count as '
      'unset, and a later save keeps the rest', () async {
    healthFile().writeAsStringSync(jsonEncode({
      'manualAge': 50,
      'manualSex': 5,
      'manualHrv': 'x',
      'healthSex': 'male',
      'manualWeight': 80.0,
    }));
    final p = make();
    await p.initialized;
    expect(p.manualSex, isNull);
    expect(p.manualHrvMs, isNull);
    expect(p.manualAge, 50);
    expect(p.healthSex, 'male');
    await p.setManualVo2Max(48);
    await settle();
    final stored =
        jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
    expect(stored['manualAge'], 50);
    expect(stored['healthSex'], 'male');
    expect(stored['manualWeight'], 80.0);
    expect(stored['manualVo2Max'], 48);
    p.dispose();
  });

  test('every launch setting of the wrong type takes its default without a '
      'throw', () async {
    SharedPreferences.setMockInitialValues({
      for (final k in [
        'announceInterval', 'deltaAnnounceEnabled', 'deltaThreshold',
        'welcomeEnabled', 'chartHaptics', 'zoneCoachingEnabled', 'targetZone',
        'boxingRoundsEnabled', 'roundSecs', 'restSecs', 'totalRounds',
        'roundWarnEnabled', 'useImperial', 'saveToHealth',
      ])
        k: 'x',
      'trendsCache': 5,
      'workoutType': 5,
    });
    final logs = <String>[];
    final saved = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    try {
      final p = make();
      await p.initialized;
      expect(logs.where((l) => l.contains('reading settings failed')), isEmpty,
          reason: 'a launch read still throws on a wrong type');
      expect(p.announceIntervalSeconds, 60);
      expect(p.deltaThreshold, 10);
      expect(p.roundSecs, 180);
      expect(p.restSecs, 60);
      expect(p.totalRounds, 12);
      expect(p.useImperial, true);
      expect(p.saveToHealth, true);
      expect(p.selectedWorkoutType, WorkoutType.walking);
      p.dispose();
    } finally {
      debugPrint = saved;
    }
  });

  test('a settings read that throws does not skip the health load', () async {
    healthFile().writeAsStringSync(jsonEncode({
      'manualAge': 50,
      'manualSex': 'female',
    }));
    final logs = <String>[];
    final saved = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    try {
      final p = WorkoutProvider(
          tts: FakeTtsService(),
          workout: FakeWorkoutService(),
          plusFactory: (_) => _ThrowingLoadPlus());
      await p.initialized;
      expect(logs.where((l) => l.contains('reading settings failed')),
          isNotEmpty);
      expect(p.manualAge, 50);
      await p.setManualVo2Max(48);
      await settle();
      final stored =
          jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
      expect(stored['manualAge'], 50);
      expect(stored['manualSex'], 'female');
      expect(stored['manualVo2Max'], 48);
      p.dispose();
    } finally {
      debugPrint = saved;
    }
  });

  test('a legacy double key holding an int is migrated, not dropped', () async {
    SharedPreferences.setMockInitialValues({'manualHrv': 55});
    final p = make();
    await p.initialized;
    await settle();
    expect(p.manualHrvMs, 55.0);
    final stored =
        jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
    expect(stored['manualHrv'], 55.0);
    p.dispose();
  });

  test('a legacy prefs health key of the wrong type counts as unset', () async {
    SharedPreferences.setMockInitialValues({
      'manualAge': 'fifty',
      'healthSex': 5,
      'manualSex': 'female',
    });
    final p = make();
    await p.initialized;
    expect(p.manualAge, isNull);
    expect(p.healthSex, isNull);
    expect(p.manualSex, 'female');
    p.dispose();
  });
}

/// The inert module, except that reading its settings throws: stands in for
/// any settings read that fails part way.
class _ThrowingLoadPlus extends NoPlusFeatures {
  @override
  void loadPrefs(SharedPreferences prefs) => throw StateError('test');
}
