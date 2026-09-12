import 'drug.dart';

class Prescription {
  final String id;
  final String patientName;
  final String age;
  final String sex;
  final String notes;
  final DateTime date;
  final List<Drug> drugs;
  final String? patientId;
  final String prefix;
  final String suffix;
  final String? requestedByDoctorId;
  final String? requestedByDoctorName;
  final String status;
  final String clinicId;

  Prescription({
    required this.id,
    required this.patientName,
    required this.age,
    required this.sex,
    required this.notes,
    required this.date,
    required this.drugs,
    this.patientId,
    this.status = 'pending',
    this.prefix = '',
    this.suffix = '',
    this.requestedByDoctorId,
    this.requestedByDoctorName,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientName': patientName,
    'age': age,
    'sex': sex,
    'notes': notes,
    'date': date.toIso8601String(),
    'drugs': drugs.map((d) => d.toJson()).toList(),
    'patientId': patientId,
    'status': status,
    'prefix': prefix,
    'suffix': suffix,
    'requestedByDoctorId': requestedByDoctorId,
    'requestedByDoctorName': requestedByDoctorName,
    'clinicId': clinicId,
  };

  factory Prescription.fromJson(Map<String, dynamic> json) => Prescription(
    id: json['id'],
    patientName: json['patientName'],
    age: json['age'] ?? '',
    sex: json['sex'] ?? 'Unknown',
    notes: json['notes'] ?? '',
    date: DateTime.parse(json['date']),
    drugs: (json['drugs'] as List).map((d) => Drug.fromJson(d)).toList(),
    patientId: json['patientId'],
    status: json['status'] ?? 'pending',
    prefix: json['prefix'] ?? '',
    suffix: json['suffix'] ?? '',
    requestedByDoctorId: json['requestedByDoctorId'],
    requestedByDoctorName: json['requestedByDoctorName'],
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  Prescription copyWith({
    String? id,
    String? patientName,
    String? age,
    String? sex,
    String? notes,
    DateTime? date,
    List<Drug>? drugs,
    String? patientId,
    String? status,
    String? prefix,
    String? suffix,
    String? clinicId,
  }) {
    return Prescription(
      id: id ?? this.id,
      patientName: patientName ?? this.patientName,
      age: age ?? this.age,
      sex: sex ?? this.sex,
      notes: notes ?? this.notes,
      date: date ?? this.date,
      drugs: drugs ?? this.drugs,
      patientId: patientId ?? this.patientId,
      status: status ?? this.status,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
      requestedByDoctorId: requestedByDoctorId,
      requestedByDoctorName: requestedByDoctorName,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
