import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/services/export_service.dart';
import 'package:steady_heart_beat/services/health_profile_store.dart';
import 'helpers/fakes.dart';

// The health profile is one JSON file that every save rewrites whole from the
// in-memory fields. When the launch cannot READ a stored file (it may be fine
// and only unreadable now), no save may run until the next launch: the launch
// write-back, or a later setter, would replace the stored profile with the
// defaults. Bytes that cannot be PARSED hold nothing the app can use, and are
// replaced. A save lands whole or not at all (temp file, then rename).

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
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
  File tempFile() => File('${tempDir.path}/private/health_profile.json.tmp');

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('shb_profile_load_');
    PathProviderPlatform.instance = FakePathProvider(tempDir.path);
    SharedPreferences.setMockInitialValues({});
    HealthProfileStore.debugResetForTest();
    Directory('${tempDir.path}/private').createSync(recursive: true);
  });

  tearDown(() {
    try {
      Process.runSync('chmod', ['-R', 'u+rwx', tempDir.path]);
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  WorkoutProvider make() =>
      WorkoutProvider(tts: FakeTtsService(), workout: FakeWorkoutService());

  Future<void> settle(WorkoutProvider p, Future<void> op) async {
    await op;
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void chmod(String mode, [String? path]) {
    final r = Process.runSync('chmod', [mode, path ?? healthFile().path]);
    expect(r.exitCode, 0, reason: 'chmod $mode: ${r.stderr}');
  }

  // The tests below simulate a read failure with chmod; run as root, it
  // blocks nothing, so each checks that the read really fails first.
  void expectUnreadable() => expect(() => healthFile().readAsBytesSync(),
      throwsA(isA<FileSystemException>()),
      reason: 'chmod did not make the profile unreadable (run as root?)');

  test('a profile unreadable at launch survives the launch and a later save',
      () async {
    healthFile().writeAsStringSync(seeded);
    chmod('000'); // readable by nobody: the launch read fails
    expectUnreadable();
    final p = make();
    await p.initialized;
    chmod('600'); // readable again, as after a transient failure
    await settle(p, p.setManualVo2Max(48));
    expect(p.manualVo2Max, 48, reason: 'the tap still applies in memory');
    expect(healthFile().readAsStringSync(), seeded,
        reason: 'no save may replace a profile the launch could not read');
  });

  test('Delete all data deletes the unreadable profile and lifts the hold',
      () async {
    healthFile().writeAsStringSync(seeded);
    chmod('000');
    expectUnreadable();
    final p = make();
    await p.initialized;
    chmod('600');
    await settle(p, p.clearAllData());
    expect(healthFile().existsSync(), isFalse);
    await settle(p, p.setManualAge(40));
    final stored =
        jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
    expect(stored['manualAge'], 40, reason: 'saves resume after the wipe');
  });

  test('a folder the launch cannot read holds saves too (not "no file")',
      () async {
    healthFile().writeAsStringSync(seeded);
    final dir = '${tempDir.path}/private';
    chmod('000', dir); // the file cannot even be looked up
    expectUnreadable();
    final p = make();
    await p.initialized;
    chmod('700', dir);
    await settle(p, p.setManualVo2Max(48));
    expect(healthFile().readAsStringSync(), seeded);
  });

  test('a read that fails after a good launch (the export) holds no save',
      () async {
    healthFile().writeAsStringSync(seeded);
    final p = make();
    await p.initialized;
    chmod('000');
    expectUnreadable();
    final bundle = await ExportService.buildBundle();
    expect(bundle['healthProfile'], isEmpty);
    chmod('600');
    await settle(p, p.setManualAge(41));
    final stored =
        jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
    expect(stored['manualAge'], 41, reason: 'only the launch load holds');
    expect(stored['manualSex'], 'female');
  });

  test('overlapping saves both land, the last one whole', () async {
    final a = HealthProfileStore.save({'manualAge': 1});
    final b = HealthProfileStore.save({'manualAge': 2});
    expect(await a, isTrue);
    expect(await b, isTrue);
    expect(await HealthProfileStore.load(), {'manualAge': 2});
    expect(tempFile().existsSync(), isFalse);
  });

  test('a save started before clear does not bring the profile back',
      () async {
    final s = HealthProfileStore.save({'manualAge': 1});
    final c = HealthProfileStore.clear();
    expect(await s, isTrue, reason: 'the save ran whole, before the clear');
    await c;
    expect(healthFile().existsSync(), isFalse);
    expect(tempFile().existsSync(), isFalse);
  });

  for (final c in [
    ('a write cut short', utf8.encode('{"manualAge": 50, "manualHr')),
    ('bytes that are not UTF-8', [0xff, 0xfe, 0x00, 0x7b]),
    ('JSON that is not an object', utf8.encode('[1, 2, 3]')),
  ]) {
    test('a profile holding ${c.$1} is replaced, and saves are not held',
        () async {
      healthFile().writeAsBytesSync(c.$2);
      final p = make();
      await p.initialized;
      expect(p.manualAge, isNull);
      await settle(p, p.setManualAge(40));
      final stored =
          jsonDecode(healthFile().readAsStringSync()) as Map<String, dynamic>;
      expect(stored['manualAge'], 40);
    });
  }

  test('a save whose write fails leaves the stored profile as it was',
      () async {
    healthFile().writeAsStringSync(seeded);
    // A folder where the temp file goes: the write fails before the rename.
    Directory(tempFile().path).createSync();
    final ok = await HealthProfileStore.save({'manualAge': 1});
    expect(ok, isFalse);
    expect(healthFile().readAsStringSync(), seeded);
  });

  test('a save replaces a stale temp file and leaves none behind', () async {
    tempFile().writeAsStringSync('{"manualAge": 9');
    expect(await HealthProfileStore.save({'manualAge': 33}), isTrue);
    expect(tempFile().existsSync(), isFalse);
    expect(await HealthProfileStore.load(), {'manualAge': 33});
  });

  test('clear deletes a stale temp file too', () async {
    healthFile().writeAsStringSync(seeded);
    tempFile().writeAsStringSync(seeded);
    await HealthProfileStore.clear();
    expect(healthFile().existsSync(), isFalse);
    expect(tempFile().existsSync(), isFalse,
        reason: 'the temp file holds health data too');
  });
}
