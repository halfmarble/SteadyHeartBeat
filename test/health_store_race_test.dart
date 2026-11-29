import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'helpers/fakes.dart';

// The health profile is one JSON file that every save rewrites whole from the
// in-memory fields, and those fields hold the stored values only once the
// constructor's unawaited _loadPrefs has read the file. A health write that
// runs before that (a manual setter, the Refresh button, Delete all data) must
// wait for it: otherwise its save drops the other stored fields, or the load
// undoes the tap or the wipe.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('shb_health_race_');
    PathProviderPlatform.instance = FakePathProvider(tempDir.path);
    SharedPreferences.setMockInitialValues({});
    // The stored profile of a user who entered age 50, sex, HRV and weight.
    final dir = Directory('${tempDir.path}/private')..createSync(recursive: true);
    File('${dir.path}/health_profile.json').writeAsStringSync(jsonEncode({
      'dangerZoneThreshold': 156,
      'manualAge': 50,
      'healthAge': 50,
      'maxHeartRate': 173,
      'zone1End': 87,
      'zone2Start': 104,
      'zone3Start': 121,
      'zone4Start': 138,
      'zone5Start': 156,
      'manualHrv': 55.0,
      'manualWeight': 80.0,
      'manualSex': 'female',
    }));
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  File healthFile() => File('${tempDir.path}/private/health_profile.json');
  Map<String, dynamic> stored() =>
      jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;

  Future<void> settle(WorkoutProvider p, Future<void> op) async {
    await p.initialized;
    await op;
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  WorkoutProvider make() =>
      WorkoutProvider(tts: FakeTtsService(), workout: FakeWorkoutService());

  test('a manual metric set before the load keeps the tap and the stored fields',
      () async {
    final p = make();
    final op = p.setManualVo2Max(48); // same turn as the constructor
    await settle(p, op);
    expect(p.manualVo2Max, 48, reason: 'the load must not undo the tap');
    expect(p.manualAge, 50);
    expect(p.manualHrvMs, 55);
    final s = stored();
    expect(s['manualVo2Max'], 48, reason: 'the tap is stored');
    expect(s['manualAge'], 50, reason: 'the early save must not drop it');
    expect(s['manualHrv'], 55);
    expect(s['manualWeight'], 80);
    expect(s['manualSex'], 'female');
    expect(s['zone5Start'], 156);
    p.dispose();
  });

  test('a manual age set before the load keeps the tap and the stored fields',
      () async {
    final p = make();
    final op = p.setManualAge(40);
    await settle(p, op);
    expect(p.manualAge, 40);
    expect(p.maxHeartRate, 180); // round(208 − 0.7·40)
    expect(p.manualSex, 'female');
    final s = stored();
    expect(s['manualAge'], 40);
    expect(s['maxHeartRate'], 180);
    expect(s['manualHrv'], 55, reason: 'the early save must not drop it');
    expect(s['manualSex'], 'female');
    p.dispose();
  });

  test('a manual sex set before the load keeps the tap and the stored fields',
      () async {
    final p = make();
    final op = p.setManualSex('male');
    await settle(p, op);
    expect(p.manualSex, 'male', reason: 'the load must not undo the tap');
    expect(p.manualAge, 50);
    final s = stored();
    expect(s['manualSex'], 'male');
    expect(s['manualAge'], 50, reason: 'the early save must not drop it');
    expect(s['manualHrv'], 55);
    p.dispose();
  });

  test('Refresh from Apple Health before the load keeps the stored fields',
      () async {
    final p = make();
    final op = p.refreshHealthData(); // Apple Health has nothing to adopt
    await settle(p, op);
    expect(p.manualHrvMs, 55);
    final s = stored();
    expect(s['manualAge'], 50);
    expect(s['manualHrv'], 55);
    expect(s['manualSex'], 'female');
    p.dispose();
  });

  test('Delete all data before the load stays deleted', () async {
    final p = make();
    final op = p.clearAllData();
    await settle(p, op);
    expect(p.manualAge, isNull, reason: 'the load must not bring it back');
    expect(p.manualHrvMs, isNull);
    expect(p.manualSex, isNull);
    final s = healthFile().existsSync() ? stored() : <String, dynamic>{};
    expect(s.containsKey('manualAge'), isFalse,
        reason: 'no stored health field survives the wipe');
    expect(s.containsKey('manualHrv'), isFalse);
    expect(s.containsKey('manualSex'), isFalse);
    p.dispose();
  });
}
