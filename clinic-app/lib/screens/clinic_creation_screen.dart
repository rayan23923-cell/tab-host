import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/clinic_management_provider.dart';
import '../models/clinic.dart';

class ClinicCreationScreen extends StatefulWidget {
  final Clinic? clinic; // For editing existing clinic

  const ClinicCreationScreen({super.key, this.clinic});

  @override
  State<ClinicCreationScreen> createState() => _ClinicCreationScreenState();
}

class _ClinicCreationScreenState extends State<ClinicCreationScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _adminEmailController;
  late TextEditingController _adminPasswordController;
  late TextEditingController _addressController;
  late TextEditingController _phoneController;

  bool get isEditing => widget.clinic != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.clinic?.name ?? '');
    _adminEmailController = TextEditingController(text: widget.clinic?.adminEmail ?? '');
    _adminPasswordController = TextEditingController(text: widget.clinic?.adminPassword ?? '');
    _addressController = TextEditingController(text: widget.clinic?.address ?? '');
    _phoneController = TextEditingController(text: widget.clinic?.phone ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _adminEmailController.dispose();
    _adminPasswordController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Clinic' : 'Create New Clinic'),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Clinic Information',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Clinic Name',
                        prefixIcon: Icon(Icons.business),
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter clinic name';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _addressController,
                      decoration: const InputDecoration(
                        labelText: 'Address (Optional)',
                        prefixIcon: Icon(Icons.location_on),
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _phoneController,
                      decoration: const InputDecoration(
                        labelText: 'Phone (Optional)',
                        prefixIcon: Icon(Icons.phone),
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.phone,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Admin Account',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _adminEmailController,
                      decoration: const InputDecoration(
                        labelText: 'Admin Email',
                        prefixIcon: Icon(Icons.email),
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter admin email';
                        }
                        if (!value.contains('@')) {
                          return 'Please enter a valid email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _adminPasswordController,
                      decoration: const InputDecoration(
                        labelText: 'Admin Password',
                        prefixIcon: Icon(Icons.lock),
                        border: OutlineInputBorder(),
                        helperText: 'Minimum 6 characters',
                      ),
                      obscureText: true,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter admin password';
                        }
                        if (value.length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _saveClinic,
              icon: const Icon(Icons.save),
              label: Text(isEditing ? 'Update Clinic' : 'Create Clinic'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _saveClinic() {
    if (_formKey.currentState!.validate()) {
      final provider = context.read<ClinicManagementProvider>();

      if (isEditing) {
        // Update existing clinic
        final updatedClinic = widget.clinic!.copyWith(
          name: _nameController.text.trim(),
          adminEmail: _adminEmailController.text.trim(),
          adminPassword: _adminPasswordController.text,
          address: _addressController.text.trim(),
          phone: _phoneController.text.trim(),
        );
        provider.updateClinic(widget.clinic!.id, updatedClinic);
        
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clinic updated successfully')),
        );
      } else {
        // Create new clinic
        final newClinic = Clinic.create(
          name: _nameController.text.trim(),
          adminEmail: _adminEmailController.text.trim(),
          adminPassword: _adminPasswordController.text,
          address: _addressController.text.trim(),
          phone: _phoneController.text.trim(),
        );
        provider.createClinic(newClinic);
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Clinic "${newClinic.name}" created successfully')),
        );
      }

      Navigator.pop(context);
    }
  }
}
