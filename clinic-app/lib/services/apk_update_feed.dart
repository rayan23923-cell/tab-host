import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_version.dart';

/// Android in-app updates from a `latest.json` feed.
///
/// Each release is published to the project's GitHub Releases, and the clinic's own server
/// (Amazon EC2) mirrors it. The app asks the server first and falls back to GitHub, so an
/// update still arrives when one of them is down.
///
/// latest.json:
/// ```json
/// {"versionCode": 17, "versionName": "1.0.16", "file": "azo-clinic-1.0.16.apk",
///  "sha256": "…", "sizeBytes": 199000000, "mandatory": false,
///  "notesAr": "…", "notesEn": "…", "releaseDate": "2026-12-02T00:00:00Z"}
/// ```
/// `file` is resolved against the feed's own URL, so a mirror serves the APK next to its feed.
///
/// latest.json describes the edition with the server; `latest-clinic.json`, next to it in the
/// same format, describes the clinic-only edition (see AppEdition).
class ApkUpdateFeed {
  static const _channel = MethodChannel('com.example.mikrotik_manager/updater');

  /// The clinic's own update server (Caddy on the clinic's AWS server, synced from GitHub every
  /// 10 minutes). A build can point elsewhere with --dart-define=UPDATE_MIRROR_URL=…
  static const builtInMirror = String.fromEnvironment(
    'UPDATE_MIRROR_URL',
    defaultValue: 'https://dental.azoclinic.duckdns.org/downloads/azo-updates/latest.json',
  );
  static const githubFeed = 'https://github.com/rayan23923-cell/tab-host/releases/latest/download/latest.json';
  static const mirrorPrefKey = 'update_mirror_url';

  /// A mirror named by the GitHub feed's `mirror` field, remembered so it is asked first next time.
  /// This lets the clinic's server be added or moved without a new app build.
  static const advertisedPrefKey = 'update_mirror_advertised';

  static Future<String?> savedMirror() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getString(mirrorPrefKey)?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  static Future<void> setMirror(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final v = url?.trim() ?? '';
    if (v.isEmpty) {
      await prefs.remove(mirrorPrefKey);
    } else {
      await prefs.setString(mirrorPrefKey, v);
    }
  }

  static Future<List<String>> feeds() async {
    final saved = await savedMirror();
    final prefs = await SharedPreferences.getInstance();
    final advertised = prefs.getString(advertisedPrefKey);
    return {
      if (saved != null) saved,
      if (builtInMirror.isNotEmpty) builtInMirror,
      if (advertised != null && advertised.isNotEmpty) advertised,
      githubFeed,
    }.toList();
  }

  /// The feed of [edition] next to [feed]: latest.json is the server edition's,
  /// latest-clinic.json the clinic edition's.
  static String feedFor(String feed, String edition) {
    if (edition != 'clinic') return feed;
    return feed.endsWith('latest.json') ? '${feed.substring(0, feed.length - 'latest.json'.length)}latest-clinic.json' : feed;
  }

  /// Where else each offered version can be downloaded, best first (versionCode → URLs).
  static final Map<int, List<String>> _sources = {};
  static String _edition = 'server';

