import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../services/server_license.dart';

/// The clinic server's licence: its state, this server's device number (for the licensing portal), and
/// activation with a code from the system's administration. The server decides who may activate (an admin).
class ServerLicenseScreen extends StatefulWidget {
  const ServerLicenseScreen({super.key});

  @override
  State<ServerLicenseScreen> createState() => _ServerLicenseScreenState();
}

class _ServerLicenseScreenState extends State<ServerLicenseScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ServerLicense.instance.refresh();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      _code.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on ClinicSystemApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    return ChangeNotifierProvider.value(
      value: ServerLicense.instance,
      child: Consumer<ServerLicense>(builder: (context, license, _) {
        final activated = license.isActive || license.isStopped;
        return Scaffold(
          appBar: AppBar(title: Text(ar ? 'ترخيص السيرفر' : 'Server licence')),
          body: RefreshIndicator(
            onRefresh: license.refresh,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (!license.known)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(ar ? 'لا تتوفر معلومات الترخيص' : 'No licence information'),
                    subtitle: Text(ar
                        ? 'السيرفر غير متصل أو إصداره أقدم من نظام التراخيص.'
                        : 'The server is not reachable, or its version predates licences.'),
                  ),
                )
              else ...[
                _StatusCard(license: license, ar: ar),
                const SizedBox(height: 12),
                Card(
                  child: Column(children: [
                    ListTile(
                      leading: const Icon(Icons.memory),
                      title: Text(ar ? 'رقم جهاز السيرفر' : 'Server device number'),
                      subtitle: SelectableText(license.machineId, textDirection: TextDirection.ltr),
                      trailing: IconButton(
                        tooltip: ar ? 'نسخ' : 'Copy',
                        icon: const Icon(Icons.copy),
                        onPressed: () => Clipboard.setData(ClipboardData(text: license.machineId)),
                      ),
                    ),
                    if (license.licensedTo != null && license.licensedTo!.isNotEmpty)
                      ListTile(
                        leading: const Icon(Icons.apartment),
                        title: Text(ar ? 'مرخّص لـ' : 'Licensed to'),
                        subtitle: Text(license.licensedTo!),
                      ),
                    if (license.code != null)
                      ListTile(
                        leading: const Icon(Icons.vpn_key_outlined),
                        title: Text(ar ? 'رمز التفعيل' : 'Activation code'),
                        subtitle: Text(license.code!, textDirection: TextDirection.ltr),
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
                if (!activated)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(ar ? 'تفعيل السيرفر' : 'Activate the server',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          ar
                              ? 'اكتب رمز التفعيل من إدارة النظام. يُربط الرمز بجهاز السيرفر، ويحتاج جهاز السيرفر اتصالاً بالإنترنت لحظة التفعيل.'
                              : 'Enter the activation code from the system administration. It is bound to the server device, which needs internet at activation.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _code,
                          textDirection: TextDirection.ltr,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            hintText: 'XXXX-XXXX-XXXX-XXXX',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(
                                    () => ClinicSystemApiService().activateServerLicense(_code.text.trim()),
                                    ar ? 'تم تفعيل السيرفر' : 'Server activated',
                                  ),
                          icon: _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.verified_outlined),
                          label: Text(ar ? 'تفعيل' : 'Activate'),
                        ),
                      ]),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ClinicSystemApiService().checkServerLicense(),
                              ar ? 'تم التحقق من الترخيص' : 'Licence checked',
                            ),
                    icon: const Icon(Icons.sync),
                    label: Text(ar ? 'تحقّق من الترخيص الآن' : 'Check the licence now'),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
                ],
              ],
            ]),
          ),
        );
      }),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final ServerLicense license;
  final bool ar;
  const _StatusCard({required this.license, required this.ar});

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String title) = switch (license.state) {
      'ACTIVE' => (Colors.green.shade700, Icons.verified, ar ? 'السيرفر مفعّل' : 'Server activated'),
      'TRIAL' => (
          Colors.blue.shade700,
          Icons.hourglass_bottom,
          ar ? 'نسخة تجريبية · باقي ${license.trialDaysLeft} يوم' : 'Trial · ${license.trialDaysLeft} days left'
        ),
      'EXPIRED' => (Colors.orange.shade800, Icons.lock_clock, ar ? 'انتهت الفترة التجريبية' : 'Trial ended'),
      _ => (Colors.red.shade700, Icons.block, ar ? 'السيرفر موقوف' : 'Server stopped'),
    };
    return Card(
      color: color.withValues(alpha: 0.1),
      child: ListTile(
        leading: Icon(icon, color: color, size: 32),
        title: Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
        subtitle: Text(license.message),
      ),
    );
  }
}
