import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../models/patient.dart';
import '../providers/patient_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../widgets/qr_scanner_dialog.dart';

class PatientListScreen extends StatefulWidget {
  const PatientListScreen({super.key});

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  String _searchQuery = '';
  final ScrollController _scrollController = ScrollController();
  DateTime? _filterDate;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<PatientProvider>().fetchMorePatients(dateFilter: _filterDate);
    }
  }

  bool _isSameDay(DateTime? d1, DateTime? d2) {
    if (d1 == null || d2 == null) return false;
    return d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
  }

  void _showBarcodeScanner(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => const QRScannerDialog(),
    );
    if (result != null && mounted) {
      setState(() {
         // If it's an AZO code, we might want to just search for the ID part
         if (result.startsWith('AZO:')) {
           final parts = result.split(':');
           if (parts.length >= 3) {
             _searchQuery = parts[2];
           } else {
             _searchQuery = result;
           }
         } else {
           _searchQuery = result;
         }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final provider = context.watch<PatientProvider>();
    
    // Client-side combined filtering (server-side handles most, this is for local search/overlap)
    final filteredPatients = provider.patients.where((p) {
      if (p.isArchived) return false;
      
      final matchesSearch = p.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.phone.contains(_searchQuery) ||
          p.id.contains(_searchQuery);
      
      if (_filterDate == null) return matchesSearch;
      
      final matchesDate = _isSameDay(p.nextVisit, _filterDate) || _isSameDay(p.createdAt, _filterDate);
      return matchesSearch && matchesDate;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_filterDate == null 
          ? l10n.translate('patients') 
          : DateFormat('yyyy-MM-dd').format(_filterDate!)),
        actions: [
          if (context.watch<PermissionProvider>().canAccess('cost') || context.watch<PermissionProvider>().canAccess('patient_tabs_costs'))
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: FilledButton.tonalIcon(
                onPressed: () => Navigator.pushNamed(context, '/dental_accounts'),
                icon: const Icon(Icons.account_balance_wallet_rounded, size: 20),
                label: Text(l10n.isArabic ? 'الحسابات' : 'Accounts'),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.calendar_month),
            onPressed: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (date != null) {
                setState(() => _filterDate = date);
                context.read<PatientProvider>().fetchInitialPatients(dateFilter: date);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.today),
            onPressed: () {
              final today = DateTime.now();
              setState(() => _filterDate = today);
              context.read<PatientProvider>().fetchInitialPatients(dateFilter: today);
            },
          ),
          if (_filterDate != null)
            IconButton(
              icon: const Icon(Icons.filter_list_off),
              onPressed: () {
                setState(() => _filterDate = null);
                context.read<PatientProvider>().fetchInitialPatients();
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              decoration: InputDecoration(
                hintText: '${l10n.translate('search')}...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () => _showBarcodeScanner(context),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => provider.fetchInitialPatients(dateFilter: _filterDate),
              child: ListView.builder(
                controller: _scrollController,
                itemCount: filteredPatients.length + (provider.hasMorePatients ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == filteredPatients.length) {
                    return const Center(child: Padding(padding: EdgeInsets.all(16.0), child: CircularProgressIndicator()));
                  }
                  
                  final patient = filteredPatients[index];
                  final myId = context.read<PermissionProvider>().currentUser?.id;
                  final isSharedWithMe = myId != null && patient.sharedWithDoctorIds.contains(myId);
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    child: ListTile(
                      title: Row(
                        children: [
                          Flexible(child: Text(patient.name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
                          if (isSharedWithMe) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: context.read<L10nProvider>().translate('shared_with_you'),
                              child: const Icon(Icons.groups, size: 16, color: Colors.teal),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text('${patient.phone} | Age: ${patient.age}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            patient.isSynced ? Icons.cloud_done : Icons.cloud_off,
                            size: 16,
                            color: patient.isSynced ? Colors.green : Colors.grey,
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward_ios, size: 16),
                        ],
                      ),
                      onTap: () {
                        Navigator.pushNamed(
                          context,
                          '/patient_details',
                          arguments: patient.id,
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: (context.watch<PermissionProvider>().canModifyData && 
                            context.watch<PermissionProvider>().canAccess('patients_create')) 
          ? FloatingActionButton(
              onPressed: () {
                Navigator.pushNamed(context, '/add_patient');
              },
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