  /// The newest release any feed offers, or null when none can be reached. All feeds are read;
  /// the newest version wins, and on a tie the clinic's own server (listed first) wins. So a
  /// mirror that hasn't synced a new release yet never hides it.
  static Future<AppVersion?> fetchLatest({String edition = 'server'}) async {
    final queue = (await feeds()).map((f) => feedFor(f, edition)).toList();
    final tried = <String>{};
    final found = <AppVersion>[];
    _sources.clear();
    while (queue.isNotEmpty) {
      final feed = queue.removeAt(0);
      if (!tried.add(feed)) continue;
      try {
        final res = await http.get(Uri.parse(feed)).timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) continue;
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final mirror = (j['mirror'] as String?)?.trim();
        if (feed == feedFor(githubFeed, edition) && mirror != null && mirror.isNotEmpty && !tried.contains(feedFor(mirror, edition))) {
          // GitHub names the clinic's server: remember it so it is asked first next time.
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(advertisedPrefKey, mirror);
          queue.add(feedFor(mirror, edition));
        }
        final file = j['file'] as String?;
        final url = file != null ? Uri.parse(feed).resolve(file).toString() : j['url'] as String?;
        if (url == null) continue;
        final code = (j['versionCode'] as num?)?.toInt() ?? 0;
        (_sources[code] ??= []).add(url);
        final notesAr = (j['notesAr'] as String?)?.trim() ?? '';
        final notesEn = (j['notesEn'] as String?)?.trim() ?? '';
        found.add(AppVersion(
          version: '${j['versionName'] ?? ''}',
          buildNumber: code,
          downloadUrl: url,
          releaseNotes: [notesAr, notesEn].where((s) => s.isNotEmpty).join('\n\n'),
          releaseDate: DateTime.tryParse('${j['releaseDate']}') ?? DateTime.now(),
          fileSizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
          platform: 'android',
          isMandatory: j['mandatory'] == true,
          checksum: '${j['sha256'] ?? ''}'.toLowerCase(),
        ));
      } catch (e) {
        debugPrint('ApkUpdateFeed: $feed failed: $e');
      }
    }
    if (found.isEmpty) return null;
    var best = found.first;
    for (final v in found.skip(1)) {
      if (v.buildNumber > best.buildNumber) best = v;
    }
    // A mirror found after GitHub (advertised) still downloads first.
    final urls = _sources[best.buildNumber]!;
    final mirrors = urls.where((u) => !u.startsWith('https://github.com/')).toList();
    // The two editions share version numbers: keep the downloaded file apart by name too.
    _edition = edition;
    _sources[best.buildNumber] = [...mirrors, ...urls.where((u) => !mirrors.contains(u))];
    return best;
  }

  static Future<File> _target(AppVersion v) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    await dir.create(recursive: true);
    return File('${dir.path}/azo-clinic-$_edition-${v.buildNumber}.apk');
  }

  /// Downloads the APK and checks its SHA-256. A file already downloaded and verified is reused.
  static Future<File> download(AppVersion v, void Function(double) onProgress) async {
    final file = await _target(v);
    if (await file.exists() && await _verify(file, v.checksum)) {
      onProgress(1);
      return file;
    }
    Object? lastError;
    var verified = false;
    for (final url in _sources[v.buildNumber] ?? [v.downloadUrl]) {
      final client = http.Client();
      try {
        onProgress(0);
        final res = await client.send(http.Request('GET', Uri.parse(url)));
        if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
        final total = res.contentLength ?? v.fileSizeBytes;
        final sink = file.openWrite();
        var got = 0;
        try {
          await for (final chunk in res.stream) {
            sink.add(chunk);
            got += chunk.length;
            if (total > 0) onProgress(got / total);
          }
        } finally {
          await sink.close();
        }
        if (await _verify(file, v.checksum)) {
          verified = true;
          break;
        }
        lastError = Exception('checksum');
      } catch (e) {
        // This source failed: try the next one (the clinic's server first, then GitHub).
        lastError = e;
        debugPrint('ApkUpdateFeed: download from $url failed: $e');
      } finally {
        client.close();
      }
    }
    if (!verified) {
      if (await file.exists()) await file.delete();
      throw lastError ?? Exception('download');
    }
    // Old downloads only take space.
    for (final f in file.parent.listSync().whereType<File>()) {
      if (f.path != file.path) f.deleteSync();
    }
    return file;
  }

  static Future<bool> _verify(File file, String expected) async {
    if (expected.isEmpty) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expected.toLowerCase();
  }

  /// Android 8+ asks once to let this app install updates.
  static Future<bool> canInstall() async => await _channel.invokeMethod<bool>('canInstall') ?? false;

  static Future<void> openInstallSettings() => _channel.invokeMethod('openInstallSettings');

  static Future<void> install(File apk) => _channel.invokeMethod('installApk', {'path': apk.path});
}
