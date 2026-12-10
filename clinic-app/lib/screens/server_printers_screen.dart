import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../services/clinic_system_api_service.dart' show ClinicSystemApiException;
import '../services/server_print_service.dart';

/// Settings > Printing > Server printers: the printers attached to the clinic server machine
/// (USB, Bluetooth, Windows printers or network printers). The browser version sends its prints
/// there; any device can choose to as well.
class ServerPrintersScreen extends StatefulWidget {
  const ServerPrintersScreen({super.key});

  @override
  State<ServerPrintersScreen> createState() => _ServerPrintersScreenState();
}

class _ServerPrintersScreenState extends State<ServerPrintersScreen> {
  final _server = ServerPrintService.instance;
  bool _loading = true;
  String? _busyId;
  int? _pendingFeed;

  @override
  void initState() {
    super.initState();
    _server.addListener(_changed);
    _reload();
  }

  @override
  void dispose() {
    _server.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    await _server.refresh(force: true);
    if (mounted) setState(() => _loading = false);
  }

  bool get _ar => context.read<L10nProvider>().isArabic;
  String _t(String ar, String en) => _ar ? ar : en;

  void _say(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? Colors.red.shade700 : null));
  }

  String _err(Object e) => e is ClinicSystemApiException ? e.message : '$e';

  Future<void> _run(String id, Future<void> Function() action, String done) async {
    setState(() => _busyId = id);
    try {
      await action();
      if (mounted) _say(done);
    } catch (e) {
      if (mounted) _say(_err(e), error: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _kindLabel(String kind) {
    for (final t in _server.transports) {
      if (t.kind == kind) return _ar ? t.labelAr : t.labelEn;
    }
    return kind;
  }

  @override
  Widget build(BuildContext context) {
    context.watch<L10nProvider>();
    final canEdit = context.watch<PermissionProvider>().canAccess('printers');
    return DefaultTabController(
      length: 4,
      initialIndex: 1,
      child: Builder(builder: (context) {
        final tabs = DefaultTabController.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(_t('طابعات السيرفر', 'Server printers')),
            actions: [IconButton(onPressed: _loading ? null : _reload, icon: const Icon(Icons.refresh), tooltip: _t('تحديث', 'Refresh'))],
            bottom: TabBar(
              isScrollable: true,
              tabs: [
                Tab(icon: const Icon(Icons.tune), text: _t('عام', 'General')),
                Tab(icon: const Icon(Icons.receipt_long), text: _t('الحرارية', 'Thermal')),
                Tab(icon: const Icon(Icons.description_outlined), text: 'A4 / A5'),
                Tab(icon: const Icon(Icons.history), text: _t('السجل', 'History')),
              ],
            ),
          ),
          floatingActionButton: canEdit
              ? AnimatedBuilder(
                  animation: tabs,
                  builder: (_, __) => tabs.index == 1 || tabs.index == 2
                      ? FloatingActionButton.extended(
                          onPressed: () => _openEditor(null, role: tabs.index == 2 ? ServerPrintService.roleDocument : ServerPrintService.roleReceipt),
                          icon: const Icon(Icons.add),
                          label: Text(_t('إضافة طابعة', 'Add printer')),
                        )
                      : const SizedBox.shrink(),
                )
              : null,
          body: Column(
            children: [
              if (_loading) const LinearProgressIndicator(),
              Expanded(
                child: TabBarView(
                  children: [
                    _generalTab(),
                    _roleTab(ServerPrintService.roleReceipt, canEdit),
                    _roleTab(ServerPrintService.roleDocument, canEdit),
                    _historyTab(),
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _generalTab() {
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              value: _server.enabled,
              onChanged: (v) => _server.setEnabled(v),
              title: Text(_t('الطباعة عبر السيرفر', 'Print through the server')),
              subtitle: Text(_t(
                kIsWeb
                    ? 'الوصفات والإيصالات تُرسل إلى السيرفر فيطبعها على طابعته. أطفئها لاستخدام مربع الطباعة في المتصفح.'
                    : 'ترسل هذا الجهاز طبعاته إلى طابعة السيرفر بدل الطابعة الموصولة به.',
                kIsWeb
                    ? 'Prescriptions and receipts are sent to the server, which prints them. Turn off to use the browser print dialog.'
                    : 'This device sends its prints to the server printer instead of its own printer.',
              )),
              secondary: const Icon(Icons.dns_outlined),
            ),
          ),
          if (_server.lastError != null && !_loading)
            Card(
              color: Colors.red.shade50,
              child: ListTile(
                leading: Icon(Icons.error_outline, color: Colors.red.shade700),
                title: Text(_t('تعذر الاتصال بالسيرفر', 'Could not reach the server')),
                subtitle: Text(_server.lastError!),
              ),
            ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.receipt_long),
                  title: Text(_t('طابعة الإيصالات', 'Receipt printer')),
                  subtitle: Text(_server.receiptPrinter == null
                      ? _t('غير محددة — تُطبع الإيصالات كـ PDF', 'None — receipts print as a PDF')
                      : '${_server.receiptPrinter!.name} · ${_server.receiptPrinter!.paperWidth} mm'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(_t('طابعة المستندات', 'Document printer')),
                  subtitle: Text(_server.documentPrinter?.name ?? _t('غير محددة — يفتح مربع الطباعة في المتصفح', 'None — the browser print dialog opens')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _t(
              'تلميح: طابعة البلوتوث تُقرن أولاً بجهاز السيرفر من إعدادات البلوتوث. على ويندوز تظهر كمنفذ COM، وطابعة USB الحرارية تُثبّت كطابعة "Generic / Text Only" إن لم يكن لها تعريف.',
              'Tip: pair a Bluetooth printer with the server device first. On Windows it shows up as a COM port; a USB receipt printer without a driver can be added as a "Generic / Text Only" printer.',
            ),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _historyTab() {
    if (_server.recentJobs.isEmpty) {
      return Center(child: Text(_t('لا توجد طبعات بعد', 'No prints yet'), style: TextStyle(color: Colors.grey.shade600)));
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: _server.recentJobs
            .map((j) => ListTile(
                  leading: Icon(j.ok ? Icons.check_circle : Icons.error, color: j.ok ? Colors.green : Colors.red),
                  title: Text('${j.title} · ${j.printerName}'),
                  subtitle: Text([j.at, if (j.by != null) j.by!, if (j.message != null) j.message!].join(' · ')),
                ))
            .toList(),
      ),
    );
  }

  Widget _roleTab(String role, bool canEdit) {
    final isReceipt = role == ServerPrintService.roleReceipt;
    final def = isReceipt ? _server.receiptPrinter : _server.documentPrinter;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _section(isReceipt ? _t('طابعات الإيصالات والوصفات الحرارية', 'Receipt / thermal printers') : _t('طابعات المستندات A4 / A5', 'A4 / A5 document printers'), role, canEdit),
          if (isReceipt && def != null) _receiptSettings(def, canEdit),
          if (!isReceipt)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _t('حجم الورق (A4 أو A5) يُختار من إعدادات الطباعة للوصفة نفسها، والطابعة تطبع بالحجم المرسل.',
                    'The paper size (A4 or A5) comes from the prescription print settings; the printer uses the size sent.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  /// Settings of the default receipt printer: paper width and blank space before the cut.
  Widget _receiptSettings(ServerPrinterInfo p, bool canEdit) {
    Future<void> save(ServerPrinterInfo next, String done) => _run(p.id, () => _server.savePrinter(next), done);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_t('إعدادات ${p.name}', 'Settings of ${p.name}'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 12),
              Text(_t('عرض الورق', 'Paper width')),
              const SizedBox(height: 6),
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 58, label: Text(_t('58 مم', '58 mm'))),
                  ButtonSegment(value: 80, label: Text(_t('80 مم', '80 mm'))),
                ],
                selected: {p.paperWidth <= 60 ? 58 : 80},
                onSelectionChanged: !canEdit || _busyId != null
                    ? null
                    : (v) => save(p.copyWith(paperWidth: v.first), _t('تم حفظ عرض الورق', 'Paper width saved')),
              ),
              const SizedBox(height: 16),
              Text(_t('مسافة فارغة بعد انتهاء الطباعة: ${_pendingFeed ?? p.feedLines} أسطر', 'Blank space after printing: ${_pendingFeed ?? p.feedLines} lines')),
              Slider(
                value: (_pendingFeed ?? p.feedLines).toDouble().clamp(0, 10),
                min: 0,
                max: 10,
                divisions: 10,
                label: '${_pendingFeed ?? p.feedLines}',
                onChanged: canEdit ? (v) => setState(() => _pendingFeed = v.round()) : null,
                onChangeEnd: canEdit
                    ? (v) => save(p.copyWith(feedLines: v.round()), _t('تم حفظ المسافة', 'Spacing saved')).then((_) => _pendingFeed = null)
                    : null,
              ),
              Text(
                _t('تُضاف قبل القص حتى لا تنقطع نهاية الوصفة عند تمزيق الورقة.', 'Added before the cut so the end of the receipt is not torn off.'),
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton.icon(
                  onPressed: _busyId != null ? null : () => _run(p.id, () => _server.testPrint(p.id), _t('تم إرسال صفحة التجربة', 'Test page sent')),
                  icon: const Icon(Icons.print_outlined),
                  label: Text(_t('طباعة تجربة', 'Test print')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, String role, bool canEdit) {
    final list = _server.printers.where((p) => p.role == role).toList();
    final defaultId = role == ServerPrintService.roleReceipt ? _server.receiptPrinter?.id : _server.documentPrinter?.id;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    role == ServerPrintService.roleReceipt
                        ? _t('لا توجد. الإيصالات والوصفات الحرارية تُطبع كـ PDF.', 'None. Receipts and thermal prescriptions print as a PDF.')
                        : _t('لا توجد. الوصفات A4/A5 تفتح مربع الطباعة في المتصفح.', 'None. A4/A5 prescriptions open the browser print dialog.'),
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              ...list.map((p) => ListTile(
                    leading: Icon(p.id == defaultId ? Icons.star : Icons.print_outlined, color: p.id == defaultId ? Colors.amber.shade700 : null),
                    title: Text(p.name),
                    subtitle: Text([
                      _kindLabel(p.kind),
                      p.address,
                      if (p.isReceipt) '${p.paperWidth} mm',
                    ].join(' · ')),
                    trailing: _busyId == p.id
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : PopupMenuButton<String>(
                            onSelected: (v) {
                              switch (v) {
                                case 'test':
                                  _run(p.id, () => _server.testPrint(p.id), _t('تم إرسال صفحة التجربة', 'Test page sent'));
                                case 'default':
                                  _run(p.id, () => _server.setDefault(p.role, p.id), _t('أصبحت الطابعة الافتراضية', 'Now the default printer'));
                                case 'edit':
                                  _openEditor(p);
                                case 'delete':
                                  _run(p.id, () => _server.deletePrinter(p.id), _t('تم الحذف', 'Removed'));
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'test', child: Text(_t('طباعة تجربة', 'Test print'))),
                              if (canEdit && p.id != defaultId) PopupMenuItem(value: 'default', child: Text(_t('اجعلها الافتراضية', 'Make default'))),
                              if (canEdit) PopupMenuItem(value: 'edit', child: Text(_t('تعديل', 'Edit'))),
                              if (canEdit) PopupMenuItem(value: 'delete', child: Text(_t('حذف', 'Remove'), style: const TextStyle(color: Colors.red))),
                            ],
                          ),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditor(ServerPrinterInfo? existing, {String? role}) async {
    if (_server.transports.isEmpty) {
      await _server.refresh(force: true);
      if (!mounted) return;
      if (_server.transports.isEmpty) {
        _say(_t('السيرفر لا يدعم الطباعة بعد، حدّث السيرفر', 'This server does not support printing yet; update it'), error: true);
        return;
      }
    }
    final saved = await showDialog<bool>(context: context, builder: (_) => _PrinterEditor(existing: existing, ar: _ar, role: role));
    if (saved == true && mounted) _say(_t('تم حفظ الطابعة، جرّب "طباعة تجربة"', 'Printer saved. Try "Test print"'));
  }
}

class _PrinterEditor extends StatefulWidget {
  final ServerPrinterInfo? existing;
  final bool ar;
  final String? role;
  const _PrinterEditor({this.existing, required this.ar, this.role});

  @override
  State<_PrinterEditor> createState() => _PrinterEditorState();
}

class _PrinterEditorState extends State<_PrinterEditor> {
  final _server = ServerPrintService.instance;
  late String _kind;
  late String _role;
  late int _width;
  late final TextEditingController _name;
  late final TextEditingController _address;
  List<Map<String, dynamic>> _found = const [];
  bool _searching = false;
  bool _saving = false;
  String? _error;

  String _t(String ar, String en) => widget.ar ? ar : en;

  ServerPrinterTransport? get _transport {
    for (final t in _server.transports) {
      if (t.kind == _kind) return t;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final kinds = _server.transports.map((t) => t.kind).toList();
    _role = e?.role ?? widget.role ?? ServerPrintService.roleReceipt;
    final pdfKinds = _server.transports.where((t) => t.supportsPdf).map((t) => t.kind).toList();
    _kind = e?.kind ??
        (_role == ServerPrintService.roleDocument && pdfKinds.isNotEmpty
            ? (pdfKinds.contains('system') ? 'system' : pdfKinds.first)
            : (kinds.contains('system') ? 'system' : kinds.contains('bluetooth') ? 'bluetooth' : kinds.first));
    _width = e?.paperWidth ?? 80;
    _name = TextEditingController(text: e?.name ?? '');
    _address = TextEditingController(text: e?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _error = null;
      _found = const [];
    });
    try {
      final found = await _server.discover(_kind);
      if (!mounted) return;
      setState(() {
        _found = found;
        if (found.isEmpty) {
          _error = _kind == 'network'
              ? _t('لم يتم العثور على طابعة في الشبكة. اكتب عنوان IP يدوياً.', 'No printer found on the network. Type its IP address.')
              : _t('لم يتم العثور على شيء. تأكد أن الطابعة مشغلة وموصولة أو مقترنة بجهاز السيرفر.', 'Nothing found. Check the printer is on and connected or paired with the server device.');
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ClinicSystemApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _server.savePrinter(ServerPrinterInfo(
        id: widget.existing?.id ?? '',
        name: _name.text.trim().isEmpty ? _address.text.trim() : _name.text.trim(),
        kind: _kind,
        address: _address.text.trim(),
        role: _role,
        paperWidth: _width,
        feedLines: widget.existing?.feedLines ?? 3,
      ));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ClinicSystemApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final supportsPdf = _transport?.supportsPdf ?? false;
    return AlertDialog(
      title: Text(widget.existing == null ? _t('إضافة طابعة على السيرفر', 'Add a server printer') : _t('تعديل الطابعة', 'Edit printer')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_t('كيف تتصل الطابعة بالسيرفر؟', 'How is the printer connected to the server?'), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              ..._server.transports.map((t) => RadioListTile<String>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: t.kind,
                    groupValue: _kind,
                    title: Text(widget.ar ? t.labelAr : t.labelEn),
                    onChanged: (v) => setState(() {
                      _kind = v!;
                      _found = const [];
                      _error = null;
                      if (!t.supportsPdf) _role = ServerPrintService.roleReceipt;
                    }),
                  )),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _searching ? null : _search,
                icon: _searching ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search),
                label: Text(_searching
                    ? (_kind == 'network' ? _t('جارٍ البحث في الشبكة… (حتى دقيقة)', 'Searching the network… (up to a minute)') : _t('جارٍ البحث…', 'Searching…'))
                    : _t('بحث عن الطابعات على السيرفر', 'Find printers on the server')),
              ),
              ..._found.map((d) {
                final address = '${d['address']}';
                final selected = _address.text == address;
                return Card(
                  color: selected ? Colors.blue.shade50 : null,
                  child: ListTile(
                    dense: true,
                    leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: Colors.blue),
                    title: Text('${d['name']}'),
                    subtitle: Text([address, '${d['detail'] ?? ''}'].where((s) => s.isNotEmpty).join(' · ')),
                    onTap: () => setState(() {
                      _address.text = address;
                      if (_name.text.trim().isEmpty || _found.any((f) => f['name'] == _name.text)) _name.text = '${d['name']}';
                    }),
                  ),
                );
              }),
              const SizedBox(height: 8),
              TextField(
                controller: _address,
                decoration: InputDecoration(
                  labelText: _kind == 'network' ? _t('عنوان IP للطابعة', 'Printer IP address') : _t('العنوان', 'Address'),
                  hintText: _kind == 'network' ? '192.168.1.50' : null,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                decoration: InputDecoration(labelText: _t('اسم الطابعة', 'Printer name'), border: const OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              Text(_t('ماذا تطبع؟', 'What does it print?'), style: const TextStyle(fontWeight: FontWeight.bold)),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(_t('إيصالات ووصفات حرارية', 'Receipts / thermal')),
                    selected: _role == ServerPrintService.roleReceipt,
                    onSelected: (_) => setState(() => _role = ServerPrintService.roleReceipt),
                  ),
                  if (supportsPdf)
                    ChoiceChip(
                      label: Text(_t('مستندات A4 / A5', 'A4 / A5 documents')),
                      selected: _role == ServerPrintService.roleDocument,
                      onSelected: (_) => setState(() => _role = ServerPrintService.roleDocument),
                    ),
                ],
              ),
              if (_role == ServerPrintService.roleReceipt)
                Wrap(
                  spacing: 8,
                  children: [58, 80]
                      .map((w) => ChoiceChip(label: Text(_t('ورق $w مم', '$w mm paper')), selected: _width == w, onSelected: (_) => setState(() => _width = w)))
                      .toList(),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Colors.red.shade700)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_t('إلغاء', 'Cancel'))),
        FilledButton(
          onPressed: _saving || _address.text.trim().isEmpty ? null : _save,
          child: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_t('حفظ', 'Save')),
        ),
      ],
    );
  }
}
