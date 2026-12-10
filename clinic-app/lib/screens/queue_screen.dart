import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';
import '../providers/queue_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/queue_item.dart';
import '../models/queue_window.dart';
import '../models/ticket_template.dart';
import '../providers/ticket_provider.dart';
import '../widgets/ticket_renderer.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;
import '../theme/app_theme.dart';


class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final TextEditingController _nameController = TextEditingController();
  final FlutterTts _flutterTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  String _selectedService = 'Consultation';
  final List<String> _services = ['Consultation', 'Checkup', 'Emergency', 'Surgery', 'Other'];

  /// Sentinel for the "Unassigned" filter chip — distinct from any real window id (a UUID).
  static const String _unassignedFilterValue = '__unassigned__';
  String? _selectedWindowFilter; // null = All
  String? _selectedAddWindowId; // null = unassigned pool
  
  final GlobalKey _printKey = GlobalKey();
  QueueItem? _currentPrintItem;
  bool _isPrinting = false;
  List<dynamic> _voices = [];
  bool _isCurrentlySpeaking = false;

  List<dynamic> _engines = [];
  String _currentEngine = '';
  String _ttsStatus = 'Initializing...';

  @override
  void initState() {
    super.initState();
    _initTts();
    
    // Connect remote announcement listener
    WidgetsBinding.instance.addPostFrameCallback((_) {
    context.read<QueueProvider>().onRemoteAnnounce = (id, name, number, repeatCount) {
      if (mounted) {
        _speak(id, name, number, overrideRepeatCount: repeatCount);
      }
    };
      context.read<QueueProvider>().onVolumeChanged = (volume) {
        if (mounted) {
          _flutterTts.setVolume(volume);
        }
      };
    });
  }

  Future<void> _initTts() async {
    try {
      if (!kIsWeb && Theme.of(context).platform == TargetPlatform.android) {
        _engines = (await _flutterTts.getEngines) ?? [];
        
        // Use user selected engine if available, otherwise default
        final provider = context.read<QueueProvider>();
        if (provider.selectedTtsEngine.isNotEmpty && _engines.contains(provider.selectedTtsEngine)) {
           _currentEngine = provider.selectedTtsEngine;
           await _flutterTts.setEngine(_currentEngine);
        } else {
           _currentEngine = await _flutterTts.getDefaultEngine ?? '';
           // If Google TTS exists but isn't default, let's try to set it as it's most reliable for Arabic
           if (_engines.contains("com.google.android.tts") && _currentEngine != "com.google.android.tts") {
               await _flutterTts.setEngine("com.google.android.tts");
               _currentEngine = "com.google.android.tts";
           }
        }
      }

      await _flutterTts.setLanguage("ar");
      await _flutterTts.setPitch(1.0);
      await _flutterTts.setSpeechRate(0.5);
      
      _voices = (await _flutterTts.getVoices) ?? [];
      _ttsStatus = "Ready (${_voices.length} voices)";
      
      if (mounted) setState(() {});
    } catch (e) {
      _ttsStatus = "Error: $e";
      debugPrint("TTS Init Error: $e");
      if (mounted) setState(() {});
    }
  }

  Future<void> _changeEngine(String engine) async {
    try {
      await _flutterTts.setEngine(engine);
      _currentEngine = engine;
      context.read<QueueProvider>().updateSettings(selectedTtsEngine: engine);
      _initTts(); // Re-init to refresh voices
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to set engine: $e')));
    }
  }

  Future<void> _speak(String id, String name, int number, {int? overrideRepeatCount}) async {
    if (_isCurrentlySpeaking) return;
    _isCurrentlySpeaking = true;

    try {
      final provider = context.read<QueueProvider>();
      // Remember it, so the same call coming back from the server isn't spoken twice here.
      provider.noteAnnouncement(name, number, force: true);
      
      // 1. Play offline alert if enabled
      if (provider.ringtone != 'none') {
          // Since online URLs failed, we use TTS to make an alert sound/phrase
          String alertText = "تنبيه"; 
          if (provider.ringtone == 'chime') alertText = "انتباه";
          if (provider.ringtone == 'bell') alertText = "إعلان";
          
          await _flutterTts.setPitch(1.5); // Higher pitch for alert
          await _flutterTts.speak(alertText);
          await Future.delayed(const Duration(milliseconds: 800));
          await _flutterTts.setPitch(1.0); // Reset pitch
      }

      // 2. Select Voice
      try {
        if (provider.selectedVoice.isNotEmpty) {
          // Try to find the exact voice by name
          final voice = _voices.firstWhere(
            (v) => v['name'] == provider.selectedVoice,
            orElse: () => null,
          );
          if (voice != null) {
            await _flutterTts.setVoice({"name": voice["name"], "locale": voice["locale"]});
          }
        } else {
          // Fallback to gender-based filtering if no specific voice selected
          final gender = provider.voiceGender.toLowerCase();
          final isMale = gender == 'male';

          // Define keywords for each gender
          final maleKeywords = ['male', 'man', 'guy', 'boy', 'david', 'mark', 'stefan', 'أحمد', 'ماجد', 'نايف', 'ar-xa-x-f-local', 'ar-xa-x-i-local'];
          final femaleKeywords = ['female', 'woman', 'girl', 'lady', 'zira', 'amy', 'susan', 'ليلى', 'نور', 'هدى', 'ar-xa-x-a-local', 'ar-xa-x-b-local', 'ar-xa-x-c-local', 'ar-xa-x-d-local', 'ar-xa-x-e-local', 'ar-xa-x-g-local', 'ar-xa-x-h-local'];
          final targetKeywords = isMale ? maleKeywords : femaleKeywords;

          dynamic targetVoice = _voices.where((v) => v['locale'].toString().startsWith('ar')).firstWhere(
            (v) {
              final name = v['name'].toString().toLowerCase();
              return targetKeywords.any((kw) => name.contains(kw));
            },
            orElse: () => null,
          );

          // Ultimate fallback: Just any Arabic voice
          targetVoice ??= _voices.firstWhere(
            (v) => v['locale'].toString().startsWith('ar'),
            orElse: () => null,
          );

          if (targetVoice != null) {
            await _flutterTts.setVoice({"name": targetVoice["name"], "locale": targetVoice["locale"]});
          }
        }
      } catch (e) {
        debugPrint("Voice Selection Error: $e");
      }

      // 3. Prepare Announcement Text
      String announceText = "تذكرة رقم $number ";
      if (provider.announcePrefix.isNotEmpty) {
        announceText += "${provider.announcePrefix} ";
      }
      announceText += name;
      if (provider.announceSuffix.isNotEmpty) {
        announceText += " ${provider.announceSuffix}";
      }

      // 4. Remote Announcement Handling
      if (!provider.isReceiverMode) {
        if (provider.sendAudioData) {
          // Send audio file
          provider.triggerRemoteAudioAnnounce(id, name, number, announceText);
        } else {
          // Send text only
          provider.triggerRemoteAnnounce(name, number);
        }
        
        // If we only want remote speech, exit here
        if (!provider.speakLocally) {
          _isCurrentlySpeaking = false;
          return;
        }
      }

      // 5. Local Announcement
      final repeatCount = overrideRepeatCount ?? provider.repeatCount;
      for (int i = 0; i < repeatCount; i++) {
          await _flutterTts.awaitSpeakCompletion(true);
          await _flutterTts.speak(announceText);
          if (i < repeatCount - 1) {
            await Future.delayed(const Duration(seconds: 3));
          }
      }
    } finally {
      _isCurrentlySpeaking = false;
    }
  }

  void _showSettings() {
    final arabicVoices = _voices.where((v) => v['locale'].toString().startsWith('ar')).toList();
    final TextEditingController ipController = TextEditingController(
      text: context.read<QueueProvider>().remoteReceiverIp
    );
    final TextEditingController nameController = TextEditingController(
      text: context.read<QueueProvider>().deviceName
    );
    final TextEditingController prefixController = TextEditingController(
      text: context.read<QueueProvider>().announcePrefix
    );
    final TextEditingController suffixController = TextEditingController(
      text: context.read<QueueProvider>().announceSuffix
    );

    showDialog(
      context: context,
      builder: (context) {
        final l10n = context.watch<L10nProvider>();
        return Consumer<QueueProvider>(
          builder: (context, provider, _) => AlertDialog(
            title: Text(l10n.translate('sound_settings')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.translate('announcement_repeats'), style: const TextStyle(fontWeight: FontWeight.bold)),
                Slider(
                  value: provider.repeatCount.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: provider.repeatCount.toString(),
                  onChanged: (val) => provider.updateSettings(repeatCount: val.toInt()),
                ),
                const Divider(),
                Text(l10n.translate('print_copies') ?? 'Ticket Copies', style: const TextStyle(fontWeight: FontWeight.bold)),
                Consumer<PermissionProvider>(
                  builder: (context, permProvider, _) {
                    final ticketCopies = permProvider.currentUser?.preferences['ticket_copies'] ?? 1;
                    return Slider(
                      value: ticketCopies.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      label: ticketCopies.toString(),
                      onChanged: (val) async {
                        final currentUser = permProvider.currentUser;
                        if (currentUser != null) {
                          final updatedPrefs = Map<String, dynamic>.from(currentUser.preferences);
                          updatedPrefs['ticket_copies'] = val.toInt();
                          final updatedUser = currentUser.copyWith(preferences: updatedPrefs);
                          await permProvider.updateUser(updatedUser);
                        }
                      },
                    );
                  },
                ),
                const Divider(),
                Text(l10n.translate('voice_type'), style: const TextStyle(fontWeight: FontWeight.bold)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.translate('man')),
                      selected: provider.voiceGender == 'male',
                      onSelected: (val) => provider.updateSettings(voiceGender: 'male', selectedVoice: ''),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(l10n.translate('woman')),
                      selected: provider.voiceGender == 'female',
                      onSelected: (val) => provider.updateSettings(voiceGender: 'female', selectedVoice: ''),
                    ),
                  ],
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(l10n.translate('speak_patient_name')),
                  value: provider.speakPatientName,
                  onChanged: (val) => provider.updateSettings(speakPatientName: val),
                ),
                const Divider(),
                Text("Announce Prefix", style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: prefixController,
                  decoration: const InputDecoration(
                    labelText: "Prefix (e.g. Please Welcome)",
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (val) => provider.updateSettings(announcePrefix: val),
                ),
                const SizedBox(height: 12),
                Text("Announce Suffix", style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: suffixController,
                  decoration: const InputDecoration(
                    labelText: "Suffix (e.g. Have a nice stay)",
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (val) => provider.updateSettings(announceSuffix: val),
                ),
                const Divider(),
                Text(l10n.translate('local_identity'), style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: l10n.translate('device_name_hint'),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (val) => provider.setDeviceName(val),
                ),
                const Divider(),
                Text(l10n.translate('remote_control'), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: Text(l10n.translate('receive_announcements')),
                  subtitle: const Text('Act as the speaker device'),
                  value: provider.isReceiverMode,
                  onChanged: (val) => provider.setReceiverMode(val),
                ),
                if (provider.isReceiverMode && kIsWeb)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.translate('web_receiver_hint'),
                      style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
                    ),
                  ),
                if (provider.isReceiverMode && !kIsWeb)
                   FutureBuilder<String?>(
                     future: provider.getLocalIp(),
                     builder: (context, snapshot) => Padding(
                       padding: const EdgeInsets.symmetric(vertical: 8),
                       child: SelectableText(
                         'My IP: ${snapshot.data ?? "Loading..."}',
                         style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                       ),
                     ),
                   ),
                if (!provider.isReceiverMode) ...[
                  SwitchListTile(
                    title: Text(l10n.translate('speak_locally')),
                    subtitle: const Text('Also announce here when calling'),
                    value: provider.speakLocally,
                    onChanged: (val) => provider.setSpeakLocally(val),
                  ),
                  SwitchListTile(
                    title: const Text("Direct Audio Transfer"),
                    subtitle: const Text("Send audio file instead of text. Fixes 'No Voices' on TV."),
                    value: provider.sendAudioData,
                    onChanged: (val) => provider.updateSettings(sendAudioData: val),
                  ),
                  Text(l10n.translate('discovered_receivers'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  if (provider.discoveredReceivers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(l10n.translate('searching_receivers'), style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey, fontSize: 12)),
                    )
                  else
                    ...provider.discoveredReceivers.map((device) => ListTile(
                      dense: true,
                      leading: Icon(Icons.speaker, color: device.ip == provider.remoteReceiverIp ? Colors.blue : Colors.grey),
                      title: Text(device.name),
                      subtitle: Text(device.ip),
                      onTap: () {
                        provider.setRemoteReceiverIp(device.ip);
                        ipController.text = device.ip;
                      },
                      trailing: device.ip == provider.remoteReceiverIp ? const Icon(Icons.check_circle, color: Colors.blue) : null,
                    )),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ipController,
                    decoration: InputDecoration(
                      labelText: l10n.translate('receiver_ip'),
                      hintText: 'e.g. 192.168.1.10',
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (val) => provider.setRemoteReceiverIp(val),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.sync),
                      label: Text(l10n.translate('sync_queue')),
                      onPressed: () {
                        provider.syncQueueRemote();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.translate('syncing_msg'))),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade100,
                        foregroundColor: Colors.blue.shade900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    provider.isConnectedToReceiver 
                        ? '● ${l10n.translate('connected_to')} ${provider.remoteReceiverIp}' 
                        : '○ ${l10n.translate('not_connected')}',
                    style: TextStyle(
                      color: provider.isConnectedToReceiver ? Colors.green : Colors.red,
                      fontSize: 12,
                    ),
                  ),
                  if (provider.isConnectedToReceiver) ...[
                    const SizedBox(height: 12),
                    Text(l10n.translate('remote_volume'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    Slider(
                      value: provider.remoteVolume,
                      min: 0.0,
                      max: 1.0,
                      onChanged: (val) => provider.setRemoteVolume(val),
                    ),
                  ],
                ],
                const Divider(),
                Text(l10n.translate('receiver_appearance'), style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    _colorCircle(0xFF2196F3, provider), // Blue
                    _colorCircle(0xFF4CAF50, provider), // Green
                    _colorCircle(0xFFF44336, provider), // Red
                    _colorCircle(0xFF9C27B0, provider), // Purple
                    _colorCircle(0xFFFF9800, provider), // Orange
                    _colorCircle(0xFF000000, provider), // Black
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  title: Text(l10n.translate('show_waiting')),
                  subtitle: Text(l10n.translate('receiver_waiting_desc')),
                  value: provider.isWaitingMode,
                  onChanged: (val) => provider.setReceiverWaiting(val),
                ),
                const Divider(),
                Text(l10n.translate('tv_display_mode'), style: const TextStyle(fontWeight: FontWeight.bold)),
                DropdownButton<String?>(
                  value: provider.tvDisplayWindowId,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(value: null, child: Text(l10n.translate('tv_display_all_windows'))),
                    ...provider.windows.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))),
                  ],
                  onChanged: (val) => provider.setTvDisplayWindowId(val),
                ),
                const Divider(),
                Text(l10n.translate('alert_type'), style: const TextStyle(fontWeight: FontWeight.bold)),
                DropdownButton<String>(
                  value: provider.ringtone,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(value: 'none', child: Text(l10n.translate('none'))),
                    DropdownMenuItem(value: 'ding', child: Text(l10n.translate('alert'))),
                    DropdownMenuItem(value: 'chime', child: Text(l10n.translate('attention'))),
                    DropdownMenuItem(value: 'bell', child: Text(l10n.translate('announce'))),
                  ],
                  onChanged: (val) => provider.updateSettings(ringtone: val),
                ),
                const Divider(),
                ListTile(
                  leading: Icon(Icons.tv, color: AppTheme.primaryColor),
                  title: const Text("TV Setup & Audio"),
                  subtitle: const Text("Configure TTS engines and audio diagnostics"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(context); // Close settings
                    Navigator.pushNamed(context, '/tv_setup');
                  },
                ),
                const Divider(),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text("Test TTS Sound (Arabic)"),
                    onPressed: () {
                      _speak("test", "اختبار الصوت", 123);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange.shade100,
                      foregroundColor: Colors.orange.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.translate('cancel')),
            ),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (!provider.isReceiverMode && ipController.text != provider.remoteReceiverIp) {
                  provider.setRemoteReceiverIp(ipController.text);
                }
                if (nameController.text != provider.deviceName) {
                  provider.setDeviceName(nameController.text);
                }
                
                // Save prefix and suffix
                provider.updateSettings(
                  announcePrefix: prefixController.text,
                  announceSuffix: suffixController.text,
                );
                
                Navigator.pop(context);
              } : null,
              child: Text(l10n.translate('save')),
            ),
          ],
        ));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final queueProvider = Provider.of<QueueProvider>(context);

    if (queueProvider.isReceiverMode && (queueProvider.isWaitingMode || queueProvider.currentAnnouncing != null)) {
      return _withWebSoundUnlock(
        queueProvider,
        l10n,
        Scaffold(
          body: _buildFullscreenReceiver(context, queueProvider),
        ),
      );
    }

    return _withWebSoundUnlock(queueProvider, l10n, _buildMainScaffold(context, l10n, queueProvider));
  }

  /// Browsers only let a page speak after someone has clicked in it. After a reload, a browser
  /// left as the call speaker would stay silent until then, so it shows a button until the
  /// first tap anywhere on the page.
  static bool _webSoundUnlocked = false;

  Widget _withWebSoundUnlock(QueueProvider provider, L10nProvider l10n, Widget child) {
    if (!kIsWeb || !provider.isReceiverMode || _webSoundUnlocked) return child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _unlockWebSound(),
      child: Stack(
        children: [
          child,
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                icon: const Icon(Icons.volume_up_rounded),
                label: Text(l10n.translate('web_tap_to_enable_sound')),
                onPressed: _unlockWebSound,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _unlockWebSound() {
    if (_webSoundUnlocked) return;
    _webSoundUnlocked = true;
    // Speaking something inside the tap is what unlocks speech for the rest of the visit.
    unawaited(_flutterTts.speak(context.read<L10nProvider>().translate('web_sound_enabled')));
    if (mounted) setState(() {});
  }

  Widget _buildMainScaffold(BuildContext context, L10nProvider l10n, QueueProvider queueProvider) {

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                l10n.translate('queue_title'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            if (!queueProvider.isReceiverMode)
              Tooltip(
                message: queueProvider.isConnectedToReceiver 
                    ? 'Connected to ${queueProvider.remoteReceiverIp}' 
                    : 'Disconnected',
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: queueProvider.isConnectedToReceiver ? Colors.green : Colors.red,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.pushNamed(context, '/queue_history'),
            tooltip: l10n.translate('queue_history'),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _showSettings,
            tooltip: l10n.translate('settings'),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            onPressed: context.read<PermissionProvider>().canModifyData ? () => queueProvider.clearQueue() : null,
            tooltip: l10n.translate('clear_all'),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Add Patient Section
              if (Provider.of<PermissionProvider>(context).currentUser?.defaultRole != UserRole.admin)
              Card(
                margin: const EdgeInsets.all(16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      TextField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: l10n.translate('name'),
                          prefixIcon: const Icon(Icons.person),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _selectedService,
                        decoration: InputDecoration(
                          labelText: l10n.translate('service_type'),
                          prefixIcon: const Icon(Icons.medical_services),
                          border: const OutlineInputBorder(),
                        ),
                        items: _services.map((s) => DropdownMenuItem(value: s, child: Text(l10n.translate(s.toLowerCase())))).toList(),
                        onChanged: (val) => setState(() => _selectedService = val!),
                      ),
                      if (queueProvider.windows.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          value: _selectedAddWindowId,
                          decoration: InputDecoration(
                            labelText: l10n.translate('assign_window'),
                            prefixIcon: const Icon(Icons.meeting_room),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem(value: null, child: Text(l10n.translate('unassigned'))),
                            ...queueProvider.windows.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))),
                          ],
                          onChanged: (val) => setState(() => _selectedAddWindowId = val),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: context.read<PermissionProvider>().canModifyData ? () => _addToQueue(queueProvider) : null,
                          icon: const Icon(Icons.add_task),
                          label: Text(l10n.translate('add_to_queue')),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            backgroundColor: Colors.blue,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Queue Windows Section (multi-window/per-doctor queue)
              if (queueProvider.windows.isNotEmpty || context.read<PermissionProvider>().canModifyData)
                _buildWindowsRow(queueProvider, l10n),

              // Queue List Section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text(l10n.translate('active_queue'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              if (queueProvider.windows.isNotEmpty) _buildWindowFilterChips(queueProvider, l10n),
              Expanded(
                child: queueProvider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        itemCount: _filteredQueue(queueProvider).length,
                        itemBuilder: (context, index) {
                          final item = _filteredQueue(queueProvider)[index];
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            color: item.isCalled ? Colors.grey[200] : Colors.white,
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Text('#${item.sequenceNumber}'),
                              ),
                              title: Text(item.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text('${item.serviceType} • ${DateFormat('HH:mm').format(item.timestamp)}'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.volume_up, color: Colors.green),
                                    onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                      if (!queueProvider.isReceiverMode) {
                                        _speak(item.id, item.patientName, item.sequenceNumber);
                                      }
                                      queueProvider.markAsCalled(item.id);
                                    } : null,
                                    tooltip: l10n.translate('call_patient'),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.check, color: Colors.green),
                                    onPressed: context.read<PermissionProvider>().canModifyData ? () => queueProvider.removeFromQueue(item.id, moveToHistory: true) : null,
                                    tooltip: l10n.translate('mark_done'),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (value) {
                                      if (!context.read<PermissionProvider>().canModifyData) return;
                                      if (value == 'replay') {
                                        queueProvider.playSavedAudio(item);
                                      } else if (value == 'delete') {
                                        queueProvider.removeFromQueue(item.id);
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      const PopupMenuItem(
                                        value: 'replay',
                                        child: ListTile(
                                          leading: Icon(Icons.replay, color: Colors.blue),
                                          title: Text('Replay Sound'),
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: ListTile(
                                          leading: Icon(Icons.delete, color: Colors.red),
                                          title: Text('Delete'),
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),

          // Hidden Renderer for Printing Ticket
          if (_currentPrintItem != null)
            Positioned(
              left: -1000,
              top: 0,
              child: RepaintBoundary(
                key: _printKey,
                child: Consumer<TicketProvider>(
                  builder: (context, ticketProvider, _) => TicketRenderer(
                    template: ticketProvider.getEffectiveTemplate(TicketTemplateType.queueTicket)!,
                    data: {
                      'sequence': '#${_currentPrintItem!.sequenceNumber}',
                      'patient': _currentPrintItem!.patientName,
                      'service': l10n.translate(_currentPrintItem!.serviceType.toLowerCase()),
                      'prefix': '',
                      'suffix': '',
                    },
                  ),
                ),
              ),
            ),
          
          if (_isPrinting)
            Container(
              color: Colors.black26,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  List<QueueItem> _filteredQueue(QueueProvider provider) {
    if (_selectedWindowFilter == null) return provider.queue;
    if (_selectedWindowFilter == _unassignedFilterValue) {
      return provider.queue.where((q) => q.windowId == null).toList();
    }
    return provider.queue.where((q) => q.windowId == _selectedWindowFilter).toList();
  }

  Widget _buildWindowFilterChips(QueueProvider provider, L10nProvider l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(l10n.translate('all')),
                selected: _selectedWindowFilter == null,
                onSelected: (_) => setState(() => _selectedWindowFilter = null),
              ),
            ),
            ...provider.windows.map((w) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(w.name),
                selected: _selectedWindowFilter == w.id,
                onSelected: (_) => setState(() => _selectedWindowFilter = w.id),
              ),
            )),
            ChoiceChip(
              label: Text(l10n.translate('unassigned')),
              selected: _selectedWindowFilter == _unassignedFilterValue,
              onSelected: (_) => setState(() => _selectedWindowFilter = _unassignedFilterValue),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWindowsRow(QueueProvider provider, L10nProvider l10n) {
    final canModify = context.read<PermissionProvider>().canModifyData;
    return SizedBox(
      height: 172,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        children: [
          ...provider.windows.map((w) => _buildWindowCard(provider, l10n, w, canModify)),
          if (canModify) _buildAddWindowCard(provider, l10n),
        ],
      ),
    );
  }

  Widget _buildWindowCard(QueueProvider provider, L10nProvider l10n, QueueWindow window, bool canModify) {
    final current = window.currentEntryId == null
        ? null
        : provider.queue.cast<QueueItem?>().firstWhere((q) => q?.id == window.currentEntryId, orElse: () => null);
    final visuals = _windowStatusVisuals(window.status);

    return Container(
      width: 190,
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(window.name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              ),
              if (canModify)
                PopupMenuButton<String>(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  onSelected: (value) {
                    if (value == 'rename') _showRenameWindowDialog(provider, l10n, window);
                    if (value == 'status') _showWindowStatusDialog(provider, l10n, window);
                    if (value == 'delete') _confirmDeleteWindow(provider, l10n, window);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'rename', child: Text(l10n.translate('rename'))),
                    PopupMenuItem(value: 'status', child: Text(l10n.translate('window_status_title'))),
                    PopupMenuItem(value: 'delete', child: Text(l10n.translate('delete'))),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: visuals.$1.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
            child: Text(
              l10n.translate(visuals.$2),
              style: TextStyle(color: visuals.$1, fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Text(
              current != null ? '#${current.sequenceNumber} ${current.patientName}' : l10n.translate('no_current_ticket'),
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: canModify ? () => _callNextAtWindow(provider, window) : null,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 4)),
              child: Text(l10n.translate('call_next'), style: const TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddWindowCard(QueueProvider provider, L10nProvider l10n) {
    return SizedBox(
      width: 160,
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () => _showCreateWindowDialog(provider, l10n),
          icon: const Icon(Icons.add),
          label: Text(l10n.translate('add_window'), overflow: TextOverflow.ellipsis, maxLines: 1),
        ),
      ),
    );
  }

  Future<void> _callNextAtWindow(QueueProvider provider, QueueWindow window) async {
    final item = await provider.callNextAtWindow(window.id);
    if (item != null && !provider.isReceiverMode) {
      _speak(item.id, item.patientName, item.sequenceNumber);
    }
  }

  Future<void> _showCreateWindowDialog(QueueProvider provider, L10nProvider l10n) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('add_window')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.translate('window_name')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(l10n.translate('save'))),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) await provider.createWindow(name);
  }

  Future<void> _showRenameWindowDialog(QueueProvider provider, L10nProvider l10n, QueueWindow window) async {
    final controller = TextEditingController(text: window.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('rename')),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(l10n.translate('save'))),
        ],
      ),
    );
    if (name != null && name.isNotEmpty && name != window.name) await provider.renameWindow(window.id, name);
  }

  Future<void> _showWindowStatusDialog(QueueProvider provider, L10nProvider l10n, QueueWindow window) async {
    QueueWindowStatus selected = window.status;
    final noteController = TextEditingController(text: window.statusNote ?? '');
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10n.translate('window_status_title')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: QueueWindowStatus.values.map((s) {
                    final visuals = _windowStatusVisuals(s);
                    return ChoiceChip(
                      label: Text(l10n.translate(visuals.$2)),
                      selected: selected == s,
                      onSelected: (_) => setDialogState(() => selected = s),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  decoration: InputDecoration(labelText: l10n.translate('window_status_note')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.translate('save'))),
          ],
        ),
      ),
    );
    if (result == true) {
      final note = noteController.text.trim();
      await provider.setWindowStatus(window.id, selected, statusNote: note.isEmpty ? null : note);
    }
  }

  Future<void> _confirmDeleteWindow(QueueProvider provider, L10nProvider l10n, QueueWindow window) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('delete_window_confirm')),
        content: Text(window.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.translate('delete'))),
        ],
      ),
    );
    if (confirm == true) {
      await provider.deleteWindow(window.id);
      if (_selectedWindowFilter == window.id && mounted) setState(() => _selectedWindowFilter = null);
    }
  }

  Future<void> _addToQueue(QueueProvider provider) async {
    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter patient name')));
      return;
    }

    final name = _nameController.text;
    await provider.addToQueue(name, _selectedService, windowId: _selectedAddWindowId);

    // Get the newly added item (it's the last one)
    final newItem = provider.queue.last;

    _nameController.clear();
    setState(() {
      _currentPrintItem = newItem;
      _selectedAddWindowId = null;
    });
    
    // Delay to let the widget render
    await Future.delayed(const Duration(milliseconds: 500));
    await _printTicket();
  }

  Future<void> _printTicket() async {
    setState(() => _isPrinting = true);
    final printerProvider = context.read<PrinterProvider>();
    
    if (!printerProvider.isConnected) {
      final connect = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Printer Disconnected'),
          content: const Text('A thermal printer is required but not connected. Would you like to connect one now?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Go to Settings')),
          ],
        ),
      );
      
      if (connect == true) {
        if (mounted) Navigator.pushNamed(context, '/printer');
      }
      
      setState(() {
        _isPrinting = false;
        _currentPrintItem = null;
      });
      return;
    }

    try {
      final RenderRepaintBoundary boundary = _printKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      
      if (byteData != null) {
        // Get number of copies from user preferences
        final ticketCopies = context.read<PermissionProvider>().currentUser?.preferences['ticket_copies'] ?? 1;
        final imageBytes = byteData.buffer.asUint8List();
        
        // Print multiple copies
        for (int i = 0; i < ticketCopies; i++) {
          await printerProvider.printReceiptImage(imageBytes);
          if (i < ticketCopies - 1) {
            // Small delay between copies to avoid printer buffer issues
            await Future.delayed(const Duration(milliseconds: 300));
          }
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Print Error: $e')));
    } finally {
      setState(() {
        _isPrinting = false;
        _currentPrintItem = null;
      });
    }
  }

  Widget _colorCircle(int colorValue, QueueProvider provider) {
    return GestureDetector(
      onTap: () => provider.setBackgroundColor(colorValue),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Color(colorValue),
          shape: BoxShape.circle,
          border: Border.all(
            color: provider.backgroundColor == colorValue ? Colors.white : Colors.transparent,
            width: 3,
          ),
          boxShadow: [
            if (provider.backgroundColor == colorValue)
              BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 4)
          ],
        ),
      ),
    );
  }

  /// Dispatches to the window-aware TV displays when the clinic has set up windows, falling back
  /// to the original single-ticket display (driven by `currentAnnouncing`) for clinics that
  /// haven't adopted the multi-window feature yet — so existing setups see no behavior change.
  Widget _buildFullscreenReceiver(BuildContext context, QueueProvider provider) {
    final l10n = context.watch<L10nProvider>();

    final tvWindowId = provider.tvDisplayWindowId;
    if (tvWindowId != null) {
      final window = provider.windows.cast<QueueWindow?>().firstWhere((w) => w?.id == tvWindowId, orElse: () => null);
      if (window != null) return _buildStandaloneWindowDisplay(provider, l10n, window);
      // The configured window was deleted elsewhere — fall through to shared/legacy below.
    }

    if (provider.windows.isNotEmpty) return _buildSharedWindowsDisplay(provider, l10n);

    return _buildLegacyReceiverDisplay(context, provider, l10n);
  }

  Widget _buildStandaloneWindowDisplay(QueueProvider provider, L10nProvider l10n, QueueWindow window) {
    final current = window.currentEntryId == null
        ? null
        : provider.queue.cast<QueueItem?>().firstWhere((q) => q?.id == window.currentEntryId, orElse: () => null);
    final waiting = provider.queue.where((q) => !q.isCalled && q.windowId == window.id).toList()
      ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
    final visuals = _windowStatusVisuals(window.status);

    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Color(provider.backgroundColor),
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  window.name,
                  style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: visuals.$1, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    (window.statusNote?.isNotEmpty ?? false)
                        ? '${l10n.translate(visuals.$2)} • ${window.statusNote}'
                        : l10n.translate(visuals.$2),
                    style: const TextStyle(color: Colors.white, fontSize: 18),
                  ),
                ),
                const SizedBox(height: 30),
                if (current != null) ...[
                  Text(
                    l10n.translate('ticket_number'),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 32, fontWeight: FontWeight.w300),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    current.sequenceNumber.toString(),
                    style: const TextStyle(color: Colors.white, fontSize: 200, fontWeight: FontWeight.bold, height: 1.0),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    current.patientName,
                    style: const TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.w500),
                    textAlign: TextAlign.center,
                  ),
                ] else ...[
                  const Icon(Icons.hourglass_empty, size: 80, color: Colors.white54),
                  const SizedBox(height: 20),
                  Text(
                    l10n.translate('please_wait'),
                    style: const TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.bold),
                  ),
                ],
                const SizedBox(height: 50),
                if (waiting.isNotEmpty) _WaitingCarousel(items: waiting, l10n: l10n),
              ],
            ),
          ),
          Positioned(
            top: 40,
            right: 20,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white54, size: 40),
              onPressed: () => provider.setReceiverWaiting(false),
            ),
          ),
          if (provider.isReceiverMode)
            Positioned(
              bottom: 40,
              left: 0,
              right: 0,
              child: Center(
                child: Text(
                  provider.deviceName,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.3), fontSize: 18),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSharedWindowsDisplay(QueueProvider provider, L10nProvider l10n) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Color(provider.backgroundColor),
      child: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: provider.windows.length <= 2 ? provider.windows.length : 3,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 1.05,
                ),
                itemCount: provider.windows.length,
                itemBuilder: (context, index) {
                  final window = provider.windows[index];
                  final current = window.currentEntryId == null
                      ? null
                      : provider.queue.cast<QueueItem?>().firstWhere((q) => q?.id == window.currentEntryId, orElse: () => null);
                  final waiting = provider.queue.where((q) => !q.isCalled && q.windowId == window.id).toList()
                    ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
                  final visuals = _windowStatusVisuals(window.status);

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: visuals.$1, width: 2),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          window.name,
                          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Text(l10n.translate(visuals.$2), style: TextStyle(color: visuals.$1, fontSize: 14, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 16),
                        if (current != null) ...[
                          Text(
                            current.sequenceNumber.toString(),
                            style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.bold, height: 1.0),
                          ),
                          Text(
                            current.patientName,
                            style: const TextStyle(color: Colors.white, fontSize: 20),
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ] else
                          Text(l10n.translate('please_wait'), style: const TextStyle(color: Colors.white54, fontSize: 18)),
                        if (waiting.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _WaitingCarousel(items: waiting, l10n: l10n, compact: true),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: 20,
            right: 20,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white54, size: 32),
              onPressed: () => provider.setReceiverWaiting(false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegacyReceiverDisplay(BuildContext context, QueueProvider provider, L10nProvider l10n) {
    final current = provider.currentAnnouncing;

    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Color(provider.backgroundColor),
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (current != null) ...[
                   Text(
                    l10n.translate('ticket_number'),
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.8),
                      fontSize: 40,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    current.sequenceNumber.toString(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 250,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 40),
                  Text(
                    current.patientName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 60,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ] else ...[
                  const Icon(Icons.hourglass_empty, size: 100, color: Colors.white54),
                  const SizedBox(height: 40),
                  Text(
                    l10n.translate('please_wait'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 60,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            top: 40,
            right: 20,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current != null)
                  IconButton(
                    icon: const Icon(Icons.replay, color: Colors.white54, size: 40),
                    onPressed: () => provider.playSavedAudio(current),
                  ),
                const SizedBox(width: 20),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54, size: 40),
                  onPressed: () => provider.setReceiverWaiting(false),
                ),
              ],
            ),
          ),
          if (provider.isReceiverMode)
             Positioned(
               bottom: 40,
               left: 0,
               right: 0,
               child: Center(
                 child: Text(
                   provider.deviceName,
                   style: TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 18),
                 ),
               ),
             ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _flutterTts.stop();
    _audioPlayer.dispose();
    super.dispose();
  }
}

