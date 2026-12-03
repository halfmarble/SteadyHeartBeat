import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/screens/pre_workout_sheet.dart';
import 'package:steady_heart_beat/widgets/hr_on_notice.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'helpers/fakes.dart';

// The dialog at Start that asks for the AirPods' Heart Rate switch to be on,
// shown until a live heart-rate reading has ever arrived.

const _title = 'Turn on AirPods Heart Rate';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WakelockPlusPlatformInterface.instance = FakeWakelock();

  late WorkoutProvider provider;

  /// Pumps a button that runs [action] and stores its answer.
  Future<List<bool>> pumpButton(WidgetTester tester,
      Future<bool> Function(BuildContext) action,
      {Map<String, Object> prefs = const {},
      String authStatus = 'unnecessary',
      double textScale = 1.0}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final fake = FakeWorkoutService()..authStatus = authStatus;
    provider = WorkoutProvider(workout: fake, tts: FakeTtsService());
    final answers = <bool>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answers.add(await action(context)),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return answers;
  }

  Future<List<bool>> pumpGate(WidgetTester tester,
          {Map<String, Object> prefs = const {}, double textScale = 1.0}) =>
      pumpButton(tester, (c) => confirmHeartRateOn(c, provider),
          prefs: prefs, textScale: textScale);

  testWidgets('no reading yet: the dialog is shown, names the switch, and waits',
      (tester) async {
    final answers = await pumpGate(tester);
    expect(find.text(_title), findsOneWidget);
    expect(
        find.textContaining(
            'Settings → [your AirPods name] → Privacy → Heart Rate'),
        findsOneWidget);
    // Health access is a different switch: allowing it does not turn the
    // AirPods' sensor on. The whole sentence is pinned: a rewording that adds
    // a claim (such as what iOS asks next) must fail here.
    expect(
        find.byWidgetPredicate((w) =>
            w is Text &&
            (w.data ?? '').endsWith(' it\'s turned on. This is the AirPods\' '
                'own sensor switch, separate from allowing Apple Health '
                'access.')),
        findsOneWidget);
    expect(answers, isEmpty);
    provider.dispose();
  });

  testWidgets('a reading stored on an earlier run: no dialog, Start goes ahead',
      (tester) async {
    final answers = await pumpGate(tester, prefs: {'hrEverReceived': true});
    expect(find.text(_title), findsNothing);
    expect(answers, [true]);
    provider.dispose();
  });

  testWidgets('Continue returns true', (tester) async {
    final answers = await pumpGate(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(find.text(_title), findsNothing);
    provider.dispose();
  });

  testWidgets('Not now returns false', (tester) async {
    final answers = await pumpGate(tester);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    provider.dispose();
  });

  testWidgets('dismissing the dialog returns false', (tester) async {
    final answers = await pumpGate(tester);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    provider.dispose();
  });

  testWidgets('Continue does not end the asking: it asks again until a reading',
      (tester) async {
    final answers = await pumpGate(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    // A second Start with still no reading: asked again.
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    // A live in-range reading during a workout: never asked again.
    provider.setRunningForTest();
    provider.simulateHeartRateForTest(120);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(answers, [true, true, true]);
    provider.dispose();
  });

  testWidgets('the dialog body scrolls (needed in landscape at text size 1.4)',
      (tester) async {
    await pumpGate(tester);
    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,
        isTrue);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    provider.dispose();
  });

  testWidgets('on a 375x667 phone at text size 1.4 both buttons are reachable',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667) * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await pumpGate(tester, textScale: 1.4);
    } finally {
      FlutterError.onError = onError;
    }
    expect(errors, isEmpty, reason: errors.map((e) => e.toString()).join('\n'));
    for (final label in ['Not now', 'Continue']) {
      final r = tester.getRect(find.text(label));
      expect(r.bottom <= 667 && r.top >= 0, isTrue, reason: '$label at $r');
    }
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    provider.dispose();
  });

  // Start: this dialog comes before the Health one, whose "Next, iOS shows
  // Apple Health's permission screen" must stay true.
  testWidgets('Start asks about the switch before the Health notice',
      (tester) async {
    await pumpButton(tester, (c) async {
      await maybeStartWorkout(c, provider);
      return true;
    }, authStatus: 'shouldRequest');
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Apple Health asks only once'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Apple Health asks only once'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(provider.state, MonitoringState.idle);
    provider.dispose();
  });

  testWidgets('Not now on the switch dialog stops Start before the Health notice',
      (tester) async {
    await pumpButton(tester, (c) async {
      await maybeStartWorkout(c, provider);
      return true;
    }, authStatus: 'shouldRequest');
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Apple Health asks only once'), findsNothing);
    expect(provider.state, MonitoringState.idle);
    provider.dispose();
  });

  group('hrEverReceived', () {
    Future<WorkoutProvider> make(Map<String, Object> prefs) async {
      SharedPreferences.setMockInitialValues(prefs);
      final p = WorkoutProvider(
          workout: FakeWorkoutService(), tts: FakeTtsService());
      await Future.delayed(Duration.zero);
      return p;
    }

    test('false on a fresh install', () async {
      final p = await make({});
      expect(p.hrEverReceived, false);
      p.dispose();
    });

    test('read back from prefs at launch', () async {
      final p = await make({'hrEverReceived': true});
      expect(p.hrEverReceived, true);
      p.dispose();
    });

    test('a live reading sets it and stores it', () async {
      final p = await make({});
      p.setRunningForTest();
      p.simulateHeartRateForTest(120);
      expect(p.hrEverReceived, true);
      await Future.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hrEverReceived'), true);
      p.dispose();
    });

    test('an out-of-range sample does not count as a reading', () async {
      final p = await make({});
      p.setRunningForTest();
      p.simulateHeartRateForTest(300);
      expect(p.hrEverReceived, false);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hrEverReceived'), isNull);
      p.dispose();
    });

    test('a sample outside a running workout does not count', () async {
      final p = await make({});
      p.simulateHeartRateForTest(120);
      expect(p.hrEverReceived, false);
      p.dispose();
    });
  });
}
