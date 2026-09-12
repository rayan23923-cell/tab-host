import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/queue_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../models/patient.dart';
import '../models/clinic_user.dart';
import 'patient_details_screen.dart';
import '../widgets/calendar_page.dart';

class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({super.key});

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  bool _isCalendarView = false;
  String _searchQuery = '';
  String? _filterDoctorId;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final provider = context.watch<PatientProvider>();
    final permissions = context.watch<PermissionProvider>();
    final isAdmin = permissions.currentUser?.defaultRole == UserRole.admin || permissions.currentUser?.isSuperAdmin == true;
    
    final appointments = provider.appointments
        .where((a) {
          final matchesSearch = a.name.toLowerCase().contains(_searchQuery.toLowerCase());
          final matchesDoctor = _filterDoctorId == null || a.appointmentDoctorId == _filterDoctorId;
          return matchesSearch && matchesDoctor;
        })
        .toList()
      ..sort((a, b) => (a.nextVisit ?? DateTime.now()).compareTo(b.nextVisit ?? DateTime.now()));

    return Scaffold(
      appBar: AppBar(
        title: _isSearching 
          ? TextField(
              controller: _searchController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: l10n.translate('search'),
                border: InputBorder.none,
                hintStyle: const TextStyle(color: Colors.white70),
              ),
              style: const TextStyle(color: Colors.white),
              onChanged: (val) => setState(() => _searchQuery = val),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.translate('my_appointments')),
                if (_filterDoctorId != null)
                  Text(
                    'Filter: ${permissions.users.firstWhere((u) => u.id == _filterDoctorId, orElse: () => ClinicUser(id: '', username: 'Unknown', email: '', password: '', defaultRole: UserRole.doctor, permissions: [])).username}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
              ],
            ),
        actions: [
          if (isAdmin)
             PopupMenuButton<String>(
               icon: const Icon(Icons.filter_list),
               tooltip: 'Filter by Doctor',
               onSelected: (val) {
                 setState(() => _filterDoctorId = val == 'all' ? null : val);
               },
               itemBuilder: (context) {
                 final doctors = permissions.users.where((u) => u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist).toList();
                 return [
                   const PopupMenuItem(value: 'all', child: Text('Show All')),
                   ...doctors.map((d) => PopupMenuItem(
                     value: d.id,
                     child: Text(d.username),
                   )),
                 ];
               },
             ),
          IconButton(
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchQuery = '';
                  _searchController.clear();
                } else {
                  _isSearching = true;
                }
              });
            },
          ),
          IconButton(
            icon: Icon(_isCalendarView ? Icons.list : Icons.calendar_month),
            onPressed: () => setState(() => _isCalendarView = !_isCalendarView),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => provider.fetchAppointments(),
          ),
        ],
      ),
      body: _isCalendarView 
        ? const CalendarPage()
        : appointments.isEmpty
          ? Center(child: Text(l10n.translate('no_appointments')))
          : ListView.builder(
              itemCount: appointments.length,
              itemBuilder: (context, index) {
                final patient = appointments[index];
                final scheduledTime = patient.nextVisit ?? DateTime.now();
                final endTime = patient.nextVisitEnd;
                final bool isPast = scheduledTime.isBefore(DateTime.now());
                final String status = patient.appointmentStatus;

                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Column(
                    children: [
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isPast ? Colors.red.shade100 : Colors.blue.shade100,
                          child: Icon(
                            Icons.calendar_today,
                            color: isPast ? Colors.red : Colors.blue,
                          ),
                        ),
                        title: Text(patient.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              endTime != null
                                  ? '${DateFormat('yyyy-MM-dd HH:mm').format(scheduledTime)} - ${DateFormat('HH:mm').format(endTime)}'
                                  : DateFormat('yyyy-MM-dd HH:mm').format(scheduledTime),
                              style: TextStyle(color: isPast ? Colors.red : Colors.blue.shade700, fontWeight: FontWeight.w500),
                            ),
                            if (patient.appointmentDoctor.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2.0),
                                child: Text('Dr. ${patient.appointmentDoctor}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.indigo)),
                              ),
                            if (patient.appointmentNotes.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  patient.appointmentNotes,
                                  style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => PatientDetailsScreen(patientId: patient.id),
                            ),
                          );
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                        child: Row(
                          children: [
                            PopupMenuButton<String>(
                              enabled: context.watch<PermissionProvider>().canModifyData,
                              initialValue: status,
                              onSelected: (val) {
                                  if (val == 'delete') {
                                    provider.updatePatient(patient.copyWith(
                                      nextVisit: null,
                                      nextVisitEnd: null,
                                      appointmentStatus: 'cancelled',
                                    ));
                                  } else {
                                    provider.updatePatient(patient.copyWith(
                                      appointmentStatus: val,
                                    ));
                                  }
                              },
                              child: Chip(
                                label: Text(status.toUpperCase()),
                                backgroundColor: _getStatusColor(status),
                                labelStyle: const TextStyle(color: Colors.white, fontSize: 10),
                              ),
                              itemBuilder: (context) => [
                                const PopupMenuItem(value: 'pending', child: Text('Pending')),
                                const PopupMenuItem(value: 'present', child: Text('Present')),
                                const PopupMenuItem(value: 'processing', child: Text('In Processing')),
                                const PopupMenuItem(value: 'completed', child: Text('Completed')),
                                const PopupMenuItem(value: 'missed', child: Text('No Show / Missed')),
                                const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red), Text(' Delete', style: TextStyle(color: Colors.red))])),
                              ],
                            ),
                            
                            const Spacer(),

                            if (isSameDay(scheduledTime, DateTime.now()) && status != 'present')
                              ElevatedButton.icon(
                                icon: const Icon(Icons.check, size: 16),
                                label: Text(l10n.translate('check_in')),
                                onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                  context.read<QueueProvider>().addToQueue(patient.name, 'checkup');
                                  
                                  provider.updatePatient(patient.copyWith(
                                    appointmentStatus: 'present',
                                  ));
                                  
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('${patient.name} added to queue')),
                                  );
                                } : null,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  bool isSameDay(DateTime? date1, DateTime? date2) {
    if (date1 == null || date2 == null) return false;
    return date1.year == date2.year && date1.month == date2.month && date1.day == date2.day;
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'present': return Colors.green;
      case 'processing': return Colors.orange;
      case 'completed': return Colors.blue;
      case 'missed': return Colors.red;
      case 'cancelled': return Colors.grey;
      default: return Colors.grey.shade400;
    }
  }
}
