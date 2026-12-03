import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/update_provider.dart';

String _t(BuildContext context, String ar, String en) => context.read<L10nProvider>().isArabic ? ar : en;

/// A strip at the top of the app when a newer version is out, with an "Update now" button.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final update = context.watch<UpdateProvider>();
    final v = update.availableUpdate;
    if (v == null || update.bannerDismissed) return const SizedBox.shrink();
    final downloading = update.status == UpdateStatus.downloading;
    return Material(
      color: update.isMandatoryUpdate ? Colors.red.shade700 : Colors.indigo.shade600,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(children: [
            const Icon(Icons.system_update, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(
                  _t(context, 'يتوفر تحديث جديد ${v.version}', 'Update ${v.version} is available'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                if (downloading)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: LinearProgressIndicator(value: update.downloadProgress, color: Colors.white, backgroundColor: Colors.white24),
                  )
                else if (update.status == UpdateStatus.downloaded)
                  Text(_t(context, 'جاهز للتثبيت', 'Ready to install'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.indigo.shade800, visualDensity: VisualDensity.compact),
              onPressed: () => showUpdateSheet(context),
              child: Text(_t(context, 'تحديث الآن', 'Update now')),
            ),
            if (!update.isMandatoryUpdate)
              IconButton(
                tooltip: _t(context, 'لاحقًا', 'Later'),
                icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                onPressed: update.dismissUpdate,
              ),
          ]),
        ),
      ),
    );
  }
}

/// What's new, the download progress, and the install button.
Future<void> showUpdateSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    useSafeArea: true,
    isDismissible: !context.read<UpdateProvider>().isMandatoryUpdate,
    builder: (ctx) => const _UpdateSheet(),
  );
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet();

  @override
  Widget build(BuildContext context) {
    final update = context.watch<UpdateProvider>();
    final v = update.availableUpdate;
    final current = update.currentVersion;
    if (v == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_t(context, 'التطبيق محدّث', 'The app is up to date')),
      );
    }
    final error = switch (update.errorMessage) {
      'checksum' => _t(context, 'الملف المحمّل تالف. أعد المحاولة.', 'The download was damaged. Try again.'),
      'download' => _t(context, 'تعذر التحميل. تأكد من الإنترنت وأعد المحاولة.', 'Download failed. Check the internet and try again.'),
      'install' => _t(context, 'تعذر فتح شاشة التثبيت.', "Couldn't open the installer."),
      'permission' => _t(context, 'اسمح للتطبيق بتثبيت التحديثات من الشاشة التي فُتحت، ثم ارجع واضغط «تثبيت» مرة أخرى.',
          'Allow this app to install updates on the screen that opened, then come back and tap Install again.'),
      _ => null,
    };
    final busy = update.status == UpdateStatus.downloading;
    final ready = update.status == UpdateStatus.downloaded;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(backgroundColor: Colors.indigo.shade50, child: Icon(Icons.system_update, color: Colors.indigo.shade700)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_t(context, 'تحديث ${v.version}', 'Update ${v.version}'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              Text(
                '${_t(context, 'النسخة الحالية', 'Current version')}: ${current?.version ?? '-'}  ·  ${v.formattedFileSize}',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ]),
          ),
        ]),
        if (v.releaseNotes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(_t(context, 'ما الجديد', "What's new"), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12)),
            child: Text(v.releaseNotes),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.verified_user, size: 18, color: Colors.green.shade700),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _t(context, 'يُثبَّت فوق النسخة الحالية وتبقى كل البيانات.', 'Installs over the current version; all data stays.'),
              style: TextStyle(color: Colors.green.shade800, fontSize: 12),
            ),
          ),
        ]),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error, style: TextStyle(color: update.errorMessage == 'permission' ? Colors.orange.shade900 : Colors.red.shade700)),
        ],
        const SizedBox(height: 16),
        if (busy) ...[
          LinearProgressIndicator(value: update.downloadProgress, minHeight: 8, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 6),
          Text('${_t(context, 'جارٍ التحميل', 'Downloading')} ${(update.downloadProgress * 100).toInt()}%', textAlign: TextAlign.center),
        ] else
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Colors.indigo.shade600),
            icon: Icon(ready ? Icons.install_mobile : Icons.download),
            label: Text(ready ? _t(context, 'تثبيت', 'Install') : _t(context, 'تحميل وتثبيت', 'Download and install')),
            onPressed: () async {
              if (!ready) await update.downloadUpdate();
              if (update.status == UpdateStatus.downloaded) await update.installUpdate();
            },
          ),
        if (!update.isMandatoryUpdate && !busy)
          TextButton(onPressed: () => Navigator.pop(context), child: Text(_t(context, 'لاحقًا', 'Later'))),
      ]),
    );
  }
}
