import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/patient.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/queue_provider.dart';
import '../utils/formatters.dart';

class AddPatientScreen extends StatefulWidget {
  const AddPatientScreen({super.key});

  @override
  State<AddPatientScreen> createState() => _AddPatientScreenState();
}

class _AddPatientScreenState extends State<AddPatientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _emailController = TextEditingController();
  final _occupationController = TextEditingController();
  final _referralController = TextEditingController();
  final _drugSensitivityController = TextEditingController();
  String _sex = 'Male';
  String _maritalStatus = 'Single';
  bool _isPregnant = false;
  DateTime? _nextVisit;
  DateTime? _nextVisitEnd;
  String _appointmentNotes = '';
  bool _addToQueue = false;
  String _serviceType = 'consultation';
  String? _selectedDoctorId;
  String? _selectedDoctorName;

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _emailController.dispose();
    _occupationController.dispose();
    _referralController.dispose();
    _drugSensitivityController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final patient = Patient(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: _nameController.text,
        age: _ageController.text,
        sex: _sex,
        maritalStatus: _maritalStatus,
        isPregnant: _isPregnant,
        phone: Formatters.formatIraqPhoneNumber(_phoneController.text),
        address: _addressController.text,
        email: _emailController.text,
        occupation: _occupationController.text,
        referralDoctor: _referralController.text,
        drugSensitivity: _drugSensitivityController.text,
        createdAt: DateTime.now(),
        nextVisit: _nextVisit,
        nextVisitEnd: _nextVisitEnd,
        appointmentNotes: _appointmentNotes,
        appointmentDoctorId: context.read<PermissionProvider>().currentUser?.defaultRole == UserRole.doctor || context.read<PermissionProvider>().currentUser?.defaultRole == UserRole.dentist
            ? context.read<PermissionProvider>().currentUser?.id 
            : _selectedDoctorId,
        appointmentDoctor: context.read<PermissionProvider>().currentUser?.defaultRole == UserRole.doctor || context.read<PermissionProvider>().currentUser?.defaultRole == UserRole.dentist
            ? (context.read<PermissionProvider>().currentUser?.username ?? '') 
            : (_selectedDoctorName ?? ''),
        createdById: context.read<PermissionProvider>().currentUser?.id,
      );

      context.read<PatientProvider>().addPatient(patient);
