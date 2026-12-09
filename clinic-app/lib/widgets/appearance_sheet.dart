import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/theme_provider.dart';
import '../theme/app_theme.dart';

/// Settings > Appearance: light/dark/automatic and one accent colour, applied live with a
/// small preview so the effect is visible before closing.
Future<void> showAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AppearanceSheet(),
  );
}

class _AppearanceSheet extends StatelessWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final ar = context.watch<L10nProvider>().locale.languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Widget heading(String s) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Text(s, style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700)),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(ar ? 'المظهر' : 'Appearance', style: text.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            ar ? 'يُطبَّق فوراً على كل الشاشات' : 'Applies to every screen right away',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          const _Preview(),
          heading(ar ? 'الوضع' : 'Mode'),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radius)),
              selectedBackgroundColor: scheme.primaryContainer,
              selectedForegroundColor: scheme.onPrimaryContainer,
            ),
            segments: [
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(ar ? 'فاتح' : 'Light'),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(ar ? 'داكن' : 'Dark'),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(ar ? 'تلقائي' : 'Auto'),
              ),
            ],
            selected: {theme.mode},
            onSelectionChanged: (s) => theme.setMode(s.first),
          ),
          if (theme.mode == ThemeMode.system)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                ar ? 'يتبع إعداد الجهاز (فاتح نهاراً، داكن ليلاً إن كان مفعّلاً)' : 'Follows the device setting',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          heading(ar ? 'اللون' : 'Colour'),
          Row(
            children: [
              for (final a in AppAccent.values)
                Expanded(
                  child: _AccentSwatch(
                    accent: a,
                    label: a.label(ar),
                    selected: theme.accent == a,
                    onTap: () => theme.setAccent(a),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(ar ? 'تم' : 'Done'),
          ),
        ],
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  final AppAccent accent;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _AccentSwatch({required this.accent, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = dark ? accent.darkColor : accent.color;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radius),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 48,
              height: 48,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? c : Colors.transparent, width: 2.5),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                child: selected
                    ? Icon(Icons.check_rounded, size: 20, color: dark ? Colors.black87 : Colors.white)
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A miniature screen (bar, card, field, button) drawn with the live theme.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = t.colorScheme;
    final bar = t.appBarTheme;
    Widget line(double w, Color c) => Container(
          width: w,
          height: 8,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
        );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      height: 150,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        border: Border.all(color: s.outlineVariant),
      ),
      child: Column(
        children: [
          Container(
            height: 38,
            color: bar.backgroundColor,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(Icons.menu, size: 18, color: bar.foregroundColor),
                const Spacer(),
                line(70, (bar.foregroundColor ?? s.onSurface).withValues(alpha: 0.85)),
                const Spacer(),
                Icon(Icons.search, size: 18, color: bar.foregroundColor),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: s.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: s.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: s.primaryContainer,
                            child: Icon(Icons.person, size: 18, color: s.primary),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                line(80, s.onSurface.withValues(alpha: 0.8)),
                                const SizedBox(height: 6),
                                line(50, s.onSurfaceVariant.withValues(alpha: 0.5)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 74,
                        height: 30,
                        decoration: BoxDecoration(color: s.primary, borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: line(36, s.onPrimary.withValues(alpha: 0.9)),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: 74,
                        height: 30,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: s.outlineVariant, width: 1.2),
                        ),
                        alignment: Alignment.center,
                        child: line(36, s.primary.withValues(alpha: 0.8)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
