import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/screens/import_health_screen.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'helpers/fakes.dart';

// Not now in the Apple Health notice leaves the Import screen: nothing was
// asked or denied, so it must not say "Health access denied."

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WakelockPlusPlatformInterface.instance = FakeWakelock();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('shb_import_notice_');
    PathProviderPlatform.instance = FakePathProvider(tempDir.path);
    // The file-backed stores mark their dir excluded-from-backup over the
    // workout channel; the provider listens on the entitlements stream
    // (an EventChannel's listen/cancel are method calls on its channel).
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('steadyheartbeat/workout'), (call) async => true);
    messenger.setMockMethodCallHandler(
        const MethodChannel('steadyheartbeat/entitlements'),
        (call) async => null);
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('steadyheartbeat/workout'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('steadyheartbeat/entitlements'), null);
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// The screen reads files and prefs (real I/O) while a spinner animates, so
  /// pumpAndSettle never settles: give the I/O real time, then pump frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  late WorkoutProvider provider;
  late FakeWorkoutService fake;

  Future<void> openImport(WidgetTester tester, String status) async {
    SharedPreferences.setMockInitialValues({});
    fake = FakeWorkoutService()..authStatus = status;
    provider = WorkoutProvider(workout: fake, tts: FakeTtsService());
    await tester.pumpWidget(ChangeNotifierProvider<WorkoutProvider>.value(
      value: provider,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const ImportHealthScreen())),
            child: const Text('host'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('host'));
    await settle(tester);
  }

  testWidgets('Not now: the screen is popped, no denied page, nothing listed',
      (tester) async {
    await openImport(tester, 'shouldRequest');
    expect(find.text('Apple Health asks only once'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester);
    expect(find.byType(ImportHealthScreen), findsNothing);
    expect(find.text('host'), findsOneWidget);
    expect(find.textContaining('Health access denied.'), findsNothing);
    expect(fake.listHealthWorkoutsCalls, 0);
    provider.dispose();
  });

  testWidgets('Continue: workouts are listed for and the screen stays',
      (tester) async {
    await openImport(tester, 'shouldRequest');
    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(fake.listHealthWorkoutsCalls, 1);
    expect(find.byType(ImportHealthScreen), findsOneWidget);
    provider.dispose();
  });

  testWidgets('sheet cannot appear: no dialog, workouts are listed',
      (tester) async {
    await openImport(tester, 'unnecessary');
    expect(find.text('Apple Health asks only once'), findsNothing);
    expect(fake.listHealthWorkoutsCalls, 1);
    expect(find.byType(ImportHealthScreen), findsOneWidget);
    provider.dispose();
  });
}
