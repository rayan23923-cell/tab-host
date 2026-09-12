import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/router_provider.dart';

class InterfaceListScreen extends StatelessWidget {
  const InterfaceListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Interfaces')),
      body: Consumer<RouterProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading && provider.interfaces.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.interfaces.isEmpty) {
            return const Center(child: Text('No interfaces found'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: provider.interfaces.length,
            itemBuilder: (context, index) {
              final iface = provider.interfaces[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: iface.running ? Colors.green : Colors.grey,
                    child: Icon(
                      iface.type == 'bridge' ? Icons.lan : Icons.settings_ethernet,
                      color: Colors.white,
                    ),
                  ),
                  title: Text(iface.name),
                  subtitle: Text('${iface.type}${iface.comment != null ? ' - ${iface.comment}' : ''}'),
                  trailing: Switch(
                    value: !iface.disabled,
                    onChanged: (val) {
                      provider.toggleInterface(iface.id, iface.disabled);
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
