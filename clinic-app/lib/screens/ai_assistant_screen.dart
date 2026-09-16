import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../services/clinic_system_api_service.dart';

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

  @override
  void dispose() {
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
