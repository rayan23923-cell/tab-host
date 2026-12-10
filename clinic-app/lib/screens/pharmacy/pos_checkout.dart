import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../models/cart_session.dart';
import '../../models/cost.dart';
import '../../models/pharmacy_customer.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/cost_provider.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/clinic_system_api_service.dart';
import '../../utils/pdf_utils.dart';
import 'customers_screen.dart';
import 'ph_strings.dart';
import '../../utils/app_printing.dart';

/// What a finished checkout hands back to the sales screen.
class CheckoutResult {
  final PharmacyTransaction transaction;
  final double change;
  const CheckoutResult(this.transaction, this.change);
}

/// Full checkout: discount, cash rounding, cash received and change, credit to a customer
/// account with an optional part payment, or card.
Future<CheckoutResult?> showCheckout(BuildContext context, CartSession session) {
  return showModalBottomSheet<CheckoutResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _CheckoutSheet(session: session),
  );
}

class _CheckoutSheet extends StatefulWidget {
  final CartSession session;
  const _CheckoutSheet({required this.session});

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  final _discount = TextEditingController();
  final _received = TextEditingController();
  final _paidNow = TextEditingController();
  String _payment = 'cash';
  PharmacyCustomer? _customer;
  /// Spend the customer's loyalty points on this sale.
  bool _usePoints = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final pharmacy = context.read<PharmacyProvider>();
    // An invoice named after a saved customer starts with that customer chosen.
    final linkedId = widget.session.customerId;
    _customer = linkedId == null ? null : pharmacy.customers.where((c) => c.id == linkedId).firstOrNull;
    if (pharmacy.customers.isEmpty || (linkedId != null && _customer == null)) {
      pharmacy.fetchCustomers().then((list) {
        if (!mounted || _customer != null || linkedId == null) return;
        final c = list.where((c) => c.id == linkedId).firstOrNull;
        if (c != null) setState(() => _customer = c);
      }).catchError((_) {});
    }
    pharmacy.fetchSettings().catchError((_) => <String, String>{});
  }

  @override
  void dispose() {
    _discount.dispose();
    _received.dispose();
    _paidNow.dispose();
    super.dispose();
  }

  double get _gross => widget.session.cart.fold(0.0, (s, i) => s + i.subtotal);

  double _num(TextEditingController c) => phParseNum(c.text) ?? 0;

  /// Points to spend: as many as the customer has, up to what the bill is worth.
  int _redeem(PharmacyProvider p, double payable) {
    final c = _customer;
    if (!_usePoints || c == null || !p.loyaltyOn || c.points <= 0 || payable <= 0) return 0;
    final most = (payable / p.loyaltyPointValue).floor();
    return c.points < most ? c.points : most;
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final gross = _gross;
    final typedDiscount = _num(_discount).clamp(0, gross).toDouble();
    final redeem = _redeem(pharmacy, gross - typedDiscount);
    final pointsValue = redeem * pharmacy.loyaltyPointValue;
    final total = pharmacy.roundTotal(gross - typedDiscount - pointsValue);
    final rounding = (gross - typedDiscount - pointsValue) - total;
    final received = _num(_received);
    final change = received - total;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)))),
            Text(ph(context, 'checkout_title'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            // Total card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.teal.shade700, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _row(ph(context, 'subtotal'), phMoney(context, gross), light: true),
                if (typedDiscount > 0) _row(ph(context, 'discount'), '- ${phMoney(context, typedDiscount)}', light: true),
                if (redeem > 0) _row(ph(context, 'points_discount', args: {'n': redeem}), '- ${phMoney(context, pointsValue)}', light: true),
                if (rounding > 0.001) _row(ph(context, 'rounding'), '- ${phMoney(context, rounding)}', light: true),
                const Divider(color: Colors.white24),
                Row(children: [
                  Text(ph(context, 'total'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  FittedBox(child: Text(phMoney(context, total), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))),
                ]),
                Text(ph(context, 'items_n', args: {'n': widget.session.cart.length}), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            const SizedBox(height: 16),
            // Discount
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [PhNumberFormatter()],
              decoration: InputDecoration(labelText: ph(context, 'discount'), prefixIcon: const Icon(Icons.discount_outlined), border: const OutlineInputBorder(), isDense: true),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final pct in [5, 10, 15])
                ActionChip(
                  label: Text(ph(context, 'discount_pct', args: {'n': pct})),
                  onPressed: () => setState(() => _discount.text = (gross * pct / 100).roundToDouble().toStringAsFixed(0)),
                ),
              if (_discount.text.isNotEmpty)
                ActionChip(avatar: const Icon(Icons.close, size: 16), label: Text(ph(context, 'cancel')), onPressed: () => setState(() => _discount.clear())),
            ]),
            const SizedBox(height: 16),
            // Payment method
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'cash', icon: const Icon(Icons.payments_outlined), label: Text(ph(context, 'pay_cash'))),
                ButtonSegment(value: 'credit', icon: const Icon(Icons.person_outline), label: Text(ph(context, 'pay_credit'))),
                ButtonSegment(value: 'card', icon: const Icon(Icons.credit_card), label: Text(ph(context, 'pay_card'))),
              ],
              selected: {_payment},
              onSelectionChanged: (v) => setState(() {
                _payment = v.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 16),
            if (pharmacy.loyaltyOn && _payment != 'credit') ...[_customerCard(context), const SizedBox(height: 12)],
            if (pharmacy.loyaltyOn && _customer != null && _customer!.points > 0) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.stars, color: Colors.amber),
                title: Text(ph(context, 'use_points', args: {'n': _customer!.points, 'value': phMoney(context, _customer!.points * pharmacy.loyaltyPointValue)})),
                value: _usePoints,
                onChanged: (v) => setState(() => _usePoints = v),
              ),
              const SizedBox(height: 8),
            ],
            if (pharmacy.loyaltyOn && _customer != null && pharmacy.pointsFor(total) > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(ph(context, 'will_earn', args: {'n': pharmacy.pointsFor(total)}), style: TextStyle(color: Colors.amber.shade900, fontWeight: FontWeight.w600)),
              ),
            if (_payment == 'cash') ..._cashSection(context, total, received, change),
            if (_payment == 'credit') ..._creditSection(context, pharmacy, total),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold)),
              ),
            const SizedBox(height: 20),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.teal.shade700, textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_circle),
                label: Text(ph(context, 'confirm_sale')),
                onPressed: _busy ? null : () => _confirm(pharmacy, gross, total, redeem),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, {bool light = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Text(label, style: TextStyle(color: light ? Colors.white70 : null)),
          const Spacer(),
          Text(value, style: TextStyle(color: light ? Colors.white : null, fontWeight: FontWeight.w600)),
        ]),
      );

  List<Widget> _cashSection(BuildContext context, double total, double received, double change) {
    // Iraqi dinar notes; amounts below the total are skipped.
    final notes = [1000, 5000, 10000, 25000, 50000].where((n) => n > total).take(3).toList();
    return [
      TextField(
        controller: _received,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [PhNumberFormatter()],
        decoration: InputDecoration(labelText: ph(context, 'received_amount'), prefixIcon: const Icon(Icons.payments), border: const OutlineInputBorder()),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 6, children: [
        ActionChip(label: Text(ph(context, 'exact_amount')), onPressed: () => setState(() => _received.text = total.toStringAsFixed(total % 1 == 0 ? 0 : 2))),
        for (final n in notes) ActionChip(label: Text(phMoney(context, n)), onPressed: () => setState(() => _received.text = '$n')),
      ]),
      if (_received.text.isNotEmpty) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: change < 0 ? Colors.red.shade50 : Colors.green.shade50,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            Icon(change < 0 ? Icons.warning_amber : Icons.currency_exchange, color: change < 0 ? Colors.red : Colors.green.shade800),
            const SizedBox(width: 8),
            Text(change < 0 ? ph(context, 'amount_short') : ph(context, 'change_due'),
                style: TextStyle(fontWeight: FontWeight.bold, color: change < 0 ? Colors.red.shade800 : Colors.green.shade900)),
            const Spacer(),
            if (change >= 0) Text(phMoney(context, change), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.green.shade900)),
          ]),
        ),
      ],
    ];
  }

  /// The customer for a cash or card sale: optional, for loyalty points.
  Widget _customerCard(BuildContext context) {
    final c = _customer;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: CircleAvatar(backgroundColor: Colors.amber.shade50, child: Icon(Icons.stars, color: Colors.amber.shade800)),
        title: Text(c?.name ?? ph(context, 'customer_optional'), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: c == null ? Text(ph(context, 'customer_optional_hint')) : Text(ph(context, 'points_n', args: {'n': c.points})),
        trailing: c == null
            ? const Icon(Icons.arrow_drop_down)
            : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                  _customer = null;
                  _usePoints = false;
                })),
        onTap: () async {
          final picked = await pickCustomer(context);
          if (picked != null) setState(() => _customer = picked);
        },
      ),
    );
  }

  List<Widget> _creditSection(BuildContext context, PharmacyProvider pharmacy, double total) {
    final c = _customer;
    final paid = _num(_paidNow).clamp(0, total).toDouble();
    final newBalance = (c?.balance ?? 0) + total - paid;
    return [
      Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: CircleAvatar(backgroundColor: Colors.orange.shade50, child: Icon(Icons.person, color: Colors.orange.shade800)),
          title: Text(c?.name ?? ph(context, 'choose_customer'), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: c == null ? null : Text('${ph(context, 'current_balance')}: ${phMoney(context, c.balance)}${c.phone == null ? '' : ' · ${c.phone}'}'),
          trailing: const Icon(Icons.arrow_drop_down),
          onTap: () async {
            final picked = await pickCustomer(context);
            if (picked != null) setState(() => _customer = picked);
          },
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _paidNow,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [PhNumberFormatter()],
        decoration: InputDecoration(labelText: ph(context, 'paid_now'), prefixIcon: const Icon(Icons.payments_outlined), border: const OutlineInputBorder(), isDense: true),
        onChanged: (_) => setState(() {}),
      ),
      if (c != null) ...[
        const SizedBox(height: 10),
        Row(children: [
          Text(ph(context, 'on_account')),
          const Spacer(),
          Text(phMoney(context, total - paid), style: const TextStyle(fontWeight: FontWeight.bold)),
        ]),
        Row(children: [
          Text(ph(context, 'balance')),
          const Spacer(),
          Text(phMoney(context, newBalance), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange.shade900)),
        ]),
        if (c.creditLimit != null && newBalance > c.creditLimit!)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('⚠ ${ph(context, 'over_limit')} (${phMoney(context, c.creditLimit!)})', style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold)),
          ),
      ],
    ];
  }

  Future<void> _confirm(PharmacyProvider pharmacy, double gross, double total, int redeem) async {
    final session = widget.session;
    if (_payment == 'credit' && _customer == null) {
      setState(() => _error = ph(context, 'credit_needs_customer'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final received = _num(_received);
    final paidNow = _payment == 'credit' ? _num(_paidNow).clamp(0, total).toDouble() : 0.0;
    try {
      final tx = await pharmacy.sell(
        session.cart,
        discount: (gross - total).clamp(0, gross).toDouble(),
        paymentMethod: _payment,
        customerName: _customer?.name ?? (session.patientName == 'Walk-in Patient' ? null : session.patientName),
        patientId: session.originalPrescription?.patientId,
        prescriptionId: session.originalPrescription?.id,
        customerId: _customer?.id,
        paidNow: paidNow,
        redeemPoints: redeem,
      );
      if (!mounted) return;
      // Departmental finance keeps its own record of pharmacy income.
      context.read<CostProvider>().addCost(Cost(
            id: '${tx.id}_pharmacy',
            patientId: session.originalPrescription?.patientId ?? 'pharmacy_sale',
            serviceName: 'Pharmacy: ${tx.customerName ?? 'Sale'}',
            totalAmount: tx.totalAmount,
            paidAmount: _payment == 'credit' ? paidNow : tx.totalAmount,
            date: DateTime.now(),
            department: 'Pharmacy',
          ));
      if (_customer != null) pharmacy.fetchCustomers().catchError((_) => <PharmacyCustomer>[]);
      Navigator.pop(context, CheckoutResult(tx, _payment == 'cash' && received > total ? received - total : 0));
    } on ClinicSystemApiException catch (e) {
      setState(() {
        _busy = false;
        _error = e.code == 'PHARMACY_INSUFFICIENT_STOCK' ? '${ph(context, 'not_enough_stock')}: ${e.message}' : e.message;
      });
      pharmacy.syncDrugsRemote();
    } catch (e) {
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }
}

/// Prints a sale receipt (thermal or A4/A5).
Future<void> printSaleReceipt(BuildContext context, PharmacyTransaction tx, {Map<String, int>? unitsPerPack}) async {
  final l10n = context.read<L10nProvider>();
  final currency = context.read<CostProvider>().currency;
  final format = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(l10n.isArabic ? 'اختر تنسيق الطباعة' : 'Choose print format'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'Thermal'), child: ListTile(leading: const Icon(Icons.receipt_long), title: Text(l10n.isArabic ? 'وصل حراري' : 'Thermal ticket'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'A4'), child: ListTile(leading: const Icon(Icons.picture_as_pdf), title: Text(l10n.isArabic ? 'ورقة A4/A5' : 'A4/A5 page'))),
      ],
    ),
  );
  if (format == null) return;
  final pdf = await PdfUtils.buildAccountantReceipt(
    patientName: tx.customerName ?? (l10n.isArabic ? 'زبون نقدي' : 'Walk-in customer'),
    serviceName: '${l10n.isArabic ? 'صيدلية' : 'Pharmacy'}${tx.invoiceNumber == null ? '' : ' #${tx.invoiceNumber}'}',
    totalAmount: tx.totalAmount,
    paidAmount: tx.paymentMethod == 'credit' ? 0 : tx.totalAmount,
    date: tx.date,
    currency: currency,
    isArabic: l10n.isArabic,
    details: tx.items.map((i) => {'name': i.drugName, 'qty': 'x${i.quantity}'}).toList(),
    isA4: format == 'A4',
  );
  await AppPrinting.layoutPdf(onLayout: (PdfPageFormat f) async => pdf.save());
}
