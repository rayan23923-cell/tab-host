import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// The glassy, big-button look shared by the dental clinic screens (debtors, doctors' shares,
/// the patient's treatment plan and costs). Kept in one place so the screens look the same.

const Color kGlassTeal = Color(0xFF0F766E);
const Color kGlassTealLight = Color(0xFF14B8A6);
const Color kGlassRed = Color(0xFFD64545);
const Color kGlassOrange = Color(0xFFE08A1E);
const Color kGlassBlue = Color(0xFF2F6FDB);
const Color kGlassSlate = Color(0xFF5B7A99);

BoxDecoration glassDecoration(BuildContext context, {double radius = 24}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark ? const [Color(0x33FFFFFF), Color(0x14FFFFFF)] : const [Color(0xE6FFFFFF), Color(0xB3EEF5FA)],
    ),
    border: Border.all(color: dark ? const Color(0x33FFFFFF) : const Color(0xCCFFFFFF), width: 1.2),
    boxShadow: [
      BoxShadow(color: kGlassSlate.withOpacity(dark ? 0.25 : 0.14), blurRadius: 18, offset: const Offset(0, 6)),
    ],
  );
}

/// Soft blue page background behind the glass cards.
class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF151C22), Color(0xFF1B252E)]
              : const [Color(0xFFEAF4FB), Color(0xFFF7FBFE), Color(0xFFEAF4FB)],
        ),
      ),
      child: child,
    );
  }
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(decoration: glassDecoration(context), padding: padding, child: child);
}

/// A label over a big coloured number.
class GlassStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool big;
  final Color? dot;
  const GlassStat({super.key, required this.label, required this.value, required this.color, this.big = false, this.dot});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (dot != null) ...[
              Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: TextStyle(fontSize: big ? 24 : 18, fontWeight: FontWeight.w900, color: color)),
        ),
      ],
    );
  }
}

/// Thin vertical line between stats in one card.
class GlassDivider extends StatelessWidget {
  const GlassDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(width: 1, height: 44, color: const Color(0x225B7A99));
}

/// Paid-of-total bar with the two amounts under it.
class GlassPaidBar extends StatelessWidget {
  final double paid;
  final double total;
  final String paidLabel;
  final String totalLabel;
  const GlassPaidBar({super.key, required this.paid, required this.total, required this.paidLabel, required this.totalLabel});

  @override
  Widget build(BuildContext context) {
    final fraction = total <= 0 ? (paid > 0 ? 1.0 : 0.0) : (paid / total).clamp(0.0, 1.0);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            backgroundColor: const Color(0x33D64545),
            valueColor: const AlwaysStoppedAnimation(kGlassTealLight),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(paidLabel, style: const TextStyle(fontSize: 12, color: kGlassTeal, fontWeight: FontWeight.w700)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(totalLabel,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            ),
          ],
        ),
      ],
    );
  }
}

class GlassBigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool outlined;
  const GlassBigButton({super.key, required this.icon, required this.label, required this.color, this.onTap, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = outlined ? (enabled ? color : color.withOpacity(0.4)) : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: outlined ? color.withOpacity(0.08) : (enabled ? color : color.withOpacity(0.4)),
            border: outlined ? Border.all(color: color.withOpacity(enabled ? 0.5 : 0.2), width: 1.4) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: fg, size: 22),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round gradient badge with a letter or an icon.
class GlassAvatar extends StatelessWidget {
  final String name;
  final List<Color> colors;
  final IconData? icon;
  final double size;
  const GlassAvatar({super.key, required this.name, required this.colors, this.icon, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [BoxShadow(color: colors.last.withOpacity(0.35), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: size / 2)
          : Text(letter, style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w900)),
    );
  }
}

/// Small rounded tag, e.g. a tooth number or a status.
class GlassChip extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const GlassChip({super.key, required this.text, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(text,
                overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet frame with a grab handle.
class GlassSheetFrame extends StatelessWidget {
  final Widget child;
  const GlassSheetFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      decoration: glassDecoration(context, radius: 28).copyWith(
        color: Theme.of(context).colorScheme.surface,
        gradient: null,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0x335B7A99), borderRadius: BorderRadius.circular(3))),
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

/// Empty state: big icon and one line.
class GlassEmpty extends StatelessWidget {
  final IconData icon;
  final String text;
  const GlassEmpty({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 64, color: kGlassTealLight),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Still owed / paid / total in one glass card, with a paid bar and an optional button.
class GlassMoneySummary extends StatelessWidget {
  final double total;
  final double paid;
  final String Function(double) money;
  final String Function(String, String) t;
  final String countLine;
  final Widget? action;
  const GlassMoneySummary({
    super.key,
    required this.total,
    required this.paid,
    required this.money,
    required this.t,
    required this.countLine,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final remaining = total - paid;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: GlassStat(
                  label: t('المتبقي', 'Still owed'),
                  value: money(remaining > 0 ? remaining : 0),
                  color: remaining > 0.5 ? kGlassRed : kGlassTeal,
                  big: true,
                ),
              ),
              const GlassDivider(),
              Expanded(child: GlassStat(label: t('المدفوع', 'Paid'), value: money(paid), color: kGlassTeal, dot: kGlassTealLight)),
              const GlassDivider(),
              Expanded(
                child: GlassStat(
                  label: t('الإجمالي', 'Total'),
                  value: money(total),
                  color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF1F2A33),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GlassPaidBar(
            paid: paid,
            total: total,
            paidLabel: total <= 0 ? '' : '${(paid / total * 100).clamp(0, 100).round()}% ${t('مدفوع', 'paid')}',
            totalLabel: countLine,
          ),
          if (action != null) ...[
            const SizedBox(height: 12),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Bottom sheet that asks how much was paid, with "all of it", "half" and round-number chips.
/// Returns the amount (never more than [owed]) or null when closed.
Future<double?> showGlassPaymentSheet(
  BuildContext context, {
  required String title,
  required String name,
  required double owed,
  required String currency,
  required bool arabic,
}) {
  String t(String ar, String en) => arabic ? ar : en;
  String money(double v) => '${NumberFormat('#,##0', 'en').format(v.round())} $currency';
  final controller = TextEditingController(text: owed.round().toString());
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: GlassSheetFrame(
          child: StatefulBuilder(builder: (ctx, setSheet) {
            void setAmount(double v) {
              controller.text = v.round().toString();
              setSheet(() {});
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 4),
                Text('${t('المتبقي', 'Still owed')}: ${money(owed)}',
                    textAlign: TextAlign.center, style: const TextStyle(color: kGlassRed, fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                  decoration: InputDecoration(
                    filled: true,
                    suffixText: currency,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(label: Text(t('كامل المبلغ', 'All of it')), onPressed: () => setAmount(owed)),
                    ActionChip(label: Text(t('النصف', 'Half')), onPressed: () => setAmount(owed / 2)),
                    for (final v in const [5000.0, 10000.0, 25000.0, 50000.0])
                      if (v < owed) ActionChip(label: Text(NumberFormat('#,##0', 'en').format(v)), onPressed: () => setAmount(v)),
                  ],
                ),
                const SizedBox(height: 18),
                GlassBigButton(
                  icon: Icons.check_circle_rounded,
                  label: t('تأكيد التسديد', 'Confirm payment'),
                  color: kGlassTeal,
                  onTap: () {
                    final v = double.tryParse(controller.text) ?? 0;
                    if (v <= 0) return;
                    Navigator.pop(ctx, v > owed ? owed : v);
                  },
                ),
              ],
            );
          }),
        ),
      );
    },
  );
}
