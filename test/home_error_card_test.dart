// The home screen after a start error. Start clears the chart first, and
// "Heart rate not detected." comes before any reading, so a start error shows
// the idle view, which lists the error's steps under its red line (before,
// it showed only the red line). The AirPods errors show their steps in a
// dialog instead. The chart view's error card has no "Open Settings" button:
// on iOS 26 `app-settings:` opens Settings → Apps → SteadyHeartBeat, which
// does not list Health access.
import 'dart:async';

import 'package:flutter/foundation.dart' show DiagnosticsTreeStyle;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'package:steady_heart_beat/constants.dart';
import 'package:steady_heart_beat/providers/workout_provider.dart';
import 'package:steady_heart_beat/screens/home_screen.dart';
import 'package:steady_heart_beat/services/workout_service.dart';

import 'helpers/fakes.dart';

/// The AirPods Heart Rate tip, word for word, in the three cards that carry it
/// (start failed, AirPods not found, no reading).
const _kHrSwitchTip =
    'Go to Settings → [your AirPods name] → Privacy → Heart Rate and make sure '
    'it\'s turned on. This is the AirPods\' own sensor switch, separate from '
    'allowing Apple Health access.';

/// Health access is refused at Start.
class _DeniedWorkoutService extends FakeWorkoutService {
  @override
  Future<bool> requestAuthorization() async => false;
}

/// The workout session will not start.
class _NoSessionWorkoutService extends FakeWorkoutService {
  @override
  Future<bool> startWorkout(
          {String workoutType = 'other', int announceIntervalSeconds = 15}) async =>
      false;
}

/// A platform-channel call throws at Start.
class _ThrowingWorkoutService extends FakeWorkoutService {
  @override
  Future<bool> requestAuthorization() async =>
      throw PlatformException(code: 'test');
}

/// Start's authorization request goes over the real channel, whose handler
/// (mocked in the test) answers with a native error, as AppDelegate does.
class _AuthErrorWorkoutService extends FakeWorkoutService {
  @override
  Future<bool> requestAuthorization() => WorkoutService().requestAuthorization();
}

/// The AirPods cannot be made this iPhone's output at Start.
class _AirPodsWorkoutService extends FakeWorkoutService {
  _AirPodsWorkoutService({required bool connected})
      : super(airPods: {
          'connected': connected,
          'activeOnThisDevice': false,
          'name': connected ? 'Test AirPods' : '',
        });
  @override
  Future<bool> bindAirPods() async => false;
}

/// iPhone SE (3rd gen) logical size at standard Display Zoom, the smallest
/// screen these cases cover (zoomed, it lays out narrower).
const Size _kSmallPhone = Size(375, 667);

Future<WorkoutProvider> _startedProvider(
    WidgetTester tester, FakeWorkoutService workout) async {
  SharedPreferences.setMockInitialValues({});
  late WorkoutProvider provider;
  await tester.runAsync(() async {
    provider = WorkoutProvider(workout: workout, tts: FakeTtsService());
    await provider.initialized;
    await provider.start();
  });
  return provider;
}

/// Starts with no reading arriving, and runs out the no-data timeout.
Future<WorkoutProvider> _noReadingProvider(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  late WorkoutProvider provider;
  await tester.runAsync(() async {
    provider =
        WorkoutProvider(workout: FakeWorkoutService(), tts: FakeTtsService());
    await provider.initialized;
  });
  // Started in the test's fake time, so its timeout can be run out here.
  unawaited(provider.start());
  for (var i = 0; i < 50 && provider.state != MonitoringState.running; i++) {
    await tester.pump();
  }
  expect(provider.state, MonitoringState.running);
  await tester.pump(const Duration(seconds: kNoDataTimeoutSeconds + 1));
  return provider;
}

