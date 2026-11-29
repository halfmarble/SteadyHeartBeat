import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/services/health_profile_store.dart';
import 'helpers/fakes.dart';

// "Delete all data" awaits several file operations. A save built while they
// run (a setter, the save after a HealthKit fetch) must not bring the old
// profile back after the clear: the in-memory fields are reset first, so such
// a save writes the defaults.

/// A path provider whose n-th documents-path call after [arm] stops until
/// [release] completes, so a test can act while a wipe is half done.
class _GatedPathProvider extends FakePathProvider {
  _GatedPathProvider(super.basePath);
  int _remaining = -1;
  Completer<void> entered = Completer<void>();
  Completer<void> release = Completer<void>();

  void arm(int n) {
    _remaining = n;
    entered = Completer<void>();
    release = Completer<void>();
  }

  @override
  Future<String?> getApplicationDocumentsPath() async {
    if (_remaining > 0 && --_remaining == 0) {
      entered.complete();
      await release.future;
    }
    return basePath;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _GatedPathProvider gate;
  final seeded = jsonEncode({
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
  });

  File healthFile() => File('${tempDir.path}/private/health_profile.json');
  File sessionFile() => File('${tempDir.path}/sessions/s1.json');

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('shb_clear_race_');
    gate = _GatedPathProvider(tempDir.path);
    PathProviderPlatform.instance = gate;
    SharedPreferences.setMockInitialValues({});
    HealthProfileStore.debugResetForTest();
    Directory('${tempDir.path}/private').createSync(recursive: true);
    Directory('${tempDir.path}/sessions').createSync(recursive: true);
    healthFile().writeAsStringSync(seeded);
    sessionFile().writeAsStringSync('{}');
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<WorkoutProvider> make() async {
    final p = WorkoutProvider(
      tts: FakeTtsService(),
      workout: FakeWorkoutService(),
    );
    await p.initialized;
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(p.manualAge, 50, reason: 'the seeded profile loaded');
    return p;
  }

  test(
    'a save built during Delete all data does not bring the old profile back',
    () async {
      final p = await make();
      gate.arm(2); // 1st: deleteAll's _dir(); 2nd: HealthProfileStore.clear()
      final f = p.clearAllData();
      await gate.entered.future;
      expect(
        healthFile().existsSync(),
        isTrue,
        reason: 'clear has not run yet',
      );
      expect(sessionFile().existsSync(), isFalse, reason: 'deleteAll has run');
      final s = p.setManualVo2Max(48);
      gate.release.complete();
      await f;
      await s;
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      // The save made during the wipe lands after the clear, and holds the
      // defaults plus its own new value: none of the 12 seeded values came back.
      expect(healthFile().existsSync(), isTrue,
          reason: 'the save made during the wipe landed after the clear');
      final stored =
          jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
      expect(stored, {'dangerZoneThreshold': 175, 'manualVo2Max': 48.0});
      p.dispose();
    },
  );

  test(
    'Delete all data resets the health fields before the wipe awaits anything',
    () async {
      final p = await make();
      gate.arm(2);
      final f = p.clearAllData();
      expect(p.manualAge, isNull);
      expect(p.manualSex, isNull);
      expect(p.healthAge, isNull);
      expect(p.maxHeartRate, isNull);
      expect(p.zone5Start, isNull);
      expect(p.manualHrvMs, isNull);
      expect(p.manualWeightKg, isNull);
      expect(p.dangerZoneThreshold, 175);
      await gate.entered.future;
      gate.release.complete();
      await f;
      p.dispose();
    },
  );
}
