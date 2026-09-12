import 'package:flutter/material.dart';

class MedicalAssessmentScreen extends StatefulWidget {
  final String patientId;
  const MedicalAssessmentScreen({super.key, required this.patientId});

  @override
  State<MedicalAssessmentScreen> createState() => _MedicalAssessmentScreenState();
}

class _MedicalAssessmentScreenState extends State<MedicalAssessmentScreen> {
  bool _usesRoaccutane = false;
  bool _isPregnantOrBreastfeeding = false;
  bool _hasColdSores = false;
  bool _hasLidocaineAllergy = false;
  bool _hasPermanentFiller = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Medical Assessment (التقييم الطبي)', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.teal.shade50, Colors.white],
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 24),
              _buildAssessmentCard(),
              const SizedBox(height: 32),
              _buildActionButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Clinical Screening',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.teal),
        ),
        Text(
          'Please verify the patient data for cosmetic safety.',
          style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _buildAssessmentCard() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            _buildRoaccutaneItem(),
            const Divider(),
            _buildCheckboxItem(
              title: 'Pregnancy & Breastfeeding (الحمل والرضاعة)',
              subtitle: 'Commonly contraindicates Botox & certain Lasers.',
              value: _isPregnantOrBreastfeeding,
              onChanged: (val) => setState(() => _isPregnantOrBreastfeeding = val!),
            ),
            const Divider(),
            _buildCheckboxItem(
              title: "Cold Sores / Herpes (الهربس الفموي)",
              subtitle: "Lip injections must be postponed.",
              value: _hasColdSores,
              onChanged: (val) => setState(() => _hasColdSores = val!),
            ),
             const Divider(),
            _buildCheckboxItem(
              title: "Lidocaine / Anesthesia Allergy (حساسية التخدير)",
              subtitle: "Important for Fillers & Skin Care procedures.",
              value: _hasLidocaineAllergy,
              onChanged: (val) => setState(() => _hasLidocaineAllergy = val!),
            ),
             const Divider(),
            _buildCheckboxItem(
              title: "Permanent Filler (فيلر دائم قديم)",
              subtitle: "Usually blocks new filler injections (common in Iraq).",
              value: _hasPermanentFiller,
              onChanged: (val) => setState(() => _hasPermanentFiller = val!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoaccutaneItem() {
    return Column(
      children: [
        CheckboxListTile(
          title: const Text(
            'Roaccutane / Isotretinoin (دواء الرواكيوتان)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: const Text('Affects skin healing and thinning.'),
          value: _usesRoaccutane,
          activeColor: Colors.red,
          onChanged: (val) => setState(() => _usesRoaccutane = val!),
        ),
        if (_usesRoaccutane)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'WARNING: Laser and peeling are forbidden until 6 months after stopping Roaccutane.',
                    style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCheckboxItem({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool?> onChanged,
  }) {
    return CheckboxListTile(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(subtitle),
      value: value,
      activeColor: Colors.teal,
      onChanged: onChanged,
    );
  }

  Widget _buildActionButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: () {
          // In a real app, save this to Patient model or a specialized screening log
          Navigator.pop(context, {
            'roaccutane': _usesRoaccutane,
            'pregnant': _isPregnantOrBreastfeeding,
            'coldSores': _hasColdSores,
            'lidocaine': _hasLidocaineAllergy,
            'permanentFiller': _hasPermanentFiller,
          });
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.teal,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 4,
        ),
        child: const Text('SAVE ASSESSMENT', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
