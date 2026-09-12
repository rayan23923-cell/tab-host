import 'dart:io';
import 'package:udp/udp.dart';
import 'package:flutter/foundation.dart';

class MikrotikDiscoveryService {
  UDP? _udp;
  final int _port = 5678;

  Future<void> startDiscovery(Function(String ip, String id, String version) onDeviceFound) async {
    try {
      // 1. Bind to ANY IPv4 address.
      _udp = await UDP.bind(Endpoint.any(port: Port(_port)));
      debugPrint('MNDP Discovery started on port $_port');

      // 2. IMPORTANT: Send a broadcast probe to trigger a response
      // Winbox sends to 255.255.255.255:5678
      try {
        await _udp!.send(
          [0, 0, 0, 0], // Empty/Null probe
          Endpoint.broadcast(port: Port(_port)),
        );
        debugPrint('Sent MNDP probe');
      } catch (e) {
        debugPrint('Error sending MNDP probe: $e');
      }

      _udp!.asStream().listen((datagram) {
        if (datagram != null) {
          try {
             final data = datagram.data;
             final address = datagram.address.address; 
             debugPrint('Received UDP packet from $address length: ${data.length}');

             // Basic parsing of MNDP packet (Type-Length-Value)
             // Header: 00 00 (2 bytes) OR IPv6 stuff. V4 usually 00 00.
             
             // Check header
             if (data.length < 4) return;
             
             int offset = 0;
             // Some sources say header is 00 00, others say no header for V4.
             // Winbox usually sends 00 00 00 00. 
             // Let's assume standard MNDP often starts with 00 00.
             if (data[0] == 0 && data[1] == 0) {
               offset = 4; // Skip header? Or just 2 bytes? Usually 2 bytes version/type but let's try robust scanning
               // Actually if data[0]==0 and data[1]==0, it could be the header.
               // Let's parse TLVs carefully.
             }

             // Reset offset to 0 and try to hunt for TLVs if direct offset fails? 
             // No, let's follow standard:
             // Header: 4 bytes (0,0,0,1 or 0,0,0,0) - skipped in my legacy code as '4'. 
             // Let's try 0.
             
             offset = 0;
             // If first two bytes are 0, skip them?
             if(data.length > 2 && data[0] == 0 && data[1] == 0) offset = 4; // Assuming 4 byte header 

             String? id;
             String? version;
             
             while (offset < data.length) {
               if (offset + 4 > data.length) break;
               
               // Type (2 bytes big endian)
               int type = (data[offset] << 8) | data[offset+1];
               // Length (2 bytes big endian)
               int length = (data[offset+2] << 8) | data[offset+3];
               offset += 4;
               
               if (offset + length > data.length) break;
               
               // Extract Value
               // Valid Types:
               // 1: MAC
               // 5: Identity
               // 7: Version
               // 8: Platform
               // 10: Uptime
               // 11: Software ID
               // 12: Board Name
               
               if (type == 5) { // Identity
                 id = String.fromCharCodes(data.sublist(offset, offset + length));
               } else if (type == 7) { // Version
                 version = String.fromCharCodes(data.sublist(offset, offset + length));
               } else if (type == 12) { // Board Name
                  // We could use this too
               }
               
               offset += length;
             }
             
             // If ID found, or at least it seems valid and we have an IP
             if (id != null) {
               debugPrint('MNDP Found: $id ($version) at $address');
               onDeviceFound(address, id, version ?? 'Unknown');
             } else {
               // Fallback: if we received a packet on 5678 from an IP, it's likely a Mikrotik even if parse failed.
               // We can show it as "Unknown Device" to verify connectivity.
               debugPrint('Packet received but Identity not valid. Raw: ${data.sublist(0, data.length > 20 ? 20 : data.length)}...');
               // onDeviceFound(address, 'Unknown Device', 'Unknown');
             }
             
          } catch (e) {
            debugPrint('MNDP parse error details: $e');
          }
        }
      });
    } catch (e) {
      debugPrint('Error starting MNDP: $e');
    }
  }

  void stopDiscovery() {
    _udp?.close();
    _udp = null;
  }
}