/// Pumps the home screen and returns the layout errors it reported, each in
/// full (the exception alone does not say which widget overflowed).
Future<List<String>> _pumpHome(WidgetTester tester, WorkoutProvider provider,
    {Size size = _kSmallPhone, double textScale = 1.0}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  return _layoutReports(() async {
    await tester.pumpWidget(ChangeNotifierProvider<WorkoutProvider>.value(
      value: provider,
      child: MaterialApp(
        home: MediaQuery(
          // The SE's status bar (20 pt) in portrait.
          data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
              padding: EdgeInsets.only(top: size.height > size.width ? 20 : 0)),
          child: const HomeScreen(),
        ),
      ),
    ));
    await tester.pump();
  });
}

/// Runs [body] and returns the errors it reported, each in full.
Future<List<String>> _layoutReports(Future<void> Function() body) async {
  final reports = <String>[];
  final onError = FlutterError.onError;
  FlutterError.onError = (d) => reports.add(
      d.toDiagnosticsNode(style: DiagnosticsTreeStyle.error).toStringDeep());
  try {
    await body();
  } finally {
    FlutterError.onError = onError;
  }
  return reports;
}

/// Only the idle view's own layout errors count. (On a 375 pt phone the
/// AppBar title, and at 1.4x the Start button's row in home_controls.dart,
/// can overflow on their own.)
void _expectNoIdleViewOverflow(List<String> reports) {
  expect(reports.where((r) => r.contains('home_idle_view.dart')), isEmpty,
      reason: reports.join('\n'));
}

/// Whether [f] lies wholly inside the scroll view that holds it and inside
/// the screen ([find.text] also finds text scrolled out of view).
bool _visible(WidgetTester tester, Finder f, Size screen) {
  final r = tester.getRect(f);
  final view = tester.getRect(
      find.ancestor(of: f, matching: find.byType(Scrollable)).first);
  return r.top >= view.top - 0.5 &&
      r.bottom <= view.bottom + 0.5 &&
      r.bottom <= screen.height;
}

/// Whether [f]'s first line is on screen, inside the scroll view that holds it.
bool _startsInView(WidgetTester tester, Finder f, Size screen) {
  final r = tester.getRect(f);
  final view = tester.getRect(
      find.ancestor(of: f, matching: find.byType(Scrollable)).first);
  return r.top >= view.top - 0.5 &&
      r.top + 14 <= view.bottom &&
      r.top + 14 <= screen.height;
}

