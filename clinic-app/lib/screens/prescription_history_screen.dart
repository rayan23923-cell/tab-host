import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/prescription_history_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/printer_provider.dart';
import '../widgets/ticket_renderer.dart';
import '../models/prescription.dart';
import '../providers/l10n_provider.dart';
import '../widgets/qr_scanner_dialog.dart';
import '../models/ticket_template.dart';

class PrescriptionHistoryScreen extends StatefulWidget {
  const PrescriptionHistoryScreen({super.key});

  @override
  State<PrescriptionHistoryScreen> createState() => _PrescriptionHistoryScreenState();
}

class _PrescriptionHistoryScreenState extends State<PrescriptionHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<PrescriptionHistoryProvider>().fetchMoreHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('history_title')),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync History',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<PrescriptionHistoryProvider>().syncPrescriptionsRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing prescriptions...')),
              );
            } : null,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '${l10n.translate('search')}...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_query.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner),
                      onPressed: () => _scanQRCode(context),
                      tooltip: 'Scan QR Code',
                    ),
                  ],
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
                fillColor: Colors.white,
              ),
              onChanged: (val) => setState(() => _query = val),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Consumer<PrescriptionHistoryProvider>(
            builder: (context, provider, child) {
              final l10n = context.watch<L10nProvider>();
              if (provider.isLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              final results = provider.search(_query);

              if (results.isEmpty) {
                return Center(
                  child: Text(_query.isEmpty ? l10n.translate('history_empty') : l10n.translate('no_patients')), // history_empty needed
                );
              }

              return ListView.builder(
                controller: _scrollController,
                itemCount: results.length + (provider.hasMoreHistory && _query.isEmpty ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == results.length) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }

                  final p = results[index];
                  final dateStr = DateFormat('MMM dd, yyyy HH:mm').format(p.date);
                  
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: ListTile(
                      title: Text(p.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$dateStr • ${p.age} • ${l10n.translate(p.sex.toLowerCase())}'),
                          if (p.drugs.isNotEmpty)
                            Text(
                              '${l10n.translate('medications')}: ${p.drugs.map((d) => d.name).join(", ")}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showDetails(context, p),
                    ),
                  );
                },
              );
            },
          ),
          
          // Hidden Renderer for Reprinting
          if (_currentPrintData != null)
            Positioned(
              left: -1000,
              top: 0,
              child: Opacity(
                opacity: 0.01,
                child: RepaintBoundary(
                  key: _printKey,
                  child: Material(
                    color: Colors.white,
                    child: TicketRenderer(
                      template: context.read<TicketProvider>().getEffectiveTemplate(TicketTemplateType.prescription)!,
                      data: _currentPrintData!,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _scanQRCode(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => const QRScannerDialog(),
    );

    if (result != null && mounted) {
      // Extract prescription ID from QR code
      String prescriptionId = result;
      if (result.startsWith('PRESCRIPTION:')) {
        prescriptionId = result.substring(13);
      }

      // Find prescription by ID using the new provider method (checks cloud too)
      final provider = context.read<PrescriptionHistoryProvider>();
      final prescription = await provider.getPrescriptionById(prescriptionId);

      if (prescription != null) {
        // Update search query to show this item in the list
        setState(() {
          _query = prescriptionId;
          _searchController.text = prescriptionId;
        });
        
        // Show prescription details
        if (mounted) _showDetails(context, prescription);
      } else {
        // Show error
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Prescription not found')),
          );
        }
      }
    }
  }

  void _showDetails(BuildContext context, Prescription p) {
    final l10n = context.read<L10nProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        expand: false,
        builder: (context, scrollController) => Padding(
          padding: const EdgeInsets.all(24.0),
          child: ListView(
            controller: scrollController,
            children: [
              Text(p.patientName, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Date: ${DateFormat('yyyy-MM-dd HH:mm').format(p.date)}'),
              Text('${l10n.translate('age')}: ${p.age} • ${l10n.translate('sex')}: ${l10n.translate(p.sex.toLowerCase())}'),
              const Divider(height: 32),
              Text('${l10n.translate('medications')}:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 8),
              ...p.drugs.map((d) => ListTile(
                title: Text(d.name),
                subtitle: Text(d.instructions),
                contentPadding: EdgeInsets.zero,
                dense: true,
              )),
              if (p.notes.isNotEmpty) ...[
                const Divider(height: 32),
                Text('${l10n.translate('notes_hint')}:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 8),
                Text(p.notes),
              ],
              const SizedBox(height: 32),
              ElevatedButton.icon(
                icon: const Icon(Icons.print),
                label: Text(l10n.translate('print_save')), // can use print_save or add reprint
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => _reprint(context, p),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reprint(BuildContext context, Prescription p) async {
    // We need TicketRenderer and capture logic. 
    // For simplicity, we can navigate back to Prescription screen with this data
    // or just trigger print if we had a hidden renderer here.
    // Let's add a hidden renderer to History screen too.
    setState(() {
      String medsInfo = '';
      for (int i = 0; i < p.drugs.length; i++) {
        medsInfo += '${i + 1}. ${p.drugs[i].name}\n   ${p.drugs[i].instructions}\n';
      }
      
      
      _currentPrintData = {
        'id': p.id,
        'prefix': p.prefix,
        'patient': '${p.prefix} ${p.patientName} ${p.suffix}'.trim(),
        'suffix': p.suffix,
        'age': p.age,
        'sex': p.sex,
        'age_sex': '${p.age} / ${p.sex}',
        'notes': p.notes,
        'medications': medsInfo.isEmpty ? 'No medications selected' : medsInfo,
        'medications_list': p.drugs.map((d) => '• ${d.name}\n  (${d.instructions})').join('\n\n'),
        'date': DateFormat('dd/MM/yyyy HH:mm').format(p.date),
      };
    });
    
    // Logic similar to _printPrescription in PrescriptionScreen
    await Future.delayed(const Duration(milliseconds: 500));
    _executePrint(context);
    Navigator.pop(context); // Close details
  }

  Map<String, String>? _currentPrintData;
  final GlobalKey _printKey = GlobalKey();

  Future<void> _executePrint(BuildContext context) async {
    if (_currentPrintData == null) return;
    
    final printerProvider = context.read<PrinterProvider>();
    if (!printerProvider.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Printer not connected!')));
      return;
    }

    try {
      final RenderRepaintBoundary boundary = _printKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      
      if (byteData != null) {
        await printerProvider.printReceiptImage(byteData.buffer.asUint8List());
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reprinting...')));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Print Error: $e')));
    } finally {
      setState(() => _currentPrintData = null);
    }
  }
}
