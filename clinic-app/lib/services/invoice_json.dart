import 'dart:convert';

/// A supplier's sales invoice ("قائمة المبيعات") as JSON: typed by hand, read off a photo by a free
/// AI chat (ChatGPT, Gemini...) using [invoicePrompt], or sent by another program. The server's
/// `POST /api/v1/clinics/{clinicId}/pharmacy-invoice-import` takes the same JSON.
///
/// Reading is lenient: the JSON may sit inside ```json fences with a sentence around it, numbers
/// may be strings with thousands commas ("11,950") or Arabic digits, dates may be dd/MM/yyyy.
class InvoiceDoc {
  final String? supplier;
  final String? invoiceNumber;
  final DateTime? invoiceDate;
  /// 'credit' (owed to the supplier, "آجل") or 'cash'.
  final String paymentMethod;
  final double? invoiceTotal;
  final List<InvoiceLine> items;
  /// Lines that could not be read (no name).
  final List<String> warnings;

  const InvoiceDoc({
    this.supplier,
    this.invoiceNumber,
    this.invoiceDate,
    this.paymentMethod = 'credit',
    this.invoiceTotal,
    required this.items,
    this.warnings = const [],
  });

  double get itemsTotal => items.fold(0.0, (s, l) => s + l.lineTotal);
}

class InvoiceLine {
  String name;
  String? form;
  String? manufacturer;
  String? barcode;
  String? batch;
  DateTime? expiry;
  /// The expiry as written, when it could not be read as a date.
  String? expiryRaw;
  /// Packs bought ("كارتون" on Iraqi store invoices) and free packs ("بونص" + "بونص مندوب").
  int quantity;
  int bonus;
  /// Price of one pack on the invoice.
  double price;
  double? total;
  int unitsPerPack;
  double? sellingPrice;

  InvoiceLine({
    required this.name,
    this.form,
    this.manufacturer,
    this.barcode,
    this.batch,
    this.expiry,
    this.expiryRaw,
    this.quantity = 0,
    this.bonus = 0,
    this.price = 0,
    this.total,
    this.unitsPerPack = 1,
    this.sellingPrice,
  });

  int get totalPacks => quantity + bonus;
  double get lineTotal => total ?? price * quantity;
  /// Free packs lower the cost of every pack on the line; what is owed stays the line total.
  double get effectiveCost => totalPacks > 0 ? lineTotal / totalPacks : price;
  /// price × quantity disagrees with the written total (a misread digit, usually).
  bool get totalMismatch => total != null && price > 0 && quantity > 0 && (total! - price * quantity).abs() > 1;
}

class InvoiceJsonException implements Exception {
  final String message;
  InvoiceJsonException(this.message);
  @override
  String toString() => message;
}

/// AI chats wrap the JSON in ```json fences and add a sentence or two around it.
String stripToJson(String text) {
  final s = text.trim();
  final start = s.indexOf(RegExp(r'[\[{]'));
  final end = s.lastIndexOf(RegExp(r'[\]}]'));
  return start >= 0 && end > start ? s.substring(start, end + 1) : s;
}

const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
const _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

String _westernDigits(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    var i = _arabicDigits.indexOf(ch);
    if (i == -1) i = _persianDigits.indexOf(ch);
    b.write(i == -1 ? ch : '$i');
  }
  return b.toString();
}

double? invoiceNumber(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  var s = _westernDigits(v.toString()).replaceAll('٫', '.').replaceAll('٬', ',').replaceAll(RegExp(r'[^0-9.,\-]'), '');
  if (s.isEmpty) return null;
  if (s.contains('.') && s.contains(',')) {
    s = s.replaceAll(',', '');
  } else if (s.contains(',')) {
    // "11,950" is eleven thousand; "2,5" is two and a half.
    s = RegExp(r',\d{3}(,|$)').hasMatch(s) ? s.replaceAll(',', '') : s.replaceAll(',', '.');
  }
  return double.tryParse(s);
}

