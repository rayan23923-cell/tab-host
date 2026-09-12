import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/log_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import 'package:intl/intl.dart';

class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key});

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<LogProvider>().fetchMoreLogs();
    }
  }

  @override
  Widget build(BuildContext context) {
    // final l10n = context.watch<L10nProvider>(); // Removed unused l10n
    final logProvider = context.watch<LogProvider>();
    final logs = logProvider.logs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity Logs'),
        actions: [
          PopupMenuButton<String>(
           icon: const Icon(Icons.filter_list),
           tooltip: 'Filter by User',
           onSelected: (val) {
             logProvider.setFilterUser(val == 'all' ? null : val);
           },
           itemBuilder: (context) {
             final users = context.read<PermissionProvider>().users;
             return [
               const PopupMenuItem(value: 'all', child: Text('Show All')),
               ...users.map((u) => PopupMenuItem(
                 value: u.id,
                 child: Text(u.username),
               )),
             ];
           },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => logProvider.fetchInitialLogs(),
            tooltip: 'Refresh Logs',
          ),
        ],
      ),
      body: logs.isEmpty && !logProvider.isLoading
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history_edu, size: 64, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  const Text('No logs found', style: TextStyle(color: Colors.grey)),
                ],
              ),
            )
          : ListView.separated(
              controller: _scrollController,
              itemCount: logs.length + (logProvider.hasMore ? 1 : 0),
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                if (index == logs.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final log = logs[index];
                return ListTile(
                  leading: _buildActionIcon(log.action),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(log.userName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      Text(
                        DateFormat('MMM d, HH:mm').format(log.timestamp),
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4.0),
                    child: Text(
                      '${log.action.toUpperCase()}: ${log.details}',
                      style: const TextStyle(color: Colors.black87),
                    ),
                  ),
                  isThreeLine: true,
                );
              },
            ),
    );
  }

  Widget _buildActionIcon(String action) {
    IconData icon;
    Color color;
    switch (action.toLowerCase()) {
      case 'create':
        icon = Icons.add_circle;
        color = Colors.green;
        break;
      case 'update':
        icon = Icons.edit_note;
        color = Colors.blue;
        break;
      case 'delete':
        icon = Icons.delete_forever;
        color = Colors.red;
        break;
      case 'archive':
        icon = Icons.archive;
        color = Colors.orange;
        break;
      case 'restore':
        icon = Icons.unarchive;
        color = Colors.teal;
        break;
      default:
        icon = Icons.info;
        color = Colors.grey;
    }
    return CircleAvatar(
      backgroundColor: color.withOpacity(0.1),
      child: Icon(icon, color: color, size: 20),
    );
  }
}
