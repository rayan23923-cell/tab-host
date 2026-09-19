import 'package:flutter/material.dart';

import '../services/anesok_camera/wire.dart';

/// Camera battery percentage, shown over the live view. Renders nothing until the first heartbeat
/// has told us the level. Only the percentage is shown: which raw flag means "charging" has not been
/// confirmed on the camera yet (the tooltip carries the raw value for that).
class BatteryChip extends StatelessWidget {
  const BatteryChip({super.key, required this.status, this.label = 'Camera battery'});

  final CameraStatus? status;

  /// Tooltip text (localised by the caller); the raw field value is appended for diagnostics.
  final String label;

  static IconData iconFor(int percent) {
    if (percent >= 95) return Icons.battery_full;
    if (percent >= 80) return Icons.battery_6_bar;
    if (percent >= 65) return Icons.battery_5_bar;
    if (percent >= 50) return Icons.battery_4_bar;
    if (percent >= 35) return Icons.battery_3_bar;
    if (percent >= 20) return Icons.battery_2_bar;
    if (percent >= 8) return Icons.battery_1_bar;
    return Icons.battery_alert;
  }

  static Color colorFor(int percent) {
    if (percent <= 15) return Colors.redAccent;
    if (percent <= 30) return Colors.orangeAccent;
    return Colors.greenAccent;
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s == null) return const SizedBox.shrink();
    final color = colorFor(s.batteryPercent);
    return Tooltip(
      message: '$label (raw 0x${s.raw.toRadixString(16).padLeft(4, '0')})',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(iconFor(s.batteryPercent), size: 18, color: color),
            const SizedBox(width: 6),
            Text('${s.batteryPercent}%', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
