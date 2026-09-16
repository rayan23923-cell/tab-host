import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../utils/speech_error_messages.dart';

/// One question/answer pair. Mutable so the same instance already inserted into the list can be
/// updated in place once the server responds, instead of replacing it (which would need tracking
/// its index through any later insertions).
class _ChatEntry {
  final String question;
  String? answer;
  String? error;
  bool isLoading;

  _ChatEntry({required this.question, this.isLoading = true});
}

/// General "ask about anything in the system" assistant — see `ClinicSystemApiService.askAssistant`.
/// Single-turn by design (each question is answered independently; the server doesn't take prior
/// turns as context yet), so this only needs to keep the visible transcript, not a real
/// conversation state to replay. Nothing here writes any data — it's a read-only Q&A surface, and
/// what it can actually answer is bounded server-side by the caller's own permissions.
///
/// Supports voice in both directions: the mic button dictates the question (same
/// `speech_to_text` package/pattern as `PatientDetailsScreen._listen`) and auto-sends it once
/// recognition finishes, and a spoken answer is read back via `flutter_tts` unless muted.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatEntry> _entries = [];
  bool _sending = false;

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;

  final FlutterTts _tts = FlutterTts();
  bool _speakAnswers = true;

  @override
  void dispose() {
    if (_isListening) _speech.stop();
    _tts.stop();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            final hasText = _controller.text.trim().isNotEmpty;
            if (mounted) setState(() => _isListening = false);
            // Talking to it is the point of voice input here — send the moment recognition
            // finishes instead of making the user also tap send.
            if (hasText) _send();
          }
        },
        onError: (error) {
          if (mounted) setState(() => _isListening = false);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(speechErrorMessage(context.read<L10nProvider>(), error.errorMsg))),
            );
          }
        },
      );
      if (!available) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.read<L10nProvider>().translate('speech_not_available'))),
          );
        }
        return;
      }
      setState(() => _isListening = true);
      _speech.listen(
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 4),
        onResult: (result) {
          if (result.recognizedWords.isNotEmpty) {
            _controller.text = result.recognizedWords;
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _isListening = false);
    }
  }

  Future<void> _speak(String text) async {
    if (!_speakAnswers || text.isEmpty) return;
    final isArabic = context.read<L10nProvider>().isArabic;
    await _tts.stop();
    await _tts.setLanguage(isArabic ? 'ar' : 'en-US');
    await _tts.speak(text);
  }

  Future<void> _send() async {
    final question = _controller.text.trim();
    if (question.isEmpty || _sending) return;
    final clinicId = context.read<PermissionProvider>().currentUser?.clinicId;
    if (clinicId == null || clinicId.isEmpty) return;

    final entry = _ChatEntry(question: question);
    setState(() {
      _entries.add(entry);
      _controller.clear();
      _sending = true;
    });
    _scrollToBottom();

    final l10n = context.read<L10nProvider>();
    try {
      final answer = await ClinicSystemApiService().askAssistant(clinicId: clinicId, question: question);
      if (!mounted) return;
      setState(() {
        entry.answer = answer;
        entry.isLoading = false;
      });
      unawaited(_speak(answer));
    } on ClinicSystemApiException catch (e) {
      if (!mounted) return;
      setState(() {
        entry.error = e.statusCode == 503 ? l10n.translate('ai_assistant_unavailable') : e.message;
        entry.isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        entry.error = l10n.translate('ai_assistant_error');
        entry.isLoading = false;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.auto_awesome, size: 20),
            const SizedBox(width: 8),
            Text(l10n.translate('ai_assistant_title')),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l10n.translate(_speakAnswers ? 'ai_assistant_mute' : 'ai_assistant_unmute'),
            icon: Icon(_speakAnswers ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              if (_speakAnswers) _tts.stop();
              setState(() => _speakAnswers = !_speakAnswers);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome, size: 56, color: Colors.grey.shade300),
                          const SizedBox(height: 16),
                          Text(
                            l10n.translate('ai_assistant_empty_state'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _entries.length,
                    itemBuilder: (context, index) => _buildEntry(context, _entries[index]),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.translate('ai_assistant_speak_question'),
                    style: IconButton.styleFrom(backgroundColor: _isListening ? Colors.red.shade50 : Colors.white),
                    icon: Icon(_isListening ? Icons.mic : Icons.mic_none, color: _isListening ? Colors.red : Colors.teal),
                    onPressed: _toggleListening,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: l10n.translate('ai_assistant_ask_hint'),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Colors.teal),
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntry(BuildContext context, _ChatEntry entry) {
    final maxWidth = MediaQuery.of(context).size.width * 0.75;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: Colors.teal, borderRadius: BorderRadius.circular(16)),
              child: Text(entry.question, style: const TextStyle(color: Colors.white)),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: entry.isLoading
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(
                      entry.error ?? entry.answer ?? '',
                      style: TextStyle(color: entry.error != null ? Colors.red.shade700 : Colors.black87),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
