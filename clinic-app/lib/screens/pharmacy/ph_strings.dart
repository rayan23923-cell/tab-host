import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/l10n_provider.dart';

/// Text for the pharmacy portal, Arabic and English side by side so each screen's wording
/// lives in one place.
const Map<String, List<String>> _strings = {
  // tabs
  'tab_home': ['الرئيسية', 'Home'],
  'tab_sales': ['البيع', 'Sales'],
  'tab_inventory': ['المخزون', 'Inventory'],
  'tab_receiving': ['الاستلام', 'Receiving'],
  'tab_reports': ['التقارير', 'Reports'],
  'settings': ['إعدادات الصيدلية', 'Pharmacy settings'],
  // home
  'today_sales': ['مبيعات اليوم', "Today's sales"],
  'today_profit': ['ربح اليوم', "Today's profit"],
  'today_count': ['عدد الفواتير اليوم', 'Sales today'],
  'stock_value': ['قيمة المخزون (شراء)', 'Stock value (cost)'],
  'expiring_title': ['قاربت على الانتهاء', 'Expiring soon'],
  'expired_title': ['منتهية الصلاحية', 'Expired'],
  'low_stock_title': ['تحت الحد الأدنى', 'Low stock'],
  'out_of_stock_title': ['نفدت', 'Out of stock'],
  'pending_rx': ['وصفات بانتظار الصرف', 'Prescriptions waiting'],
  'pending_sync': ['عمليات بانتظار الإرسال للسيرفر', 'Waiting to reach the server'],
  'sync_now': ['إرسال الآن', 'Send now'],
  'nothing_here': ['لا يوجد شيء هنا', 'Nothing here'],
  'all_good': ['كل شيء على ما يرام', 'All good'],
  'days_left': ['{n} يوم', '{n} days'],
  'expired_ago': ['انتهى منذ {n} يوم', 'expired {n} days ago'],
  'offline_note': ['لا يوجد اتصال بالسيرفر، تُعرض آخر بيانات محفوظة', 'No server connection; showing saved data'],
  // inventory
  'search_drugs': ['ابحث بالاسم أو الباركود أو الاسم العلمي', 'Search by name, barcode or generic name'],
  'in_stock_only': ['المتوفر فقط', 'In stock only'],
  'show_catalog': ['كل الكتالوج', 'Whole catalog'],
  'packs': ['علبة', 'packs'],
  'units': ['شريط', 'units'],
  'stock': ['المخزون', 'Stock'],
  'nearest_expiry': ['أقرب انتهاء', 'Nearest expiry'],
  'price': ['السعر', 'Price'],
  'unit_price': ['سعر الوحدة', 'Unit price'],
  'pack_price': ['سعر العلبة', 'Pack price'],
  'no_drugs': ['لا توجد أدوية مطابقة', 'No matching drugs'],
  // drug detail
  'batches': ['الدفعات', 'Batches'],
  'movements': ['حركة المخزون', 'Stock movements'],
  'barcodes': ['الباركودات', 'Barcodes'],
  'batch_no': ['رقم الدفعة', 'Batch no.'],
  'expiry': ['تاريخ الانتهاء', 'Expiry'],
  'qty': ['الكمية', 'Quantity'],
  'cost': ['سعر الشراء', 'Cost'],
  'received': ['استُلمت', 'Received'],
  'invoice': ['رقم الفاتورة', 'Invoice no.'],
  'adjust_count': ['تصحيح الجرد', 'Correct count'],
  'dispose': ['إتلاف', 'Write off'],
  'edit_batch': ['تعديل الدفعة', 'Edit batch'],
  'reason': ['السبب', 'Reason'],
  'reason_required': ['السبب مطلوب', 'A reason is required'],
  'new_qty_units': ['الكمية الصحيحة (بالوحدات)', 'Correct quantity (units)'],
  'dispose_qty': ['الكمية المتبقية بعد الإتلاف (بالوحدات)', 'Quantity left after write-off (units)'],
  'reason_expired': ['منتهي الصلاحية', 'Expired'],
  'reason_damaged': ['تالف', 'Damaged'],
  'reason_count': ['جرد', 'Stock count'],
  'add_barcode': ['إضافة باركود', 'Add barcode'],
  'scan_to_add': ['امسح لإضافة باركود', 'Scan to add a barcode'],
  'no_batches': ['لا توجد دفعات متوفرة', 'No batches in stock'],
  'show_empty': ['عرض الدفعات الفارغة', 'Show empty batches'],
  'needs_server': ['هذه الشاشة تحتاج اتصالاً بالسيرفر', 'This needs a connection to the server'],
  'mv_opening': ['رصيد افتتاحي', 'Opening balance'],
  'mv_receive': ['استلام', 'Received'],
  'mv_sale': ['بيع', 'Sale'],
  'mv_return': ['إرجاع', 'Return'],
  'mv_adjust': ['تصحيح', 'Correction'],
  'mv_dispose': ['إتلاف', 'Write-off'],
  'edit_drug': ['تعديل بيانات الدواء', 'Edit drug'],
  // receiving
  'receive_title': ['استلام بضاعة', 'Receive stock'],
  'scan_box': ['امسح العلبة', 'Scan the box'],
  'scan_hint': ['امسح الباركود أو رمز DataMatrix، أو ابحث بالاسم', 'Scan the barcode or DataMatrix, or search by name'],
  'search_catalog': ['ابحث في الكتالوج', 'Search the catalog'],
  'supplier': ['المورد', 'Supplier'],
  'no_supplier': ['بدون مورد', 'No supplier'],
  'lines': ['البنود', 'Items'],
  'add_line': ['إضافة بند', 'Add item'],
  'save_receipt': ['حفظ الاستلام', 'Save delivery'],
  'receipt_saved': ['تم حفظ الاستلام وتحديث المخزون', 'Delivery saved and stock updated'],
  'receipt_queued': ['لا يوجد اتصال، حُفظ الاستلام وسيُرسل تلقائياً', 'Offline: saved and will be sent automatically'],
  'unknown_barcode': ['باركود غير معروف: {code}', 'Unknown barcode: {code}'],
  'create_new_drug': ['إضافة دواء جديد', 'Add a new drug'],
  'link_to_existing': ['ربطه بدواء موجود', 'Link to an existing drug'],
  'packs_qty': ['عدد العلب', 'Packs'],
  'loose_units': ['أشرطة إضافية', 'Extra units'],
  'purchase_price_pack': ['سعر شراء العلبة', 'Purchase price / pack'],
  'selling_price_pack': ['سعر بيع العلبة', 'Selling price / pack'],
  'read_expiry_camera': ['قراءة التاريخ بالكاميرا', 'Read date with camera'],
  'expiry_not_found': ['لم أجد تاريخاً واضحاً، أدخله يدوياً', "Couldn't find a clear date; enter it by hand"],
  'expiry_from_code': ['قُرئ من الرمز', 'read from the code'],
  'expiry_required': ['تاريخ الانتهاء مطلوب', 'Expiry date is required'],
  'expiry_past': ['تاريخ الانتهاء في الماضي', 'The expiry date has passed'],
  'qty_required': ['أدخل الكمية', 'Enter a quantity'],
  'sell_below_cost': ['سعر البيع أقل من سعر الشراء', 'Selling price is below cost'],
  'empty_receipt': ['امسح أو أضف دواءً للبدء', 'Scan or add a drug to start'],
  'total_cost': ['إجمالي الشراء', 'Total cost'],
  'name': ['اسم الدواء', 'Drug name'],
  'generic_name': ['الاسم العلمي', 'Generic name'],
  'strength': ['التركيز', 'Strength'],
  'form': ['الشكل', 'Form'],
  'category': ['الصنف', 'Category'],
  'units_per_pack': ['عدد الأشرطة في العلبة', 'Units per pack'],
  'unit_name': ['اسم الوحدة (شريط، أمبولة...)', 'Unit name (strip, ampoule...)'],
  'reorder_level': ['الحد الأدنى (علب)', 'Reorder level (packs)'],
  'box_location': ['الصندوق / الرف', 'Box / shelf'],
  'barcode': ['الباركود', 'Barcode'],
  'manufacturer': ['الشركة المصنعة', 'Manufacturer'],
  'save': ['حفظ', 'Save'],
  'cancel': ['إلغاء', 'Cancel'],
  'remove': ['حذف', 'Remove'],
  'required': ['مطلوب', 'Required'],
  // sales
  'pack': ['علبة', 'Pack'],
  'unit': ['شريط', 'Unit'],
  'discount': ['الخصم', 'Discount'],
  'payment': ['طريقة الدفع', 'Payment'],
  'pay_cash': ['نقداً', 'Cash'],
  'pay_card': ['بطاقة', 'Card'],
  'pay_credit': ['آجل', 'On credit'],
  'subtotal': ['المجموع', 'Subtotal'],
  'total': ['الإجمالي', 'Total'],
  'confirm_sale': ['تأكيد البيع', 'Confirm sale'],
  'sale_done': ['تم البيع', 'Sale recorded'],
  'sale_queued': ['لا يوجد اتصال، حُفظ البيع وسيُرسل تلقائياً', 'Offline: sale saved and will be sent automatically'],
  'not_enough_stock': ['الكمية غير كافية', 'Not enough stock'],
  'expiring_warning': ['تنبيه: هذا الدواء ينتهي خلال {n} يوماً', 'Note: this drug expires in {n} days'],
  'continuous_scan': ['مسح متواصل', 'Continuous scan'],
  'scanned_added': ['أُضيف: {name}', 'Added: {name}'],
  'return_sale': ['إرجاع', 'Return'],
  'return_title': ['إرجاع من الفاتورة', 'Return from sale'],
  'return_done': ['تم الإرجاع وأُعيدت الكمية للمخزون', 'Returned and put back into stock'],
  'returnable': ['يمكن إرجاع {n}', '{n} returnable'],
  'print_receipt': ['طباعة الإيصال', 'Print receipt'],
  // reports
  'period_today': ['اليوم', 'Today'],
  'period_week': ['آخر 7 أيام', 'Last 7 days'],
  'period_month': ['هذا الشهر', 'This month'],
  'period_all': ['الكل', 'All time'],
  'sales_total': ['المبيعات', 'Sales'],
  'returns_total': ['المرتجعات', 'Returns'],
  'net_sales': ['صافي المبيعات', 'Net sales'],
  'cost_of_sales': ['كلفة المباع', 'Cost of goods sold'],
  'gross_profit': ['الربح الإجمالي', 'Gross profit'],
  'discounts': ['الخصومات', 'Discounts'],
  'purchases': ['المشتريات', 'Purchases'],
  'written_off': ['قيمة التالف والمنتهي', 'Written off'],
  'transactions': ['الفواتير', 'Transactions'],
  'expiry_report': ['تقرير الانتهاء', 'Expiry report'],
  'within_days': ['خلال {n} يوماً', 'Within {n} days'],
  'export_csv': ['تصدير Excel (CSV)', 'Export Excel (CSV)'],
  'exported': ['تم التصدير', 'Exported'],
  'tx_sale': ['بيع', 'Sale'],
  'tx_purchase': ['استلام', 'Delivery'],
  'tx_return': ['مرتجع', 'Return'],
  'not_synced': ['لم يُرسل بعد', 'Not sent yet'],
  // settings
  'set_drug_cats': ['أصناف الأدوية', 'Drug categories'],
  'set_form_cats': ['أشكال الأدوية', 'Dosage forms'],
  'set_boxes': ['الصناديق والرفوف', 'Boxes & shelves'],
  'set_suppliers': ['الموردون', 'Suppliers'],
  'set_labels': ['تصميم الملصقات', 'Label designer'],
  'set_printer': ['الطابعة', 'Printer'],
};

String ph(BuildContext context, String key, {Map<String, Object>? args}) {
  final isArabic = context.read<L10nProvider>().isArabic;
  final pair = _strings[key];
  var value = pair == null ? key : (isArabic ? pair[0] : pair[1]);
  args?.forEach((k, v) => value = value.replaceAll('{$k}', '$v'));
  return value;
}

final _money = NumberFormat('#,##0.##');
String phMoney(BuildContext context, num value) {
  final symbol = context.read<L10nProvider>().currencySymbol;
  return '${_money.format(value)} $symbol';
}

String phDate(DateTime? d) => d == null ? '-' : DateFormat('yyyy-MM-dd').format(d);

/// "3 علب + 2 شريط" style stock text.
String phStockText(BuildContext context, int units, int unitsPerPack, {String? unitName}) {
  if (unitsPerPack <= 1) return '$units ${ph(context, 'packs')}';
  final packs = units ~/ unitsPerPack;
  final loose = units % unitsPerPack;
  final unitLabel = unitName?.isNotEmpty == true ? unitName! : ph(context, 'units');
  if (loose == 0) return '$packs ${ph(context, 'packs')}';
  return '$packs ${ph(context, 'packs')} + $loose $unitLabel';
}
