import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/cost.dart';
import '../models/treatment_plan.dart';
import 'glass_ui.dart';

/// One treatment plan in the patient's file, in the same glassy card as a debtor:
/// what it is, how much is left, a paid bar, details that open on tap, and big buttons.
class TreatmentPlanCard extends StatefulWidget {
  final TreatmentPlan plan;
  final String Function(double) money;
  final String Function(String, String) t;
  final String Function(String) toothLabel;
  final VoidCallback? onPay;
  final VoidCallback? onEdit;
  final VoidCallback onPrint;
  final VoidCallback? onDelete;
  const TreatmentPlanCard({
    super.key,
    required this.plan,
    required this.money,
    required this.t,
    required this.toothLabel,
    required this.onPay,
    required this.onEdit,
    required this.onPrint,
    required this.onDelete,
  });

  @override
  State<TreatmentPlanCard> createState() => _TreatmentPlanCardState();
}

class _TreatmentPlanCardState extends State<TreatmentPlanCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.plan;
    final t = widget.t;
    final hint = Theme.of(context).hintColor;
    final paid = p.totalPaid;
    final remaining = p.totalCost - paid;
    final settled = remaining <= 0.5;
    final doctor = p.doctorName.trim();
    return Container(
      decoration: glassDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  GlassAvatar(
                    name: p.type,
                    icon: Icons.medical_services_rounded,
                    colors: settled ? const [Color(0xFF5EEAD4), kGlassTeal] : const [Color(0xFF7FB2FF), kGlassBlue],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.type.trim().isEmpty ? t('علاج', 'Treatment') : p.type,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          [
                            DateFormat('yyyy/MM/dd', 'en').format(p.date),
                            if (doctor.isNotEmpty) '${t('د.', 'Dr.')} $doctor',
                          ].join('  •  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: hint),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (settled)
                    GlassChip(text: t('مسدد', 'Paid'), color: kGlassTeal, icon: Icons.check_circle_rounded)
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(t('المتبقي', 'Left'), style: TextStyle(fontSize: 11, color: hint)),
                        Text(widget.money(remaining), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: kGlassRed)),
                      ],
                    ),
                  const SizedBox(width: 4),
                  Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: hint),
                ],
              ),
            ),
          ),
          if (p.toothIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final id in p.toothIds) GlassChip(text: '#${widget.toothLabel(id)}', color: kGlassBlue),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: GlassPaidBar(
              paid: paid,
              total: p.totalCost,
              paidLabel: '${t('دفع', 'Paid')} ${widget.money(paid)}',
              totalLabel: '${t('من', 'of')} ${widget.money(p.totalCost)}',
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionLabel(icon: Icons.list_alt_rounded, text: t('الخدمات', 'Services')),
                  if (p.services.isEmpty)
                    Text('-', style: TextStyle(color: hint))
                  else
                    for (final s in p.services)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.circle, size: 8, color: kGlassTealLight),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${s.name}${s.toothId != null ? '  #${widget.toothLabel(s.toothId!)}' : ''}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(widget.money(s.cost), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                  if (p.payments.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _SectionLabel(icon: Icons.receipt_long_rounded, text: t('الدفعات', 'Payments')),
                    for (final pay in p.payments)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_rounded, size: 16, color: kGlassTealLight),
                            const SizedBox(width: 8),
                            Expanded(child: Text(DateFormat('yyyy/MM/dd', 'en').format(pay.date), style: TextStyle(fontSize: 13, color: hint))),
                            Text(widget.money(pay.amount), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kGlassTeal)),
                          ],
                        ),
                      ),
                  ],
                  if (p.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _SectionLabel(icon: Icons.sticky_note_2_rounded, text: t('ملاحظات', 'Notes')),
                    Text(p.notes, style: TextStyle(color: hint, fontStyle: FontStyle.italic)),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: GlassBigButton(
                    icon: Icons.payments_rounded,
                    label: t('تسديد', 'Pay'),
                    color: kGlassTeal,
                    onTap: settled ? null : widget.onPay,
                  ),
                ),
                const SizedBox(width: 8),
                _IconAction(icon: Icons.edit_rounded, color: kGlassBlue, tooltip: t('تعديل', 'Edit'), onTap: widget.onEdit),
                const SizedBox(width: 6),
                _IconAction(icon: Icons.print_rounded, color: kGlassTeal, tooltip: t('طباعة', 'Print'), onTap: widget.onPrint),
                const SizedBox(width: 6),
                _IconAction(icon: Icons.delete_outline_rounded, color: kGlassRed, tooltip: t('حذف', 'Delete'), onTap: widget.onDelete),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One service or cost line in the patient's costs, as a glass card.
class CostEntryCard extends StatelessWidget {
  final Cost cost;
  final String Function(double) money;
  final String Function(String, String) t;
  final String? doctorName;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const CostEntryCard({
    super.key,
    required this.cost,
    required this.money,
    required this.t,
    required this.doctorName,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final c = cost;
    final hint = Theme.of(context).hintColor;
    final owes = c.remainingAmount > 0.5;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Ink(
          decoration: glassDecoration(context, radius: 20),
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (owes ? kGlassOrange : kGlassTealLight).withOpacity(0.15),
                ),
                child: Icon(owes ? Icons.pending_rounded : Icons.check_circle_rounded, color: owes ? kGlassOrange : kGlassTealLight),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.serviceName.trim().isEmpty ? '-' : c.serviceName,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        DateFormat('yyyy/MM/dd', 'en').format(c.date),
                        if ((doctorName ?? '').isNotEmpty) doctorName!,
                      ].join('  •  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: hint),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money(c.totalAmount), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Text(
                    owes ? '${t('متبقي', 'Left')} ${money(c.remainingAmount)}' : t('مسدد', 'Paid'),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: owes ? kGlassRed : kGlassTeal),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _SectionLabel({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: kGlassSlate),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kGlassSlate)),
        ],
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  const _IconAction({required this.icon, required this.color, required this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 54,
        child: GlassBigButton(icon: icon, label: '', color: color, outlined: true, onTap: onTap),
      ),
    );
  }
}
