import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_drug.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/pharmacy_scan_parser.dart';
import '../pharmacy_screen.dart' show PendingRequestsTab;
import 'drug_detail_screen.dart';
import 'drug_picker.dart';
import 'adhoc_item_sheet.dart';
import 'pharmacy_scanner.dart';
import 'ph_strings.dart';
import 'stock_browser_sheet.dart';
import 'pos_checkout.dart';
import 'price_check_screen.dart';
import 'returns_screen.dart';
import 'whatsapp.dart';
import '../../services/drug_interactions.dart';

/// Price of [units] of [drug]: whole packs at the pack price, the rest at the unit price.
double linePrice(PharmacyDrug drug, int units, {double? packPrice, double? unitPrice}) {
  final upp = drug.unitsPerPack <= 0 ? 1 : drug.unitsPerPack;
  final pp = packPrice ?? drug.sellingPrice;
  final up = unitPrice ?? (packPrice != null ? packPrice / upp : drug.effectiveUnitPrice);
  return (units ~/ upp) * pp + (units % upp) * up;
}

/// The point of sale: instant search and camera scanning, a cart with packs and strips, several
/// open invoices at once, and checkout with change, discount, rounding and credit.
class PosTab extends StatefulWidget {
  const PosTab({super.key});

  @override
  State<PosTab> createState() => _PosTabState();
}

