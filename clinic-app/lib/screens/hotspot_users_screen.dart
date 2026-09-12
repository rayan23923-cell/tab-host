import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../providers/router_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/ticket_provider.dart';
import '../models/hotspot_user.dart';
import '../models/ticket_template.dart';
import '../providers/l10n_provider.dart';
import '../widgets/ticket_renderer.dart';
import 'dart:ui' as ui;
import 'dart:async';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import '../utils/pdf_utils.dart';

class HotspotUsersScreen extends StatefulWidget {
  const HotspotUsersScreen({super.key});

  @override
  State<HotspotUsersScreen> createState() => _HotspotUsersScreenState();
}

class _HotspotUsersScreenState extends State<HotspotUsersScreen> {
  final Set<String> _selectedIds = {};
  bool _selectAll = false;
  final GlobalKey _printKey = GlobalKey();
  Map<String, String>? _currentPrintData;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<RouterProvider>().loadHotspotUsers();
    });
  }

  void _toggleSelectAll(bool? value, List<HotspotUser> users) {
    setState(() {
      _selectAll = value ?? false;
      if (_selectAll) {
        _selectedIds.addAll(users.map((u) => u.id));
      } else {
        _selectedIds.clear();
      }
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        _selectAll = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  List<HotspotUser> _getSelectedUsers(List<HotspotUser> allUsers) {
    return allUsers.where((u) => _selectedIds.contains(u.id)).toList();
  }

  Future<void> _printSelected(BuildContext context) async {
    final routerProvider = context.read<RouterProvider>();
    final printerProvider = context.read<PrinterProvider>();
    final ticketProvider = context.read<TicketProvider>();
    final hotspotUsers = routerProvider.hotspotUsers;
    final selected = hotspotUsers.where((u) => _selectedIds.contains(u.id)).toList();

    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No users selected')));
      return;
    }

    if (!printerProvider.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Printer not connected')));
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Printing ${selected.length} tickets...')));

    for (final user in selected) {
      final completer = Completer<void>();
      
      setState(() {
        _currentPrintData = {
          'username': user.name,
          'password': user.password ?? '',
          'profile': user.profile ?? '',
          'comment': user.comment ?? '',
          'limit-uptime': user.limitUptime ?? '',
          'prefix': '',
          'suffix': '',
        };
        debugPrint('Setting print data for ${user.name}');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            debugPrint('PostFrameCallback for ${user.name}');
            completer.complete();
          }
        });
      });

      await completer.future;
      // Allow extra time for layout/images
      await Future.delayed(const Duration(milliseconds: 800));

      try {
        if (_printKey.currentContext == null) {
          debugPrint('Error: _printKey.currentContext is null');
          continue;
        }
        final RenderRepaintBoundary boundary = _printKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        
        // Wait until painted
        int retries = 0;
        while (boundary.debugNeedsPaint && retries < 10) {
          debugPrint('Boundary still needs paint for ${user.name} (Retry $retries)');
          await Future.delayed(const Duration(milliseconds: 200));
          retries++;
        }

        if (boundary.debugNeedsPaint) {
            debugPrint('CRITICAL: Boundary never painted for ${user.name}');
        }

        final ui.Image image = await boundary.toImage(pixelRatio: 2.0); // Slightly lower ratio for speed
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          debugPrint('Sending image to printer for ${user.name} (${byteData.lengthInBytes} bytes)');
          await printerProvider.printReceiptImage(byteData.buffer.asUint8List());
          // Wait 1.5s after each ticket to allow the printer buffer to process and avoid skipping
          await Future.delayed(const Duration(milliseconds: 1500));
        }
      } catch (e) {
        debugPrint('Render error for user ${user.name}: $e');
        // If it fails with 'debugNeedsPaint', it means it's NOT on screen enough to be painted
      }
    }
    
    routerProvider.beep();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Printing complete')));
    }
  }

  Future<void> _exportPdf(BuildContext context) async {
    final routerProvider = context.read<RouterProvider>();
    final selected = _getSelectedUsers(routerProvider.hotspotUsers);
    
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No users selected')));
      return;
    }
    try {
      final l10n = context.read<L10nProvider>();
      final bool isArabic = l10n.isArabic;
      final theme = await PdfUtils.getPdfTheme();
      final pdf = pw.Document();
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          theme: theme,
          textDirection: isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          build: (pw.Context context) {
            return [
              pw.Header(level: 0, child: pw.Text(PdfUtils.reshape(isArabic ? 'قائمة مستخدمي الهوتسبوت' : 'Hotspot Users List', reverse: isArabic))),
              pw.Table.fromTextArray(
                context: context,
                data: <List<String>>[
                  <String>['Name', 'Password', 'Profile', 'Comment', 'Uptime Limit']
                      .map((s) => PdfUtils.reshape(s, reverse: isArabic)).toList(),
                  ...selected.map((u) => [
                    PdfUtils.reshape(u.name, reverse: isArabic),
                    u.password ?? '',
                    PdfUtils.reshape(u.profile ?? '', reverse: isArabic),
                    PdfUtils.reshape(u.comment ?? '', reverse: isArabic),
                    u.limitUptime ?? ''
                  ])
                ],
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
            ];
          },
        ),
      );

      final output = await getTemporaryDirectory();
      final file = File('${output.path}/hotspot_users.pdf');
      await file.writeAsBytes(await pdf.save());
      await Share.shareXFiles([XFile(file.path)], text: 'Hotspot Users PDF');
    } catch (e) {
      debugPrint('Error exporting PDF: $e');
    }
  }

  Future<void> _exportCsv(BuildContext context) async {
    final routerProvider = context.read<RouterProvider>();
    final selected = _getSelectedUsers(routerProvider.hotspotUsers);

    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No users selected')));
      return;
    }

    try {
      final buffer = StringBuffer();
      buffer.writeln('Name,Password,Profile,Comment,Uptime Limit,Bytes Limit');
      
      for (final user in selected) {
        String escape(String? s) {
          if (s == null) return '';
          if (s.contains(',') || s.contains('"') || s.contains('\n')) {
            return '"${s.replaceAll('"', '""')}"';
          }
          return s;
        }
        buffer.write(escape(user.name));
        buffer.write(',');
        buffer.write(escape(user.password));
        buffer.write(',');
        buffer.write(escape(user.profile));
        buffer.write(',');
        buffer.write(escape(user.comment));
        buffer.write(',');
        buffer.write(escape(user.limitUptime));
        buffer.write(',');
        buffer.writeln(escape(user.limitBytesTotal));
      }

      final output = await getTemporaryDirectory();
      final file = File('${output.path}/hotspot_users.csv');
      await file.writeAsString(buffer.toString());
      await Share.shareXFiles([XFile(file.path)], text: 'Hotspot Users CSV');
    } catch (e) {
      debugPrint('Error exporting CSV: $e');
    }
  }

  void _showAddUserDialog() {
    final nameController = TextEditingController();
    final passwordController = TextEditingController();
    final profileController = TextEditingController(text: 'default');
    final commentController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Hotspot User'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Username')),
              TextField(controller: passwordController, decoration: const InputDecoration(labelText: 'Password')),
              TextField(controller: profileController, decoration: const InputDecoration(labelText: 'Profile')),
              TextField(controller: commentController, decoration: const InputDecoration(labelText: 'Comment')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              if (name.isEmpty) return;
              
              final success = await context.read<RouterProvider>().addHotspotUser(
                name: name,
                password: passwordController.text,
                profile: profileController.text,
                comment: commentController.text,
              );
              
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(success ? 'User added' : 'Failed to add user')),
                );
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _showEditUserDialog(HotspotUser user) {
    final nameController = TextEditingController(text: user.name);
    final passwordController = TextEditingController(text: user.password);
    final profileController = TextEditingController(text: user.profile);
    final commentController = TextEditingController(text: user.comment);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Hotspot User'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Username')),
              TextField(controller: passwordController, decoration: const InputDecoration(labelText: 'Password')),
              TextField(controller: profileController, decoration: const InputDecoration(labelText: 'Profile')),
              TextField(controller: commentController, decoration: const InputDecoration(labelText: 'Comment')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final success = await context.read<RouterProvider>().updateHotspotUser(
                id: user.id,
                name: nameController.text,
                password: passwordController.text,
                profile: profileController.text,
                comment: commentController.text,
              );
              
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(success ? 'User updated' : 'Failed to update user')),
                );
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(HotspotUser user) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete User'),
        content: Text('Are you sure you want to delete user "${user.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final success = await context.read<RouterProvider>().deleteHotspotUser(user.id);
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(success ? 'User deleted' : 'Failed to delete user')),
                );
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hotspot Users'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => context.read<RouterProvider>().loadHotspotUsers(),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'Print') _printSelected(context);
              if (value == 'PDF') _exportPdf(context);
              if (value == 'Excel') _exportCsv(context);
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'Print', child: ListTile(leading: Icon(Icons.print), title: Text('Print Selected'))),
              const PopupMenuItem(value: 'PDF', child: ListTile(leading: Icon(Icons.picture_as_pdf), title: Text('Save PDF'))),
              const PopupMenuItem(value: 'Excel', child: ListTile(leading: Icon(Icons.table_chart), title: Text('Save Excel/CSV'))),
            ],
          ),
        ],
      ),
      body: Consumer<RouterProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading && provider.hotspotUsers.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          final users = provider.hotspotUsers;
          if (users.isEmpty) return const Center(child: Text('No users found.'));

          return Stack(
            children: [
              // 1. All users and list view
              Column(
                children: [
                  CheckboxListTile(
                    value: _selectAll,
                    title: Text('Select All (${users.length})'),
                    onChanged: (val) => _toggleSelectAll(val, users),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      itemCount: users.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final user = users[index];
                        final isSelected = _selectedIds.contains(user.id);
                        return ListTile(
                          leading: Checkbox(
                            value: isSelected,
                            onChanged: (_) => _toggleSelection(user.id),
                          ),
                          title: Text(user.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (user.password != null) Text('Pass: ${user.password}'),
                              Text('Profile: ${user.profile ?? ""}'),
                              if (user.comment != null) Text('Note: ${user.comment}', style: const TextStyle(fontStyle: FontStyle.italic)),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(icon: const Icon(Icons.edit, color: Colors.blue), onPressed: () => _showEditUserDialog(user)),
                              IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _confirmDelete(user)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  if (_selectedIds.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      color: Colors.blue.shade50,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('${_selectedIds.length} selected'),
                          Row(
                            children: [
                              IconButton(icon: const Icon(Icons.print), onPressed: () => _printSelected(context)),
                              IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _exportPdf(context)),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              // 2. Hidden renderer on TOP but mostly transparent (forced to paint but invisible)
              Positioned(
                left: -400, // Still keep it technically "on screen" for the stack but mostly out of center
                top: 0,
                child: Opacity(
                  opacity: 0.01,
                  child: IgnorePointer(
                    child: Consumer<TicketProvider>(
                      builder: (context, tp, _) => RepaintBoundary(
                        key: _printKey,
                        child: Material(
                          child: SizedBox(
                            width: 384, // Fixed 58mm printer width
                            child: TicketRenderer(
                              template: tp.getEffectiveTemplate(TicketTemplateType.hotspot)!,
                              data: _currentPrintData ?? {},
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddUserDialog,
        child: const Icon(Icons.add),
      ),
    );
  }
}
