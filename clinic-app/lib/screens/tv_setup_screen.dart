import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;
import '../providers/l10n_provider.dart';
import '../providers/queue_provider.dart';
import '../models/queue_item.dart';
import '../theme/app_theme.dart';

class TvSetupScreen extends StatefulWidget {
  const TvSetupScreen({super.key});

  @override
  State<TvSetupScreen> createState() => _TvSetupScreenState();
}

class _TvSetupScreenState extends State<TvSetupScreen> {
  final FlutterTts _flutterTts = FlutterTts();
  List<dynamic> _engines = [];
  String _currentEngine = '';
  List<dynamic> _voices = [];
  String _ttsStatus = "Initializing...";
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initTts();
  }

  Future<void> _initTts() async {
    setState(() => _isLoading = true);
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        _engines = (await _flutterTts.getEngines) ?? [];
        
        final provider = context.read<QueueProvider>();
        if (provider.selectedTtsEngine.isNotEmpty && _engines.contains(provider.selectedTtsEngine)) {
           _currentEngine = provider.selectedTtsEngine;
           await _flutterTts.setEngine(_currentEngine);
        } else {
           // Priority: Google TTS > System Default
           if (_engines.contains("com.google.android.tts")) {
               await _flutterTts.setEngine("com.google.android.tts");
               _currentEngine = "com.google.android.tts";
           } else {
               _currentEngine = await _flutterTts.getDefaultEngine ?? '';
           }
        }
      }

      _voices = (await _flutterTts.getVoices) ?? [];
      _ttsStatus = "Ready (${_voices.length} voices)";
    } catch (e) {
      _ttsStatus = "Error: $e";
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _changeEngine(String engine) async {
    setState(() => _isLoading = true);
    try {
      await _flutterTts.setEngine(engine);
      _currentEngine = engine;
      _voices = (await _flutterTts.getVoices) ?? [];
      
      if (mounted) {
        context.read<QueueProvider>().updateSettings(selectedTtsEngine: engine);
      }
      _ttsStatus = "Engine Changed: $engine (${_voices.length} voices)";
    } catch (e) {
      _ttsStatus = "Error changing engine: $e";
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _speakTest() async {
    await _flutterTts.setLanguage("ar");
    await _flutterTts.setPitch(1.0);
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.speak("اختبار نظام الصوت في شاشة العرض");
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final provider = context.watch<QueueProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text("TV Setup & Audio"),
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildSectionHeader("Audio Selection & Download"),
              _buildInfoCard(
                "If your TV does not have Google Speech Services, the audio announcements will not work. Use the options below to install it.",
                Icons.info_outline,
                Colors.blue,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.download),
                      label: const Text("Google TTS (Play Store)"),
                      onPressed: () => url_launcher.launchUrl(Uri.parse("https://play.google.com/store/apps/details?id=com.google.android.tts")),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade50,
                        foregroundColor: Colors.blue.shade700,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text("Direct Audio Transfer"),
                subtitle: const Text("Send audio file to receiver instead of text. Fixes 'No Voices' on TV."),
                value: provider.sendAudioData,
                onChanged: (val) => provider.updateSettings(sendAudioData: val),
                activeColor: Colors.blue,
              ),
              const SizedBox(height: 16),
              if (_voices.isEmpty) ...[
                const Text(
                  "Cannot access Play Store on TV? Scan this with your phone to install on TV remotely:",
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(color: Colors.black12, blurRadius: 10, spreadRadius: 2),
                      ],
                    ),
                    child: QrImageView(
                      data: "https://play.google.com/store/apps/details?id=com.google.android.tts",
                      version: QrVersions.auto,
                      size: 200.0,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              _buildSectionHeader("TTS Engine Settings"),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text("Current Status"),
                        subtitle: Text(_ttsStatus, style: TextStyle(color: _ttsStatus.startsWith('Error') || _voices.isEmpty ? Colors.red : Colors.green, fontWeight: FontWeight.bold)),
                        trailing: IconButton(
                          icon: const Icon(Icons.refresh),
                          onPressed: _initTts,
                        ),
                      ),
                      if (_engines.isNotEmpty) ...[
                        const Divider(),
                        const Text("Select Engine", style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        DropdownButton<String>(
                          value: _currentEngine,
                          isExpanded: true,
                          items: _engines.map((e) => DropdownMenuItem(
                            value: e.toString(), 
                            child: Text(e.toString())
                          )).toList(),
                          onChanged: (val) => _changeEngine(val!),
                        ),
                      ],
                      const Divider(),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.settings),
                        label: const Text("Open System TTS Settings"),
                        onPressed: () async {
                           try {
                             // Intent to open Android TTS settings
                             await url_launcher.launchUrl(Uri.parse("package:com.google.android.tts")); 
                           } catch (e) {
                             ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open automatically. Go to Settings > System > Languages > Text-to-speech.')));
                           }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.grey.shade100,
                          foregroundColor: Colors.grey.shade700,
                          minimumSize: const Size(double.infinity, 44),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              
              if (_voices.isEmpty) ...[
                const SizedBox(height: 24),
                _buildSectionHeader("Step-by-Step Fix (0 Voices)"),
                _buildTroubleshootingStep(
                  "1. Install/Update Google TTS",
                  "Click the 'Google TTS (Play Store)' button above. If it's already installed, make sure it is updated to the latest version.",
                ),
                _buildTroubleshootingStep(
                  "2. Set as Default Engine",
                  "Click 'Open System TTS Settings' above and ensure 'Speech Services by Google' is selected as the preferred engine.",
                ),
                _buildTroubleshootingStep(
                  "3. Download Voice Data",
                  "Inside System TTS Settings, click the 'Settings' icon next to Google TTS > Install voice data > Arabic, and Ensure it is downloaded.",
                ),
                _buildTroubleshootingStep(
                    "4. Restart App",
                    "Once voice data is downloaded, return to this app and click the refresh icon at the top of 'TTS Engine Settings'.",
                ),
              ],
              
              const SizedBox(height: 16),
              _buildSectionHeader("Sound Test"),
              ElevatedButton.icon(
                icon: const Icon(Icons.volume_up),
                label: const Text("Test TTS Engine (Direct)"),
                onPressed: _speakTest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade100,
                  foregroundColor: Colors.blue.shade900,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                icon: const Icon(Icons.settings_voice),
                label: const Text("Test Direct Audio Synthesis (Local Playback)"),
                onPressed: () async {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Starting synthesis test...')));
                  // This will synthesize a test phrase and play it locally on the phone
                  await provider.triggerRemoteAudioAnnounce("test_id", "تجربة", 0, "هذا اختبار لتوليد الملف الصوتي وإرساله إلى الشاشة");
                  // Wait a bit and then try to play the saved audio locally for the test item
                  await Future.delayed(const Duration(seconds: 4));
                  final testItem = provider.queue.firstWhere((e) => e.patientName == "تجربة", 
                    orElse: () => QueueItem(id: 'test_id', patientName: 'تجربة', serviceType: '', timestamp: DateTime.now(), sequenceNumber: 0));
                  await provider.playSavedAudio(testItem);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              
              const SizedBox(height: 32),
              _buildSectionHeader("Receiver Appearance"),
              _buildAppearanceSettings(provider, l10n),
            ],
          ),
    );
  }

  Widget _buildTroubleshootingStep(String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 4),
          Text(description, style: TextStyle(color: Colors.grey.shade700, fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
      ),
    );
  }

  Widget _buildInfoCard(String text, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: color.withOpacity(0.8), fontSize: 13))),
        ],
      ),
    );
  }

  Widget _buildAppearanceSettings(QueueProvider provider, L10nProvider l10n) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(l10n.translate('receiver_appearance'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _colorCircle(0xFF2196F3, provider), // Blue
                _colorCircle(0xFF4CAF50, provider), // Green
                _colorCircle(0xFFF44336, provider), // Red
                _colorCircle(0xFF9C27B0, provider), // Purple
                _colorCircle(0xFFFF9800, provider), // Orange
                _colorCircle(0xFF000000, provider), // Black
              ],
            ),
            const Divider(height: 32),
            SwitchListTile(
              title: Text(l10n.translate('show_waiting')),
              subtitle: Text(l10n.translate('receiver_waiting_desc')),
              value: provider.isWaitingMode,
              onChanged: (val) => provider.setReceiverWaiting(val),
            ),
          ],
        ),
      ),
    );
  }

  Widget _colorCircle(int colorValue, QueueProvider provider) {
    final isSelected = provider.receiverColor == colorValue;
    return GestureDetector(
      onTap: () => provider.updateSettings(receiverColor: colorValue),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Color(colorValue),
          shape: BoxShape.circle,
          border: isSelected ? Border.all(color: Colors.white, width: 3) : null,
          boxShadow: isSelected ? [const BoxShadow(color: Colors.black26, blurRadius: 4, spreadRadius: 2)] : null,
        ),
        child: isSelected ? const Icon(Icons.check, color: Colors.white) : null,
      ),
    );
  }
}
