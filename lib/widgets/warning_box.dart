import 'package:flutter/material.dart';
import '../constants.dart';

/// A large amber warning block: icon, bold heading, body. Used where a setting
/// outside the app can silently stop heart-rate monitoring and the user must
/// not miss it (the Apple Health dialog, Preferences → Apple Health).
class WarningBox extends StatelessWidget {
  const WarningBox({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kDialogBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kZone3, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.warning_amber_rounded, color: kZone3, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: kZone3,
                    fontSize: kFontStat,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: const TextStyle(
              color: kTextBright,
              fontSize: kFontLG,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Preferences → Apple Health: AirPods carry their own Heart Rate switch, apart
/// from Apple Health access; with it off no heart rate arrives at all.
class AirPodsHeartRateNote extends StatelessWidget {
  const AirPodsHeartRateNote({super.key});

  @override
  Widget build(BuildContext context) {
    return const WarningBox(
      title: 'AirPods have their own Heart Rate switch',
      body: 'Apple Health access is not enough on its own. Your AirPods also '
          'have a separate Heart Rate switch, and it must be ON: Settings → '
          '[your AirPods name] → Privacy → Heart Rate.',
    );
  }
}