/// Color + l10n key for a window's status badge — shared by the window cards, the status-editing
/// dialog's choice chips, and both TV display layouts so they can't drift out of sync.
(Color, String) _windowStatusVisuals(QueueWindowStatus status) => switch (status) {
  QueueWindowStatus.serving => (Colors.green, 'window_status_serving'),
  QueueWindowStatus.cleaning => (Colors.orange, 'window_status_cleaning'),
  QueueWindowStatus.onBreak => (Colors.blueGrey, 'window_status_break'),
  QueueWindowStatus.closed => (Colors.red, 'window_status_closed'),
  QueueWindowStatus.waiting => (Colors.blue, 'window_status_waiting'),
};

/// Auto-advancing "next in line" strip for a window's TV display — the "animation for flipping
/// between patients" the multi-window plan asked for. Cycles through [items] every 4s.
class _WaitingCarousel extends StatefulWidget {
  final List<QueueItem> items;
  final L10nProvider l10n;
  final bool compact;

  const _WaitingCarousel({required this.items, required this.l10n, this.compact = false});

  @override
  State<_WaitingCarousel> createState() => _WaitingCarouselState();
}

class _WaitingCarouselState extends State<_WaitingCarousel> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || widget.items.isEmpty) return;
      setState(() => _index = (_index + 1) % widget.items.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final item = widget.items[_index % widget.items.length];
    final fontSize = widget.compact ? 14.0 : 22.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.l10n.translate('next_in_line'),
          style: TextStyle(color: Colors.white54, fontSize: fontSize * 0.6),
        ),
        const SizedBox(height: 4),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: Text(
            '#${item.sequenceNumber} ${item.patientName}',
            key: ValueKey(item.id),
            style: TextStyle(color: Colors.white70, fontSize: fontSize, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
