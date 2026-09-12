import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/l10n_provider.dart';
import 'signature_pad.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';

class ClinicSidebar extends StatefulWidget {
  const ClinicSidebar({super.key});

  @override
  State<ClinicSidebar> createState() => _ClinicSidebarState();
}

class _ClinicSidebarState extends State<ClinicSidebar> {
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _facebookController = TextEditingController();
  final _instagramController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _websiteController = TextEditingController();
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    final clinic = context.read<ClinicProvider>();
    _nameController.text = clinic.name;
    _addressController.text = clinic.address;
    _phoneController.text = clinic.phone;
    _emailController.text = clinic.email;
    _facebookController.text = clinic.facebook;
    _instagramController.text = clinic.instagram;
    _whatsappController.text = clinic.whatsapp;
    _websiteController.text = clinic.website;
  }

  Future<void> _pickLogo(ClinicProvider clinic) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      await clinic.setLogo(File(image.path));
    }
  }

  Future<void> _pickHeaderLogo(ClinicProvider clinic) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      await clinic.setHeaderLogo(File(image.path));
    }
  }

  Future<void> _pickFooterLogo(ClinicProvider clinic) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      await clinic.setFooterLogo(File(image.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    final clinic = context.watch<ClinicProvider>();
    final l10n = context.watch<L10nProvider>();

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.85,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                   Text(
                    l10n.translate('clinic_info'),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(),
              const SizedBox(height: 20),
              
              // Clinic Logo Section
              const Text(
                'Clinic Logo',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Center(
                child: Stack(
                  children: [
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: clinic.logoPath != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(File(clinic.logoPath!), fit: BoxFit.contain),
                            )
                          : const Icon(Icons.business, size: 48, color: Colors.grey),
                    ),
                    Positioned(
                      right: -10,
                      bottom: -10,
                      child: IconButton(
                        icon: CircleAvatar(
                          backgroundColor: Theme.of(context).primaryColor,
                          radius: 18,
                          child: const Icon(Icons.edit, size: 18, color: Colors.white),
                        ),
                        onPressed: () => _pickLogo(clinic),
                      ),
                    ),
                    if (clinic.logoPath != null)
                      Positioned(
                        left: -10,
                        bottom: -10,
                        child: IconButton(
                          icon: const CircleAvatar(
                            backgroundColor: Colors.red,
                            radius: 18,
                            child: Icon(Icons.delete, size: 18, color: Colors.white),
                          ),
                          onPressed: () => clinic.clearLogo(),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // Header Logo Section
              const Text(
                'Clinic Header Logo',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Center(
                child: Stack(
                  children: [
                    Container(
                      width: double.infinity,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: clinic.headerLogoPath != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(File(clinic.headerLogoPath!), fit: BoxFit.contain),
                            )
                          : const Icon(Icons.image, size: 32, color: Colors.grey),
                    ),
                    Positioned(
                      right: -10,
                      bottom: -10,
                      child: IconButton(
                        icon: CircleAvatar(
                          backgroundColor: Theme.of(context).primaryColor,
                          radius: 18,
                          child: const Icon(Icons.edit, size: 18, color: Colors.white),
                        ),
                        onPressed: () => _pickHeaderLogo(clinic),
                      ),
                    ),
                    if (clinic.headerLogoPath != null)
                      Positioned(
                        left: -10,
                        bottom: -10,
                        child: IconButton(
                          icon: const CircleAvatar(
                            backgroundColor: Colors.red,
                            radius: 18,
                            child: Icon(Icons.delete, size: 18, color: Colors.white),
                          ),
                          onPressed: () => clinic.clearHeaderLogo(),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              TextField(
                controller: _nameController,
                decoration: InputDecoration(labelText: l10n.translate('clinic_name')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _addressController,
                decoration: InputDecoration(labelText: l10n.translate('address')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phoneController,
                decoration: InputDecoration(labelText: l10n.translate('phone')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailController,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _facebookController,
                decoration: const InputDecoration(labelText: 'Facebook Link', prefixIcon: Icon(Icons.link)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _instagramController,
                decoration: const InputDecoration(labelText: 'Instagram Link', prefixIcon: Icon(Icons.camera_alt)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _whatsappController,
                decoration: const InputDecoration(labelText: 'WhatsApp Number/Link', prefixIcon: Icon(Icons.chat)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _websiteController,
                decoration: const InputDecoration(labelText: 'Website', prefixIcon: Icon(Icons.language)),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                     clinic.updateInfo(
                      name: _nameController.text,
                      address: _addressController.text,
                      phone: _phoneController.text,
                      email: _emailController.text,
                      facebook: _facebookController.text,
                      instagram: _instagramController.text,
                      whatsapp: _whatsappController.text,
                      website: _websiteController.text,
                    );
                    // Update L10nProvider local state for UI consistency
                    l10n.setClinicName(_nameController.text);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Clinic info updated')),
                    );
                  },
                  child: Text(l10n.translate('save')),
                ),
              ),
              const SizedBox(height: 40),
              const Text(
                'Digital Signature',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (clinic.signaturePath != null) ...[
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      Image.file(File(clinic.signaturePath!), height: 100),
                      TextButton.icon(
                        onPressed: () => clinic.clearSignature(),
                        icon: const Icon(Icons.delete, color: Colors.red),
                        label: const Text('Remove Signature', style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                const Text('No signature saved. Draw below:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                SignaturePad(
                  onSave: (file) => clinic.setSignature(file),
                  onClear: () {},
                ),
              ],
              const SizedBox(height: 40),
              
              // Footer Logo Section
              const Text(
                'Clinic Footer Logo',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Center(
                child: Stack(
                  children: [
                    Container(
                      width: 120,
                      height: 60,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: clinic.footerLogoPath != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(File(clinic.footerLogoPath!), fit: BoxFit.contain),
                            )
                          : const Icon(Icons.image, size: 32, color: Colors.grey),
                    ),
                    Positioned(
                      right: -10,
                      bottom: -10,
                      child: IconButton(
                        icon: CircleAvatar(
                          backgroundColor: Theme.of(context).primaryColor,
                          radius: 18,
                          child: const Icon(Icons.edit, size: 18, color: Colors.white),
                        ),
                        onPressed: () => _pickFooterLogo(clinic),
                      ),
                    ),
                    if (clinic.footerLogoPath != null)
                      Positioned(
                        left: -10,
                        bottom: -10,
                        child: IconButton(
                          icon: const CircleAvatar(
                            backgroundColor: Colors.red,
                            radius: 18,
                            child: Icon(Icons.delete, size: 18, color: Colors.white),
                          ),
                          onPressed: () => clinic.clearFooterLogo(),
                        ),
                      ),
                  ],
                ),
              ),
              
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}