/// Lets the screen's one-shot timers fire, then unmounts and disposes.
Future<void> _finish(WidgetTester tester, WorkoutProvider provider) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpWidget(const SizedBox.shrink());
  provider.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WakelockPlusPlatformInterface.instance = FakeWakelock();

  setUp(() {
    // The provider listens on the entitlements stream (an EventChannel's
    // listen/cancel are method calls on its channel).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('steadyheartbeat/entitlements'),
            (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('steadyheartbeat/entitlements'), null);
  });

  final errors = [
    (
      message: 'Health access denied.',
      start: (WidgetTester t) => _startedProvider(t, _DeniedWorkoutService()),
      firstTwoEverywhere: true,
      hrTip: false,
    ),
    (
      message: "Couldn't start the workout session.",
      start: (WidgetTester t) => _startedProvider(t, _NoSessionWorkoutService()),
      firstTwoEverywhere: false,
      hrTip: false,
    ),
    (
      message: 'Something went wrong starting the workout.',
      start: (WidgetTester t) => _startedProvider(t, _ThrowingWorkoutService()),
      firstTwoEverywhere: false,
      hrTip: true,
    ),
    (
      message: 'Heart rate not detected.',
      start: _noReadingProvider,
      firstTwoEverywhere: false,
      hrTip: true,
    ),
  ];
  final layouts = [
    (name: 'portrait', size: _kSmallPhone, scale: 1.0, metrics: false),
    (name: 'portrait, readiness metrics', size: _kSmallPhone, scale: 1.0, metrics: true),
    (name: 'portrait, largest text', size: _kSmallPhone, scale: 1.4, metrics: false),
    (name: 'portrait, largest text, metrics', size: _kSmallPhone, scale: 1.4, metrics: true),
    (name: 'landscape', size: const Size(667, 375), scale: 1.0, metrics: false),
    (name: 'landscape, readiness metrics', size: const Size(667, 375), scale: 1.0, metrics: true),
    (name: 'landscape, largest text', size: const Size(667, 375), scale: 1.4, metrics: false),
  ];

  for (final e in errors) {
    for (final c in layouts) {
      testWidgets('"${e.message}" shows its steps on the home screen (${c.name})',
          (tester) async {
        final provider = await e.start(tester);
        expect(provider.state, MonitoringState.error);
        expect(provider.errorMessage, e.message);
        expect(provider.errorSteps, isNotEmpty);
        expect(provider.bpmHistory, isEmpty);
        if (c.metrics) {
          // A readiness value entered by hand, as Preferences sets it.
          await tester.runAsync(() => provider.setManualHrv(55));
          expect(provider.effectiveHrvMs, isNotNull);
        }

        final reports =
            await _pumpHome(tester, provider, size: c.size, textScale: c.scale);

        expect(find.text(e.message), findsOneWidget);
        expect(find.text('TRY THIS'), findsOneWidget);
        final steps = provider.errorSteps;
        for (final step in steps) {
          expect(find.text(step), findsOneWidget, reason: step);
        }
        // The Heart Rate tip, whole, where the card carries it.
        expect(steps.contains(_kHrSwitchTip), e.hrTip, reason: e.message);
        expect(find.text('Open Settings'), findsNothing);
        if (c.metrics) {
          // The steps take the readiness metrics' place.
          expect(find.text('resting HRV'), findsNothing);
        }
        // The red line is whole: its box holds all its lines (a fixed-height
        // slot clipped a message that wrapped).
        final line = tester.renderObject<RenderParagraph>(find.text(e.message));
        expect(line.size.height,
            greaterThanOrEqualTo(line.getMinIntrinsicHeight(line.size.width) - 0.5));
        expect(tester.getRect(find.text(e.message)).bottom,
            lessThanOrEqualTo(c.size.height));
        // In view, not only in the tree: "TRY THIS" and the start of the first
        // step everywhere; the first two steps whole in portrait at the
        // default text size (and Health's, everywhere); the rest reachable by
        // scrolling. (The test font draws every glyph 1 em wide, so its steps
        // run taller than on a phone.)
        expect(_visible(tester, find.text('TRY THIS'), c.size), isTrue);
        expect(_startsInView(tester, find.text(steps.first), c.size), isTrue);
        if (e.firstTwoEverywhere ||
            (c.scale == 1.0 && c.size.height > c.size.width)) {
          for (final step in steps.take(2)) {
            expect(_visible(tester, find.text(step), c.size), isTrue,
                reason: step);
          }
        }
        if (c.size.width > c.size.height) {
          // Landscape: the steps are in the left column, under the red line.
          expect(tester.getRect(find.text('TRY THIS')).right,
              lessThan(c.size.width * 0.6 + 0.5));
          expect(tester.getRect(find.text(e.message)).center.dx,
              lessThan(c.size.width / 2));
        }
        await tester.ensureVisible(find.text(steps.last));
        await tester.pump();
        expect(_visible(tester, find.text(steps.last), c.size), isTrue);
        // The steps scroll in the space they have: nothing in the idle view
        // overflows.
        _expectNoIdleViewOverflow(reports);
        await _finish(tester, provider);
      });
    }
  }

  testWidgets('all four Health steps are in view in portrait at the default size',
      (tester) async {
    final provider = await _startedProvider(tester, _DeniedWorkoutService());
    final reports = await _pumpHome(tester, provider);
    for (final step in provider.errorSteps) {
      expect(_visible(tester, find.text(step), _kSmallPhone), isTrue,
          reason: step);
    }
    _expectNoIdleViewOverflow(reports);
    await _finish(tester, provider);
  });

  for (final connected in [false, true]) {
    testWidgets(
        'an AirPods start error shows its steps in the dialog, not on the idle '
        'view (connected: $connected)', (tester) async {
      // The error arrives while the home screen is up, as on the phone (the
      // dialog listens for the change).
      SharedPreferences.setMockInitialValues({});
      late WorkoutProvider provider;
      await tester.runAsync(() async {
        provider = WorkoutProvider(
            workout: _AirPodsWorkoutService(connected: connected),
            tts: FakeTtsService());
        await provider.initialized;
      });
      // Before Start the idle view's AirPods status row overflows in the test
      // font, on main too: those reports are not checked.
      await _pumpHome(tester, provider);
      final reports = await _layoutReports(() async {
        await tester.runAsync(() => provider.start());
        await tester.pump();
        await tester.pump();
        // The dialog's entrance animation.
        await tester.pump(const Duration(seconds: 1));
      });
      expect(provider.state, MonitoringState.error);
      expect(
          provider.errorMessage,
          connected
              ? "AirPods aren't active on this iPhone."
              : 'AirPods not found!');
      expect(provider.errorSteps, isNotEmpty);
      // "AirPods not found!" carries the Heart Rate tip, whole.
      expect(provider.errorSteps.contains(_kHrSwitchTip), !connected);

      expect(find.text('TRY THIS'), findsNothing);
      // The dialog that lists them.
      expect(find.text('Got It'), findsOneWidget);
      expect(find.text(provider.errorSteps.first), findsOneWidget);
      // (The dialog itself overflows in the test font, on main too.)
      _expectNoIdleViewOverflow(reports);
      await _finish(tester, provider);
    });
  }

  // The dialog's steps scroll: the longest list ("AirPods not found!", with
  // the Heart Rate tip) at the largest text size still leaves Got It on
  // screen and inside the dialog, and every step reachable.
  for (final c in [
    (name: 'portrait', size: _kSmallPhone, scale: 1.0),
    (name: 'portrait, largest text', size: _kSmallPhone, scale: 1.4),
    (name: 'landscape', size: const Size(667, 375), scale: 1.0),
    (name: 'landscape, largest text', size: const Size(667, 375), scale: 1.4),
  ]) {
    testWidgets('the "AirPods not found!" dialog fits (${c.name})',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      late WorkoutProvider provider;
      await tester.runAsync(() async {
        provider = WorkoutProvider(
            workout: _AirPodsWorkoutService(connected: false),
            tts: FakeTtsService());
        await provider.initialized;
      });
      // The dialog is pushed above the home screen's MediaQuery, so its text
      // size is set where the dialog reads it: the view's.
      tester.platformDispatcher.textScaleFactorTestValue = c.scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpHome(tester, provider, size: c.size, textScale: c.scale);
      final reports = await _layoutReports(() async {
        await tester.runAsync(() => provider.start());
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      });
      expect(provider.errorMessage, 'AirPods not found!');
      expect(provider.errorSteps, contains(_kHrSwitchTip));
      // The dialog gets this case's text size.
      expect(
          MediaQuery.textScalerOf(tester.element(find.text('Got It')))
              .scale(10),
          closeTo(10 * c.scale, 0.001));
      // No layout error from the dialog (an overflow names the widget's
      // place in home_screen.dart, not the dialog's class).
      expect(reports.where((r) => r.contains('lib/screens/home_screen.dart')),
          isEmpty,
          reason: reports.join('\n'));
      // Got It whole, on screen and inside the dialog's box.
      final box = tester.getRect(find
          .ancestor(
              of: find.text('Got It'),
              matching: find.byWidgetPredicate((w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color == kDialogBg))
          .first);
      final gotIt = tester.getRect(find.text('Got It'));
      expect(gotIt.bottom, lessThanOrEqualTo(c.size.height));
      expect(gotIt.bottom, lessThanOrEqualTo(box.bottom + 0.5));
      // Each step can be scrolled to: its first line comes into view (in the
      // test font a step can be taller than the box), and at the end of the
      // scroll the last step is whole.
      for (final step in provider.errorSteps) {
        await tester.ensureVisible(find.text(step));
        await tester.pump();
        expect(_startsInView(tester, find.text(step), c.size), isTrue,
            reason: step);
      }
      // A finger scrolls them: back to the top, then a drag reaches the end.
      final last = find.text(provider.errorSteps.last);
      final scroll =
          find.ancestor(of: last, matching: find.byType(Scrollable)).first;
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(0);
      await tester.pump();
      await tester.drag(scroll, const Offset(0, -10000));
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent);
      expect(_visible(tester, last, c.size), isTrue);
      await _finish(tester, provider);
    });
  }

  testWidgets('the chart view error card has no Open Settings button',
      (tester) async {
    final workout = FakeWorkoutService();
    final provider = await _startedProvider(tester, workout);
    expect(provider.state, MonitoringState.running);
    await tester.runAsync(() async {
      workout.pushHr(120);
      await Future<void>.delayed(Duration.zero);
      // Matched "health access" and "permission" before: the button showed.
      workout.pushStatus(
          {'type': 'error', 'value': 'Health access permission lost.'});
      await Future<void>.delayed(Duration.zero);
    });
    expect(provider.state, MonitoringState.error);
    expect(provider.bpmHistory, isNotEmpty);

    final reports = await _pumpHome(tester, provider);

    // The chart view's card headline (the AppBar may repeat the message).
    expect(find.text('Health access permission lost.'), findsWidgets);
    expect(find.text('Open Settings'), findsNothing);
    _expectNoIdleViewOverflow(reports);
    await tester.runAsync(() async => workout.closeStreams());
    await _finish(tester, provider);
  });

  testWidgets(
      'a start that throws points to AirPods in the ears, Health access and '
      'AirPods Heart Rate, and logs what threw', (tester) async {
    const channel = MethodChannel('steadyheartbeat/workout');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestAuthorization') {
        throw PlatformException(
            code: 'AUTH_ERROR', message: 'Authorization request failed');
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final logs = <String>[];
    final saved = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    late WorkoutProvider provider;
    try {
      provider = await _startedProvider(tester, _AuthErrorWorkoutService());
    } finally {
      debugPrint = saved;
    }
    expect(provider.state, MonitoringState.error);
    expect(provider.errorMessage, 'Something went wrong starting the workout.');
    // Not close, reopen and restart any more.
    expect(provider.errorSteps, [
      'Make sure both AirPods are in your ears.',
      'Go to Settings → Privacy & Security → Health → SteadyHeartBeat and tap Turn On All.',
      _kHrSwitchTip,
      'Come back and tap Start Workout again.',
    ]);
    // One line, with the error's type, its code and message, and the app's
    // own frame that made the call (not Flutter's channel frames above it).
    final failed =
        logs.where((l) => l.startsWith('WorkoutProvider.start: failed')).toList();
    expect(failed, hasLength(1), reason: logs.join('\n'));
    expect(failed.single, contains('(PlatformException)'));
    expect(failed.single,
        contains('code=AUTH_ERROR message=Authorization request failed'));
    expect(failed.single, contains(' at '));
    expect(failed.single,
        contains('package:steady_heart_beat/services/workout_service.dart'));
    expect(failed.single, isNot(contains('message_codecs.dart')));

    final reports = await _pumpHome(tester, provider);
    for (final step in provider.errorSteps.take(2)) {
      expect(_visible(tester, find.text(step), _kSmallPhone), isTrue,
          reason: step);
    }
    _expectNoIdleViewOverflow(reports);
    await _finish(tester, provider);
  });
}
