import 'package:intl/intl.dart';

enum QueueServiceType { consultation, checkup, emergency, surgery, other }

class QueueItem {
  final String id;
  final String patientName;
  final String serviceType;
  final DateTime timestamp;
  final int sequenceNumber;
  bool isCalled;
  String? base64Audio;
  final String clinicId;
  /// Which QueueWindow this ticket is assigned to, if any — null means the unassigned pool.
  String? windowId;

  QueueItem({
    required this.id,
    required this.patientName,
    required this.serviceType,
    required this.timestamp,
    required this.sequenceNumber,
    this.isCalled = false,
    this.base64Audio,
    this.clinicId = 'main_clinic',
    this.windowId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientName': patientName,
    'serviceType': serviceType,
    'timestamp': timestamp.toIso8601String(),
    'sequenceNumber': sequenceNumber,
    'isCalled': isCalled,
    'base64Audio': base64Audio,
    'clinicId': clinicId,
    'windowId': windowId,
  };

  factory QueueItem.fromJson(Map<String, dynamic> json) => QueueItem(
    id: json['id'],
    patientName: json['patientName'],
    serviceType: json['serviceType'],
    timestamp: DateTime.parse(json['timestamp']),
    sequenceNumber: json['sequenceNumber'],
    isCalled: json['isCalled'] ?? false,
    base64Audio: json['base64Audio'],
    clinicId: json['clinicId'] ?? 'main_clinic',
    windowId: json['windowId'],
  );

  QueueItem copyWith({
    String? patientName,
    String? serviceType,
    DateTime? timestamp,
    int? sequenceNumber,
    bool? isCalled,
    String? base64Audio,
    String? clinicId,
    String? windowId,
  }) {
    return QueueItem(
      id: this.id,
      patientName: patientName ?? this.patientName,
      serviceType: serviceType ?? this.serviceType,
      timestamp: timestamp ?? this.timestamp,
      sequenceNumber: sequenceNumber ?? this.sequenceNumber,
      isCalled: isCalled ?? this.isCalled,
      base64Audio: base64Audio ?? this.base64Audio,
      clinicId: clinicId ?? this.clinicId,
      windowId: windowId ?? this.windowId,
    );
  }
}
