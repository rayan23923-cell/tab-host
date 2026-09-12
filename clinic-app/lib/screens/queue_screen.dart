import 'dart:typed_data';
import 'dart:ui' as ui;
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
      if (Theme.of(context).platform == TargetPlatform.android) {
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
                if (provider.isReceiverMode)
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
      return Scaffold(
        body: _buildFullscreenReceiver(context, queueProvider),
      );
    }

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

              // Queue List Section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text(l10n.translate('active_queue'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              Expanded(
                child: queueProvider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        itemCount: queueProvider.queue.length,
                        itemBuilder: (context, index) {
                          final item = queueProvider.queue[index];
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

  Future<void> _addToQueue(QueueProvider provider) async {
    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter patient name')));
      return;
    }

    final name = _nameController.text;
    await provider.addToQueue(name, _selectedService);
    
    // Get the newly added item (it's the last one)
    final newItem = provider.queue.last;
    
    _nameController.clear();
    setState(() => _currentPrintItem = newItem);
    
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

  Widget _buildFullscreenReceiver(BuildContext context, QueueProvider provider) {
    final l10n = context.watch<L10nProvider>();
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
