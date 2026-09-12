import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/note_provider.dart';
import '../providers/permission_provider.dart';
import '../models/note.dart';
import 'package:intl/intl.dart';

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Notes',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<NoteProvider>().syncNotesRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing notes...')),
              );
            } : null,
          ),
        ],
      ),
      body: Consumer<NoteProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.notes.isEmpty) {
            return const Center(
              child: Text(
                'No notes yet. Tap + to create one.',
                style: TextStyle(color: Colors.grey),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: provider.notes.length,
            itemBuilder: (context, index) {
              final note = provider.notes[index];
              return Card(
                child: ListTile(
                  title: Text(note.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    note.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    DateFormat('MM/dd HH:mm').format(note.updatedAt),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  onTap: () => _showNoteEditor(context, note),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: context.watch<PermissionProvider>().canModifyData ? FloatingActionButton(
        onPressed: () => _showNoteEditor(context, null),
        child: const Icon(Icons.add),
      ) : null,
    );
  }

  void _showNoteEditor(BuildContext context, Note? note) {
    final titleController = TextEditingController(text: note?.title ?? '');
    final contentController = TextEditingController(text: note?.content ?? '');

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text(note == null ? 'New Note' : 'Edit Note'),
            actions: [
              if (note != null && context.read<PermissionProvider>().canModifyData)
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () {
                    context.read<NoteProvider>().deleteNote(note.id);
                    Navigator.pop(context); // Close editor
                  },
                ),
              if (context.read<PermissionProvider>().canModifyData)
              IconButton(
                icon: const Icon(Icons.save),
                onPressed: () {
                  if (titleController.text.isEmpty && contentController.text.isEmpty) {
                    return;
                  }
                  
                  if (note == null) {
                    context.read<NoteProvider>().addNote(
                      titleController.text.isEmpty ? 'Untitled' : titleController.text,
                      contentController.text,
                    );
                  } else {
                    context.read<NoteProvider>().updateNote(
                      note.id,
                      titleController.text.isEmpty ? 'Untitled' : titleController.text,
                      contentController.text,
                    );
                  }
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                TextField(
                  controller: titleController,
                  enabled: context.read<PermissionProvider>().canModifyData,
                  decoration: const InputDecoration(
                    hintText: 'Title',
                    border: InputBorder.none,
                    hintStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const Divider(),
                Expanded(
                  child: TextField(
                    controller: contentController,
                    decoration: const InputDecoration(
                      hintText: 'Start typing...',
                      border: InputBorder.none,
                    ),
                    maxLines: null,
                    expands: true,
                    enabled: context.read<PermissionProvider>().canModifyData,
                    textAlignVertical: TextAlignVertical.top,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
