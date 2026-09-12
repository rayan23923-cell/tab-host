import 'package:router_os_client/router_os_client.dart';

void main() async {
  print('=== Checking MikroTik Services ===\n');
  
  final client = RouterOSClient(
    address: '192.168.88.1',
    user: 'admin',
    password: '79133133',
    port: 8728,
    useSsl: false,
    verbose: true,
  );

  try {
    print('Logging in...');
    await client.login().timeout(Duration(seconds: 10));
    print('✓ Login successful!\n');

    print('Checking enabled services...');
    final services = await client.talk(['/ip/service/print']).timeout(Duration(seconds: 10));
    
    print('\nEnabled Services:');
    print('─' * 60);
    for (var service in services) {
      final name = service['name'] ?? 'unknown';
      final port = service['port'] ?? 'N/A';
      final disabled = service['disabled'] ?? 'false';
      final status = disabled == 'true' ? '❌ DISABLED' : '✅ ENABLED';
      
      print('$status  $name (port: $port)');
    }
    
    print('\n' + '─' * 60);
    print('\nFor file upload, you need:');
    print('  ✓ www or www-ssl service enabled (for REST API)');
    print('  ✓ Port 80 (www) or 443 (www-ssl)');
    
  } catch (e) {
    print('✗ Error: $e');
  } finally {
    client.close();
  }
}
