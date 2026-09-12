import 'dart:convert';

enum RemoteCommandType { announce, syncQueue, discovery, volume, standby, color, syncCosts, syncPrescriptions, syncPatients, syncStock, syncServices, syncTodos, syncNotes, syncMedicalConditions, syncOralConditions, syncDrugCatalog, audioAnnounce }

class RemoteCommand {
  final RemoteCommandType type;
  final Map<String, dynamic> data;

  RemoteCommand({required this.type, required this.data});

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'data': data,
  };

  factory RemoteCommand.fromJson(Map<String, dynamic> json) {
    return RemoteCommand(
      type: RemoteCommandType.values.firstWhere((e) => e.name == json['type']),
      data: json['data'] as Map<String, dynamic>,
    );
  }

  String encode() => jsonEncode(toJson());
  
  factory RemoteCommand.decode(String source) => 
      RemoteCommand.fromJson(jsonDecode(source) as Map<String, dynamic>);
}
