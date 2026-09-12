class Cost {
  final String id;
  final String patientId;
  final String serviceName;
  final double totalAmount;
  final double paidAmount;
  final DateTime date;
  final String clinicId;

  final String? department;
  final String? doctorId;
  final String? technicianId;
  final bool isDevice;
  final bool isMaterial;

  Cost({
    required this.id,
    required this.patientId,
    required this.serviceName,
    required this.totalAmount,
    required this.paidAmount,
    required this.date,
    this.clinicId = 'main_clinic',
    this.department,
    this.doctorId,
    this.technicianId,
    this.isDevice = false,
    this.isMaterial = false,
  });

  double get remainingAmount => totalAmount - paidAmount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'serviceName': serviceName,
    'totalAmount': totalAmount,
    'paidAmount': paidAmount,
    'date': date.toIso8601String(),
    'clinicId': clinicId,
    'department': department,
    'doctorId': doctorId,
    'technicianId': technicianId,
    'isDevice': isDevice,
    'isMaterial': isMaterial,
  };

  factory Cost.fromJson(Map<String, dynamic> json) => Cost(
    id: json['id'],
    patientId: json['patientId'],
    serviceName: json['serviceName'],
    totalAmount: (json['totalAmount'] as num).toDouble(),
    paidAmount: (json['paidAmount'] as num).toDouble(),
    date: DateTime.parse(json['date']),
    clinicId: json['clinicId'] ?? 'main_clinic',
    department: json['department'],
    doctorId: json['doctorId'],
    technicianId: json['technicianId'],
    isDevice: json['isDevice'] ?? false,
    isMaterial: json['isMaterial'] ?? false,
  );

  Cost copyWith({
    String? patientId,
    String? serviceName,
    double? totalAmount,
    double? paidAmount,
    DateTime? date,
    String? clinicId,
    String? department,
    String? doctorId,
    String? technicianId,
    bool? isDevice,
    bool? isMaterial,
  }) {
    return Cost(
      id: this.id,
      patientId: patientId ?? this.patientId,
      serviceName: serviceName ?? this.serviceName,
      totalAmount: totalAmount ?? this.totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      date: date ?? this.date,
      clinicId: clinicId ?? this.clinicId,
      department: department ?? this.department,
      doctorId: doctorId ?? this.doctorId,
      technicianId: technicianId ?? this.technicianId,
      isDevice: isDevice ?? this.isDevice,
      isMaterial: isMaterial ?? this.isMaterial,
    );
  }
}
