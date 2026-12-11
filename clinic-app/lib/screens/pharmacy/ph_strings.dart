import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/l10n_provider.dart';
import '../../services/clinic_system_api_service.dart';
import '../../services/connection_monitor.dart';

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
  'sync_needs_login': ['انتهت جلسة الدخول على السيرفر ولم ينجح الدخول التلقائي. سجّل الخروج ثم ادخل من جديد، وستُرسل العمليات بعدها.', 'The server session ended and signing in again failed. Log out and back in, and they will be sent.'],
  'sync_unreachable': ['تعذر الوصول للسيرفر. تأكد أن جهاز السيرفر يعمل وعلى نفس الشبكة، وستُرسل تلقائياً عند عودته.', "Couldn't reach the server. Check the server device is on and on the same network; they will be sent when it is back."],
  'sync_done': ['تم إرسال كل العمليات للسيرفر', 'Everything was sent to the server'],
  'sync_now': ['إرسال الآن', 'Send now'],
  'nothing_here': ['لا يوجد شيء هنا', 'Nothing here'],
  'ok': ['حسناً', 'OK'],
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
  'pick_from_stock': ['اختيار من المخزون', 'Pick from stock'],
  'pick_from_stock_hint': ['{n} صنف متوفر. اضغط على الصنف لإضافته للفاتورة', '{n} items in stock. Tap one to add it to the invoice'],
  'sb_box': ['الصندوق', 'Box'],
  'sb_close': ['إغلاق', 'Close'],
  'sb_done': ['تم', 'Done'],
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
  'mv_count': ['جرد', 'Stock count'],
  'mv_supplier_return': ['مرتجع للمورد', 'Returned to supplier'],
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
  // point of sale
  'walk_in': ['زبون نقدي', 'Walk-in customer'],
  'invoice_n': ['فاتورة {n}', 'Invoice {n}'],
  'new_invoice': ['فاتورة جديدة', 'New invoice'],
  'hold_hint': ['الفواتير المفتوحة: انتقل بينها لخدمة أكثر من زبون', 'Open invoices: switch between them to serve several customers'],
  'pos_search_hint': ['اكتب اسم الدواء أو امسح الباركود', 'Type a drug name or scan a barcode'],
  'scan': ['مسح', 'Scan'],
  'cart_empty': ['الفاتورة فارغة', 'The invoice is empty'],
  'cart_empty_hint': ['امسح علبة بالكاميرا أو ابحث بالاسم لإضافتها', 'Scan a box with the camera or search by name to add it'],
  'items_n': ['{n} مادة', '{n} items'],
  'pay': ['الدفع', 'Pay'],
  'out_of_stock': ['نفد', 'Out of stock'],
  'alternatives': ['البدائل (نفس المادة الفعالة)', 'Alternatives (same active ingredient)'],
  'no_alternatives': ['لا توجد بدائل متوفرة', 'No alternatives in stock'],
  'edit_line': ['تعديل المادة', 'Edit item'],
  'line_price_pack': ['سعر بيع العلبة لهذه الفاتورة', 'Pack price for this sale'],
  'line_price_unit': ['سعر الشريط لهذه الفاتورة', 'Unit price for this sale'],
  'clear_invoice': ['إفراغ الفاتورة', 'Clear invoice'],
  'customer_name': ['اسم الزبون', 'Customer name'],
  'rename_invoice': ['تسمية الفاتورة', 'Name this invoice'],
  'name_or_search_customer': ['اكتب اسماً أو ابحث عن زبون مسجل', 'Type a name or search saved customers'],
  'saved_customers': ['الزبائن المسجلون', 'Saved customers'],
  'all_customers': ['الكل', 'All'],
  'owes_x': ['عليه {v}', 'Owes {v}'],
  'limit_x': ['الحد {v}', 'Limit {v}'],
  'no_limit': ['بلا حد', 'No limit'],
  'left_x': ['المتبقي {v}', '{v} left'],
  'no_match_customers': ['لا يوجد زبون مطابق، سيُحفظ الاسم كما كتبته', 'No matching customer; the name is saved as typed'],
  'linked_customer': ['مرتبطة بحساب الزبون', 'Linked to customer account'],
  // checkout
  'checkout_title': ['إتمام البيع', 'Checkout'],
  'rounding': ['التقريب', 'Rounding'],
  'received_amount': ['المبلغ المستلم', 'Amount received'],
  'exact_amount': ['المبلغ نفسه', 'Exact'],
  'change_due': ['الباقي للزبون', 'Change due'],
  'amount_short': ['المبلغ المستلم أقل من الإجمالي', 'The amount received is less than the total'],
  'choose_customer': ['اختر الزبون', 'Choose customer'],
  'new_customer': ['زبون جديد', 'New customer'],
  'paid_now': ['المدفوع الآن (اختياري)', 'Paid now (optional)'],
  'on_account': ['يُسجّل على الحساب', 'Goes on the account'],
  'current_balance': ['الرصيد الحالي', 'Current balance'],
  'over_limit': ['تجاوز حد الدين', 'Over the credit limit'],
  'credit_needs_customer': ['البيع بالآجل يحتاج اختيار زبون', 'A credit sale needs a customer'],
  'credit_needs_server': ['البيع بالآجل يحتاج اتصالاً بالسيرفر', 'Credit sales need a server connection'],
  'sale_number': ['فاتورة رقم {n}', 'Invoice no. {n}'],
  'new_sale': ['بيع جديد', 'New sale'],
  'discount_pct': ['خصم {n}%', '{n}% off'],
  // price check
  'price_check': ['كشف السعر', 'Price check'],
  // items not in the catalog
  'adhoc_item': ['مادة غير مسجلة', 'Unregistered item'],
  'adhoc_add': ['+ مادة غير مسجلة', '+ Unregistered item'],
  'adhoc_sell_named': ['بيع «{name}» كمادة غير مسجلة', 'Sell "{name}" as an unregistered item'],
  'adhoc_sell_hint': ['دواء أو مستلزم غير موجود في المخزون؟ بِعه بسعر تكتبه الآن', 'A drug or supply not in stock? Sell it at a price you type now'],
  'adhoc_title': ['بيع مادة غير مسجلة', 'Sell an unregistered item'],
  'adhoc_name': ['اسم المادة', 'Item name'],
  'adhoc_type': ['النوع', 'Type'],
  'adhoc_type_drug': ['دواء', 'Drug'],
  'adhoc_type_supplies': ['مستلزمات', 'Supplies'],
  'adhoc_type_cosmetics': ['تجميل', 'Cosmetics'],
  'adhoc_type_baby': ['أطفال', 'Baby'],
  'adhoc_type_other': ['أخرى', 'Other'],
  'adhoc_price': ['سعر القطعة', 'Price each'],
  'adhoc_qty': ['الكمية', 'Quantity'],
  'adhoc_cost': ['الكلفة (اختياري، لحساب الربح)', 'Cost (optional, for profit)'],
  'adhoc_last_price': ['آخر سعر بيعت به: {price}', 'Last sold at {price}'],
  'adhoc_use_price': ['استخدم', 'Use'],
  'adhoc_zero_price': ['السعر صفر. هل تريد البيع مجانًا؟', 'The price is zero. Give it away free?'],
  'adhoc_in_catalog': ['هذه المادة موجودة في المخزون: {name}', 'This is already in stock: {name}'],
  'adhoc_use_catalog': ['استخدم المسجلة', 'Use the stocked one'],
  'adhoc_badge': ['غير مسجلة', 'Not in stock'],
  'adhoc_add_to_cart': ['أضف للفاتورة', 'Add to invoice'],
  'adhoc_suggest_title': ['مواد غير مسجلة في هذه الفاتورة', 'Unregistered items in this sale'],
  'adhoc_suggest_body': ['أضفها للمخزون حتى تظهر بالبحث والباركود في المرة القادمة.', 'Add them to stock so search and barcode find them next time.'],
  'adhoc_add_to_catalog': ['أضف للمخزون', 'Add to stock'],
  'adhoc_later': ['لاحقًا', 'Later'],
  'adhoc_report_title': ['مواد غير مسجلة مُباعة', 'Unregistered items sold'],
  'adhoc_report_hint': ['مواد بِعتها وهي غير موجودة في المخزون. أضف المتكررة منها.', 'Items sold that are not in stock. Add the ones that repeat.'],
  'adhoc_times': ['بيعت {n} مرة', 'sold {n} times'],
  'adhoc_none': ['لا توجد مواد غير مسجلة مُباعة', 'No unregistered items sold'],
  'adhoc_added': ['أُضيفت للمخزون: {name}', 'Added to stock: {name}'],
  'adhoc_unknown_code': ['باركود غير معروف: {code}', 'Unknown barcode: {code}'],
  'adhoc_sell_it': ['بيع كمادة غير مسجلة', 'Sell as unregistered'],
  'price_check_hint': ['امسح العلبة أو اكتب الاسم لمعرفة السعر والكمية والانتهاء', 'Scan a box or type a name to see its price, stock and expiry'],
  'scan_next': ['امسح التالي', 'Scan next'],
  'add_to_sale': ['أضف للفاتورة', 'Add to invoice'],
  'details': ['التفاصيل', 'Details'],
  'location': ['المكان', 'Location'],
  'per_pack': ['للعلبة', 'per pack'],
  'per_unit': ['لل{unit}', 'per {unit}'],
  // returns
  'returns': ['المرتجعات', 'Returns'],
  'returns_hint': ['ابحث برقم الفاتورة أو اسم الزبون أو الدواء', 'Search by invoice no., customer or drug'],
  'no_sales': ['لا توجد فواتير مطابقة', 'No matching sales'],
  'return_qty': ['الكمية المرتجعة', 'Quantity to return'],
  'already_returned': ['أُرجع سابقاً', 'Already returned'],
  'refund_amount': ['المبلغ المسترد', 'Refund'],
  'confirm_return': ['تأكيد الإرجاع', 'Confirm return'],
  'reason_wrong_item': ['صرف خاطئ', 'Wrong item'],
  'reason_customer': ['طلب الزبون', 'Customer request'],
  'return_all': ['إرجاع الكل', 'Return all'],
  'returned_badge': ['فيها مرتجع', 'Has returns'],
  'nothing_to_return': ['اختر كمية لإرجاعها', 'Choose a quantity to return'],
  'unsynced_sale': ['هذه الفاتورة لم تصل للسيرفر بعد، أرسلها أولاً', 'This sale has not reached the server yet; send it first'],
  // customers / debts
  'customers': ['ديون الزبائن', 'Customer debts'],
  'customers_short': ['الديون', 'Debts'],
  'total_receivable': ['مجموع الديون', 'Total owed'],
  'phone': ['الهاتف', 'Phone'],
  'notes': ['ملاحظات', 'Notes'],
  'credit_limit': ['حد الدين (اختياري)', 'Credit limit (optional)'],
  'balance': ['الرصيد', 'Balance'],
  'owes': ['عليه {amount}', 'owes {amount}'],
  'settled': ['مسدد', 'Settled'],
  'add_payment': ['تسديد دفعة', 'Record payment'],
  'payment_amount': ['مبلغ الدفعة', 'Payment amount'],
  'payment_saved': ['تم تسجيل الدفعة', 'Payment recorded'],
  'statement': ['كشف الحساب', 'Account statement'],
  'st_sale': ['بيع آجل', 'Credit sale'],
  'st_return': ['مرتجع', 'Return'],
  'st_payment': ['دفعة', 'Payment'],
  'no_customers': ['لا يوجد زبائن بالآجل بعد', 'No credit customers yet'],
  'delete_customer_q': ['حذف الزبون {name}؟', 'Delete customer {name}?'],
  'edit': ['تعديل', 'Edit'],
  'delete': ['حذف', 'Delete'],
  'add': ['إضافة', 'Add'],
  'update': ['تحديث', 'Update'],
  'retry': ['إعادة المحاولة', 'Retry'],
  'confirm_delete_drug': ['هل تريد حذف {name}؟', 'Delete {name}?'],
  'address': ['العنوان', 'Address'],
  'email': ['البريد الإلكتروني', 'Email'],
  'all': ['الكل', 'All'],
  // home quick actions
  'quick_actions': ['إجراءات سريعة', 'Quick actions'],
  'qa_sell': ['بيع', 'Sell'],
  'qa_receive': ['استلام بضاعة', 'Receive stock'],
  'qa_inventory': ['المخزون', 'Inventory'],
  // settings
  'set_rounding': ['تقريب المبالغ', 'Round totals'],
  'set_rounding_hint': ['يُقرّب إجمالي الفاتورة للأسفل لأقرب فئة نقدية، والفرق يُسجّل خصماً', 'Rounds the total down to a cash denomination; the difference is recorded as discount'],
  'no_rounding': ['بدون تقريب', 'No rounding'],
  'new_drug_cat': ['صنف دوائي جديد', 'New drug category'],
  'new_form_cat': ['شكل دوائي جديد', 'New dosage form'],
  'manage_drug_cats': ['أصناف الأدوية', 'Drug categories'],
  'manage_form_cats': ['أشكال الأدوية', 'Dosage forms'],
  // lists & forms
  'drugs_count': ['{n} دواء', '{n} drugs'],
  'name_label': ['الاسم', 'Name'],
  'box_hint': ['مثال: رف أ، ثلاجة 1', 'e.g. Shelf A, Fridge 1'],
  'already_exists': ['موجود مسبقاً', 'Already exists'],
  'saved': ['تم الحفظ', 'Saved'],
  'drug_saved_no_stock': ['تم حفظ الدواء. كميته صفر، فاستلم منه من شاشة الاستلام حتى يظهر في البيع.', "Drug saved. It has no stock yet: receive some on the Receiving screen to sell it."],
  'delete_q': ['حذف "{name}"؟', 'Delete "{name}"?'],
  'delete_used_q': ['"{name}" مستخدم في {n} دواء. حذفه لا يحذف الأدوية. متابعة؟', '"{name}" is used by {n} drugs. Deleting it keeps the drugs. Continue?'],
  'add_supplier': ['إضافة مورد', 'Add supplier'],
  'edit_supplier': ['تعديل المورد', 'Edit supplier'],
  'supplier_name': ['اسم المورد / المذخر', 'Supplier name'],
  'invalid_phone': ['رقم هاتف غير صحيح', 'Invalid phone number'],
  'invalid_email': ['بريد إلكتروني غير صحيح', 'Invalid email'],
  'no_suppliers': ['لا يوجد موردون بعد', 'No suppliers yet'],
  // misc
  'pharmacy': ['الصيدلية', 'Pharmacy'],
  'access_denied': ['ليس لديك صلاحية لهذه الصفحة', "You don't have access to this page"],
  'language': ['اللغة', 'Language'],
  'inv_inStock': ['المتوفر', 'In stock'],
  'inv_low': ['تحت الحد الأدنى', 'Low stock'],
  'inv_expiring': ['ينتهي خلال 3 أشهر', 'Expiring in 3 months'],
  'inv_out': ['نفد', 'Out of stock'],
  'inv_all': ['الكل', 'All'],
  'sort_by': ['ترتيب', 'Sort'],
  'sort_name': ['حسب الاسم', 'By name'],
  'sort_expiry': ['حسب أقرب انتهاء', 'By expiry'],
  'sort_stock': ['حسب الكمية', 'By quantity'],
  'sort_shelf': ['حسب الرف', 'By shelf'],
  'no_pending_rx': ['لا توجد وصفات بانتظار الصرف', 'No prescriptions waiting'],
  'dispense': ['صرف', 'Dispense'],
  'send_to_sale': ['إرسال لشاشة البيع', 'Send to sales'],
  'debtors_only': ['المدينون فقط', 'With balance only'],
  'refund_to_account': ['البيع كان آجلاً: يُخصم المبلغ من حساب الزبون', 'This was a credit sale: the amount comes off the customer account'],
  // labels
  'label_settings': ['إعدادات الملصق', 'Label settings'],
  'missing_barcodes': ['{n} دواء متوفر بلا باركود. يمكن توليد باركود داخلي لها وطباعته', '{n} stocked drugs have no barcode. Generate store barcodes for them and print'],
  'barcodes_generated': ['تم توليد {n} باركود', '{n} barcodes generated'],
  'generate_all': ['توليد للكل', 'Generate all'],
  'lf_inStock': ['المتوفر', 'In stock'],
  'lf_noBarcode': ['بلا باركود', 'No barcode'],
  'lf_all': ['المحدد', 'Selected'],
  'select_all': ['تحديد الكل', 'Select all'],
  'store_code': ['داخلي', 'store'],
  'no_barcode_yet': ['بلا باركود: سيُولَّد عند الطباعة', 'No barcode: one is generated when printed'],
  'per_pack_labels': ['ملصق لكل علبة موجودة', 'One label per pack in stock'],
  'print_n': ['طباعة {n}', 'Print {n}'],
  'label_size': ['حجم الملصق', 'Label size'],
  'a4_sheet': ['ورقة A4 (24 ملصق)', 'A4 sheet (24 labels)'],
  'show_price': ['إظهار السعر', 'Show price'],
  'show_expiry': ['إظهار تاريخ الانتهاء', 'Show expiry'],
  'show_strength': ['إظهار التركيز', 'Show strength'],
  'invalid_number': ['رقم غير صحيح', 'Not a valid number'],
  'price_required': ['أدخل سعر البيع', 'Enter the selling price'],
  'barcode_taken': ['هذا الباركود مستخدم لـ {name}', 'This barcode already belongs to {name}'],
  'name_exists_warn': ['يوجد دواء بنفس الاسم: {name}', 'A drug with this name exists: {name}'],
  'markup': ['نسبة الربح', 'Markup'],
  'margin_now': ['الربح: {pct}% ({amount})', 'Profit: {pct}% ({amount})'],
  'purchase_price_hint': ['آخر سعر شراء: {amount}', 'Last purchase price: {amount}'],
  'pick_supplier': ['اختر المورد', 'Choose supplier'],
  // supplier accounts
  'paid_on_delivery': ['مدفوع عند الاستلام', 'Paid on delivery'],
  'on_supplier_credit': ['آجل على المورد', 'On credit'],
  'supplier_accounts': ['حسابات الموردين', 'Supplier accounts'],
  'total_payable': ['المستحق للموردين', 'Owed to suppliers'],
  'owed_only': ['المستحق لهم فقط', 'Only those owed'],
  'credit_purchases': ['مشتريات آجلة', 'Credit purchases'],
  'paid_total': ['المدفوع', 'Paid'],
  'pay_supplier': ['تسديد للمورد', 'Pay supplier'],
  'pay_from_drawer': ['نقداً من الصندوق', 'Cash from the drawer'],
  'pay_bank': ['تحويل / من خارج الصندوق', 'Transfer / not from the drawer'],
  'st_credit_purchase': ['فاتورة شراء آجل', 'Credit purchase'],
  'st_cash_purchase': ['فاتورة شراء مدفوعة', 'Paid purchase'],
  // shifts
  'shift': ['الوردية والصندوق', 'Shift & cash drawer'],
  'no_open_shift': ['لا توجد وردية مفتوحة', 'No shift is open'],
  'open_shift': ['فتح وردية', 'Open a shift'],
  'close_shift': ['إغلاق الوردية', 'Close the shift'],
  'opening_cash': ['النقد في بداية الوردية', 'Opening cash'],
  'counted_cash': ['النقد المعدود فعلياً', 'Cash counted'],
  'expected_cash': ['النقد المتوقع في الصندوق', 'Expected cash in drawer'],
  'cash_sales': ['مبيعات نقدية', 'Cash sales'],
  'card_sales': ['مبيعات بطاقة', 'Card sales'],
  'credit_sales': ['مبيعات آجلة', 'Credit sales'],
  'cash_returns': ['مرتجعات نقدية', 'Cash refunds'],
  'customer_payments': ['تسديدات الزبائن', 'Customer payments'],
  'supplier_payments_cash': ['دُفع للموردين من الصندوق', 'Paid to suppliers from drawer'],
  'cash_purchases_info': ['مشتريات مدفوعة (للعلم)', 'Paid purchases (info)'],
  'shift_opened_at': ['فُتحت {at} بواسطة {by}', 'Opened {at} by {by}'],
  'shortage': ['عجز', 'Short'],
  'surplus': ['زيادة', 'Over'],
  'balanced': ['مطابق', 'Balanced'],
  'shift_history': ['الورديات السابقة', 'Past shifts'],
  'shift_wait_sync': ['أرسل العمليات المعلّقة للسيرفر أولاً حتى تدخل في حساب الوردية', 'Send the waiting operations to the server first so they count in the shift'],
  'expected_formula': ['المتوقع = البداية + النقدي − المرتجع النقدي + تسديدات الزبائن − المدفوع للموردين', 'Expected = opening + cash sales − cash refunds + customer payments − paid to suppliers'],
  // insights
  'insights': ['تحليل الأصناف', 'Item insights'],
  'reorder': ['قائمة الطلب', 'Reorder list'],
  'top_sellers': ['الأكثر مبيعاً', 'Best sellers'],
  'top_profit': ['الأكثر ربحاً', 'Most profitable'],
  'dead_stock': ['راكدة', 'Not selling'],
  'period_days': ['آخر {n} يوماً', 'Last {n} days'],
  'sold_units': ['مُباع: {n}', 'Sold: {n}'],
  'revenue': ['الإيراد', 'Revenue'],
  'profit': ['الربح', 'Profit'],
  'dead_value': ['قيمة البضاعة الراكدة', 'Value sitting unsold'],
  'dead_hint': ['أصناف في المخزون لم يُبع منها شيء خلال {n} يوماً', 'In stock but nothing sold in {n} days'],
  'last_sold': ['آخر بيع: {d}', 'Last sold: {d}'],
  'never_sold': ['لم يُبع', 'Never sold'],
  'reorder_hint': ['المقترح = ما يكفي {n} يوماً حسب مبيعات آخر 30 يوماً، وعلى الأقل حتى الحد الأدنى', 'Suggested = enough for {n} days at the last 30 days\' pace, and at least up to the minimum'],
  'cover_days': ['يكفي لـ', 'Cover for'],
  'days': ['يوم', 'days'],
  'in_stock': ['الموجود: {n}', 'In stock: {n}'],
  'suggested': ['المقترح', 'Suggested'],
  'reorder_empty': ['لا شيء يحتاج طلباً الآن', 'Nothing needs ordering now'],
  'share_order': ['إرسال الطلبية', 'Send the order'],
  'all_suppliers': ['كل الموردين', 'All suppliers'],
  'order_title': ['طلبية {name}', 'Order: {name}'],
  'est_cost': ['التكلفة التقديرية', 'Estimated cost'],
  // stock count
  'stock_count': ['جلسة جرد', 'Stock count'],
  'count_add_box': ['إضافة أصناف رف/صندوق', 'Add a shelf or box'],
  'count_clear': ['مسح الجرد', 'Clear the count'],
  'count_scan': ['امسح العلب', 'Scan the boxes'],
  'count_only_diffs': ['الفروقات فقط', 'Differences only'],
  'count_summary': ['معدود: {n} · فروقات: {d}', 'Counted: {n} · differences: {d}'],
  'count_hint': ['امسح كل علبة على الرف (كل مسح = علبة)، أو ابحث عن الصنف واكتب العدد. الجرد يُحفظ على الجهاز حتى تعتمده.', 'Scan every box on the shelf (each scan = one pack), or search an item and type the count. The count is kept on this device until you apply it.'],
  'count_system': ['في النظام', 'System'],
  'count_counted': ['المعدود', 'Counted'],
  'count_diff_value': ['قيمة الفروقات (شراء)', 'Value of differences (cost)'],
  'count_apply': ['اعتماد الجرد', 'Apply the count'],
  'count_apply_q': ['سيُعدَّل مخزون {n} صنفاً ليطابق المعدود. متابعة؟', 'Stock of {n} items will be set to what was counted. Continue?'],
  'count_done': ['تم اعتماد الجرد', 'Count applied'],
  'count_queued': ['لا اتصال: طُبّق الجرد هنا وسيُرسل للسيرفر', 'Offline: count applied here and will be sent to the server'],
  // return to supplier
  'return_to_supplier': ['إرجاع للمورد', 'Return to supplier'],
  'add_item': ['إضافة صنف', 'Add item'],
  'max': ['الحد', 'max'],
  'return_reason': ['السبب', 'Reason'],
  'return_reason_hint': ['قريب الانتهاء، تالف، خطأ في الطلبية…', 'Near expiry, damaged, wrong order…'],
  'return_value': ['قيمة المرتجع (يُخصم من دين المورد)', 'Value (comes off what is owed)'],
  'return_send': ['تسجيل الإرجاع', 'Record the return'],
  'return_sent': ['تم تسجيل الإرجاع للمورد', 'Return to supplier recorded'],
  'st_supplier_return': ['مرتجع للمورد', 'Returned to supplier'],
  // prices
  'price_in_usd': ['السعر بالدولار', 'Price in dollars'],
  'usd_rate_now': ['سعر الصرف الحالي: {rate}', 'Current rate: {rate}'],
  'price_tools': ['تحديث الأسعار بالجملة', 'Bulk price update'],
  'reprice_q': ['سيتغير سعر بيع {n} صنفاً بنسبة {pct}%. متابعة؟', 'The selling price of {n} items will change by {pct}%. Continue?'],
  'apply': ['تطبيق', 'Apply'],
  'reprice_done': ['تم تحديث أسعار {n} صنفاً', 'Updated the prices of {n} items'],
  'by_percent': ['بنسبة مئوية', 'By percentage'],
  'by_usd_rate': ['بتغير سعر الدولار', 'By dollar rate'],
  'percent_change': ['نسبة التغيير', 'Change'],
  'percent_hint': ['مثلاً 10 للزيادة أو ‎-5 للتخفيض', 'e.g. 10 to raise or -5 to lower'],
  'old_rate': ['سعر الصرف القديم', 'Old rate'],
  'new_rate': ['سعر الصرف الجديد', 'New rate'],
  'apply_to': ['تطبيق على', 'Apply to'],
  'scope_all': ['كل الأصناف', 'All items'],
  'scope_category': ['فئة', 'A category'],
  'scope_supplier': ['مورد', 'A supplier'],
  'scope_manufacturer': ['شركة مصنعة', 'A manufacturer'],
  'stocked_only': ['الأصناف الموجودة في المخزون فقط', 'Only items in stock'],
  'reprice_enter': ['أدخل النسبة أو سعري الصرف', 'Enter the percentage or both rates'],
  'reprice_preview': ['{n} صنفاً · التغيير {pct}%', '{n} items · change {pct}%'],
  'usd_rate': ['سعر صرف الدولار', 'Dollar exchange rate'],
  'usd_rate_hint': ['دينار لكل دولار. يظهر زر \$ عند الاستلام لإدخال سعر الشراء بالدولار', 'Dinars per dollar. A \$ button appears when receiving to enter the cost in dollars'],
  'not_set': ['غير محدد', 'Not set'],
  // loyalty
  'loyalty_per_amount': ['نقاط الولاء: نقطة لكل', 'Loyalty: one point per'],
  'loyalty_per_amount_hint': ['مثلاً 1000 = نقطة لكل 1000 دينار. اتركه فارغاً لإيقاف النقاط', 'e.g. 1000 = a point per 1000 IQD. Leave empty to turn points off'],
  'loyalty_point_value': ['قيمة النقطة عند الاستبدال', 'What a point is worth'],
  'loyalty_point_value_hint': ['مثلاً 25 = كل نقطة تخصم 25 دينار', 'e.g. 25 = each point takes 25 IQD off'],
  'points_discount': ['خصم {n} نقطة', '{n} points'],
  'use_points': ['استخدم النقاط ({n} نقطة = {value})', 'Use points ({n} = {value})'],
  'will_earn': ['سيكسب الزبون {n} نقطة', 'The customer earns {n} points'],
  'customer_optional': ['الزبون (اختياري)', 'Customer (optional)'],
  'customer_optional_hint': ['اختره ليكسب نقاط الولاء', 'Choose one so they earn loyalty points'],
  'points_n': ['{n} نقطة', '{n} points'],
  // interactions
  'interaction_title': ['تنبيه تداخل دوائي ({n})', 'Drug interaction warning ({n})'],
  'interaction_disclaimer': ['قائمة أساسية لأشهر التداخلات الخطرة، ولا تغني عن مراجعة الصيدلاني. عدم ظهور تنبيه لا يعني أن الجمع آمن.', 'A basic list of well-known serious interactions; it does not replace the pharmacist\'s check. No warning does not mean a combination is safe.'],
  // import
  'import_drugs': ['استيراد الأدوية من Excel', 'Import drugs from Excel'],
  // paste a supplier invoice as JSON
  'inv_title': ['إدخال قائمة مذخر (JSON)', 'Paste supplier invoice (JSON)'],
  'inv_short': ['لصق قائمة المذخر', 'Paste invoice'],
  'inv_step1': ['١. انسخ التعليمات وافتح أي ذكاء اصطناعي مجاني (ChatGPT أو Gemini).', '1. Copy the instructions and open any free AI chat (ChatGPT or Gemini).'],
  'inv_step2': ['٢. الصق التعليمات وأرفق صورة القائمة (كل الصفحات) ثم أرسل.', '2. Paste them, attach a photo of the invoice (every page) and send.'],
  'inv_step3': ['٣. انسخ الرد (JSON) والصقه في المربع أدناه، راجع الأسطر ثم احفظ.', '3. Copy the reply (JSON), paste it below, check the lines and save.'],
  'inv_copy_prompt': ['نسخ التعليمات', 'Copy instructions'],
  'inv_prompt_copied': ['تم نسخ التعليمات. الصقها في المحادثة مع صورة القائمة', 'Instructions copied. Paste them in the chat with the invoice photo'],
  'inv_paste_here': ['الصق JSON هنا', 'Paste the JSON here'],
  'inv_paste': ['لصق', 'Paste'],
  'inv_open_file': ['ملف JSON', 'JSON file'],
  'inv_read': ['قراءة القائمة', 'Read invoice'],
  'inv_bad_json': ['تعذرت قراءة JSON. تأكد أنك نسخت الرد كاملاً.', "Couldn't read the JSON. Make sure you copied the whole reply."],
  'inv_skipped_lines': ['أسطر بدون اسم تُركت: {n}', 'Lines without a name left out: {n}'],
  'inv_supplier': ['المورد (المذخر)', 'Supplier'],
  'inv_new_supplier': ['مورد جديد: {name} (سيُضاف)', 'New supplier: {name} (will be added)'],
  'inv_number': ['رقم القائمة', 'Invoice no.'],
  'inv_date': ['تاريخ القائمة', 'Invoice date'],
  'inv_margin': ['نسبة الربح للأدوية الجديدة %', 'Margin for new drugs %'],
  'inv_margin_help': ['سعر البيع للدواء الجديد = سعر الفاتورة + هذه النسبة. الأدوية الموجودة تبقى بسعرها.', 'Selling price of a new drug = invoice price + this margin. Existing drugs keep their price.'],
  'inv_lines_total': ['مجموع الأسطر', 'Lines total'],
  'inv_invoice_total': ['مجموع الفاتورة', 'Invoice total'],
  'inv_total_differs': ['المجموع لا يطابق الفاتورة، راجع الأسطر', "The lines don't add up to the invoice total; check them"],
  'inv_summary': ['{n} سطر: {old} موجود، {new} جديد', '{n} lines: {old} existing, {new} new'],
  'inv_match_existing': ['موجود: {name}', 'Existing: {name}'],
  'inv_match_new': ['دواء جديد سيُضاف', 'New drug, will be added'],
  'inv_packs': ['العلب', 'Packs'],
  'inv_bonus': ['بونص', 'Bonus'],
  'inv_price': ['سعر العلبة', 'Pack price'],
  'inv_line_total': ['المجموع', 'Total'],
  'inv_effective_cost': ['كلفة العلبة بعد البونص: {v}', 'Pack cost after bonus: {v}'],
  'inv_no_expiry': ['بدون تاريخ انتهاء، اضغط للتعديل', 'No expiry date; tap to edit'],
  'inv_mismatch': ['السعر × الكمية لا يساوي المجموع', "Price × quantity doesn't match the total"],
  'inv_edit_line': ['تعديل السطر', 'Edit line'],
  'inv_link_drug': ['ربط بدواء موجود', 'Link to an existing drug'],
  'inv_as_new': ['إضافته كدواء جديد', 'Add as a new drug'],
  'inv_sell_price': ['سعر البيع (اختياري)', 'Selling price (optional)'],
  'inv_include': ['مشمول', 'Included'],
  'inv_save': ['حفظ الاستلام ({n} سطر)', 'Save receipt ({n} lines)'],
  'inv_fix_lines': ['أكمل تاريخ الانتهاء والكمية للأسطر المعلّمة بالأحمر', 'Fill in expiry and quantity on the lines marked red'],
  'inv_duplicate': ['هذه القائمة (رقم {n}) استُلمت سابقاً. هل تريد استلامها مرة أخرى؟', 'Invoice {n} was already received. Receive it again?'],
  'inv_saved': ['تم الاستلام: {n} سطر، {new} دواء جديد', 'Received: {n} lines, {new} new drugs'],
  'inv_api_note': ['يمكن أيضاً إرسال نفس JSON من برنامج آخر إلى السيرفر: POST /api/v1/clinics/{clinic}/pharmacy-invoice-import (أضف ?dryRun=true للمعاينة فقط).', 'Other programs can post the same JSON to the server: POST /api/v1/clinics/{clinic}/pharmacy-invoice-import (add ?dryRun=true to preview only).'],
  'inv_open_chatgpt': ['فتح ChatGPT', 'Open ChatGPT'],
  'inv_open_gemini': ['فتح Gemini', 'Open Gemini'],
  'inv_clear': ['مسح', 'Clear'],
  'import_help': ['اختر ملف Excel (.xlsx) أو CSV. الصف الأول عناوين الأعمدة، مثل: الاسم، الباركود، الكمية (علب)، سعر الشراء، سعر البيع، الصلاحية، الفئة، الشكل، المادة الفعالة، الشركة، رقم الدفعة، عدد الأشرطة. الأصناف الموجودة (نفس الباركود أو الاسم) تُحدَّث أسعارها، والجديدة تُضاف مع رصيدها الافتتاحي.', 'Choose an Excel (.xlsx) or CSV file. The first row holds column names, like: name, barcode, quantity (packs), cost, price, expiry, category, form, generic, manufacturer, batch, units per pack. Items already here (same barcode or name) get their prices updated; new ones are added with their opening stock.'],
  'import_pick': ['اختر الملف', 'Choose the file'],
  'import_no_rows': ['لم أجد عمود الاسم أو أي صف. تأكد أن الصف الأول عناوين', "Couldn't find a name column or any rows. Make sure the first row holds the column names"],
  'import_bad_file': ['تعذر قراءة الملف', "Couldn't read the file"],
  'import_summary': ['{n} صف: {new} جديد، {old} موجود', '{n} rows: {new} new, {old} already here'],
  'import_update_prices': ['تحديث أسعار الأصناف الموجودة', 'Update prices of items already here'],
  'import_run': ['استيراد', 'Import'],
  'import_done': ['أُضيف {added} وحُدّث {updated}', 'Added {added}, updated {updated}'],
  'quantity': ['الكمية', 'Quantity'],
  'imp_name': ['الاسم', 'Name'],
  'imp_barcode': ['الباركود', 'Barcode'],
  'imp_quantity': ['الكمية', 'Quantity'],
  'imp_cost': ['سعر الشراء', 'Cost'],
  'imp_price': ['سعر البيع', 'Price'],
  'imp_expiry': ['الصلاحية', 'Expiry'],
  'imp_category': ['الفئة', 'Category'],
  'imp_form': ['الشكل', 'Form'],
  'imp_generic': ['المادة الفعالة', 'Generic'],
  'imp_manufacturer': ['الشركة', 'Manufacturer'],
  'imp_batch': ['الدفعة', 'Batch'],
  'imp_units': ['عدد الأشرطة', 'Units/pack'],
  'imp_strength': ['التركيز', 'Strength'],
  // whatsapp
  'send_whatsapp': ['إرسال واتساب', 'Send on WhatsApp'],
  'debt_reminder': ['تذكير بالدين', 'Debt reminder'],
  'no_phone': ['لا يوجد رقم هاتف لهذا الزبون', 'This customer has no phone number'],
  'whatsapp_failed': ['تعذر فتح واتساب', "Couldn't open WhatsApp"],
  'send_receipt': ['إرسال الفاتورة', 'Send the receipt'],
  'receipt_phone': ['رقم الزبون (واتساب)', "Customer's number (WhatsApp)"],
};

