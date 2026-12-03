import 'package:flutter/material.dart';
import '../constants.dart';
import '../providers/workout_provider.dart';

/// Asks, at Start, that the AirPods' own Heart Rate switch be on.
///
/// No iOS API reads or sets that switch (Settings → [your AirPods name] →
/// Privacy → Heart Rate), and an app cannot open that Settings page, so the
/// app asks rather than checks. It asks at each Start until a live heart-rate
/// reading has ever arrived ([WorkoutProvider.hrEverReceived]), which proves
/// the switch was on, and never after. Returns true when the start may go
/// ahead (no dialog needed, or the user tapped Continue), false when the user
/// chose Not now or dismissed it.
Future<bool> confirmHeartRateOn(
    BuildContext context, WorkoutProvider provider) async {
  if (provider.hrEverReceived) return true;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kSurface,
      title: const Text('Turn on AirPods Heart Rate',
          style: TextStyle(color: kTextBright, fontSize: kFontXL)),
      scrollable: true,
      content: const Text(
        'SteadyHeartBeat reads your heart rate from your AirPods Pro 3. Go to '
        'Settings → [your AirPods name] → Privacy → Heart Rate and make sure '
        'it\'s turned on. This is the AirPods\' own sensor switch, separate '
        'from allowing Apple Health access.',
        style: TextStyle(color: kTextMuted, fontSize: kFontMD, height: 1.45),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Not now', style: TextStyle(color: kTextDim)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Continue', style: TextStyle(color: kAccent)),
        ),
      ],
    ),
  );
  return go == true;
}