class _PosTabState extends State<PosTab> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _q = '';

  /// Per-line price overrides set by the pharmacist, keyed by session id + drug id.
  final Map<String, ({double? pack, double? unit})> _prices = {};

  /// Lines being sold by the strip rather than by the pack.
  final Set<String> _byUnit = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String _key(PharmacyProvider p, String drugId) => '${p.currentSession.id}|$drugId';

  PharmacyDrug? _drug(PharmacyProvider p, String id) => p.drugs.where((d) => d.id == id).firstOrNull;

  void _setQty(PharmacyProvider pharmacy, PharmacyDrug drug, int units, {bool showAdded = false}) {
    final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
    final i = cart.indexWhere((it) => it.drugId == drug.id);
    if (units <= 0) {
      if (i != -1) cart.removeAt(i);
      pharmacy.updateCurrentSessionCart(cart);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (units > drug.quantity) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text('${ph(context, 'not_enough_stock')}: ${drug.name} (${phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName)})'),
        ));
      return;
    }
    final o = _prices[_key(pharmacy, drug.id)];
    final subtotal = linePrice(drug, units, packPrice: o?.pack, unitPrice: o?.unit);
    final item = TransactionItem(drugId: drug.id, drugName: drug.name, quantity: units, pricePerUnit: subtotal / units, subtotal: subtotal);
    if (i == -1) {
      cart.insert(0, item);
    } else {
      cart[i] = item;
    }
    pharmacy.updateCurrentSessionCart(cart);
    if (showAdded) {
      final days = drug.expirationDate?.difference(DateTime.now()).inDays;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          duration: const Duration(milliseconds: 1500),
          backgroundColor: days != null && days <= 60 ? Colors.orange.shade800 : Colors.teal.shade700,
          content: Text(days != null && days <= 60
              ? '${ph(context, 'scanned_added', args: {'name': drug.name})} · ${ph(context, 'expiring_warning', args: {'n': days})}'
              : ph(context, 'scanned_added', args: {'name': drug.name})),
        ));
    }
  }

  /// Adds one pack (or one strip, for a line sold by the strip).
  void _addOne(PharmacyProvider pharmacy, PharmacyDrug drug, {bool showAdded = true}) {
    if (drug.quantity <= 0) {
      _showAlternatives(pharmacy, drug);
      return;
    }
    final current = pharmacy.currentSession.cart.where((i) => i.drugId == drug.id).firstOrNull?.quantity ?? 0;
    final step = _byUnit.contains(_key(pharmacy, drug.id)) ? 1 : drug.unitsPerPack;
    // A pack that's partly open is sold as the strips that are left.
    final next = current + step > drug.quantity && current < drug.quantity ? drug.quantity : current + step;
    _setQty(pharmacy, drug, next, showAdded: showAdded);
  }

  /// Opens the sheet for an item not in the catalog; [existing] edits a line already in the cart.
  Future<void> _addAdHoc(PharmacyProvider pharmacy, {String? name, String? barcode, TransactionItem? existing}) async {
    final choice = await showAdHocItemSheet(context, name: name, barcode: barcode, existing: existing);
    if (choice == null || !mounted) return;
    _clearSearch();
    if (choice.stocked != null) {
      _addOne(pharmacy, choice.stocked!);
      return;
    }
    final item = choice.item!;
    final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
    final i = cart.indexWhere((it) => it.drugId == item.drugId);
    if (i == -1) {
      cart.insert(0, item);
    } else {
      cart[i] = item;
    }
    pharmacy.updateCurrentSessionCart(cart);
  }

  void _setAdHocQty(PharmacyProvider pharmacy, TransactionItem item, int qty) {
    final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
    final i = cart.indexWhere((it) => it.drugId == item.drugId);
    if (i == -1) return;
    if (qty <= 0) {
      cart.removeAt(i);
    } else {
      cart[i] = TransactionItem(
        drugId: item.drugId,
        drugName: item.drugName,
        quantity: qty,
        pricePerUnit: item.pricePerUnit,
        subtotal: item.pricePerUnit * qty,
        itemType: item.itemType,
        unitCost: item.unitCost,
        barcode: item.barcode,
      );
    }
    pharmacy.updateCurrentSessionCart(cart);
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _q = '');
  }

  Future<void> _scanContinuous(PharmacyProvider pharmacy) async {
    String? unknown;
    await Navigator.of(context).push<PharmacyScan>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PharmacyScannerPage(
        title: ph(context, 'continuous_scan'),
        onScan: (scan) async {
          final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
          if (drug == null) {
            unknown = scan.code;
            return false;
          }
          if (!mounted) return false;
          _addOne(pharmacy, drug);
          return true;
        },
      ),
    ));
    if (unknown != null && mounted) {
      final code = unknown!;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(ph(context, 'adhoc_unknown_code', args: {'code': code})),
        action: SnackBarAction(label: ph(context, 'adhoc_sell_it'), onPressed: () => _addAdHoc(pharmacy, barcode: code)),
      ));
    }
  }

  /// Enter in the search box: a USB / Bluetooth barcode reader types the code and presses Enter.
  Future<void> _onSubmitted(PharmacyProvider pharmacy, String value) async {
    final t = value.trim();
    if (t.isEmpty) return;
    final scan = PharmacyScanParser.parse(t);
    final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
    if (!mounted) return;
    if (drug != null) {
      _addOne(pharmacy, drug);
      _clearSearch();
      _searchFocus.requestFocus();
      return;
    }
    final matches = pharmacy.drugs.where((d) => d.quantity > 0 && drugMatches(d, t)).toList();
    if (matches.length == 1) {
      _addOne(pharmacy, matches.first);
      _clearSearch();
      return;
    }
    // Nothing in the catalog: a scanned code or a typed name can be sold as an unregistered item.
    if (pharmacy.drugs.every((d) => !drugMatches(d, t))) {
      final looksLikeCode = RegExp(r'^[0-9]{6,}$').hasMatch(scan.code.trim());
      await _addAdHoc(pharmacy, name: looksLikeCode ? null : t, barcode: looksLikeCode ? scan.code.trim() : null);
    }
  }

  void _showAlternatives(PharmacyProvider pharmacy, PharmacyDrug drug) {
    final g = drug.genericName?.trim().toLowerCase();
    final alts = g == null || g.isEmpty
        ? const <PharmacyDrug>[]
        : pharmacy.drugs.where((d) => d.id != drug.id && d.quantity > 0 && d.genericName?.trim().toLowerCase() == g).toList();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            leading: const Icon(Icons.remove_shopping_cart, color: Colors.red),
            title: Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(ph(ctx, 'out_of_stock')),
          ),
          const Divider(height: 1),
          ListTile(dense: true, title: Text(ph(ctx, 'alternatives'), style: const TextStyle(fontWeight: FontWeight.bold))),
          if (alts.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(ph(ctx, 'no_alternatives'))),
          for (final a in alts)
            ListTile(
              title: Text(a.name),
              subtitle: Text(phStockText(ctx, a.quantity, a.unitsPerPack, unitName: a.unitName)),
              trailing: Text(phMoney(ctx, a.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
              onTap: () {
                Navigator.pop(ctx);
                _addOne(pharmacy, a);
              },
            ),
        ]),
      ),
    );
  }

  /// Warns when two items in the sale are a known risky combination.
  Widget _interactionBanner(BuildContext context, PharmacyProvider pharmacy, List<TransactionItem> cart) {
    final texts = <String, String>{};
    for (final i in cart) {
      final d = _drug(pharmacy, i.drugId);
      texts[i.drugName] = '${i.drugName} ${d?.genericName ?? ''}';
    }
    final found = findInteractions(texts);
    if (found.isEmpty) return const SizedBox.shrink();
    final ar = context.read<L10nProvider>().isArabic;
    final major = found.any((w) => w.interaction.severity == 'major');
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      color: major ? Colors.red.shade50 : Colors.amber.shade50,
      child: ExpansionTile(
        leading: Icon(Icons.warning_amber_rounded, color: major ? Colors.red.shade700 : Colors.amber.shade800),
        title: Text(ph(context, 'interaction_title', args: {'n': found.length}), style: TextStyle(fontWeight: FontWeight.bold, color: major ? Colors.red.shade800 : Colors.amber.shade900)),
        children: [
          for (final w in found)
            ListTile(
              dense: true,
              title: Text('${w.first} + ${w.second}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(ar ? w.interaction.ar : w.interaction.en),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(ph(context, 'interaction_disclaimer'), style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
          ),
        ],
      ),
    );
  }

  Future<void> _checkout(PharmacyProvider pharmacy) async {
    final session = pharmacy.currentSession;
    final result = await showCheckout(context, session);
    if (result == null || !mounted) return;
    final index = pharmacy.activeSessions.indexWhere((s) => s.id == session.id);
    if (index != -1) pharmacy.removeSession(index);
    _prices.removeWhere((k, _) => k.startsWith('${session.id}|'));
    _byUnit.removeWhere((k) => k.startsWith('${session.id}|'));
    final tx = result.transaction;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(tx.synced ? Icons.check_circle : Icons.cloud_queue, color: tx.synced ? Colors.green : Colors.orange, size: 48),
        title: Text(tx.invoiceNumber != null ? ph(ctx, 'sale_number', args: {'n': tx.invoiceNumber!}) : ph(ctx, tx.synced ? 'sale_done' : 'sale_queued')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(phMoney(ctx, tx.totalAmount), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          if (result.change > 0) ...[
            const SizedBox(height: 8),
            Text('${ph(ctx, 'change_due')}: ${phMoney(ctx, result.change)}', style: TextStyle(fontSize: 18, color: Colors.green.shade800, fontWeight: FontWeight.bold)),
          ],
          if (!tx.synced) Padding(padding: const EdgeInsets.only(top: 8), child: Text(ph(ctx, 'sale_queued'), textAlign: TextAlign.center)),
        ]),
        actions: [
          TextButton.icon(icon: const Icon(Icons.print), label: Text(ph(ctx, 'print_receipt')), onPressed: () => printSaleReceipt(ctx, tx)),
          TextButton.icon(
            icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
            label: Text(ph(ctx, 'send_receipt')),
            onPressed: () => sendOnWhatsAppAsking(
              ctx,
              receiptText(ctx, tx),
              initial: pharmacy.customers.where((c) => c.id == tx.customerId).firstOrNull?.phone,
            ),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'new_sale'))),
        ],
      ),
    );
    if (mounted && tx.items.any((i) => i.isAdHoc)) await suggestAddingAdHocItems(context, tx.items);
  }

  Future<void> _editLine(PharmacyProvider pharmacy, TransactionItem item) async {
    if (item.isAdHoc) return _addAdHoc(pharmacy, existing: item);
    final drug = _drug(pharmacy, item.drugId);
    if (drug == null) return;
    final upp = drug.unitsPerPack <= 0 ? 1 : drug.unitsPerPack;
    final key = _key(pharmacy, drug.id);
    final o = _prices[key];
    final packs = TextEditingController(text: '${item.quantity ~/ upp}');
    final units = TextEditingController(text: '${item.quantity % upp}');
    final packPrice = TextEditingController(text: (o?.pack ?? drug.sellingPrice).toStringAsFixed(0));
    final unitPrice = TextEditingController(text: (o?.unit ?? drug.effectiveUnitPrice).toStringAsFixed(0));
    final canEditPrice = context.read<PermissionProvider>().canModifyData;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(drug.name),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${ph(ctx, 'stock')}: ${phStockText(ctx, drug.quantity, upp, unitName: drug.unitName)}'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: packs,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [PhNumberFormatter(decimal: false)],
                  decoration: InputDecoration(labelText: ph(ctx, 'packs_qty'), border: const OutlineInputBorder()),
                ),
              ),
              if (upp > 1) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: units,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [PhNumberFormatter(decimal: false)],
                    decoration: InputDecoration(labelText: drug.unitName?.isNotEmpty == true ? drug.unitName : ph(ctx, 'unit'), border: const OutlineInputBorder()),
                  ),
                ),
              ],
            ]),
            if (canEditPrice) ...[
              const SizedBox(height: 12),
              TextField(
                controller: packPrice,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [PhNumberFormatter()],
                decoration: InputDecoration(labelText: ph(ctx, 'line_price_pack'), border: const OutlineInputBorder()),
              ),
              if (upp > 1) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: unitPrice,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [PhNumberFormatter()],
                  decoration: InputDecoration(labelText: ph(ctx, 'line_price_unit'), border: const OutlineInputBorder()),
                ),
              ],
            ],
          ]),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () {
              _setQty(pharmacy, drug, 0);
              Navigator.pop(ctx, false);
            },
            child: Text(ph(ctx, 'remove')),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    if (save != true) return;
    final pp = phParseNum(packPrice.text);
    final up = phParseNum(unitPrice.text);
    final changedPack = pp != null && (pp - drug.sellingPrice).abs() > 0.001;
    final changedUnit = up != null && (up - drug.effectiveUnitPrice).abs() > 0.001;
    if (changedPack || changedUnit) {
      _prices[key] = (pack: changedPack ? pp : null, unit: changedUnit ? up : null);
    } else {
      _prices.remove(key);
    }
    final qty = (phParseInt(packs.text) ?? 0) * upp + (upp > 1 ? (phParseInt(units.text) ?? 0) : 0);
    _setQty(pharmacy, drug, qty);
  }

  Future<void> _renameSession(PharmacyProvider pharmacy) async {
    final s = pharmacy.currentSession;
    final c = TextEditingController(text: s.patientName == 'Walk-in Patient' ? '' : s.patientName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ph(ctx, 'rename_invoice')),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: ph(ctx, 'customer_name'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    if (name != null) pharmacy.renameCurrentSession(name.isEmpty ? 'Walk-in Patient' : name);
  }

  String _sessionLabel(BuildContext context, PharmacyProvider pharmacy, int index) {
    final s = pharmacy.activeSessions[index];
    return s.patientName == 'Walk-in Patient' ? ph(context, 'invoice_n', args: {'n': index + 1}) : s.patientName;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = context.watch<PharmacyProvider>();
    final canSell = context.watch<PermissionProvider>().canModifyData;
    final session = pharmacy.currentSession;
    final cart = session.cart;
    final total = cart.fold<double>(0, (s, i) => s + i.subtotal);

    final results = _q.trim().isEmpty
        ? const <PharmacyDrug>[]
        : (pharmacy.drugs.where((d) => drugMatches(d, _q)).toList()
          ..sort((a, b) {
            final s = (b.quantity > 0 ? 1 : 0) - (a.quantity > 0 ? 1 : 0);
            if (s != 0) return s;
            final q = _q.trim().toLowerCase();
            final p = (b.name.toLowerCase().startsWith(q) ? 1 : 0) - (a.name.toLowerCase().startsWith(q) ? 1 : 0);
            return p != 0 ? p : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }));

    return Column(children: [
      // Open invoices
      Material(
        color: Colors.white,
        elevation: 1,
        child: SizedBox(
          height: 52,
          child: Row(children: [
            Expanded(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                itemCount: pharmacy.activeSessions.length,
                itemBuilder: (context, i) {
                  final s = pharmacy.activeSessions[i];
                  final selected = pharmacy.currentSessionIndex == i;
                  final sum = s.cart.fold<double>(0, (a, b) => a + b.subtotal);
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: InputChip(
                      avatar: Icon(s.originalPrescription != null ? Icons.assignment : Icons.receipt, size: 16, color: selected ? Colors.white : Colors.teal),
                      label: Text('${_sessionLabel(context, pharmacy, i)}${s.cart.isEmpty ? '' : ' · ${phMoney(context, sum)}'}',
                          style: TextStyle(color: selected ? Colors.white : Colors.black87, fontWeight: selected ? FontWeight.bold : FontWeight.normal, fontSize: 12)),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: Colors.teal,
                      onSelected: (_) => selected ? _renameSession(pharmacy) : pharmacy.switchSession(i),
                      onDeleted: pharmacy.activeSessions.length > 1 || s.cart.isNotEmpty ? () => pharmacy.removeSession(i) : null,
                      deleteIconColor: selected ? Colors.white70 : Colors.grey,
                    ),
                  );
                },
              ),
            ),
            IconButton(
              tooltip: ph(context, 'new_invoice'),
              icon: const Icon(Icons.add_circle, color: Colors.teal),
              onPressed: canSell ? () => pharmacy.createSession() : null,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                switch (v) {
                  case 'rx':
                    _openPrescriptions();
                  case 'returns':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const ReturnsScreen()));
                  case 'adhoc':
                    _addAdHoc(pharmacy);
                  case 'clear':
                    pharmacy.updateCurrentSessionCart([]);
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(value: 'rx', child: ListTile(leading: const Icon(Icons.assignment), title: Text('${ph(ctx, 'pending_rx')} (${pharmacy.pendingPrescriptions.length})'))),
                PopupMenuItem(value: 'adhoc', enabled: canSell, child: ListTile(leading: const Icon(Icons.add_shopping_cart, color: Colors.deepPurple), title: Text(ph(ctx, 'adhoc_item')))),
                PopupMenuItem(value: 'returns', child: ListTile(leading: const Icon(Icons.undo), title: Text(ph(ctx, 'returns')))),
                PopupMenuItem(value: 'clear', enabled: cart.isNotEmpty, child: ListTile(leading: const Icon(Icons.delete_sweep), title: Text(ph(ctx, 'clear_invoice')))),
              ],
            ),
          ]),
        ),
      ),
      // Search + scan
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: ph(context, 'pos_search_hint'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _q.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: _clearSearch),
                filled: true,
                fillColor: Colors.grey.shade100,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              ),
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: (v) => _onSubmitted(pharmacy, v),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: ph(context, 'pick_from_stock'),
            icon: const Icon(Icons.inventory_2),
            onPressed: canSell ? () => showStockBrowser(context, onAdd: (d) => _addOne(pharmacy, d)) : null,
          ),
          const SizedBox(width: 6),
          IconButton.filledTonal(
            tooltip: ph(context, 'price_check'),
            icon: const Icon(Icons.price_check),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => PriceCheckScreen(onAddToSale: (d) => _addOne(pharmacy, d), scanOnOpen: true)),
            ),
          ),
          if (phCameraAvailable) ...[
            const SizedBox(width: 6),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Colors.teal, minimumSize: const Size(48, 48)),
              tooltip: ph(context, 'continuous_scan'),
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: canSell ? () => _scanContinuous(pharmacy) : null,
            ),
          ],
        ]),
      ),
      if (pharmacy.pendingPrescriptions.isNotEmpty && _q.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ActionChip(
            avatar: const Icon(Icons.assignment, size: 18, color: Colors.blue),
            label: Text('${ph(context, 'pending_rx')}: ${pharmacy.pendingPrescriptions.length}'),
            onPressed: _openPrescriptions,
          ),
        ),
      if (_q.trim().isEmpty && cart.length > 1) _interactionBanner(context, pharmacy, cart),
      Expanded(
        child: _q.trim().isNotEmpty
            ? _results(context, pharmacy, results, canSell)
            : cart.isEmpty
                ? _empty(context, pharmacy, canSell)
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    itemCount: cart.length,
                    itemBuilder: (context, i) => _line(context, pharmacy, cart[i], canSell),
                  ),
      ),
      // Totals bar
      Material(
        elevation: 8,
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(ph(context, 'items_n', args: {'n': cart.length}), style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(phMoney(context, pharmacy.roundTotal(total)), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.teal.shade800)),
                  ),
                ]),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.teal.shade700,
                  minimumSize: const Size(150, 54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                icon: const Icon(Icons.payments),
                label: Text(ph(context, 'pay')),
                onPressed: cart.isEmpty || !canSell ? null : () => _checkout(pharmacy),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }

  void _openPrescriptions() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: Column(children: [
          ListTile(title: Text(ph(ctx, 'pending_rx'), style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(child: PendingRequestsTab(onSentToPos: () => Navigator.of(ctx).maybePop())),
        ]),
      ),
    );
  }

  Widget _empty(BuildContext context, PharmacyProvider pharmacy, bool canSell) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.shopping_basket_outlined, size: 80, color: Colors.teal.shade100),
            const SizedBox(height: 12),
            Text(ph(context, 'cart_empty'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(ph(context, 'cart_empty_hint'), textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.teal, minimumSize: const Size(220, 48)),
              icon: const Icon(Icons.inventory_2),
              label: Text(ph(context, 'pick_from_stock')),
              onPressed: canSell ? () => showStockBrowser(context, onAdd: (d) => _addOne(pharmacy, d)) : null,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.deepPurple, side: BorderSide(color: Colors.deepPurple.shade200)),
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(ph(context, 'adhoc_add')),
              onPressed: canSell ? () => _addAdHoc(pharmacy) : null,
            ),
            const SizedBox(height: 4),
            Text(ph(context, 'adhoc_sell_hint'), textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
          ]),
        ),
      );

  Widget _results(BuildContext context, PharmacyProvider pharmacy, List<PharmacyDrug> results, bool canSell) {
    final adHocTile = ListTile(
      enabled: canSell,
      tileColor: Colors.deepPurple.shade50,
      leading: const CircleAvatar(backgroundColor: Colors.white, child: Icon(Icons.add_shopping_cart, color: Colors.deepPurple)),
      title: Text(ph(context, 'adhoc_sell_named', args: {'name': _q.trim()}), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.deepPurple)),
      subtitle: Text(ph(context, 'adhoc_sell_hint')),
      onTap: () => _addAdHoc(pharmacy, name: _q.trim()),
    );
    if (results.isEmpty) {
      return ListView(children: [
        Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(ph(context, 'no_drugs')))),
        adHocTile,
      ]);
    }
    final shown = results.length.clamp(0, 150);
    return ListView.separated(
      itemCount: shown + 1,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, i) {
        if (i == shown) return adHocTile;
        final d = results[i];
        final inCart = pharmacy.currentSession.cart.where((it) => it.drugId == d.id).firstOrNull;
        final days = d.expirationDate?.difference(DateTime.now()).inDays;
        final out = d.quantity <= 0;
        return ListTile(
          enabled: canSell,
          leading: CircleAvatar(
            backgroundColor: out ? Colors.grey.shade200 : Colors.teal.shade50,
            child: Icon(Icons.medication, color: out ? Colors.grey : Colors.teal),
          ),
          title: Text(d.name, style: TextStyle(fontWeight: FontWeight.bold, color: out ? Colors.grey : null)),
          subtitle: Text.rich(TextSpan(children: [
            TextSpan(text: [d.genericName, d.strength, phCat(context, d.formCategory)].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
            const TextSpan(text: '\n'),
            TextSpan(
              text: out ? ph(context, 'out_of_stock') : phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName),
              style: TextStyle(color: out ? Colors.red : (d.isLowStock ? Colors.deepOrange : Colors.green.shade700), fontWeight: FontWeight.w600),
            ),
            if (days != null && !out) TextSpan(text: '  ·  ${phDate(d.expirationDate)}', style: TextStyle(color: expiryColor(days))),
          ])),
          isThreeLine: true,
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(phMoney(context, d.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal, fontSize: 15)),
            if (inCart != null)
              Text('✓ ${phStockText(context, inCart.quantity, d.unitsPerPack, unitName: d.unitName)}', style: const TextStyle(fontSize: 11, color: Colors.teal)),
          ]),
          onTap: () => _addOne(pharmacy, d),
          onLongPress: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: d.id))),
        );
      },
    );
  }

  Widget _line(BuildContext context, PharmacyProvider pharmacy, TransactionItem item, bool canSell) {
    if (item.isAdHoc) return _adHocLine(context, pharmacy, item, canSell);
    final drug = _drug(pharmacy, item.drugId);
    final upp = drug?.unitsPerPack ?? 1;
    final key = _key(pharmacy, item.drugId);
    final byUnit = _byUnit.contains(key);
    final step = byUnit ? 1 : upp;
    final overridden = _prices.containsKey(key);
    final days = drug?.expirationDate?.difference(DateTime.now()).inDays;

    return Dismissible(
      key: ValueKey('${pharmacy.currentSession.id}-${item.drugId}'),
      direction: canSell ? DismissDirection.endToStart : DismissDirection.none,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: Colors.red.shade400,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) {
        if (drug != null) _setQty(pharmacy, drug, 0);
      },
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: canSell ? () => _editLine(pharmacy, item) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.drugName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    Text(
                      [
                        if (drug != null) '${phMoney(context, overridden ? (_prices[key]!.pack ?? drug.sellingPrice) : drug.sellingPrice)} / ${ph(context, 'pack')}',
                        if (drug != null && days != null) phDate(drug.expirationDate),
                      ].join('  ·  '),
                      style: TextStyle(fontSize: 12, color: days != null && days <= 60 ? expiryColor(days) : Colors.grey.shade600),
                    ),
                  ]),
                ),
                Text(phMoney(context, item.subtotal), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: overridden ? Colors.deepPurple : Colors.teal.shade800)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                if (upp > 1)
                  SegmentedButton<bool>(
                    style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Text(ph(context, 'pack'), style: const TextStyle(fontSize: 12))),
                      ButtonSegment(value: true, label: Text(drug?.unitName?.isNotEmpty == true ? drug!.unitName! : ph(context, 'unit'), style: const TextStyle(fontSize: 12))),
                    ],
                    selected: {byUnit},
                    onSelectionChanged: canSell ? (v) => setState(() => v.first ? _byUnit.add(key) : _byUnit.remove(key)) : null,
                  ),
                const Spacer(),
                _stepButton(Icons.remove, canSell && drug != null ? () => _setQty(pharmacy, drug, item.quantity - step < 0 ? 0 : item.quantity - step) : null),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Text(
                    byUnit || upp <= 1 ? '${item.quantity}' : phStockText(context, item.quantity, upp, unitName: drug?.unitName),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                _stepButton(Icons.add, canSell && drug != null ? () => _setQty(pharmacy, drug, item.quantity + step) : null),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _adHocLine(BuildContext context, PharmacyProvider pharmacy, TransactionItem item, bool canSell) {
    return Dismissible(
      key: ValueKey('${pharmacy.currentSession.id}-${item.drugId}'),
      direction: canSell ? DismissDirection.endToStart : DismissDirection.none,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: Colors.red.shade400,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => _setAdHocQty(pharmacy, item, 0),
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.deepPurple.shade100)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: canSell ? () => _editLine(pharmacy, item) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(adHocTypeIcon(item.itemType), color: Colors.deepPurple, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.drugName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    Text('${phMoney(context, item.pricePerUnit)}  ·  ${ph(context, 'adhoc_type_${item.itemType ?? 'other'}')}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  ]),
                ),
                Text(phMoney(context, item.subtotal), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: Colors.deepPurple)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.deepPurple.shade50, borderRadius: BorderRadius.circular(8)),
                  child: Text(ph(context, 'adhoc_badge'), style: TextStyle(fontSize: 11, color: Colors.deepPurple.shade700, fontWeight: FontWeight.bold)),
                ),
                const Spacer(),
                _stepButton(Icons.remove, canSell ? () => _setAdHocQty(pharmacy, item, item.quantity - 1) : null),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Text('${item.quantity}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                _stepButton(Icons.add, canSell ? () => _setAdHocQty(pharmacy, item, item.quantity + 1) : null),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _stepButton(IconData icon, VoidCallback? onTap) => Material(
        color: onTap == null ? Colors.grey.shade200 : Colors.teal.shade50,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 20, color: onTap == null ? Colors.grey : Colors.teal.shade800)),
        ),
      );
}
