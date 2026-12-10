import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/pharmacy_scan_parser.dart';
import 'drug_picker.dart';
import 'ph_strings.dart';
import 'pharmacy_scanner.dart';

/// A stock count ("جلسة جرد"): count the shelves item by item (each scan adds one pack), see the
/// differences with the system, then apply them all at once. The count in progress is kept on
/// the device, so it survives closing the app.
class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});

  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  static const _draftKey = 'pharmacy_count_draft_v1';

  /// drugId -> units counted, in the order added.
  final Map<String, int> _counted = {};
  final _note = TextEditingController();
  bool _onlyDiffs = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        (m['counted'] as Map).forEach((k, v) => _counted['$k'] = (v as num).toInt());
        _note.text = m['note'] as String? ?? '';
      });
    } catch (_) {}
  }

  Future<void> _saveDraft() async {
    final prefs = await SharedPreferences.getInstance();
    if (_counted.isEmpty) {
      await prefs.remove(_draftKey);
    } else {
      await prefs.setString(_draftKey, jsonEncode({'counted': _counted, 'note': _note.text}));
    }
  }

  void _set(String drugId, int units) {
    setState(() => _counted[drugId] = units < 0 ? 0 : units);
    _saveDraft();
  }

  void _addPack(PharmacyDrug d) {
    final upp = d.unitsPerPack <= 0 ? 1 : d.unitsPerPack;
    _set(d.id, (_counted[d.id] ?? 0) + upp);
  }

  Future<bool> _onScan(PharmacyScan scan) async {
    final drug = await context.read<PharmacyProvider>().findDrugByCodes(scan.lookupCodes);
    if (!mounted) return false;
    if (drug == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(ph(context, 'unknown_barcode', args: {'code': scan.code}))));
      return true;
    }
    _addPack(drug);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(duration: const Duration(milliseconds: 900), content: Text('${drug.name}: ${_counted[drug.id]}')));
    return true;
  }

  Future<void> _edit(PharmacyDrug d) async {
    final upp = d.unitsPerPack <= 0 ? 1 : d.unitsPerPack;
    final now = _counted[d.id] ?? 0;
    final packs = TextEditingController(text: '${now ~/ upp}');
    final units = TextEditingController(text: '${now % upp}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(d.name),
        content: Row(children: [
          Expanded(
            child: TextField(
              controller: packs,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: const [PhNumberFormatter(decimal: false)],
              decoration: InputDecoration(labelText: ph(ctx, 'packs'), border: const OutlineInputBorder()),
            ),
          ),
          if (upp > 1) ...[
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: units,
                keyboardType: TextInputType.number,
                inputFormatters: const [PhNumberFormatter(decimal: false)],
                decoration: InputDecoration(labelText: d.unitName?.isNotEmpty == true ? d.unitName : ph(ctx, 'units'), border: const OutlineInputBorder()),
              ),
            ),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    if (ok != true) return;
    _set(d.id, (phParseInt(packs.text) ?? 0) * upp + (upp > 1 ? (phParseInt(units.text) ?? 0) : 0));
  }

  Future<void> _addBox(PharmacyProvider pharmacy) async {
    final box = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ph(ctx, 'count_add_box')),
        children: [for (final b in pharmacy.boxes) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, b), child: Text(b))],
      ),
    );
    if (box == null) return;
    setState(() {
      for (final d in pharmacy.drugs.where((d) => d.box == box)) {
        _counted.putIfAbsent(d.id, () => 0);
      }
    });
    _saveDraft();
  }

  Future<void> _apply(PharmacyProvider pharmacy, int diffs) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ph(ctx, 'count_apply')),
        content: Text(ph(ctx, 'count_apply_q', args: {'n': diffs})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'count_apply'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final before = pharmacy.pendingSyncCount;
      await pharmacy.submitCount(Map.of(_counted), note: _note.text.trim().isEmpty ? null : _note.text.trim());
      if (!mounted) return;
      final queued = pharmacy.pendingSyncCount > before;
      setState(() {
        _counted.clear();
        _note.clear();
      });
      await _saveDraft();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: queued ? Colors.orange.shade800 : Colors.green.shade700,
        content: Text(ph(context, queued ? 'count_queued' : 'count_done')),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.red.shade700, content: Text(phError(context, e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final byId = {for (final d in pharmacy.drugs) d.id: d};
    final lines = _counted.entries.where((e) => byId.containsKey(e.key)).toList().reversed.toList();
    double value(PharmacyDrug d, int units) => d.purchasePrice * units / (d.unitsPerPack <= 0 ? 1 : d.unitsPerPack);
    final diffs = lines.where((e) => e.value != byId[e.key]!.quantity).toList();
    final diffValue = diffs.fold<double>(0, (s, e) => s + value(byId[e.key]!, e.value - byId[e.key]!.quantity));
    final shown = _onlyDiffs ? diffs : lines;

    return Scaffold(
      appBar: AppBar(
        title: Text(ph(context, 'stock_count')),
        actions: [
          if (pharmacy.boxes.isNotEmpty) IconButton(tooltip: ph(context, 'count_add_box'), icon: const Icon(Icons.shelves), onPressed: () => _addBox(pharmacy)),
          if (_counted.isNotEmpty)
            IconButton(
              tooltip: ph(context, 'count_clear'),
              icon: const Icon(Icons.delete_sweep),
              onPressed: () {
                setState(_counted.clear);
                _saveDraft();
              },
            ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(children: [
            if (phCameraAvailable)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(ph(context, 'count_scan')),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    fullscreenDialog: true,
                    builder: (_) => PharmacyScannerPage(onScan: _onScan, title: ph(context, 'stock_count')),
                  )),
                ),
              ),
            if (phCameraAvailable) const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.search),
              label: Text(ph(context, 'search_catalog')),
              onPressed: () async {
                final d = await pickDrug(context);
                if (d != null) await _edit(d);
              },
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            FilterChip(label: Text(ph(context, 'count_only_diffs')), selected: _onlyDiffs, onSelected: (v) => setState(() => _onlyDiffs = v)),
            const Spacer(),
            Text(ph(context, 'count_summary', args: {'n': lines.length, 'd': diffs.length}), style: const TextStyle(fontSize: 12)),
          ]),
        ),
        Expanded(
          child: shown.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(ph(context, 'count_hint'), textAlign: TextAlign.center)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final e = shown[i];
                    final d = byId[e.key]!;
                    final diff = e.value - d.quantity;
                    return Card(
                      child: ListTile(
                        onTap: () => _edit(d),
                        title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${ph(context, 'count_system')}: ${phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName)}\n'
                            '${ph(context, 'count_counted')}: ${phStockText(context, e.value, d.unitsPerPack, unitName: d.unitName)}'),
                        isThreeLine: true,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                            diff == 0 ? '✓' : (diff > 0 ? '+$diff' : '$diff'),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: diff == 0 ? Colors.green : (diff < 0 ? Colors.red : Colors.orange.shade800)),
                          ),
                          IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => _addPack(d)),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        if (lines.isNotEmpty)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(controller: _note, onChanged: (_) => _saveDraft(), decoration: InputDecoration(isDense: true, labelText: ph(context, 'notes'), border: const OutlineInputBorder())),
                const SizedBox(height: 6),
                Text('${ph(context, 'count_diff_value')}: ${phMoney(context, diffValue)}',
                    style: TextStyle(fontWeight: FontWeight.bold, color: diffValue < 0 ? Colors.red.shade700 : Colors.green.shade800)),
                const SizedBox(height: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.fact_check),
                  label: Text(ph(context, 'count_apply')),
                  onPressed: _busy ? null : () => _apply(pharmacy, diffs.length),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
