import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/l10n_provider.dart';

class LabCalculatorsTab extends StatefulWidget {
  const LabCalculatorsTab({super.key});

  @override
  State<LabCalculatorsTab> createState() => _LabCalculatorsTabState();
}

class _LabCalculatorsTabState extends State<LabCalculatorsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = Provider.of<L10nProvider>(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildLDLCaculator(l10n),
        const SizedBox(height: 16),
        _buildGlobulinCalculator(l10n),
        const SizedBox(height: 16),
        _buildBilirubinCalculator(l10n),
        const SizedBox(height: 16),
        _buildEGFRCalculator(l10n),
      ],
    );
  }

  Widget _buildLDLCaculator(L10nProvider l10n) {
    final cholCtrl = TextEditingController();
    final hdlCtrl = TextEditingController();
    final trigCtrl = TextEditingController();
    String result = '';

    return StatefulBuilder(
      builder: (context, setState) {
        void calc() {
          final chol = double.tryParse(cholCtrl.text);
          final hdl = double.tryParse(hdlCtrl.text);
          final trig = double.tryParse(trigCtrl.text);
          if (chol != null && hdl != null && trig != null) {
            setState(() => result = (chol - hdl - (trig / 5)).toStringAsFixed(2));
          }
        }

        return _buildCalcCard(
          l10n.translate('calc_ldl'),
          [
            _buildCalcField(l10n.translate('calc_total_chol'), cholCtrl, calc),
            _buildCalcField(l10n.translate('calc_hdl'), hdlCtrl, calc),
            _buildCalcField(l10n.translate('calc_trig'), trigCtrl, calc),
          ],
          result,
          'mg/dL',
          l10n,
        );
      }
    );
  }

  Widget _buildGlobulinCalculator(L10nProvider l10n) {
    final tpCtrl = TextEditingController();
    final albCtrl = TextEditingController();
    String result = '';

    return StatefulBuilder(
      builder: (context, setState) {
        void calc() {
          final tp = double.tryParse(tpCtrl.text);
          final alb = double.tryParse(albCtrl.text);
          if (tp != null && alb != null) {
            setState(() => result = (tp - alb).toStringAsFixed(2));
          }
        }

        return _buildCalcCard(
          l10n.translate('calc_globulin'),
          [
            _buildCalcField(l10n.translate('calc_total_prot'), tpCtrl, calc),
            _buildCalcField(l10n.translate('calc_albumin'), albCtrl, calc),
          ],
          result,
          'g/dL',
          l10n,
        );
      }
    );
  }

  Widget _buildBilirubinCalculator(L10nProvider l10n) {
    final totalCtrl = TextEditingController();
    final directCtrl = TextEditingController();
    String result = '';

    return StatefulBuilder(
      builder: (context, setState) {
        void calc() {
          final total = double.tryParse(totalCtrl.text);
          final direct = double.tryParse(directCtrl.text);
          if (total != null && direct != null) {
            setState(() => result = (total - direct).toStringAsFixed(2));
          }
        }

        return _buildCalcCard(
          l10n.translate('calc_indir_bili'),
          [
            _buildCalcField(l10n.translate('calc_total_bili'), totalCtrl, calc),
            _buildCalcField(l10n.translate('calc_direct_bili'), directCtrl, calc),
          ],
          result,
          'mg/dL',
          l10n,
        );
      }
    );
  }

  Widget _buildEGFRCalculator(L10nProvider l10n) {
    final ageCtrl = TextEditingController();
    final weightCtrl = TextEditingController();
    final creatCtrl = TextEditingController();
    String sex = 'Male';
    String result = '';

    return StatefulBuilder(
      builder: (context, setState) {
        void calc() {
          final age = double.tryParse(ageCtrl.text);
          final weight = double.tryParse(weightCtrl.text);
          final creat = double.tryParse(creatCtrl.text);
          if (age != null && weight != null && creat != null && creat > 0) {
            double res = ((140 - age) * weight) / (72 * creat);
            if (sex == 'Female') res *= 0.85;
            setState(() => result = res.toStringAsFixed(2));
          }
        }

        return _buildCalcCard(
          l10n.translate('calc_egfr'),
          [
            Row(
              children: [
                Expanded(child: _buildCalcField(l10n.translate('calc_age'), ageCtrl, calc)),
                const SizedBox(width: 16),
                Expanded(child: _buildCalcField(l10n.translate('calc_weight'), weightCtrl, calc)),
              ],
            ),
            const SizedBox(height: 12),
            _buildCalcField(l10n.translate('calc_serum_creat'), creatCtrl, calc),
            const SizedBox(height: 12),
            DropdownButton<String>(
              value: sex,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: 'Male', child: Text(l10n.translate('desc_male'))),
                DropdownMenuItem(value: 'Female', child: Text(l10n.translate('desc_female'))),
              ],
              onChanged: (val) {
                setState(() => sex = val!);
                calc();
              },
            ),
          ],
          result,
          'mL/min',
          l10n,
        );
      }
    );
  }

  Widget _buildCalcCard(String title, List<Widget> fields, String result, String unit, L10nProvider l10n) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 16),
            ...fields,
            if (result.isNotEmpty) ...[
              const Divider(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                   Text(l10n.translate('calc_result_label'), style: const TextStyle(fontWeight: FontWeight.bold)),
                   Text('$result $unit', style: const TextStyle(fontSize: 18, color: Colors.indigo, fontWeight: FontWeight.bold)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCalcField(String label, TextEditingController ctrl, VoidCallback onChanged) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
      onChanged: (_) => onChanged(),
    );
  }
}
