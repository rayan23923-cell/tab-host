import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/patient.dart';
import '../providers/patient_provider.dart';
import '../providers/cost_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/treatment_plan.dart';
import '../models/cost.dart';
import '../models/patient_anamnesis.dart';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc;
import '../widgets/dental_chart_widget.dart';
import '../utils/pdf_utils.dart';

class PatientReportScreen extends StatefulWidget {
  final String patientId;

  const PatientReportScreen({super.key, required this.patientId});

  @override
  State<PatientReportScreen> createState() => _PatientReportScreenState();
}

class _PatientReportScreenState extends State<PatientReportScreen> {
  bool includeBasicInfo = true;
  bool includeMedicalAnamnesis = true;
  bool includeTreatmentPlans = true;
  bool includeCostsPayments = true;
  bool includePrescription = true;
  bool includeRadiographs = false;
  bool includeDentalChart = false;
  bool includeImages = false;
  bool includeLogo = true;
  bool includeHeader = true;
  bool includeFooter = true;
  bool includeSignature = true;
  
  final GlobalKey _adultChartKey = GlobalKey();
  final GlobalKey _childChartKey = GlobalKey();
  PdfPageFormat selectedFormat = PdfPageFormat.a4;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      includeBasicInfo = prefs.getBool('report_includeBasicInfo') ?? true;
      includeMedicalAnamnesis = prefs.getBool('report_includeMedicalAnamnesis') ?? true;
      includeTreatmentPlans = prefs.getBool('report_includeTreatmentPlans') ?? true;
      includeCostsPayments = prefs.getBool('report_includeCostsPayments') ?? true;
      includePrescription = prefs.getBool('report_includePrescription') ?? true;
      includeDentalChart = prefs.getBool('report_includeDentalChart') ?? false;
      includeImages = prefs.getBool('report_includeImages') ?? false;
      includeRadiographs = prefs.getBool('report_includeRadiographs') ?? false;
      includeLogo = prefs.getBool('report_includeLogo') ?? true;
      includeHeader = prefs.getBool('report_includeHeader') ?? true;
      includeFooter = prefs.getBool('report_includeFooter') ?? true;
      includeSignature = prefs.getBool('report_includeSignature') ?? true;
      final formatIndex = prefs.getInt('report_selectedFormat') ?? 0;
      selectedFormat = formatIndex == 0 ? PdfPageFormat.a4 : PdfPageFormat.a5;
    });
  }

  Future<void> _savePreference(String key, dynamic value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) {
      await prefs.setBool('report_$key', value);
    } else if (value is int) {
      await prefs.setInt('report_$key', value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patientProvider = context.watch<PatientProvider>();
    final patient = patientProvider.getPatientById(widget.patientId);
    final l10n = context.watch<L10nProvider>();

    if (patient == null) {
      return const Scaffold(body: Center(child: Text('Patient not found')));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('report_settings') ?? 'Report Settings'),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader(context, l10n.translate('report_sections') ?? 'Report Sections'),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.4,
              children: [
                _buildSectionCard(l10n.translate('basic_info') ?? 'Basic Info', Icons.person, includeBasicInfo, (v) => setState(() { includeBasicInfo = v; _savePreference('includeBasicInfo', v); }), Colors.blue),
                _buildSectionCard(l10n.translate('medical_anamnesis') ?? 'Health Info', Icons.medical_services, includeMedicalAnamnesis, (v) => setState(() { includeMedicalAnamnesis = v; _savePreference('includeMedicalAnamnesis', v); }), Colors.orange),
                _buildSectionCard(l10n.translate('treatment_plans') ?? 'Treatments', Icons.assignment, includeTreatmentPlans, (v) => setState(() { includeTreatmentPlans = v; _savePreference('includeTreatmentPlans', v); }), Colors.green),
                _buildSectionCard(l10n.translate('costs_payments') ?? 'Finance', Icons.payments, includeCostsPayments, (v) => setState(() { includeCostsPayments = v; _savePreference('includeCostsPayments', v); }), Colors.purple),
                _buildSectionCard(l10n.translate('prescriptions') ?? 'Prescriptions', Icons.medication, includePrescription, (v) => setState(() { includePrescription = v; _savePreference('includePrescription', v); }), Colors.red),
                _buildSectionCard(l10n.translate('dental_chart') ?? 'Dental Chart', Icons.health_and_safety, includeDentalChart, (v) => setState(() { includeDentalChart = v; _savePreference('includeDentalChart', v); }), Colors.teal),
                _buildSectionCard(l10n.translate('photos') ?? 'Photos', Icons.camera_alt, includeImages, (v) => setState(() { includeImages = v; _savePreference('includeImages', v); }), Colors.indigo),
                _buildSectionCard(l10n.translate('radiographs') ?? 'Radiographs', Icons.settings_overscan, includeRadiographs, (v) => setState(() { includeRadiographs = v; _savePreference('includeRadiographs', v); }), Colors.brown),
              ],
            ),
            const SizedBox(height: 24),
            _buildSectionHeader(context, l10n.translate('branding_options') ?? 'Branding Options'),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.4,
              children: [
                _buildSectionCard(l10n.translate('show_logo') ?? 'Show Logo', Icons.image, includeLogo, (v) => setState(() { includeLogo = v; _savePreference('includeLogo', v); }), Colors.indigo),
                _buildSectionCard(l10n.translate('show_header') ?? 'Show Header', Icons.vertical_align_top, includeHeader, (v) => setState(() { includeHeader = v; _savePreference('includeHeader', v); }), Colors.cyan),
                _buildSectionCard(l10n.translate('show_footer') ?? 'Show Footer', Icons.vertical_align_bottom, includeFooter, (v) => setState(() { includeFooter = v; _savePreference('includeFooter', v); }), Colors.blueGrey),
                _buildSectionCard(l10n.translate('show_signature') ?? 'Show Signature', Icons.gesture, includeSignature, (v) => setState(() { includeSignature = v; _savePreference('includeSignature', v); }), Colors.deepPurple),
              ],
            ),
            
            if (includeDentalChart) ...[
              const SizedBox(height: 24),
              _buildSectionHeader(context, l10n.translate('dental_chart_preview') ?? 'Dental Chart Preview'),
              const SizedBox(height: 12),
              
              // Permanent Chart Area
              const Text('Permanent Chart', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Container(
                height: 300, 
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white,
                ),
                child: RepaintBoundary(
                  key: _adultChartKey,
                  child: FittedBox(
                    child: Container(
                      color: Colors.white,
                      width: 1200,
                      height: 800,
                      padding: const EdgeInsets.all(40),
                      child: DentalChartWidget(
                        dentalChart: patient.dentalChart,
                        dentalSurfaces: patient.dentalSurfaces,
                        surfaceStatuses: patient.surfaceStatuses,
                        teethWithRadiographs: patient.radiographTags.values.expand((e) => e).toSet(),
                        primaryTeeth: patient.primaryTeeth,
                        toothDoctors: patient.toothDoctors,
                        treatmentPlans: patient.treatmentPlans,
                        onToothTap: (id, status) {},
                        onSurfaceTap: (id, surface) {},
                        onRadiographTap: (id) {},
                        isStatic: true,
                        forceView: 'permanent',
                      ),
                    ),
                  ),
                ),
              ),
              
              const SizedBox(height: 16),
              
              // Primary Chart Area
              const Text('Primary Chart', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Container(
                height: 300, 
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white,
                ),
                child: RepaintBoundary(
                  key: _childChartKey,
                  child: FittedBox(
                    child: Container(
                      color: Colors.white,
                      width: 1200,
                      height: 800,
                      padding: const EdgeInsets.all(40),
                      child: DentalChartWidget(
                        dentalChart: patient.dentalChart,
                        dentalSurfaces: patient.dentalSurfaces,
                        surfaceStatuses: patient.surfaceStatuses,
                        teethWithRadiographs: patient.radiographTags.values.expand((e) => e).toSet(),
                        primaryTeeth: patient.primaryTeeth,
                        toothDoctors: patient.toothDoctors,
                        treatmentPlans: patient.treatmentPlans,
                        onToothTap: (id, status) {},
                        onSurfaceTap: (id, surface) {},
                        onRadiographTap: (id) {},
                        isStatic: true,
                        forceView: 'primary',
                      ),
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 24),
            _buildSectionHeader(context, l10n.translate('pdf_settings') ?? 'PDF Settings'),
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.description_outlined, color: Colors.grey),
                    const SizedBox(width: 12),
                    Text(l10n.translate('paper_size') ?? 'Paper Size', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    _buildFormatRadio('A4', PdfPageFormat.a4),
                    _buildFormatRadio('A5', PdfPageFormat.a5),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 40),
            _buildActionButtons(patient, l10n),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.primary.withOpacity(0.8),
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildSectionCard(String title, IconData icon, bool isSelected, Function(bool) onTap, Color color) {
    return Card(
      elevation: isSelected ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: isSelected ? BorderSide(color: color, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        onTap: () => onTap(!isSelected),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: isSelected ? color.withOpacity(0.05) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: isSelected ? color : Colors.grey, size: 32),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? color : Colors.black87,
                  fontSize: 13,
                ),
              ),
              if (isSelected) ...[
                const SizedBox(height: 4),
                Icon(Icons.check_circle, color: color, size: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(Patient patient, L10nProvider l10n) {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => _generatePdf(patient),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('PDF'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _printThermalSummary(patient),
            icon: const Icon(Icons.receipt),
            label: const Text('Thermal'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        CircleAvatar(
          radius: 26,
          backgroundColor: Colors.green.shade50,
          child: IconButton(
            icon: const Icon(Icons.share, color: Colors.green),
            onPressed: () => _sharePdf(patient),
          ),
        ),
      ],
    );
  }

  Widget _buildFormatRadio(String label, PdfPageFormat format) {
    return Row(
      children: [
        Radio<PdfPageFormat>(
          value: format,
          groupValue: selectedFormat,
          onChanged: (value) {
            if (value != null) {
              setState(() {
                selectedFormat = value;
                _savePreference('selectedFormat', value == PdfPageFormat.a4 ? 0 : 1);
              });
            }
          },
        ),
        Text(label),
      ],
    );
  }

  Future<void> _generatePdf(Patient patient) async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );
      
      final doc = await _buildPdfDocument(patient);
      Navigator.of(context).pop(); // Close loading dialog
      
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => doc.save(),
        name: 'Report_${patient.id.isNotEmpty ? PdfUtils.safeGetEnd(patient.id, 8) : DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      Navigator.of(context).pop(); // Close loading dialog if still open
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error generating PDF: $e')),
      );
    }
  }

  Future<void> _sharePdf(Patient patient) async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );
      
      final pdf = await _buildPdfDocument(patient);
      Navigator.of(context).pop(); // Close loading dialog
      
      await Printing.sharePdf(bytes: await pdf.save(), filename: 'report_${patient.name}.pdf');
    } catch (e) {
      Navigator.of(context).pop(); // Close loading dialog if still open
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error sharing PDF: $e')),
      );
    }
  }

  Future<pw.Document> _buildPdfDocument(Patient patient) async {
    final costProvider = context.read<CostProvider>();
    final l10n = context.read<L10nProvider>();
    final currency = l10n.currencySymbol;
    
    final double totalCost = costProvider.getTotalAmountForPatient(patient.id);
    final double totalPaid = costProvider.getPaidAmountForPatient(patient.id);
    final double balance = costProvider.getRemainingAmountForPatient(patient.id);
    final List<Cost> patientCosts = costProvider.getCostsForPatient(patient.id);

    final theme = await PdfUtils.getPdfTheme();
    
    Uint8List? adultChartBytes;
    Uint8List? childChartBytes;

    if (includeDentalChart) {
      // Capture Adult Chart
      if (_adultChartKey.currentContext != null) {
        try {
          await Future.delayed(const Duration(milliseconds: 100));
          RenderRepaintBoundary boundary = _adultChartKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
          if (!boundary.debugNeedsPaint) {
            ui.Image image = await boundary.toImage(pixelRatio: 3.0);
            ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
            adultChartBytes = byteData?.buffer.asUint8List();
          }
        } catch (e) { debugPrint('Error adult chart: $e'); }
      }
      
      // Capture Child Chart
      if (_childChartKey.currentContext != null) {
        try {
          await Future.delayed(const Duration(milliseconds: 100));
          RenderRepaintBoundary boundary = _childChartKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
          if (!boundary.debugNeedsPaint) {
            ui.Image image = await boundary.toImage(pixelRatio: 3.0);
            ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
            childChartBytes = byteData?.buffer.asUint8List();
          }
        } catch (e) { debugPrint('Error child chart: $e'); }
      }
    }

    final clinic = context.read<ClinicProvider>();
    final pw.MemoryImage? sigImage = clinic.signaturePath != null && File(clinic.signaturePath!).existsSync()
        ? pw.MemoryImage(File(clinic.signaturePath!).readAsBytesSync()) 
        : null;

    final pw.MemoryImage? logoImage = clinic.logoPath != null && File(clinic.logoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.logoPath!).readAsBytesSync())
        : null;

    final pw.MemoryImage? headerLogo = clinic.headerLogoPath != null && File(clinic.headerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.headerLogoPath!).readAsBytesSync())
        : null;

    final pw.MemoryImage? footerLogo = clinic.footerLogoPath != null && File(clinic.footerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.footerLogoPath!).readAsBytesSync())
        : null;

    final pdf = pw.Document();

    final bool isArabic = l10n.isArabic;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: selectedFormat,
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container (see its doc comment) — pairing that with an rtl page direction here
        // double-reverses the text, which is what made Arabic PDFs render backwards.
        textDirection: pw.TextDirection.ltr,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context context) => includeHeader ? pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (includeLogo && headerLogo != null) pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 15),
              child: pw.Image(headerLogo, width: double.infinity, height: selectedFormat == PdfPageFormat.a4 ? 60 : 45, fit: pw.BoxFit.contain, alignment: pw.Alignment.center),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(PdfUtils.reshape(clinic.name), style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                if (clinic.address.isNotEmpty) pw.Text(PdfUtils.reshape(clinic.address), style: const pw.TextStyle(fontSize: 10)),
                pw.Text(PdfUtils.reshape('Phone: ${clinic.phone} | Email: ${clinic.email}'), style: const pw.TextStyle(fontSize: 10)),
                pw.SizedBox(height: 10),
                pw.Text(PdfUtils.reshape('PATIENT REPORT'), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                pw.Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
            pw.Divider(thickness: 2, color: PdfColors.blue900),
            pw.SizedBox(height: 10),
          ],
        ) : pw.SizedBox(),
        footer: (pw.Context context) => pw.Column(
          children: [
            if (includeFooter) ...[
              if (includeLogo && footerLogo != null) pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 5),
                child: pw.Image(footerLogo, width: double.infinity, height: selectedFormat == PdfPageFormat.a4 ? 40 : 30, fit: pw.BoxFit.contain, alignment: pw.Alignment.center),
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  if (clinic.facebook.isNotEmpty) _socialIcon(clinic.facebook, isArabic),
                  if (clinic.instagram.isNotEmpty) _socialIcon(clinic.instagram, isArabic),
                  if (clinic.whatsapp.isNotEmpty) _socialIcon(clinic.whatsapp, isArabic),
                  if (clinic.website.isNotEmpty) _socialIcon(clinic.website, isArabic),
                ],
              ),
            ],
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (includeSignature && sigImage != null)
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Signature:', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey)),
                      pw.Container(height: 30, child: pw.Image(sigImage)),
                    ],
                  ),
                pw.Text('Page ${context.pageNumber} of ${context.pagesCount}', style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          ],
        ),
        build: (pw.Context pwContext) {
          return [
            if (includeBasicInfo) _buildBasicInfo(pwContext, patient),

            if (adultChartBytes != null) ...[
              pw.NewPage(),
              pw.SizedBox(height: 10),
              pw.Header(level: 1, text: 'Permanent Dental Chart'),
              pw.SizedBox(
                width: double.infinity,
                height: (selectedFormat.height - 250), // Substantial height
                child: pw.Image(pw.MemoryImage(adultChartBytes!), fit: pw.BoxFit.contain),
              ),
              pw.SizedBox(height: 5),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                   _pwLegendItem('Healthy', PdfColors.green),
                   _pwLegendItem('Decayed', PdfColors.red),
                   _pwLegendItem('Filled', PdfColors.blue),
                   _pwLegendItem('Missing', PdfColors.grey),
                   _pwLegendItem('Root Canal', PdfColors.brown),
                ],
              )
            ],

            if (childChartBytes != null) ...[
              pw.NewPage(),
              pw.SizedBox(height: 10),
              pw.Header(level: 1, text: 'Primary Dental Chart'),
              pw.SizedBox(
                width: double.infinity,
                height: (selectedFormat.height - 250), // Substantial height
                child: pw.Image(pw.MemoryImage(childChartBytes!), fit: pw.BoxFit.contain),
              ),
              pw.SizedBox(height: 5),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                   _pwLegendItem('Healthy', PdfColors.green),
                   _pwLegendItem('Decayed', PdfColors.red),
                   _pwLegendItem('Filled', PdfColors.blue),
                   _pwLegendItem('Missing', PdfColors.grey),
                   _pwLegendItem('Root Canal', PdfColors.brown),
                ],
              )
            ],

            if (includeMedicalAnamnesis) ...[
              pw.SizedBox(height: 20),
              pw.Header(level: 1, text: PdfUtils.reshape('Medical History')),
              pw.Bullet(text: PdfUtils.reshape('History: ${patient.medicalHistory}')),
              pw.Bullet(text: PdfUtils.reshape('Allergies: ${patient.allergies}')),
              if (patient.anamnesis.isNotEmpty)
                pw.Bullet(text: PdfUtils.reshape('Conditions: ${patient.anamnesis.map((a) => a.conditionName).join(', ')}')),
            ],

            if (includeTreatmentPlans && patient.treatmentPlans.isNotEmpty) ...[
              pw.SizedBox(height: 20),
              pw.Header(level: 1, text: 'Treatments'),
              pw.Table.fromTextArray(
                context: pwContext,
                headers: ['Date', 'Treatment', 'Teeth', 'Total', 'Paid', 'Remaining', 'Status'],
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
                cellStyle: const pw.TextStyle(fontSize: 8),
                cellAlignment: pw.Alignment.centerLeft,
                data: patient.treatmentPlans.map((plan) {
                  final remaining = plan.totalCost - plan.totalPaid;
                  final status = remaining <= 0 ? '✓ Paid' : remaining >= plan.totalCost ? 'Unpaid' : 'Partial';
                  return [
                    plan.date == null ? '-' : DateFormat('yyyy-MM-dd').format(plan.date),
                    PdfUtils.reshape(plan.type),
                    plan.toothIds.isEmpty ? '-' : plan.toothIds.join(','),
                    '$currency ${plan.totalCost.toStringAsFixed(0)}',
                    '$currency ${plan.totalPaid.toStringAsFixed(0)}',
                    '$currency ${remaining.toStringAsFixed(0)}',
                    status,
                  ];
                }).toList(),
              ),
            ],

            if (includeCostsPayments) ...[
              pw.SizedBox(height: 20),
              pw.Header(level: 1, text: 'Financial Summary'),
              _pwDetailRow('Total:', '$currency $totalCost'),
              _pwDetailRow('Paid:', '$currency $totalPaid'),
              _pwDetailRow('Balance:', '$currency $balance'),
            ],

            if (includeImages && patient.imagePaths.isNotEmpty) ...[
               pw.NewPage(),
               pw.Header(level: 1, text: 'Photos'),
               pw.SizedBox(height: 10),
               pw.Table(
                 children: _buildImageRows(
                   patient.imagePaths
                     .where((path) => path.toLowerCase().endsWith('.jpg') || path.toLowerCase().endsWith('.jpeg') || path.toLowerCase().endsWith('.png'))
                     .take(6)
                     .toList(),
                   selectedFormat == PdfPageFormat.a4 ? 140 : 110, // Dynamic image size
                 ),
               ),
            ],

            if (includeRadiographs && patient.radiographPaths.isNotEmpty) ...[
               pw.NewPage(),
               pw.Header(level: 1, text: 'Radiographs'),
               pw.SizedBox(height: 10),
               pw.Table(
                 children: _buildImageRows(
                   patient.radiographPaths
                     .where((path) => path.toLowerCase().endsWith('.jpg') || path.toLowerCase().endsWith('.jpeg') || path.toLowerCase().endsWith('.png'))
                     .take(6)
                     .toList(),
                   selectedFormat == PdfPageFormat.a4 ? 140 : 110, // Dynamic image size
                 ),
               ),
            ],
          ];
        },
      ),
    );

    return pdf;
  }

  pw.Widget _pwImageWidget(String path, double size) {
    final file = File(path);
    if (!file.existsSync()) return pw.Container();
    return pw.Container(
      width: size, height: size,
      decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
      child: pw.Image(pw.MemoryImage(file.readAsBytesSync()), fit: pw.BoxFit.contain),
    );
  }

  List<pw.TableRow> _buildImageRows(List<String> imagePaths, double size) {
    final rows = <pw.TableRow>[];
    for (int i = 0; i < imagePaths.length; i += 3) {
      final rowImages = <pw.Widget>[];
      for (int j = 0; j < 3; j++) {
        if (i + j < imagePaths.length) {
          rowImages.add(_pwImageWidget(imagePaths[i + j], size));
        } else {
          rowImages.add(pw.Container(width: size, height: size));
        }
      }
      rows.add(pw.TableRow(children: rowImages));
    }
    return rows;
  }

  pw.Widget _pwLegendItem(String label, PdfColor color) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4),
      child: pw.Row(
        children: [
          pw.Container(width: 8, height: 8, color: color),
          pw.SizedBox(width: 4),
          pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
    );
  }

  pw.Widget _pwDetailRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        children: [
          pw.SizedBox(width: 100, child: pw.Text(label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
          pw.Text(value),
        ],
      ),
    );
  }

  pw.Widget _socialIcon(String data, bool isArabic) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10),
      child: pw.Text(PdfUtils.reshape(data, reverse: isArabic), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
    );
  }

  Future<void> _printThermalSummary(Patient patient) async {
    final printerProvider = context.read<PrinterProvider>();
    final l10n = context.read<L10nProvider>();
    final clinic = context.read<ClinicProvider>();
    
    if (!printerProvider.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Connect printer first')));
      return;
    }

    final costProvider = context.read<CostProvider>();
    final totalCost = costProvider.getTotalAmountForPatient(patient.id);
    final totalPaid = costProvider.getPaidAmountForPatient(patient.id);
    final remaining = costProvider.getRemainingAmountForPatient(patient.id);
    final currency = l10n.currencySymbol;
    
    // Determine payment status
    String paymentStatus;
    if (remaining <= 0) {
      paymentStatus = 'FULLY PAID';
    } else if (totalPaid <= 0) {
      paymentStatus = 'UNPAID';
    } else {
      paymentStatus = 'PARTIAL PAYMENT';
    }

    List<String> lines = [
      '================================',
      '    ${clinic.name.toUpperCase()}',
      '================================',
      DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
      'Patient: ${patient.name}',
      if (patient.id.isNotEmpty) 'ID: ${PdfUtils.safeGetEnd(patient.id, 8)}',
      '--------------------------------',
      'FINANCIAL SUMMARY',
      '--------------------------------',
      'Total Cost:     $currency ${totalCost.toStringAsFixed(0)}',
      'Total Paid:     $currency ${totalPaid.toStringAsFixed(0)}',
      'Remaining:      $currency ${remaining.toStringAsFixed(0)}',
      'Status: $paymentStatus',
    ];

    // Add treatment plan summary if exists
    if (patient.treatmentPlans.isNotEmpty) {
      lines.addAll([
        '--------------------------------',
        'RECENT TREATMENTS',
        '--------------------------------',
      ]);
      
      // Show last 5 treatments
      final recentTreatments = patient.treatmentPlans.take(5).toList();
      for (int i = 0; i < recentTreatments.length; i++) {
        final plan = recentTreatments[i];
        final planRemaining = plan.totalCost - plan.totalPaid;
        
        lines.addAll([
          '',
          '${i + 1}. ${plan.type}',
          if (plan.toothIds.isNotEmpty) '   Teeth: ${plan.toothIds.join(", ")}',
          '   Date: ${DateFormat('yyyy-MM-dd').format(plan.date)}',
          '   Cost: $currency ${plan.totalCost.toStringAsFixed(0)} | Paid: $currency ${plan.totalPaid.toStringAsFixed(0)}',
          '   Remaining: $currency ${planRemaining.toStringAsFixed(0)}',
        ]);
      }
    }

    lines.addAll([
      '--------------------------------',
      'Thank you for your visit!',
      if (clinic.phone.isNotEmpty) 'Tel: ${clinic.phone}',
      '================================',
      '\n\n\n',
    ]);

    await printerProvider.printText(lines);
  }

  pw.Widget _buildBasicInfo(pw.Context context, Patient patient) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Header(level: 1, text: 'Basic Information'),
        pw.SizedBox(height: 8),
        _buildInfoRow('Name', patient.name),
        _buildInfoRow('Age', patient.age),
        _buildInfoRow('Sex', patient.sex),
        _buildInfoRow('Phone', patient.phone),
        _buildInfoRow('Address', patient.address),
        _buildInfoRow('Drug Sensitivity', patient.drugSensitivity.isEmpty ? 'None' : patient.drugSensitivity),
        pw.SizedBox(height: 16),
      ],
    );
  }

  pw.Widget _buildInfoRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        children: [
          pw.Text(PdfUtils.reshape('$label: '), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
          pw.Text(PdfUtils.reshape(value.isEmpty ? 'Not Provided' : value), style: const pw.TextStyle(fontSize: 10)),
        ],
      ),
    );
  }
}
