import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/patient.dart';

/// The dashboard's own accent palette — a soft clinical teal, distinct from [AppTheme.primaryColor]
/// (the app's MikroTik-blue brand color used elsewhere) so this redesign stays scoped to the
/// dashboard screen instead of recoloring the whole app.
class DashTheme {
  static const primary = Color(0xFF0F6E5C);
  static const primaryLight = Color(0xFFE3F3EF);
  static const textDark = Color(0xFF1F2A24);
  static const textMuted = Color(0xFF6B7A75);

  /// One radius for every dashboard card — metric, appointment, action tile and
  /// recent-patient cards all share it so the grid reads as one consistent system
  /// instead of a mix of ad-hoc corner values.
  static const double cardRadius = 18.0;

  static List<BoxShadow> cardShadow({double opacity = 0.05, double blur = 16, double dy = 6}) => [
        BoxShadow(color: Colors.black.withOpacity(opacity), blurRadius: blur, offset: Offset(0, dy)),
      ];
}

class DashboardMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const DashboardMetricCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DashTheme.cardRadius),
        boxShadow: DashTheme.cardShadow(),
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
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: DashTheme.textDark, height: 1.1),
          ),
          const SizedBox(height: 3),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w500, height: 1.1),
          ),
        ],
      ),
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
                  const Icon(Icons.event_available_outlined, color: DashTheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      emptyLabel,
                      style: const TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: DashTheme.primary, size: 18),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleLabel.toUpperCase(),
                    style: const TextStyle(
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
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DashTheme.textDark),
                            ),
                            if (visit.appointmentDoctor.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                visit.appointmentDoctor,
                                style: const TextStyle(fontSize: 12.5, color: DashTheme.textMuted),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: const Icon(Icons.calendar_month, color: DashTheme.primary, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.access_time_rounded, size: 14, color: DashTheme.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        DateFormat('d MMM, h:mm a').format(visit.nextVisit!),
                        style: const TextStyle(fontSize: 12.5, color: DashTheme.textMuted),
                      ),
                      const Spacer(),
                      Text(
                        viewLabel,
                        style: const TextStyle(color: DashTheme.primary, fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.arrow_forward_rounded, size: 14, color: DashTheme.primary),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class DashboardActionTile extends StatefulWidget {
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
  State<DashboardActionTile> createState() => _DashboardActionTileState();
}

class _DashboardActionTileState extends State<DashboardActionTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(DashTheme.cardRadius),
                boxShadow: _isHovered
                    ? [BoxShadow(color: widget.color.withOpacity(0.18), blurRadius: 16, offset: const Offset(0, 6))]
                    : DashTheme.cardShadow(),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: widget.color.withOpacity(0.12), shape: BoxShape.circle),
                    child: Icon(widget.icon, color: widget.color, size: 24),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: DashTheme.textDark),
                  ),
                ],
              ),
            ),
            if ((widget.badgeCount ?? 0) > 0)
              Positioned(
                top: -6,
                right: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  constraints: const BoxConstraints(minWidth: 20),
                  decoration: BoxDecoration(color: Colors.red.shade600, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    widget.badgeCount! > 99 ? '99+' : '${widget.badgeCount}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
          ],
        ),
      ),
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
            style: const TextStyle(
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
