import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/pharmacy_customer.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/l10n_provider.dart';
import 'ph_strings.dart';

/// A phone number as WhatsApp wants it: digits only, with the country code. Local numbers
/// ("0770…") get [countryCode]; "+…" and "00…" numbers keep theirs.
String? waNumber(String? phone, {String countryCode = '964'}) {
  if (phone == null) return null;
  var d = phNormalizeDigits(phone).trim();
  final international = d.startsWith('+') || d.startsWith('00');
  d = d.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.isEmpty) return null;
  if (d.startsWith('00')) return d.substring(2);
  if (international) return d;
  if (d.startsWith('0')) return '$countryCode${d.substring(1)}';
  if (d.length <= 10) return '$countryCode$d';
  return d;
}

/// Opens WhatsApp with [text] ready to send, to [phone] or, without one, to a chat the user picks.
Future<void> openWhatsApp(BuildContext context, String text, {String? phone}) async {
  final number = waNumber(phone);
  final uri = Uri.parse('https://wa.me/${number ?? ''}?text=${Uri.encodeComponent(text)}');
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'whatsapp_failed'))));
  }
}

String _qty(int units) => '$units';

/// A sale as a short message: items, total, how it was paid.
String receiptText(BuildContext context, PharmacyTransaction t, {String? pharmacyName}) {
  final ar = context.read<L10nProvider>().isArabic;
  final b = StringBuffer();
  if (pharmacyName != null && pharmacyName.isNotEmpty) b.writeln('*$pharmacyName*');
  b.writeln(ar ? 'فاتورة${t.invoiceNumber != null ? ' رقم ${t.invoiceNumber}' : ''}' : 'Receipt${t.invoiceNumber != null ? ' #${t.invoiceNumber}' : ''}');
  b.writeln(DateFormat('yyyy-MM-dd HH:mm').format(t.date));
  b.writeln('—————');
  for (final i in t.items) {
    b.writeln('${i.drugName} × ${_qty(i.quantity)} = ${phMoney(context, i.subtotal)}');
  }
  b.writeln('—————');
  if (t.discount > 0) b.writeln('${ph(context, 'discount')}: ${phMoney(context, t.discount)}');
  b.writeln('*${ph(context, 'total')}: ${phMoney(context, t.totalAmount)}*');
  if (t.paymentMethod != null) b.writeln('${ph(context, 'payment')}: ${ph(context, 'pay_${t.paymentMethod}')}');
  b.write(ar ? 'شكراً لزيارتكم، مع تمنياتنا بالشفاء' : 'Thank you, get well soon');
  return b.toString();
}

/// A polite reminder of what a credit customer owes.
String debtReminderText(BuildContext context, PharmacyCustomer c, {String? pharmacyName}) {
  final ar = context.read<L10nProvider>().isArabic;
  final from = (pharmacyName == null || pharmacyName.isEmpty) ? (ar ? 'الصيدلية' : 'the pharmacy') : pharmacyName;
  return ar
      ? 'مرحباً ${c.name}،\nنود تذكيركم بأن الرصيد المستحق عليكم لدى $from هو ${phMoney(context, c.balance)}.\nنرجو التسديد عند أقرب فرصة، وشكراً لثقتكم.'
      : 'Hello ${c.name},\nA friendly reminder that your balance with $from is ${phMoney(context, c.balance)}.\nPlease settle it when you can. Thank you.';
}

/// Asks for a number (prefilled with [initial]) and sends [text] on WhatsApp.
Future<void> sendOnWhatsAppAsking(BuildContext context, String text, {String? initial}) async {
  final ctrl = TextEditingController(text: initial ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(scrollable: true, 
      title: Text(ph(ctx, 'send_whatsapp')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(labelText: ph(ctx, 'receipt_phone'), hintText: '07xx xxx xxxx', border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.send), label: Text(ph(ctx, 'send_whatsapp'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await openWhatsApp(context, text, phone: ctrl.text.trim().isEmpty ? null : ctrl.text.trim());
}
