import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/patient_provider.dart';
import '../models/patient.dart';
import '../screens/patient_details_screen.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/queue_provider.dart';
import '../services/notification_service.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    _selectedDay = _focusedDay;
  }

  List<Patient> _getEventsForDay(DateTime day, List<Patient> patients) {
    return patients.where((p) {
      if (p.nextVisit == null) return false;
      return _isSameDay(p.nextVisit, day);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final patientProvider = context.watch<PatientProvider>();
    final patientsWithVisits = patientProvider.patients.where((p) => p.nextVisit != null).toList();

    return Column(
      children: [
        TableCalendar<Patient>(
          firstDay: DateTime.utc(2020, 1, 1),
          lastDay: DateTime.utc(2100, 12, 31),
          focusedDay: _focusedDay,
          calendarFormat: _calendarFormat,
          selectedDayPredicate: (day) => _isSameDay(_selectedDay, day),
          onDaySelected: (selectedDay, focusedDay) {
            setState(() {
              _selectedDay = selectedDay;
              _focusedDay = focusedDay;
            });
          },
          onFormatChanged: (format) {
            if (_calendarFormat != format) {
              setState(() => _calendarFormat = format);
            }
          },
          onPageChanged: (focusedDay) {
            _focusedDay = focusedDay;
          },
          eventLoader: (day) => _getEventsForDay(day, patientsWithVisits),
          calendarStyle: const CalendarStyle(
            markerDecoration: BoxDecoration(color: Colors.blueAccent, shape: BoxShape.circle),
            selectedDecoration: BoxDecoration(color: Colors.blueAccent, shape: BoxShape.circle),
            todayDecoration: BoxDecoration(color: Colors.orangeAccent, shape: BoxShape.circle),
          ),
        ),
        if (_selectedDay != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ElevatedButton.icon(
              onPressed: () => _showAddAppointmentDialog(context),
              icon: const Icon(Icons.add_alarm),
              label: Text(context.read<L10nProvider>().translate('add_appointment')),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(45),
                backgroundColor: Colors.blueAccent,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        const SizedBox(height: 8.0),
        Expanded(
          child: _buildEventList(patientsWithVisits),
        ),
      ],
    );
  }

  Widget _buildEventList(List<Patient> patients) {
    final events = _getEventsForDay(_selectedDay!, patients);
    
    if (events.isEmpty) {
      return const Center(child: Text('No appointments for this day'));
    }

    return ListView.builder(
      itemCount: events.length,
      itemBuilder: (context, index) {
        final patient = events[index];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            title: Text(patient.name),
            subtitle: Text('Time: ${DateFormat('HH:mm').format(patient.nextVisit!)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isSameDay(_selectedDay, DateTime.now()) && patient.appointmentStatus != 'present')
                  IconButton(
                    icon: const Icon(Icons.check, color: Colors.green),
                    tooltip: context.read<L10nProvider>().translate('check_in'),
                    onPressed: () {
                      context.read<QueueProvider>().addToQueue(patient.name, 'checkup');
                      context.read<PatientProvider>().updatePatient(patient.copyWith(
                        appointmentStatus: 'present',
                      ));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${patient.name} added to queue')),
                      );
                    },
                  ),
                const Icon(Icons.chevron_right),
              ],
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => PatientDetailsScreen(patientId: patient.id),
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _showAddAppointmentDialog(BuildContext context) {
    final patientProvider = context.read<PatientProvider>();
    final permissionProvider = context.read<PermissionProvider>();
    final queueProvider = context.read<QueueProvider>();
    final l10n = context.read<L10nProvider>();
    
    Patient? selectedPatient;
    TimeOfDay startTime = const TimeOfDay(hour: 9, minute: 0);
    TimeOfDay endTime = const TimeOfDay(hour: 9, minute: 30);
    String? selectedDoctor = permissionProvider.currentUser?.username;
    bool addToQueue = false;

    // Get list of doctors
    final doctors = permissionProvider.users
        .where((u) => u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.admin)
        .toList();

    if (doctors.isEmpty && permissionProvider.users.isNotEmpty) {
      // Fallback if no specific doctors defined
      doctors.addAll(permissionProvider.users);
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(l10n.translate('add_appointment')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<Patient>(
                  decoration: InputDecoration(labelText: l10n.translate('select_patient')),
                  items: patientProvider.patients.map((p) => DropdownMenuItem(value: p, child: Text(p.name))).toList(),
                  onChanged: (val) => setModalState(() => selectedPatient = val),
                ),
                const SizedBox(height: 16),
                
                // Doctor Selection
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Doctor'),
                  value: selectedDoctor,
                  items: doctors.map((d) => DropdownMenuItem(value: d.username, child: Text(d.username))).toList(),
                  onChanged: (val) => setModalState(() => selectedDoctor = val),
                ),
                const SizedBox(height: 16),
    
                ListTile(
                  title: Text(l10n.translate('start_time')),
                  trailing: Text(startTime.format(context)),
                  onTap: () async {
                    final picked = await showTimePicker(context: context, initialTime: startTime);
                    if (picked != null) setModalState(() => startTime = picked);
                  },
                ),
                ListTile(
                  title: Text(l10n.translate('end_time')),
                  trailing: Text(endTime.format(context)),
                  onTap: () async {
                    final picked = await showTimePicker(context: context, initialTime: endTime);
                    if (picked != null) setModalState(() => endTime = picked);
                  },
                ),
                
                const SizedBox(height: 8),
                CheckboxListTile(
                  title: Text(l10n.translate('add_to_queue')),
                  value: addToQueue,
                  onChanged: (val) => setModalState(() => addToQueue = val ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.translate('cancel')),
            ),
            ElevatedButton(
              onPressed: selectedPatient == null ? null : () {
                final startDateTime = DateTime(
                  _selectedDay!.year,
                  _selectedDay!.month,
                  _selectedDay!.day,
                  startTime.hour,
                  startTime.minute,
                );
                final endDateTime = DateTime(
                  _selectedDay!.year,
                  _selectedDay!.month,
                  _selectedDay!.day,
                  endTime.hour,
                  endTime.minute,
                );
                
                final updated = selectedPatient!.copyWith(
                  nextVisit: startDateTime,
                  nextVisitEnd: endDateTime,
                  appointmentDoctor: selectedDoctor ?? '',
                  appointmentStatus: addToQueue ? 'present' : 'pending',
                );
                
                patientProvider.updatePatient(updated);
                
                if (addToQueue) {
                  queueProvider.addToQueue(selectedPatient!.name, 'consultation'); // Default service checkup/consultation
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('${selectedPatient!.name} added to queue')),
                  );
                }
                
                // Schedule notification
                NotificationService.scheduleAppointmentNotification(
                  selectedPatient!.name,
                  startDateTime,
                  selectedPatient!.id,
                );
                
                Navigator.pop(context);
                setState(() {});
              },
              child: Text(l10n.translate('save')),
            ),
          ],
        ),
      ),
    );
  }

  bool _isSameDay(DateTime? date1, DateTime? date2) {
    if (date1 == null || date2 == null) return false;
    return date1.year == date2.year && date1.month == date2.month && date1.day == date2.day;
  }
}
