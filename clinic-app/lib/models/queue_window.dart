enum QueueWindowStatus { waiting, serving, cleaning, onBreak, closed }

QueueWindowStatus queueWindowStatusFromWire(String value) {
  switch (value) {
    case 'serving':
      return QueueWindowStatus.serving;
    case 'cleaning':
      return QueueWindowStatus.cleaning;
    case 'break':
      return QueueWindowStatus.onBreak;
    case 'closed':
      return QueueWindowStatus.closed;
    case 'waiting':
    default:
      return QueueWindowStatus.waiting;
  }
}

String queueWindowStatusToWire(QueueWindowStatus status) {
  switch (status) {
    case QueueWindowStatus.serving:
      return 'serving';
    case QueueWindowStatus.cleaning:
      return 'cleaning';
    case QueueWindowStatus.onBreak:
      return 'break';
    case QueueWindowStatus.closed:
      return 'closed';
    case QueueWindowStatus.waiting:
      return 'waiting';
  }
}

/// A named lane (e.g. "Window 1", "Doctor A") clinic staff create manually — not tied to a
/// `ClinicUser`/doctor account. Mirrors `clinic-system`'s `QueueWindow`.
class QueueWindow {
  final String id;
  final String clinicId;
  String name;
  int sortOrder;
  QueueWindowStatus status;
  String? statusNote;
  String? currentEntryId;

  QueueWindow({
    required this.id,
    required this.clinicId,
    required this.name,
    required this.sortOrder,
    this.status = QueueWindowStatus.waiting,
    this.statusNote,
    this.currentEntryId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'clinicId': clinicId,
    'name': name,
    'sortOrder': sortOrder,
    'status': queueWindowStatusToWire(status),
    'statusNote': statusNote,
    'currentEntryId': currentEntryId,
  };

  factory QueueWindow.fromJson(Map<String, dynamic> json) => QueueWindow(
    id: json['id'],
    clinicId: json['clinicId'] ?? 'main_clinic',
    name: json['name'],
    sortOrder: json['sortOrder'] ?? 0,
    status: queueWindowStatusFromWire(json['status'] ?? 'waiting'),
    statusNote: json['statusNote'],
    currentEntryId: json['currentEntryId'],
  );
}
