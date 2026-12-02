import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/api_config.dart';
import '../providers/l10n_provider.dart';
import '../services/connection_monitor.dart';
import '../services/server_discovery_service.dart';
import '../theme/app_theme.dart';
import 'qr_scanner_dialog.dart';

/// Lets the user connect to a clinic-host server without typing its IP address by hand — the
/// same broadcast-discovery experience Mikrotik's Winbox offers for finding routers on a LAN.
/// Falls back to QR scanning (server already shows one) or manual entry when broadcast can't
/// reach the server (e.g. it's on a different subnet through the hotspot).
class ServerDiscoveryDialog extends StatefulWidget {
  const ServerDiscoveryDialog({super.key});

  @override
  State<ServerDiscoveryDialog> createState() => _ServerDiscoveryDialogState();
}

class _ServerDiscoveryDialogState extends State<ServerDiscoveryDialog> {
  final _discovery = ServerDiscoveryService();
  bool _isSearching = true;
  List<DiscoveredServer> _found = [];
  bool _showManualEntry = false;
  final _manualController = TextEditingController();
  String? _manualError;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _manualController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _isSearching = true;
      _found = [];
    });
    final results = await _discovery.discover();
    if (!mounted) return;
    setState(() {
      _found = results;
      _isSearching = false;
    });
  }

  Future<void> _selectServer(String baseUrl, {String? name}) async {
    await ApiConfig.setBaseUrl(baseUrl);
    if (name != null) await ConnectionMonitor.rememberServerName(name);
    unawaited(ConnectionMonitor.instance.checkNow());
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _scanQr() async {
    final code = await showDialog<String>(
      context: context,
      builder: (context) => const QRScannerDialog(),
    );
    if (code == null) return;
    if (!code.startsWith('http://') && !code.startsWith('https://')) {
      if (!mounted) return;
      final l10n = context.read<L10nProvider>();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.translate('invalid_server_address'))),
      );
      return;
    }
    await _selectServer(code);
  }

  void _submitManualAddress() {
    final l10n = context.read<L10nProvider>();
    var value = _manualController.text.trim();
    if (value.isEmpty) {
      setState(() => _manualError = l10n.translate('invalid_server_address'));
      return;
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      setState(() => _manualError = l10n.translate('invalid_server_address'));
      return;
    }
    _selectServer(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.translate('find_server'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            Text(
              '${l10n.translate('current_server')}: ${ApiConfig.baseUrl}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            if (_isSearching)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(l10n.translate('searching_for_server'), textAlign: TextAlign.center),
                  ],
                ),
              )
            else if (_found.isNotEmpty) ...[
              Text(l10n.translate('servers_found'), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _found.length,
                  itemBuilder: (context, index) {
                    final server = _found[index];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: AppTheme.primaryColor,
                        child: Icon(Icons.dns, color: Colors.white),
                      ),
                      title: Text(server.name),
                      subtitle: Text('${server.ip}:${server.port}'),
                      onTap: () => _selectServer(server.baseUrl, name: server.name),
                    );
                  },
                ),
              ),
              TextButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.translate('rescan')),
              ),
            ] else ...[
              Text(l10n.translate('no_servers_found'), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                l10n.translate('no_servers_found_hint'),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.translate('rescan')),
              ),
            ],
            const Divider(height: 32),
            OutlinedButton.icon(
              onPressed: _scanQr,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(l10n.translate('scan_qr_instead')),
            ),
            const SizedBox(height: 8),
            if (_showManualEntry) ...[
              TextField(
                controller: _manualController,
                decoration: InputDecoration(
                  labelText: l10n.translate('server_address'),
                  hintText: l10n.translate('server_address_hint'),
                  errorText: _manualError,
                ),
                onChanged: (_) {
                  if (_manualError != null) setState(() => _manualError = null);
                },
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _submitManualAddress,
                child: Text(l10n.translate('use_this_server')),
              ),
            ] else
              TextButton(
                onPressed: () => setState(() => _showManualEntry = true),
                child: Text(l10n.translate('enter_address_manually')),
              ),
          ],
        ),
      ),
    );
  }
}
