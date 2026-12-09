import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:flutter_thermal_printer/utils/printer.dart' show Printer;
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc_pos;
import '../providers/printer_provider.dart';
import '../services/printer_service.dart';
import '../providers/l10n_provider.dart';
import 'server_printers_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class PrinterScreen extends StatefulWidget {
  const PrinterScreen({super.key});

  @override
  State<PrinterScreen> createState() => _PrinterScreenState();
}

class _PrinterScreenState extends State<PrinterScreen> {
  final GlobalKey _printKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<PrinterProvider>();
      if (provider.shouldAutoScan) {
        provider.setShouldAutoScan(false);
        provider.searchDevices();
      }
    });
  }

  Future<void> _captureAndPrint(PrinterProvider provider) async {
    try {
      final boundary = _printKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      // Increase pixel ratio for better quality
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      await provider.printReceiptImage(bytes);
    } catch (e) {
      debugPrint('Error capturing image: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.read<L10nProvider>().isArabic ? 'خطأ في إنشاء الإيصال' : 'Error generating receipt'}: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: Text(l10n.translate('printer_settings')),
            actions: [
              Consumer<PrinterProvider>(
                builder: (context, provider, child) => IconButton(
                  icon: const Icon(Icons.settings),
                  tooltip: l10n.translate('settings'),
                  onPressed: () => _showPrinterSettingsModal(context, provider, l10n),
                ),
              ),
            ],
          ),
          body: Consumer<PrinterProvider>(
            builder: (context, provider, child) {
              return Column(
                children: [
                  if (kIsWeb || provider.viaServer)
                    Material(
                      color: Colors.blue.shade50,
                      child: ListTile(
                        leading: Icon(Icons.dns_outlined, color: Colors.blue.shade800),
                        title: Text(l10n.isArabic ? 'الطباعة عبر طابعة السيرفر' : "Printing on the server's printer"),
                        subtitle: Text(provider.viaServer
                            ? (l10n.isArabic ? 'الإيصالات تُطبع على: ${provider.connectionStatus.replaceFirst('Server: ', '')}' : 'Receipts print on: ${provider.connectionStatus.replaceFirst('Server: ', '')}')
                            : (l10n.isArabic ? 'المتصفح لا يتصل بالطابعة مباشرة. أضف طابعة على السيرفر من هنا.' : "The browser can't reach a printer itself. Add one on the server here.")),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerPrintersScreen())),
                      ),
                    ),
                  // Connection Status and Controls
                  Container(
                    padding: const EdgeInsets.all(16.0),
                    color: Colors.grey.shade100,
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text('${l10n.translate('status')}: ${provider.connectionStatus}', 
                                   style: TextStyle(
                                     fontWeight: FontWeight.bold,
                                     color: provider.isConnected ? Colors.green : Colors.red
                                   )),
                            ),
                            if (provider.isConnected)
                              TextButton.icon(
                                icon: const Icon(Icons.link_off, color: Colors.red),
                                label: Text(l10n.translate('disconnect'), style: const TextStyle(color: Colors.red)),
                                onPressed: provider.disconnect,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.search),
                                label: Text(l10n.translate('scan_devices')),
                                onPressed: provider.isLoading ? null : provider.searchDevices,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.print),
                                label: Text(l10n.translate('test_print')),
                                onPressed: provider.isConnected 
                                  ? () => _captureAndPrint(provider)
                                  : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  
                  // Device List
                  if (provider.isLoading)
                    const Expanded(child: Center(child: CircularProgressIndicator()))
                  else if (provider.isBluetoothOff)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.bluetooth_disabled, size: 64, color: Colors.orange),
                            const SizedBox(height: 16),
                            Text(
                              l10n.isArabic ? 'البلوتوث مطفأ' : 'Bluetooth is turned off',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Text(l10n.isArabic ? 'فعّل البلوتوث للاتصال بالطابعة.' : 'Please enable Bluetooth to connect to a printer.'),
                            const SizedBox(height: 24),
                            ElevatedButton(
                              onPressed: () {
                                // Open Bluetooth settings
                                // Since we don't have a direct package for settings, we rely on the user.
                                // But we can try openAppSettings from permission_handler if imported (it's in provider file, not here).
                                // For now, just a re-scan button which will re-trigger the check.
                                provider.searchDevices();
                              },
                              child: Text(l10n.isArabic ? 'إعادة المحاولة / بحث' : 'Try again / Scan'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (provider.devices.isEmpty && provider.lastPrinterName == null)
                     Expanded(
                      child: Center(
                        child: Text(l10n.translate('no_devices')),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView(
                        children: [
                          if (provider.lastPrinterName != null) ...[
                            // Try to find the last used printer in the currently scanned devices
                            ...provider.devices
                                .where((d) => (d.address != null && d.address == provider.lastPrinterAddress) || d.name == provider.lastPrinterName)
                                .take(1)
                                .map((device) => Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                                      child: Text(
                                        l10n.translate('previously_used'),
                                        style: TextStyle(
                                          color: Colors.blue.shade700,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                    ),
                                    _buildDeviceTile(context, provider, device, l10n, isSaved: true),
                                    const Divider(),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                                      child: Text(
                                        l10n.translate('available_devices'),
                                        style: TextStyle(
                                          color: Colors.grey.shade700,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                )),
                            
                            // If it wasn't found in scanned devices, show a "Searching/Not Found" status if it's the only info we have
                            if (!provider.devices.any((d) => (d.address != null && d.address == provider.lastPrinterAddress) || d.name == provider.lastPrinterName))
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.translate('previously_used'),
                                      style: TextStyle(color: Colors.blue.shade700, fontWeight: FontWeight.bold, fontSize: 12),
                                    ),
                                    ListTile(
                                      leading: const Icon(Icons.print_disabled, color: Colors.grey),
                                      title: Text(provider.lastPrinterName!),
                                      subtitle: Text(provider.isLoading ? (l10n.isArabic ? 'جارِ البحث...' : 'Searching...') : (l10n.isArabic ? 'لم يظهر في آخر بحث' : 'Not found in recent scan')),
                                      onTap: provider.isLoading ? null : () => provider.searchDevices(),
                                    ),
                                    const Divider(),
                                  ],
                                ),
                              ),
                          ],
                          
                          // Show other devices
                          ...provider.devices
                              .where((d) => (d.address == null || d.address != provider.lastPrinterAddress) && d.name != provider.lastPrinterName)
                              .map((device) => _buildDeviceTile(context, provider, device, l10n)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        
        // Hidden Receipt Widget for Generation
        Transform.translate(
          offset: const Offset(-9999, 0),
          child: RepaintBoundary(
            key: _printKey,
            child: Material(
              color: Colors.white,
              child: Container(
                width: 380, 
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 10),
                color: Colors.white,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Text(
                      'TEST: ',
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.black,
                      ),
                    ),
                    Text(
                      'مرحبا بك',
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.black,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showPrinterSettingsModal(BuildContext context, PrinterProvider provider, L10nProvider l10n) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.translate('printer_settings'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            ListTile(
              title: Text(l10n.isArabic ? 'حجم الورق' : 'Paper size'),
              trailing: DropdownButton<esc_pos.PaperSize>(
                value: provider.paperSize,
                onChanged: (val) {
                  if (val != null) provider.setPaperSize(val);
                },
                items: const [
                  DropdownMenuItem(value: esc_pos.PaperSize.mm58, child: Text('58mm')),
                  DropdownMenuItem(value: esc_pos.PaperSize.mm80, child: Text('80mm')),
                ],
              ),
            ),
            ListTile(
              title: Text(l10n.isArabic ? 'سرعة الطباعة' : 'Print speed'),
              trailing: DropdownButton<PrintSpeed>(
                value: provider.printSpeed,
                onChanged: (val) {
                  if (val != null) provider.setPrintSpeed(val);
                },
                items: PrintSpeed.values.map((s) => DropdownMenuItem(
                  value: s,
                  child: Text(s.name.toUpperCase()),
                )).toList(),
              ),
            ),
            ListTile(
              title: Text(l10n.isArabic ? 'طريقة الاتصال' : 'Connection mode'),
              trailing: DropdownButton<PrinterType>(
                value: provider.connectionType,
                onChanged: (val) {
                  if (val != null) provider.setConnectionType(val);
                },
                items: const [
                  DropdownMenuItem(value: PrinterType.bluetooth, child: Text('Bluetooth')),
                  DropdownMenuItem(value: PrinterType.usb, child: Text('USB')),
                ],
              ),
            ),
            const Divider(),
            SwitchListTile(
              title: Text(l10n.isArabic ? 'وضع الحزمة الواحدة' : 'Single packet mode'),
              subtitle: Text(l10n.isArabic ? 'بدء فوري وطباعة متواصلة (يعالج الخطوط البيضاء)' : 'Instant start, fast & continuous (fixes white lines)'),
              value: provider.isSinglePacket,
              onChanged: (val) => provider.setSinglePacket(val),
            ),
          ],
        ),
      ),
    );
  }
  Widget _buildDeviceTile(BuildContext context, PrinterProvider provider, Printer device, L10nProvider l10n, {bool isSaved = false}) {
    final isConnected = device.name == provider.connectedDevice?.name;
    
    return ListTile(
      leading: Icon(
        Icons.print, 
        color: isConnected ? Colors.blue : (isSaved ? Colors.blueGrey : Colors.grey)
      ),
      title: Text(device.name ?? 'Unknown Device'),
      subtitle: Text(isSaved ? 'Saved Printer' : 'Thermal Printer'),
      trailing: isConnected && provider.isConnected
        ? const Icon(Icons.check_circle, color: Colors.green)
        : SizedBox(
            width: 100,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => provider.connect(device),
              child: Text(l10n.translate('connect'), style: const TextStyle(fontSize: 12)),
            ),
          ),
      onTap: () => provider.connect(device),
    );
  }
}
