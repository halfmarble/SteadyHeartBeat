import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steady_heart_beat/constants.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/screens/preferences_screen.dart';
import 'package:steady_heart_beat/widgets/warning_box.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'helpers/fakes.dart';

// Preferences → Apple Health: the note on the AirPods' own Heart Rate switch.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WakelockPlusPlatformInterface.instance = FakeWakelock();

  Future<List<FlutterErrorDetails>> pumpNote(WidgetTester tester,
      {double textScale = 1.0}) async {
    tester.view.physicalSize =
        const Size(375, 667) * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        // The Preferences sub-screens pad their list 20 on each side.
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: AirPodsHeartRateNote(),
          ),
        ),
      ));
      await tester.pump();
    } finally {
      FlutterError.onError = onError;
    }
    return errors;
  }

  testWidgets('names the separate AirPods switch and its Settings path',
      (tester) async {
    final errors = await pumpNote(tester);
    expect(errors, isEmpty);
    expect(find.text('AirPods have their own Heart Rate switch'), findsOneWidget);
    expect(
        find.textContaining(
            'Settings → [your AirPods name] → Privacy → Heart Rate'),
        findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('lays out at text size 1.4 on a 375-wide phone', (tester) async {
    final errors = await pumpNote(tester, textScale: 1.4);
    expect(errors, isEmpty,
        reason: errors.map((e) => e.toString()).join('\n'));
  });

  testWidgets('the heading is big and bold', (tester) async {
    await pumpNote(tester);
    final style = tester
        .widget<Text>(find.text('AirPods have their own Heart Rate switch'))
        .style!;
    expect(style.fontSize, greaterThanOrEqualTo(kFontStat));
    expect(style.fontWeight, FontWeight.w700);
  });

  testWidgets('Preferences → Apple Health shows the note', (tester) async {
    tester.view.physicalSize =
        const Size(375, 667) * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final provider = WorkoutProvider(
        workout: FakeWorkoutService()..authStatus = 'unnecessary',
        tts: FakeTtsService());
    await tester.pumpWidget(ChangeNotifierProvider<WorkoutProvider>.value(
      value: provider,
      child: const MaterialApp(home: PreferencesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AirPodsHeartRateNote), findsNothing);
    await tester.tap(find.text('Apple Health').first);
    await tester.pumpAndSettle();
    expect(find.byType(AirPodsHeartRateNote), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    provider.dispose();
  });
}
