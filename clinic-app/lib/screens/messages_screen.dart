import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/chat_message.dart';
import '../providers/l10n_provider.dart';
import '../providers/message_provider.dart';
import '../providers/permission_provider.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final _bodyController = TextEditingController();
  final _scrollController = ScrollController();
  String? _recipientId; // null = broadcast to the whole clinic
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<MessageProvider>();
      provider.refresh();
      // Opening this screen means the user has seen every pending message — clear their
      // notifications (and so the launcher icon's unread badge) the same as tapping one would.
      provider.clearNotifications();
    });
  }

  @override
  void dispose() {
    _bodyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _bodyController.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await context.read<MessageProvider>().send(recipientId: _recipientId, body: body);
      _bodyController.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showMessageActions(ChatMessage message) {
    final l10n = context.read<L10nProvider>();
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.translate('edit')),
              onTap: () {
                Navigator.pop(sheetContext);
                _editMessage(message);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(sheetContext);
                _confirmDelete(message);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editMessage(ChatMessage message) async {
    final l10n = context.read<L10nProvider>();
    final controller = TextEditingController(text: message.body);
    final newBody = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('edit')),
        content: TextField(controller: controller, autofocus: true, minLines: 1, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
    if (newBody == null || newBody.isEmpty || newBody == message.body) return;
    if (!mounted) return;
    final messageProvider = context.read<MessageProvider>();
    try {
      await messageProvider.editMessage(message.id, newBody);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _confirmDelete(ChatMessage message) async {
    final l10n = context.read<L10nProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.translate('delete')),
        content: Text(l10n.translate('delete_message_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    final messageProvider = context.read<MessageProvider>();
    try {
      await messageProvider.deleteMessage(message.id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final currentUserId = context.watch<PermissionProvider>().currentUser?.id;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('messages')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => context.read<MessageProvider>().refresh(),
          ),
        ],
      ),
      body: Consumer<MessageProvider>(
        builder: (context, provider, child) {
          return Column(
            children: [
              Expanded(
                child: provider.isLoading && provider.messages.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : provider.messages.isEmpty
                        ? Center(
                            child: Text(
                              l10n.translate('no_messages_yet'),
                              style: const TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(12),
                            itemCount: provider.messages.length,
                            itemBuilder: (context, index) {
                              final message = provider.messages[index];
                              final isMine = message.senderId == currentUserId;
                              return _MessageBubble(
                                message: message,
                                isMine: isMine,
                                onTap: (!isMine && message.recipientId == currentUserId && message.readAt == null)
                                    ? () => context.read<MessageProvider>().markRead(message.id)
                                    : null,
                                onLongPress: isMine ? () => _showMessageActions(message) : null,
                              );
                            },
                          ),
              ),
              const Divider(height: 1),
              _Composer(
                controller: _bodyController,
                recipientId: _recipientId,
                staff: provider.staff,
                sending: _sending,
                onRecipientChanged: (value) => setState(() => _recipientId = value),
                onSend: _send,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMine;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _MessageBubble({required this.message, required this.isMine, this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final unread = onTap != null;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
          decoration: BoxDecoration(
            color: isMine
                ? Theme.of(context).primaryColor.withOpacity(0.9)
                : (unread ? Colors.amber.shade50 : Colors.grey.shade100),
            borderRadius: BorderRadius.circular(14),
            border: unread ? Border.all(color: Colors.amber.shade400) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    message.senderName,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: isMine ? Colors.white70 : Colors.black54,
                    ),
                  ),
                  if (message.isBroadcast) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: isMine ? Colors.white24 : Colors.blueGrey.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l10n.translate('everyone'),
                        style: TextStyle(fontSize: 10, color: isMine ? Colors.white : Colors.blueGrey.shade700),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(message.body, style: TextStyle(color: isMine ? Colors.white : Colors.black87)),
              const SizedBox(height: 4),
              Text(
                DateFormat('MM/dd HH:mm').format(message.createdAt.toLocal()),
                style: TextStyle(fontSize: 10, color: isMine ? Colors.white70 : Colors.black45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final String? recipientId;
  final List<StaffDirectoryEntry> staff;
  final bool sending;
  final ValueChanged<String?> onRecipientChanged;
  final VoidCallback onSend;

  const _Composer({
    required this.controller,
    required this.recipientId,
    required this.staff,
    required this.sending,
    required this.onRecipientChanged,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: recipientId,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text('📢 ${l10n.translate('everyone')}')),
                    ...staff.map(
                      (entry) => DropdownMenuItem<String?>(value: entry.id, child: Text(entry.username)),
                    ),
                  ],
                  onChanged: onRecipientChanged,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    decoration: InputDecoration(
                      hintText: l10n.translate('type_a_message'),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: sending ? null : onSend,
                  icon: sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
