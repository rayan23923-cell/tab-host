import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../models/patient.dart';
import '../models/clinic_user.dart';

class DoctorDashboardScreen extends StatefulWidget {
  const DoctorDashboardScreen({super.key});

  @override
  State<DoctorDashboardScreen> createState() => _DoctorDashboardScreenState();
}

class _DoctorDashboardScreenState extends State<DoctorDashboardScreen> {
  String? _selectedDoctorId;
  String? _selectedDoctorName;

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final user = permissions.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text('Not logged in')));

    final isAdmin = user.defaultRole == UserRole.admin || user.isSuperAdmin || permissions.canAccess('view_all_dashboards');
    
    // Initialize selection if needed
    if (_selectedDoctorId == null && !isAdmin) {
      _selectedDoctorId = user.id;
      _selectedDoctorName = user.username;
    } else if (_selectedDoctorId == null && isAdmin) {
       // Try to find the first doctor to show default, or show "All" if applicable (but dashboard is specific)
       // Let's default to current user if they are a doctor, otherwise first available doctor
       final doctors = permissions.users.where((u) => u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist).toList();
       if (doctors.isNotEmpty) {
         _selectedDoctorId = doctors.first.id;
         _selectedDoctorName = doctors.first.username;
       } else {
         _selectedDoctorId = user.id;
         _selectedDoctorName = user.username;
       }
    }

    // Ensure we have a name to query with
    final doctorName = _selectedDoctorName ?? user.username;

    final patientProvider = context.watch<PatientProvider>();
    
    final totalIncome = patientProvider.getIncomeForDoctor(doctorName);
    final appointments = patientProvider.getAppointmentsForDoctor(doctorName);
    
    final now = DateTime.now();
    final todayAppointments = appointments.where((p) => 
      p.nextVisit != null && 
      p.nextVisit!.year == now.year && 
      p.nextVisit!.month == now.month && 
      p.nextVisit!.day == now.day
    ).toList();

    return Scaffold(
      appBar: AppBar(
        title: isAdmin 
          ? DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedDoctorId,
                dropdownColor: Theme.of(context).primaryColor,
                icon: const Icon(Icons.arrow_drop_down, color: Colors.white),
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                items: permissions.users
                    .where((u) => u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist || u.id == user.id)
                    .map((u) => DropdownMenuItem(
                      value: u.id,
                      child: Text('Dash: ${u.username}'),
                    )).toList(),
                onChanged: (val) {
                  if (val != null) {
                    final selected = permissions.users.firstWhere((u) => u.id == val);
                    setState(() {
                      _selectedDoctorId = val;
                      _selectedDoctorName = selected.username;
                    });
                  }
                },
              ),
            )
          : Text('Doctor: $doctorName'),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStatCards(context, totalIncome, todayAppointments.length),
            const SizedBox(height: 24),
            _buildSectionHeader('Today\'s Appointments', todayAppointments.length),
            const SizedBox(height: 12),
            _buildAppointmentList(todayAppointments),
            const SizedBox(height: 24),
            _buildSectionHeader('Your Recent Patients', 0), // Count for recent?
            const SizedBox(height: 12),
            _buildRecentPatients(patientProvider.patients, doctorName),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCards(BuildContext context, double income, int appointmentCount) {
    return Row(
      children: [
        Expanded(
          child: _buildStatCard(
            'Total Income',
            '\$${NumberFormat("#,###.##").format(income)}',
            Icons.payments,
            Colors.green,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _buildStatCard(
            'Today',
            '$appointmentCount Appts',
            Icons.calendar_today,
            Colors.blue,
          ),
        ),
      ],
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontSize: 14, color: Colors.grey)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, int count) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        if (count > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.blue.shade100, borderRadius: BorderRadius.circular(12)),
            child: Text('$count', style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }

  Widget _buildAppointmentList(List<Patient> list) {
    if (list.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Center(child: Text('No appointments for today')),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final p = list[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(DateFormat('HH:mm').format(p.nextVisit!)),
            trailing: Text(p.appointmentStatus.toUpperCase(), style: TextStyle(color: _getStatusColor(p.appointmentStatus))),
            onTap: () => Navigator.pushNamed(context, '/patient_details', arguments: p.id),
          ),
        );
      },
    );
  }

  Widget _buildRecentPatients(List<Patient> allPatients, String doctorName) {
    final filtered = allPatients.where((p) => p.toothDoctors.values.contains(doctorName)).take(10).toList();
    
    if (filtered.isEmpty) {
      return const Center(child: Text('No patients assigned yet.'));
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final p = filtered[index];
        return ListTile(
          dense: true,
          title: Text(p.name),
          subtitle: Text('ID: ${p.id}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.pushNamed(context, '/patient_details', arguments: p.id),
        );
      },
    );
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'confirmed': return Colors.green;
      case 'pending': return Colors.orange;
      case 'cancelled': return Colors.red;
      default: return Colors.grey;
    }
  }
}