/// Display names for the built-in categories and dosage forms, which are stored in English.
/// Names the user typed are shown as they are.
const Map<String, List<String>> _catalogNames = {
  'Tablet': ['أقراص', 'Tablet'],
  'Capsule': ['كبسول', 'Capsule'],
  'Syrup': ['شراب', 'Syrup'],
  'Injection': ['حقن', 'Injection'],
  'Cream': ['كريم', 'Cream'],
  'Ointment': ['مرهم', 'Ointment'],
  'Drops': ['قطرة', 'Drops'],
  'Suspension': ['معلّق', 'Suspension'],
  'Other': ['أخرى', 'Other'],
  'Analgesic': ['مسكنات', 'Analgesic'],
  'Antibiotic': ['مضادات حيوية', 'Antibiotic'],
  'Antipyretic': ['خافضات حرارة', 'Antipyretic'],
  'Antihistamine': ['مضادات الحساسية', 'Antihistamine'],
  'Inhaler': ['بخاخ', 'Inhaler'],
  'Spray': ['بخاخ', 'Spray'],
  'Gel': ['جل', 'Gel'],
  'Powder': ['بودرة', 'Powder'],
  'Suppository': ['تحاميل', 'Suppository'],
  'Vitamins': ['فيتامينات', 'Vitamins'],
  'Antacid': ['مضادات الحموضة', 'Antacid'],
  'Antidiabetic': ['أدوية السكري', 'Antidiabetic'],
  'Antihypertensive': ['أدوية الضغط', 'Antihypertensive'],
};