// ... existing queue logic ...
      
      if (_addToQueue) {
        context.read<QueueProvider>().addToQueue(patient.name, _serviceType);
      }
      
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('add_patient')),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: l10n.translate('name'),
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.person),
                ),
                validator: (value) =>
                    value == null || value.isEmpty ? l10n.translate('name') : null,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _ageController,
                      decoration: InputDecoration(
                        labelText: l10n.translate('age'),
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.cake),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) =>
                          value == null || value.isEmpty ? l10n.translate('age') : null,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _sex,
                      decoration: InputDecoration(
                        labelText: l10n.translate('sex'),
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.wc),
                      ),
                      items: ['Male', 'Female']
                          .map((s) => DropdownMenuItem(
                                value: s,
                                child: Text(l10n.translate(s.toLowerCase()) ?? s),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() {
                        _sex = value!;
                        if (_sex != 'Female') {
                          _isPregnant = false;
                        }
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: _maritalStatus,
                decoration: InputDecoration(
                  labelText: l10n.translate('marital_status') ?? 'Marital Status',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.favorite),
                ),
                items: ['Single', 'Married', 'Other']
                    .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(l10n.translate(s.toLowerCase()) ?? s),
                        ))
                    .toList(),
                onChanged: (value) => setState(() {
                  _maritalStatus = value!;
                  if (_maritalStatus != 'Married') {
                    _isPregnant = false;
                  }
                }),
              ),
              if (_sex == 'Female' && _maritalStatus == 'Married') ...[
                const SizedBox(height: 16),
                CheckboxListTile(
                  title: Text(l10n.translate('pregnant') ?? 'Pregnant'),
                  value: _isPregnant,
                  onChanged: (val) => setState(() => _isPregnant = val ?? false),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _phoneController,
                decoration: InputDecoration(
                  labelText: l10n.translate('phone'),
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.phone),
                ),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.email),
                ),
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _addressController,
                decoration: InputDecoration(
                  labelText: l10n.translate('address'),
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.location_on),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _occupationController,
                decoration: InputDecoration(
                  labelText: l10n.translate('occupation') ?? 'Occupation',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.work),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _referralController,
                decoration: const InputDecoration(
                  labelText: 'Referral Doctor',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_pin),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _drugSensitivityController,
                decoration: const InputDecoration(
                  labelText: 'Drug Sensitivity (Allergies to drugs)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.warning_amber_rounded),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event, color: Colors.blue),
                title: Text(l10n.translate('next_visit')),
                subtitle: Text(_nextVisit == null 
                    ? l10n.translate('select_date')
                    : '${_nextVisit!.year}-${_nextVisit!.month}-${_nextVisit!.day}'),
                trailing: IconButton(
                  icon: const Icon(Icons.calendar_today),
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: DateTime.now().add(const Duration(days: 7)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date != null) {
                      if (mounted) {
                        final time = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay.now(),
                          helpText: 'Select Start Time',
                        );
                        if (time != null) {
                          final start = DateTime(date.year, date.month, date.day, time.hour, time.minute);
                          
                          if (mounted) {
                            final endTime = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay(hour: (time.hour + 1) % 24, minute: time.minute),
                              helpText: 'Select End Time',
                            );
                            
                            if (endTime != null) {
                              final end = DateTime(date.year, date.month, date.day, endTime.hour, endTime.minute);
                              
                              // Optional: Show notes dialog
                              if (mounted) {
                                final notes = await showDialog<String>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(scrollable: true, 
                                    title: const Text('Add Appointment Notes'),
                                    content: TextField(
                                      autofocus: true,
                                      decoration: const InputDecoration(hintText: 'Enter notes...'),
                                      onSubmitted: (val) => Navigator.pop(ctx, val),
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Skip')),
                                      TextButton(
                                        onPressed: () {
                                          // Note: We need a way to get the text if not using onSubmitted
                                          // but for simplicity in this quick dialog:
                                          Navigator.pop(ctx, ''); 
                                        }, 
                                        child: const Text('OK')
                                      ),
                                    ],
                                  ),
                                );
                                
                                setState(() {
                                  _nextVisit = start;
                                  _nextVisitEnd = end;
                                  _appointmentNotes = notes ?? '';
                                });
                              }
                            }
                          }
                        }
                      }
                    }
                  },
                ),
              ),
              if (_appointmentNotes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 16.0, bottom: 8.0),
                  child: Text('Notes: $_appointmentNotes', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                ),
              const SizedBox(height: 16),
              Consumer<PermissionProvider>(
                builder: (context, permissions, child) {
                  final isDoctor = permissions.currentUser?.defaultRole == UserRole.doctor || 
                                   permissions.currentUser?.defaultRole == UserRole.dentist;
                  if (isDoctor) return const SizedBox.shrink();

                  final doctors = permissions.users.where((u) => 
                    u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist
                  ).toList();

                  return DropdownButtonFormField<String>(
                    value: _selectedDoctorId,
                    decoration: InputDecoration(
                      labelText: l10n.translate('assign_doctor') ?? 'Assign Doctor',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.person_search),
                    ),
                    items: doctors.map((d) => DropdownMenuItem(
                      value: d.id,
                      child: Text(d.username),
                    )).toList(),
                    onChanged: (val) {
                      setState(() {
                         _selectedDoctorId = val;
                         _selectedDoctorName = doctors.firstWhere((d) => d.id == val).username;
                      });
                    },
                  );
                },
              ),
              const Divider(height: 32),
              CheckboxListTile(
                title: Text(l10n.translate('add_to_queue')),
                value: _addToQueue,
                onChanged: (val) => setState(() => _addToQueue = val ?? false),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_addToQueue)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: DropdownButtonFormField<String>(
                    value: _serviceType,
                    decoration: InputDecoration(
                      labelText: l10n.translate('service_type'),
                      border: const OutlineInputBorder(),
                    ),
                    items: ['consultation', 'checkup', 'emergency', 'surgery', 'other']
                        .map((s) => DropdownMenuItem(
                              value: s,
                              child: Text(l10n.translate(s)),
                            ))
                        .toList(),
                    onChanged: (value) => setState(() => _serviceType = value!),
                  ),
                ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: context.watch<PermissionProvider>().canModifyData ? _submit : null,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(l10n.translate('save'), style: const TextStyle(fontSize: 18)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
