import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/queue_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/queue_item.dart';

class QueueHistoryScreen extends StatelessWidget {
  const QueueHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final provider = context.watch<QueueProvider>();
    
    // Group history by date
    final Map<String, List<QueueItem>> grouped = {};
    for (var item in provider.history) {
      final dateKey = DateFormat('yyyy-MM-dd').format(item.timestamp);
      if (!grouped.containsKey(dateKey)) {
        grouped[dateKey] = [];
      }
      grouped[dateKey]!.add(item);
    }

    final sortedDates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('queue_history')),
      ),
      body: provider.history.isEmpty
          ? Center(child: Text(l10n.translate('no_history')))
          : ListView.builder(
              itemCount: sortedDates.length,
              itemBuilder: (context, index) {
                final date = sortedDates[index];
                final items = grouped[date]!;
                
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      color: Colors.grey.shade200,
                      child: Text(
                        date,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ...items.map((item) => ListTile(
                          leading: CircleAvatar(
                            child: Text('#${item.sequenceNumber}'),
                          ),
                          title: Text(item.patientName),
                          subtitle: Text('${l10n.translate(item.serviceType.toLowerCase())} • ${DateFormat('HH:mm').format(item.timestamp)}'),
                          trailing: item.isCalled 
                              ? const Icon(Icons.check_circle, color: Colors.green)
                              : const Icon(Icons.history, color: Colors.grey),
                        )),
                  ],
                );
              },
            ),
    );
  }
}
