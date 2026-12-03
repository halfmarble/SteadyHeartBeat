import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/widgets/health_sheet_notice.dart';
import 'package:steady_heart_beat/widgets/warning_box.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'helpers/fakes.dart';

// The dialog that warns, before Apple Health's one-time sheet, that a Cancel
// cannot be undone from inside the app.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WakelockPlusPlatformInterface.instance = FakeWakelock();

  /// Pumps a button that runs [confirmHealthSheet] and stores its answer.
  late WorkoutProvider provider;

  Future<List<bool>> pumpGate(WidgetTester tester, String status,
      {double textScale = 1.0}) async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeWorkoutService()..authStatus = status;
    provider = WorkoutProvider(workout: fake, tts: FakeTtsService());
    final answers = <bool>[];
    await tester.pumpWidget(MaterialApp(
      // Applies to the dialog's route too, unlike a MediaQuery under home.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              answers.add(await confirmHealthSheet(context, provider)),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('sheet cannot appear: no dialog, the action goes ahead',
      (tester) async {
    final answers = await pumpGate(tester, 'unnecessary');
    expect(find.text('Apple Health asks only once'), findsNothing);
    expect(answers, [true]);
    provider.dispose();
  });

  testWidgets('sheet can appear: the dialog is shown and waits', (tester) async {
    final answers = await pumpGate(tester, 'shouldRequest');
    expect(find.text('Apple Health asks only once'), findsOneWidget);
    expect(find.textContaining('iOS will not ask again'), findsOneWidget);
    expect(answers, isEmpty);
    provider.dispose();
  });

  testWidgets('the decline warning is the big amber box and names the Settings path',
      (tester) async {
    await pumpGate(tester, 'shouldRequest');
    final box = find.byType(WarningBox);
    expect(box, findsOneWidget);
    expect(
        find.descendant(
            of: box,
            matching: find.text('If you decline, iOS will not ask again')),
        findsOneWidget);
    expect(
        find.descendant(
            of: box,
            matching: find.textContaining(
                'Settings → Privacy & Security → Health → SteadyHeartBeat → Turn On All')),
        findsOneWidget);
    expect(find.descendant(of: box, matching: find.byIcon(Icons.warning_amber_rounded)),
        findsOneWidget);
    // The warning leads the dialog, above the explanation.
    expect(tester.getRect(box).bottom,
        lessThanOrEqualTo(tester.getRect(find.textContaining('Next, iOS shows')).top));
    provider.dispose();
  });

  testWidgets('on a 375x667 phone at text size 1.4 the dialog lays out and both '
      'buttons are reachable', (tester) async {
    tester.view.physicalSize = const Size(375, 667) * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await pumpGate(tester, 'shouldRequest', textScale: 1.4);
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

  testWidgets('Continue returns true', (tester) async {
    final answers = await pumpGate(tester, 'shouldRequest');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(find.text('Apple Health asks only once'), findsNothing);
    provider.dispose();
  });

  testWidgets('Not now returns false', (tester) async {
    final answers = await pumpGate(tester, 'shouldRequest');
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    provider.dispose();
  });

  testWidgets('dismissing the dialog returns false', (tester) async {
    final answers = await pumpGate(tester, 'shouldRequest');
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    provider.dispose();
  });
}