String phCat(BuildContext context, String name) {
  final pair = _catalogNames[name];
  if (pair == null) return name;
  return context.read<L10nProvider>().isArabic ? pair[0] : pair[1];
}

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

/// Arabic-Indic and Persian digits to ASCII, Arabic decimal mark to '.', thousands separators
/// dropped, so "١٢٬٥٠٠" and "12,500" both read as 12500.
String phNormalizeDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else if (r == 0x066B) {
      b.write('.');
    } else if (r == 0x066C || r == 0x2C) {
      // thousands separator: skip
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

double? phParseNum(String? s) => s == null ? null : double.tryParse(phNormalizeDigits(s).trim());

int? phParseInt(String? s) => s == null ? null : int.tryParse(phNormalizeDigits(s).trim());

/// Lets a number field accept Arabic digits (converted as typed) and nothing but digits and a
/// decimal point.
class PhNumberFormatter extends TextInputFormatter {
  final bool decimal;
  const PhNumberFormatter({this.decimal = true});

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var t = phNormalizeDigits(newValue.text).replaceAll(RegExp(decimal ? r'[^0-9.]' : r'[^0-9]'), '');
    if (decimal) {
      final i = t.indexOf('.');
      if (i != -1) t = t.substring(0, i + 1) + t.substring(i + 1).replaceAll('.', '');
    }
    if (t == newValue.text) return newValue;
    // Keep the caret where it was relative to the end (Arabic digits are swapped one for one),
    // and drop any composing range: iPhone keyboards on the web compose digits, and a range
    // left pointing past the rewritten text let the browser put the old value back.
    final fromEnd = newValue.selection.isValid ? newValue.text.length - newValue.selection.extentOffset : 0;
    final caret = (t.length - fromEnd).clamp(0, t.length);
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: caret), composing: TextRange.empty);
  }
}


/// An error as the pharmacist should read it: the server's own message, or plain words when the
/// server couldn't be reached, never a raw exception.
String phError(BuildContext context, Object e) {
  if (e is ClinicSystemApiException) return e.message;
  if (ConnectionMonitor.isUnreachable(e)) {
    return context.read<L10nProvider>().isArabic
        ? 'تعذر الوصول للسيرفر. تأكد من الشبكة، والتطبيق يعيد المحاولة وحده.'
        : "Couldn't reach the server. Check the network; the app keeps retrying.";
  }
  return '$e';
}

/// [lastSyncError] as text: a known reason key is translated, a server message is shown as is.
String phSyncError(BuildContext context, String error) =>
    error.startsWith('sync_') ? ph(context, error) : error;