/// yyyy-MM-dd, yyyy-MM, dd/MM/yyyy, MM/yyyy; two-digit years are 20xx. Month-only dates take the
/// month's last day.
DateTime? invoiceDate(Object? v) {
  if (v == null) return null;
  final s = _westernDigits(v.toString()).replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty) return null;
  int year(String y) {
    final n = int.parse(y);
    return n < 100 ? 2000 + n : n;
  }

  DateTime? valid(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    return dt.month == m ? dt : null;
  }

  DateTime monthEnd(int y, int m) => DateTime(y, m + 1, 0);
  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(s);
  if (m != null) return valid(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  m = RegExp(r'^(\d{4})[-/.](\d{1,2})$').firstMatch(s);
  if (m != null) {
    final mo = int.parse(m[2]!);
    return mo >= 1 && mo <= 12 ? monthEnd(int.parse(m[1]!), mo) : null;
  }
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})$').firstMatch(s);
  if (m != null) return valid(year(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  m = RegExp(r'^(\d{1,2})[-/.](\d{2,4})$').firstMatch(s);
  if (m != null) {
    final mo = int.parse(m[1]!);
    return mo >= 1 && mo <= 12 ? monthEnd(year(m[2]!), mo) : null;
  }
  return null;
}

Object? _pick(Map<String, dynamic> o, List<String> keys) {
  for (final k in keys) {
    final v = o[k] ?? o.entries.where((e) => e.key.toLowerCase() == k.toLowerCase()).firstOrNull?.value;
    if (v != null) return v;
  }
  return null;
}

String? _text(Object? v) {
  if (v is Map) v = v['name'];
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty || s.toLowerCase() == 'null' ? null : s;
}

/// Parses pasted text. Throws [InvoiceJsonException] when there is no readable item.
InvoiceDoc parseInvoiceJson(String text) {
  Object? root;
  try {
    root = jsonDecode(stripToJson(text));
  } on FormatException catch (e) {
    throw InvoiceJsonException('JSON: ${e.message}');
  }
  if (root is List) root = <String, dynamic>{'items': root};
  if (root is! Map<String, dynamic>) throw InvoiceJsonException('items');
  final o = root;
  final raw = _pick(o, const ['items', 'lines', 'drugs', 'products']);
  if (raw is! List) throw InvoiceJsonException('items');
  final warnings = <String>[];
  final items = <InvoiceLine>[];
  for (var i = 0; i < raw.length; i++) {
    final r = raw[i];
    if (r is! Map) continue;
    final m = r.cast<String, dynamic>();
    final name = _text(_pick(m, const ['name', 'drugName', 'drug', 'item', 'product']));
    if (name == null) {
      warnings.add('${i + 1}');
      continue;
    }
    final expiryRaw = _text(_pick(m, const ['expiry', 'expiryDate', 'expirationDate', 'exp']));
    final expiry = invoiceDate(expiryRaw);
    items.add(InvoiceLine(
      name: name,
      form: _text(_pick(m, const ['form', 'type', 'dosageForm'])),
      manufacturer: _text(_pick(m, const ['manufacturer', 'company'])),
      barcode: _text(_pick(m, const ['barcode', 'ean', 'code'])),
      batch: _text(_pick(m, const ['batch', 'batchNumber', 'lot'])),
      expiry: expiry,
      expiryRaw: expiry == null ? expiryRaw : null,
      quantity: (invoiceNumber(_pick(m, const ['quantity', 'qty', 'packs', 'cartons', 'count'])) ?? 0).round(),
      bonus: (invoiceNumber(_pick(m, const ['bonus', 'free', 'freeQuantity'])) ?? 0).round(),
      price: invoiceNumber(_pick(m, const ['price', 'unitPrice', 'purchasePrice', 'cost'])) ?? 0,
      total: invoiceNumber(_pick(m, const ['total', 'lineTotal', 'amount', 'subtotal'])),
      unitsPerPack: ((invoiceNumber(_pick(m, const ['unitsPerPack', 'packSize'])) ?? 1).round()).clamp(1, 10000),
      sellingPrice: invoiceNumber(_pick(m, const ['sellingPrice', 'salePrice', 'retailPrice'])),
    ));
  }
  if (items.isEmpty) throw InvoiceJsonException('items');
  final pay = _text(_pick(o, const ['paymentMethod', 'payment']))?.toLowerCase();
  return InvoiceDoc(
    supplier: _text(_pick(o, const ['supplier', 'supplierName', 'vendor', 'store'])),
    invoiceNumber: _text(_pick(o, const ['invoiceNumber', 'invoiceNo', 'number'])),
    invoiceDate: invoiceDate(_pick(o, const ['invoiceDate', 'date'])),
    paymentMethod: pay == 'cash' || pay == 'نقد' || pay == 'نقدي' ? 'cash' : 'credit',
    invoiceTotal: invoiceNumber(_pick(o, const ['invoiceTotal', 'total', 'grandTotal'])),
    items: items,
    warnings: warnings,
  );
}

/// Lower case, punctuation to spaces, so "Cefix 100mg susp 60ml" and "CEFIX 100MG SUSP. 60ML" match.
String normalizeDrugName(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');

/// The app's built-in dosage forms, from what invoices write ("tab", "sus", "Syrup"...).
String invoiceFormCategory(String? form) {
  final f = form?.toLowerCase().trim();
  if (f == null || f.isEmpty) return 'Other';
  if (f.startsWith('tab') || f.contains('قرص') || f.contains('حبوب')) return 'Tablet';
  if (f.startsWith('cap') || f.contains('كبسول')) return 'Capsule';
  if (f.startsWith('sus') || f.contains('معلق')) return 'Suspension';
  if (f.startsWith('syr') || f.contains('شراب')) return 'Syrup';
  if (f.startsWith('inj') || f.startsWith('amp') || f.startsWith('vial') || f.contains('حقن')) return 'Injection';
  if (f.startsWith('cream') || f.contains('كريم')) return 'Cream';
  if (f.startsWith('oint') || f.contains('مرهم')) return 'Ointment';
  if (f.startsWith('drop') || f.contains('قطرة')) return 'Drops';
  return 'Other';
}

/// Instructions to paste into a free AI chat together with a photo of the invoice. It answers
/// with JSON that the "paste invoice" screen (and the server's import route) read.
const String invoicePrompt = '''أنت مساعد إدخال بيانات لصيدلية. الصورة (أو الصور) المرفقة قائمة مبيعات / فاتورة شراء من مذخر أدوية.
اقرأ كل سطر في الجدول وأعد JSON فقط، بدون أي شرح قبله أو بعده، بهذا الشكل بالضبط:

{
  "supplier": "اسم المذخر من رأس الفاتورة",
  "invoiceNumber": "رقم القائمة",
  "invoiceDate": "YYYY-MM-DD",
  "paymentMethod": "credit",
  "invoiceTotal": 0,
  "items": [
    {
      "name": "Cefix 100mg susp 60ml",
      "form": "sus",
      "manufacturer": "Pharma International",
      "barcode": null,
      "batch": null,
      "expiry": "YYYY-MM-DD",
      "quantity": 0,
      "bonus": 0,
      "price": 0,
      "total": 0,
      "sellingPrice": null
    }
  ]
}

القواعد:
- name: اسم المادة كما هو مكتوب حرفياً (مع التركيز والشكل والحجم).
- form: نوع المادة (tab, cap, syrup, sus, inj ...) أو null.
- manufacturer: الشركة المنتجة.
- expiry: تاريخ الانتهاء بصيغة YYYY-MM-DD. التواريخ في الفاتورة مكتوبة يوم/شهر/سنة (مثلاً 01/12/2028 تعني 2028-12-01).
- quantity: عمود "كارتون" أو "الكمية" (عدد العلب المشتراة) كرقم.
- bonus: مجموع "بونص" و"بونص مندوب" (العلب المجانية) كرقم، 0 إذا كان فارغاً.
- price: سعر العلبة الواحدة كما في الفاتورة (عمود "أسعار البيع" أو "السعر")، رقم بدون فواصل.
- total: "المجموع" للسطر، رقم بدون فواصل.
- barcode: رقم الباركود (عادة 8 أو 13 رقماً تحت خطوط الباركود) إن كان مكتوباً أو ظاهراً في الصورة، وإلا null.
- batch: رقم الدفعة (Batch / Lot) إن كان مكتوباً، وإلا null.
- sellingPrice: سعر البيع للمستهلك (عمود "سعر المستهلك" أو "سعر الجمهور") إن وجد في الفاتورة، وإلا null. لا تضع فيه سعر الشراء.
- invoiceTotal: "سعر القائمة" أو "المجموع بعد الخصم" إن وجد، وإلا null.
- paymentMethod: "cash" إذا كانت الفاتورة نقدية، وإلا "credit".
- اكتب الأرقام بالأرقام الإنجليزية (0-9)، وبدون فواصل الآلاف.
- لا تحذف أي سطر ولا تكرره. إذا كانت الفاتورة أكثر من صفحة اجمع كل الأسطر في JSON واحد.
- لا تخمّن: إذا لم تستطع قراءة قيمة اكتب null.''';
