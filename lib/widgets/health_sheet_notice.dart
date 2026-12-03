import 'package:flutter/material.dart';
import '../constants.dart';
import '../providers/workout_provider.dart';
import 'warning_box.dart';

/// Asks before any action that can show Apple Health's permission sheet.
///
/// iOS shows that sheet only while it can still appear, and a Cancel counts as
/// an answer: it never asks again, and only Settings can change it. So the
/// dialog appears only while the sheet can still show. Returns true when the
/// action may go ahead (no dialog needed, or the user tapped Continue), false
/// when the user chose Not now or dismissed it.
Future<bool> confirmHealthSheet(
    BuildContext context, WorkoutProvider provider) async {
  if (!await provider.healthSheetCanAppear()) return true;
  if (!context.mounted) return false;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kSurface,
      title: const Text('Apple Health asks only once',
          style: TextStyle(color: kTextBright, fontSize: kFontXL)),
      scrollable: true,
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // The warning comes first, so that at the largest text size it is in
        // view before Continue can be tapped.
        children: [
          WarningBox(
            title: 'If you decline, iOS will not ask again',
            body: 'Tapping Cancel or leaving anything off cannot be undone from '
                'inside the app. To fix it later, go to Settings → Privacy & '
                'Security → Health → SteadyHeartBeat → Turn On All.',
          ),
          SizedBox(height: 16),
          Text(
            'Next, iOS shows Apple Health\'s permission screen. Tap Turn On All so '
            'SteadyHeartBeat can read your heart rate and date of birth and save '
            'your workouts.',
            style: TextStyle(color: kTextMuted, fontSize: kFontMD, height: 1.45),
          ),
        ],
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
