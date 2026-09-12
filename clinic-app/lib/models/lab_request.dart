class LabRequest {
  final String id;
  final String patientId;
  final String patientName;
  final List<String> testIds;
  final String? groupId;
  final String? groupName;
  final String type; // 'single', 'group', 'offer'
  final String status; // 'pending', 'completed'
  final DateTime date;
  final DateTime? sentToAccountantDate;
  final String? technicianNotes;
  final String? sampleType; // e.g., 'Tube Blood', 'Urine', 'Swab'
  final Map<String, String> results; // testId -> resultValue
  final double totalPrice;
  final double basePrice;
  final double discount;
  final String? requestedByDoctorId;
  final String? requestedByDoctorName;
  final bool sentToAccountant;
  final String paymentStatus; // 'unpaid', 'partial', 'paid'
  final double paidAmount;
  final String clinicId;

  LabRequest({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.testIds,
    this.groupId,
    this.groupName,
    this.type = 'single',
    this.status = 'pending',
    required this.date,
    this.sentToAccountantDate,
    this.technicianNotes,
    this.sampleType,
    this.results = const {},
    this.totalPrice = 0.0,
    this.basePrice = 0.0,
    this.discount = 0.0,
    this.requestedByDoctorId,
    this.requestedByDoctorName,
    this.sentToAccountant = false,
    this.paymentStatus = 'unpaid',
    this.paidAmount = 0.0,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'testIds': testIds,
    'groupId': groupId,
    'groupName': groupName,
    'type': type,
    'status': status,
    'date': date.toIso8601String(),
    'sentToAccountantDate': sentToAccountantDate?.toIso8601String(),
    'technicianNotes': technicianNotes,
    'sampleType': sampleType,
    'results': results,
    'totalPrice': totalPrice,
    'basePrice': basePrice,
    'discount': discount,
    'requestedByDoctorId': requestedByDoctorId,
    'requestedByDoctorName': requestedByDoctorName,
    'sentToAccountant': sentToAccountant,
    'paymentStatus': paymentStatus,
    'paidAmount': paidAmount,
    'clinicId': clinicId,
  };

  factory LabRequest.fromMap(Map<String, dynamic> json) => LabRequest(
    id: json['id'],
    patientId: json['patientId'],
    patientName: json['patientName'],
    testIds: List<String>.from(json['testIds'] ?? []),
    groupId: json['groupId'],
    groupName: json['groupName'],
    type: json['type'] ?? 'single',
    status: json['status'] ?? 'pending',
    date: DateTime.parse(json['date']),
    sentToAccountantDate: json['sentToAccountantDate'] != null ? DateTime.parse(json['sentToAccountantDate']) : null,
    technicianNotes: json['technicianNotes'],
    sampleType: json['sampleType'],
    results: Map<String, String>.from(json['results'] ?? {}),
    totalPrice: (json['totalPrice'] ?? 0.0).toDouble(),
    basePrice: (json['basePrice'] ?? 0.0).toDouble(),
    discount: (json['discount'] ?? 0.0).toDouble(),
    requestedByDoctorId: json['requestedByDoctorId'],
    requestedByDoctorName: json['requestedByDoctorName'],
    sentToAccountant: json['sentToAccountant'] ?? false,
    paymentStatus: json['paymentStatus'] ?? 'unpaid',
    paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0.0,
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  LabRequest copyWith({
    String? status,
    String? technicianNotes,
    String? sampleType,
    Map<String, String>? results,
    bool? sentToAccountant,
    DateTime? sentToAccountantDate,
    String? paymentStatus,
    double? paidAmount,
    double? totalPrice,
    double? basePrice,
    double? discount,
    String? clinicId,
  }) {
    return LabRequest(
      id: id,
      patientId: patientId,
      patientName: patientName,
      testIds: testIds,
      groupId: groupId,
      groupName: groupName,
      type: type,
      status: status ?? this.status,
      date: date,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      sampleType: sampleType ?? this.sampleType,
      results: results ?? this.results,
      totalPrice: totalPrice ?? this.totalPrice,
      basePrice: basePrice ?? this.basePrice,
      discount: discount ?? this.discount,
      requestedByDoctorId: requestedByDoctorId,
      requestedByDoctorName: requestedByDoctorName,
      sentToAccountant: sentToAccountant ?? this.sentToAccountant,
      sentToAccountantDate: sentToAccountantDate ?? this.sentToAccountantDate,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paidAmount: paidAmount ?? this.paidAmount,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
