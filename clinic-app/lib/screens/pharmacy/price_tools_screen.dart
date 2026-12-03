import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'ph_strings.dart';

/// Changes many selling prices at once: by a percentage, or by how much the dollar moved
/// (the usual case in Iraq, where most medicine is bought in dollars).
class PriceToolsScreen extends StatefulWidget {
  const PriceToolsScreen({super.key});

  @override
  State<PriceToolsScreen> createState() => _PriceToolsScreenState();
}

class _PriceToolsScreenState extends State<PriceToolsScreen> {
  /// 'percent' or 'rate'.
  String _mode = 'percent';
  final _percent = TextEditingController();
  final _oldRate = TextEditingController();
  final _newRate = TextEditingController();
  /// 'all', 'category', 'supplier', 'manufacturer'.
  String _scope = 'all';
  String? _scopeValue;
  int _roundTo = 250;
  bool _stockedOnly = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = context.read<PharmacyProvider>();
    if (p.usdRate != null) _oldRate.text = p.usdRate!.toStringAsFixed(0);
    p.fetchSettings().then((_) {
      if (mounted && _oldRate.text.isEmpty && p.usdRate != null) setState(() => _oldRate.text = p.usdRate!.toStringAsFixed(0));
    }).catchError((_) => <String, String>{});
  }

  @override
  void dispose() {
    for (final c in [_percent, _oldRate, _newRate]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _pct {
    if (_mode == 'percent') return phParseNum(_percent.text);
    final o = phParseNum(_oldRate.text), n = phParseNum(_newRate.text);
    if (o == null || n == null || o <= 0 || n <= 0) return null;
    return (n / o - 1) * 100;
  }

  List<PharmacyDrug> _targets(PharmacyProvider p) => p.drugs.where((d) {
        if (_stockedOnly && d.quantity <= 0) return false;
        if (d.sellingPrice <= 0) return false;
        return switch (_scope) {
          'category' => d.category == _scopeValue,
          'supplier' => d.supplierId == _scopeValue,
          'manufacturer' => d.manufacturer == _scopeValue,
          _ => true,
        };
      }).toList();

  double _apply(double v, double pct) {
    final r = v * (1 + pct / 100);
    return _roundTo > 0 ? (r / _roundTo).ceil() * _roundTo.toDouble() : (r * 100).round() / 100;
  }

  Future<void> _run(PharmacyProvider p, List<PharmacyDrug> targets, double pct) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ph(ctx, 'price_tools')),
        content: Text(ph(ctx, 'reprice_q', args: {'n': targets.length, 'pct': pct.toStringAsFixed(1)})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'apply'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await p.reprice(targets.map((d) => d.id).toList(), pct, roundTo: _roundTo);
      if (_mode == 'rate') {
        // The new rate becomes the pharmacy's rate, for receiving in dollars too.
        await p.saveSettings({'usd_rate': phParseNum(_newRate.text)!.toStringAsFixed(0)}).catchError((_) {});
        _oldRate.text = _newRate.text;
        _newRate.clear();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.green.shade700, content: Text(ph(context, 'reprice_done', args: {'n': targets.length}))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.red.shade700, content: Text(phError(context, e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PharmacyProvider>();
    final targets = _targets(p);
    final pct = _pct;
    final options = switch (_scope) {
      'category' => p.drugs.map((d) => d.category).toSet().toList(),
      'manufacturer' => p.drugs.map((d) => d.manufacturer).whereType<String>().where((m) => m.isNotEmpty).toSet().toList(),
      'supplier' => p.suppliers.map((s) => s.id).toList(),
      _ => <String>[],
    }..sort();
    InputDecoration deco(String label, {String? suffix}) => InputDecoration(labelText: label, suffixText: suffix, border: const OutlineInputBorder(), isDense: true);

    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'price_tools'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'percent', icon: const Icon(Icons.percent), label: Text(ph(context, 'by_percent'))),
            ButtonSegment(value: 'rate', icon: const Icon(Icons.currency_exchange), label: Text(ph(context, 'by_usd_rate'))),
          ],
          selected: {_mode},
          onSelectionChanged: (v) => setState(() => _mode = v.first),
        ),
        const SizedBox(height: 12),
        if (_mode == 'percent')
          TextField(
            controller: _percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: deco(ph(context, 'percent_change'), suffix: '%').copyWith(helperText: ph(context, 'percent_hint')),
            onChanged: (_) => setState(() {}),
          )
        else
          Row(children: [
            Expanded(child: TextField(controller: _oldRate, keyboardType: TextInputType.number, inputFormatters: const [PhNumberFormatter()], decoration: deco(ph(context, 'old_rate')), onChanged: (_) => setState(() {}))),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward)),
            Expanded(child: TextField(controller: _newRate, keyboardType: TextInputType.number, inputFormatters: const [PhNumberFormatter()], decoration: deco(ph(context, 'new_rate')), onChanged: (_) => setState(() {}))),
          ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _scope,
          decoration: deco(ph(context, 'apply_to')),
          items: [
            for (final k in const ['all', 'category', 'supplier', 'manufacturer']) DropdownMenuItem(value: k, child: Text(ph(context, 'scope_$k'))),
          ],
          onChanged: (v) => setState(() {
            _scope = v ?? 'all';
            _scopeValue = null;
          }),
        ),
        if (_scope != 'all') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _scopeValue,
            isExpanded: true,
            decoration: deco(ph(context, 'scope_$_scope')),
            items: [
              for (final o in options)
                DropdownMenuItem(
                  value: o,
                  child: Text(_scope == 'supplier' ? (p.suppliers.where((s) => s.id == o).firstOrNull?.name ?? o) : (_scope == 'category' ? phCat(context, o) : o), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _scopeValue = v),
          ),
        ],
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(ph(context, 'stocked_only')), value: _stockedOnly, onChanged: (v) => setState(() => _stockedOnly = v)),
        Text(ph(context, 'set_rounding')),
        Wrap(spacing: 6, children: [
          for (final v in const [0, 50, 100, 250, 500, 1000])
            ChoiceChip(label: Text(v == 0 ? ph(context, 'no_rounding') : phMoney(context, v)), selected: _roundTo == v, onSelected: (_) => setState(() => _roundTo = v)),
        ]),
        const Divider(height: 24),
        Text(
          pct == null ? ph(context, 'reprice_enter') : ph(context, 'reprice_preview', args: {'n': targets.length, 'pct': pct.toStringAsFixed(1)}),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (pct != null)
          for (final d in targets.take(8))
            ListTile(
              dense: true,
              title: Text(d.name),
              trailing: Text('${phMoney(context, d.sellingPrice)} → ${phMoney(context, _apply(d.sellingPrice, pct))}'),
            ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.price_change),
          label: Text(ph(context, 'apply')),
          onPressed: _busy || pct == null || pct == 0 || targets.isEmpty || (_scope != 'all' && _scopeValue == null) ? null : () => _run(p, targets, pct),
        ),
      ]),
    );
  }
}
