class XRayRequest {
  final String id;
  final String patientId;
  final String patientName;
  final String xrayTypeId;
  final String xrayTypeName;
  final String category;
  final String modality;
  final String? side;
  final List<int>? teeth;
  final String? arch;
  final String notes;
  final String status; // 'pending', 'completed'
  final DateTime date;
  final DateTime? sentToAccountantDate;
  final List<String>? resultFilePaths;
  final String? technicianNotes;
  final bool withReport;
  final double totalPrice;
  final double basePrice;
  final double discount;
  final String? requestedByDoctorId;
  final String? requestedByDoctorName;
  final bool isManualSend;
  final bool sentToAccountant;
  final String paymentStatus; // 'unpaid', 'partial', 'paid'
  final double paidAmount;
  final String? manualSendNotes;
  final String clinicId;

  XRayRequest({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.xrayTypeId,
    required this.xrayTypeName,
    required this.category,
    required this.modality,
    this.side,
    this.teeth,
    this.arch,
    this.notes = '',
    this.status = 'pending',
    required this.date,
    this.sentToAccountantDate,
    this.resultFilePaths,
    this.technicianNotes,
    this.withReport = false,
    this.totalPrice = 0.0,
    this.basePrice = 0.0,
    this.discount = 0.0,
    this.requestedByDoctorId,
    this.requestedByDoctorName,
    this.isManualSend = false,
    this.sentToAccountant = false,
    this.paymentStatus = 'unpaid',
    this.paidAmount = 0.0,
    this.manualSendNotes,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'xrayTypeId': xrayTypeId,
    'xrayTypeName': xrayTypeName,
    'category': category,
    'modality': modality,
    'side': side,
    'teeth': teeth,
    'arch': arch,
    'notes': notes,
    'status': status,
    'date': date.toIso8601String(),
    'sentToAccountantDate': sentToAccountantDate?.toIso8601String(),
    'resultFilePaths': resultFilePaths,
    'technicianNotes': technicianNotes,
    'withReport': withReport,
    'totalPrice': totalPrice,
    'basePrice': basePrice,
    'discount': discount,
    'requestedByDoctorId': requestedByDoctorId,
    'requestedByDoctorName': requestedByDoctorName,
    'isManualSend': isManualSend,
    'sentToAccountant': sentToAccountant,
    'paymentStatus': paymentStatus,
    'paidAmount': paidAmount,
    'manualSendNotes': manualSendNotes,
    'clinicId': clinicId,
  };

  factory XRayRequest.fromJson(Map<String, dynamic> json) => XRayRequest(
    id: json['id'],
    patientId: json['patientId'],
    patientName: json['patientName'],
    xrayTypeId: json['xrayTypeId'],
    xrayTypeName: json['xrayTypeName'],
    category: json['category'],
    modality: json['modality'],
    side: json['side'],
    teeth: json['teeth'] != null ? List<int>.from(json['teeth']) : null,
    arch: json['arch'],
    notes: json['notes'] ?? '',
    status: json['status'] ?? 'pending',
    date: DateTime.parse(json['date']),
    sentToAccountantDate: json['sentToAccountantDate'] != null ? DateTime.parse(json['sentToAccountantDate']) : null,
    resultFilePaths: json['resultFilePaths'] != null ? List<String>.from(json['resultFilePaths']) : null,
    technicianNotes: json['technicianNotes'],
    withReport: json['withReport'] ?? false,
    totalPrice: (json['totalPrice'] ?? 0.0).toDouble(),
    basePrice: (json['basePrice'] ?? 0.0).toDouble(),
    discount: (json['discount'] ?? 0.0).toDouble(),
    requestedByDoctorId: json['requestedByDoctorId'],
    requestedByDoctorName: json['requestedByDoctorName'],
    isManualSend: json['isManualSend'] ?? false,
    sentToAccountant: json['sentToAccountant'] ?? false,
    paymentStatus: json['paymentStatus'] ?? 'unpaid',
    paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0.0,
    manualSendNotes: json['manualSendNotes'],
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  XRayRequest copyWith({
    String? status,
    List<String>? resultFilePaths,
    String? technicianNotes,
    String? notes,
    List<int>? teeth,
    String? side,
    String? arch,
    bool? withReport,
    double? totalPrice,
    double? basePrice,
    double? discount,
    bool? isManualSend,
    bool? sentToAccountant,
    DateTime? sentToAccountantDate,
    String? paymentStatus,
    double? paidAmount,
    String? manualSendNotes,
    String? clinicId,
  }) {
    return XRayRequest(
      id: id,
      patientId: patientId,
      patientName: patientName,
      xrayTypeId: xrayTypeId,
      xrayTypeName: xrayTypeName,
      category: category,
      modality: modality,
      side: side ?? this.side,
      teeth: teeth ?? this.teeth,
      arch: arch ?? this.arch,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      date: date,
      resultFilePaths: resultFilePaths ?? this.resultFilePaths,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      withReport: withReport ?? this.withReport,
      totalPrice: totalPrice ?? this.totalPrice,
      basePrice: basePrice ?? this.basePrice,
      discount: discount ?? this.discount,
      requestedByDoctorId: requestedByDoctorId,
      requestedByDoctorName: requestedByDoctorName,
      isManualSend: isManualSend ?? this.isManualSend,
      sentToAccountant: sentToAccountant ?? this.sentToAccountant,
      sentToAccountantDate: sentToAccountantDate ?? this.sentToAccountantDate,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paidAmount: paidAmount ?? this.paidAmount,
      manualSendNotes: manualSendNotes ?? this.manualSendNotes,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
