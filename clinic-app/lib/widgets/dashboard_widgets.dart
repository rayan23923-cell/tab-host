import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/patient.dart';
import '../theme/app_theme.dart';

/// Home-screen colours. They follow the appearance chosen in Settings (accent colour and
/// light/dark), so the home screen matches the rest of the app.
class DashTheme {
  static Color get primary => AppTheme.palette.primary;
  static Color get primaryLight => AppTheme.palette.primarySoft;
  static Color get textDark => AppTheme.palette.text;
  static Color get textMuted => AppTheme.palette.textMuted;
  static Color get background => AppTheme.palette.background;
  static Color get card => AppTheme.palette.card;
  static Color get border => AppTheme.palette.border;

  /// One radius for every dashboard card — metric, appointment, action tile and
  /// recent-patient cards all share it so the grid reads as one consistent system
  /// instead of a mix of ad-hoc corner values.
  static const double cardRadius = 18.0;

  /// Soft shadow in light mode; in dark mode shadows don't show, so cards get a hairline
  /// border instead (see [cardBorder]).
  static List<BoxShadow> cardShadow({double opacity = 0.05, double blur = 16, double dy = 6}) =>
      AppTheme.palette.isDark
          ? const []
          : [BoxShadow(color: Colors.black.withOpacity(opacity), blurRadius: blur, offset: Offset(0, dy))];

  static Border? get cardBorder => AppTheme.palette.isDark ? Border.all(color: border) : null;
}

class DashboardMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const DashboardMetricCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: DashTheme.card,
        borderRadius: BorderRadius.circular(DashTheme.cardRadius),
        boxShadow: DashTheme.cardShadow(),
        border: DashTheme.cardBorder,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: DashTheme.textDark, height: 1.1),
          ),
          const SizedBox(height: 3),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: DashTheme.textMuted, fontWeight: FontWeight.w500, height: 1.1),
          ),
        ],
      ),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(DashTheme.cardRadius), onTap: onTap, child: card),
    );
  }
}

/// The soft mint "next appointment" spotlight card — real data only: shows the soonest upcoming
/// [appointment] (a patient with a future `nextVisit`), or an honest empty state when there is
/// none, never a placeholder.
class NextAppointmentCard extends StatelessWidget {
  final Patient? appointment;
  final VoidCallback onTap;
  final String titleLabel;
  final String emptyLabel;
  final String viewLabel;

  const NextAppointmentCard({
    super.key,
    required this.appointment,
    required this.onTap,
    required this.titleLabel,
    required this.emptyLabel,
    required this.viewLabel,
  });

  @override
  Widget build(BuildContext context) {
    final visit = appointment;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DashTheme.cardRadius),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: DashTheme.primaryLight,
          borderRadius: BorderRadius.circular(DashTheme.cardRadius),
        ),
        child: visit == null
            ? Row(
                children: [
                  Icon(Icons.event_available_outlined, color: DashTheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      emptyLabel,
                      style: TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: DashTheme.primary, size: 18),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: DashTheme.primary,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              visit.name,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DashTheme.textDark),
                            ),
                            if (visit.appointmentDoctor.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                visit.appointmentDoctor,
                                style: TextStyle(fontSize: 12.5, color: DashTheme.textMuted),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: Icon(Icons.calendar_month, color: DashTheme.primary, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded, size: 14, color: DashTheme.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        DateFormat('d MMM, h:mm a').format(visit.nextVisit!),
                        style: TextStyle(fontSize: 12.5, color: DashTheme.textMuted),
                      ),
                      const Spacer(),
                      Text(
                        viewLabel,
                        style: TextStyle(color: DashTheme.primary, fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.arrow_forward_rounded, size: 14, color: DashTheme.primary),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class DashboardActionTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  /// Small red count badge in the top-right corner (e.g. unread messages) — hidden when null or 0.
  final int? badgeCount;

  const DashboardActionTile({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    // Same card language as DashboardMetricCard above (white background, this radius/shadow,
    // an icon roundel followed by left-aligned text) so the grid below reads as one continuation
    // of the metrics row instead of a visually separate widget. This used to center everything
    // with a bigger centered icon; that made the two sections look unrelated even though they
    // sit on the same screen a few pixels apart.
    //
    // Hover state was deliberately never added here — this is a touchscreen-only device, and a
    // MouseRegion-driven hover glow doesn't reliably fire onExit on touch, so a tapped tile could
    // get stuck showing it. InkWell's splash/highlight is tied to the actual touch down/up and
    // can't get stuck like that.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: DashTheme.card,
          borderRadius: BorderRadius.circular(DashTheme.cardRadius),
          shadowColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DashTheme.cardRadius),
              boxShadow: DashTheme.cardShadow(),
              border: DashTheme.cardBorder,
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(DashTheme.cardRadius),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle),
                    child: Icon(icon, color: color, size: 18),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: DashTheme.textDark, height: 1.15),
                  ),
                ],
              ),
            ),
          ),
        ),
        if ((badgeCount ?? 0) > 0)
          Positioned(
            top: -6,
            right: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              constraints: const BoxConstraints(minWidth: 20),
              decoration: BoxDecoration(color: Colors.red.shade600, borderRadius: BorderRadius.circular(12)),
              child: Text(
                badgeCount! > 99 ? '99+' : '$badgeCount',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
      ],
    );
  }
}

class DashboardSectionHeader extends StatelessWidget {
  final String title;
  final IconData? icon;

  const DashboardSectionHeader({
    super.key,
    required this.title,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: DashTheme.primary),
            const SizedBox(width: 8),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: DashTheme.textDark,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    DashTheme.primary.withOpacity(0.18),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
