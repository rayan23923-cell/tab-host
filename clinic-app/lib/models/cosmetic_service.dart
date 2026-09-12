import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'drawing_stroke.dart';

enum CosmeticServiceType { laser, botox, filler, skinCare }

enum MachineStatus { active, maintenance, retired }

class LaserMachine {
  final String name;
  final String defaultRoom;
  final List<String> wavelengths;
  final List<double> supportedSpotSizes;
  final int maxStrokes;
  final MachineStatus status;

  LaserMachine({
    required this.name,
    required this.defaultRoom,
    required this.wavelengths,
    required this.supportedSpotSizes,
    required this.maxStrokes,
    this.status = MachineStatus.active,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'defaultRoom': defaultRoom,
    'wavelengths': wavelengths,
    'supportedSpotSizes': supportedSpotSizes,
    'maxStrokes': maxStrokes,
    'status': status.name,
  };

  factory LaserMachine.fromJson(Map<String, dynamic> json) => LaserMachine(
    name: json['name'],
    defaultRoom: json['defaultRoom'],
    wavelengths: List<String>.from(json['wavelengths'] ?? []),
    supportedSpotSizes: List<double>.from(json['supportedSpotSizes']?.map((e) => e.toDouble()) ?? []),
    maxStrokes: json['maxStrokes'] ?? 0,
    status: MachineStatus.values.firstWhere(
      (e) => e.name == json['status'],
      orElse: () => MachineStatus.active,
    ),
  );
}

class CosmeticVisit {
  final String id;
  final DateTime date;
  final AnatomyDrawing? anatomyDrawing;
  final List<String> selectedPoints;
  final double paymentIQD;
  final double paymentUSD;
  final String? notes;
  final int? strokeCount;
  final TimeOfDay? startTime;
  final TimeOfDay? endTime;
  final String? staffName;
  final String? staffId;
  final List<String> beforeImagePaths;
  final List<String> afterImagePaths;

  CosmeticVisit({
    required this.id,
    required this.date,
    this.anatomyDrawing,
    this.selectedPoints = const [],
    this.paymentIQD = 0,
    this.paymentUSD = 0,
    this.notes,
    this.strokeCount,
    this.startTime,
    this.endTime,
    this.staffName,
    this.staffId,
    this.beforeImagePaths = const [],
    this.afterImagePaths = const [],
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'anatomyDrawing': anatomyDrawing?.toJson(),
    'selectedPoints': selectedPoints,
    'paymentIQD': paymentIQD,
    'paymentUSD': paymentUSD,
    'notes': notes,
    'strokeCount': strokeCount,
    'startTime': startTime != null ? '${startTime!.hour}:${startTime!.minute}' : null,
    'endTime': endTime != null ? '${endTime!.hour}:${endTime!.minute}' : null,
    'staffName': staffName,
    'staffId': staffId,
    'beforeImagePaths': beforeImagePaths,
    'afterImagePaths': afterImagePaths,
  };

  factory CosmeticVisit.fromJson(Map<String, dynamic> json) => CosmeticVisit(
    id: json['id'],
    date: DateTime.parse(json['date']),
    anatomyDrawing: json['anatomyDrawing'] != null ? AnatomyDrawing.fromJson(json['anatomyDrawing']) : null,
    selectedPoints: List<String>.from(json['selectedPoints'] ?? []),
    paymentIQD: (json['paymentIQD'] ?? 0).toDouble(),
    paymentUSD: (json['paymentUSD'] ?? 0).toDouble(),
    notes: json['notes'],
    strokeCount: json['strokeCount'],
    startTime: json['startTime'] != null ? TimeOfDay(hour: int.parse(json['startTime'].split(':')[0]), minute: int.parse(json['startTime'].split(':')[1])) : null,
    endTime: json['endTime'] != null ? TimeOfDay(hour: int.parse(json['endTime'].split(':')[0]), minute: int.parse(json['endTime'].split(':')[1])) : null,
    staffName: json['staffName'],
    staffId: json['staffId'],
    beforeImagePaths: List<String>.from(json['beforeImagePaths'] ?? []),
    afterImagePaths: List<String>.from(json['afterImagePaths'] ?? []),
  );
}

abstract class CosmeticSession {
  final String id;
  final String patientId;
  final DateTime date;
  final double priceIQD;
  final double priceUSD;
  double paidIQD;
  double paidUSD;
  final String doctorId;
  final String? notes;
  final CosmeticServiceType type;
  final List<CosmeticVisit> visits;
  final List<String> beforeImagePaths;
  final List<String> afterImagePaths;

  CosmeticSession({
    required this.id,
    required this.patientId,
    required this.date,
    required this.priceIQD,
    required this.priceUSD,
    this.paidIQD = 0,
    this.paidUSD = 0,
    required this.doctorId,
    this.notes,
    required this.type,
    List<CosmeticVisit>? visits,
    this.beforeImagePaths = const [],
    this.afterImagePaths = const [],
    this.patientName = 'Patient',
  }) : visits = visits ?? [];

  final String patientName;

  Map<String, dynamic> toJson();

  factory CosmeticSession.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String;
    final type = CosmeticServiceType.values.byName(typeStr);
    switch (type) {
      case CosmeticServiceType.laser: return LaserSession.fromJson(json);
      case CosmeticServiceType.botox: return BotoxSession.fromJson(json);
      case CosmeticServiceType.filler: return FillerSession.fromJson(json);
      case CosmeticServiceType.skinCare: return SkinCareSession.fromJson(json);
    }
  }

  double get remainingIQD => priceIQD - paidIQD - visits.fold(0.0, (sum, v) => sum + v.paymentIQD);
  double get remainingUSD => priceUSD - paidUSD - visits.fold(0.0, (sum, v) => sum + v.paymentUSD);
}

class LaserSession extends CosmeticSession {
  final String area;
  final String machine;
  final double fluence;
  final double pulseDuration;
  final double spotSize;
  final String pulseType;
  final bool isPackageSession;
  final AnatomyDrawing? anatomyDrawing;
  final List<String> injectionPoints;
  final int maxStrokes;
  final String? deviceSettings;
  final String? room;
  final String? wavelength;

  LaserSession({
    required super.id,
    required super.patientId,
    required super.date,
    required super.priceIQD,
    required super.priceUSD,
    super.paidIQD,
    super.paidUSD,
    required super.doctorId,
    super.notes,
    required this.area,
    required this.machine,
    required this.fluence,
    this.pulseDuration = 0,
    this.spotSize = 0,
    required this.pulseType,
    this.isPackageSession = false,
    this.anatomyDrawing,
    this.injectionPoints = const [],
    this.maxStrokes = 0,
    this.deviceSettings,
    this.room,
    this.wavelength,
    super.visits,
    super.beforeImagePaths,
    super.afterImagePaths,
    super.patientName,
  }) : super(type: CosmeticServiceType.laser);

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'date': date.toIso8601String(),
    'priceIQD': priceIQD,
    'priceUSD': priceUSD,
    'paidIQD': paidIQD,
    'paidUSD': paidUSD,
    'doctorId': doctorId,
    'notes': notes,
    'type': type.name,
    'area': area,
    'machine': machine,
    'fluence': fluence,
    'pulseDuration': pulseDuration,
    'spotSize': spotSize,
    'pulseType': pulseType,
    'isPackageSession': isPackageSession,
    'anatomyDrawing': anatomyDrawing?.toJson(),
    'injectionPoints': injectionPoints,
    'maxStrokes': maxStrokes,
    'deviceSettings': deviceSettings,
    'room': room,
    'wavelength': wavelength,
    'visits': visits.map((v) => v.toJson()).toList(),
    'beforeImagePaths': beforeImagePaths,
    'afterImagePaths': afterImagePaths,
  };

  factory LaserSession.fromJson(Map<String, dynamic> json) => LaserSession(
    id: json['id'],
    patientId: json['patientId'],
    date: DateTime.parse(json['date']),
    priceIQD: json['priceIQD'].toDouble(),
    priceUSD: json['priceUSD'].toDouble(),
    paidIQD: (json['paidIQD'] ?? 0).toDouble(),
    paidUSD: (json['paidUSD'] ?? 0).toDouble(),
    doctorId: json['doctorId'],
    notes: json['notes'],
    area: json['area'],
    machine: json['machine'],
    fluence: json['fluence'].toDouble(),
    pulseDuration: (json['pulseDuration'] ?? 0).toDouble(),
    spotSize: (json['spotSize'] ?? 0).toDouble(),
    pulseType: json['pulseType'],
    isPackageSession: json['isPackageSession'] ?? false,
    anatomyDrawing: json['anatomyDrawing'] != null ? AnatomyDrawing.fromJson(json['anatomyDrawing']) : null,
    injectionPoints: List<String>.from(json['injectionPoints'] ?? []),
    maxStrokes: json['maxStrokes'] ?? 0,
    deviceSettings: json['deviceSettings'],
    room: json['room'],
    wavelength: json['wavelength'],
    visits: (json['visits'] as List?)?.map((v) => CosmeticVisit.fromJson(v)).toList().cast<CosmeticVisit>(),
    beforeImagePaths: List<String>.from(json['beforeImagePaths'] ?? []),
    afterImagePaths: List<String>.from(json['afterImagePaths'] ?? []),
    patientName: json['patientName'] ?? 'Patient',
  );
}

class BotoxSession extends CosmeticSession {
  final String brand;
  final Map<String, int> areas;
  final bool isRetouch;
  final String? originalSessionId;
  final AnatomyDrawing? anatomyDrawing;

  BotoxSession({
    required super.id,
    required super.patientId,
    required super.date,
    required super.priceIQD,
    required super.priceUSD,
    super.paidIQD,
    super.paidUSD,
    required super.doctorId,
    super.notes,
    required this.brand,
    required this.areas,
    this.isRetouch = false,
    this.originalSessionId,
    this.anatomyDrawing,
    super.visits,
    super.beforeImagePaths,
    super.afterImagePaths,
    super.patientName,
  }) : super(type: CosmeticServiceType.botox);

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'date': date.toIso8601String(),
    'priceIQD': priceIQD,
    'priceUSD': priceUSD,
    'paidIQD': paidIQD,
    'paidUSD': paidUSD,
    'doctorId': doctorId,
    'notes': notes,
    'type': type.name,
    'brand': brand,
    'areas': areas,
    'isRetouch': isRetouch,
    'originalSessionId': originalSessionId,
    'anatomyDrawing': anatomyDrawing?.toJson(),
    'visits': visits.map((v) => v.toJson()).toList(),
    'beforeImagePaths': beforeImagePaths,
    'afterImagePaths': afterImagePaths,
  };

  factory BotoxSession.fromJson(Map<String, dynamic> json) => BotoxSession(
    id: json['id'],
    patientId: json['patientId'],
    date: DateTime.parse(json['date']),
    priceIQD: json['priceIQD'].toDouble(),
    priceUSD: json['priceUSD'].toDouble(),
    paidIQD: (json['paidIQD'] ?? 0).toDouble(),
    paidUSD: (json['paidUSD'] ?? 0).toDouble(),
    doctorId: json['doctorId'],
    notes: json['notes'],
    brand: json['brand'],
    areas: Map<String, int>.from(json['areas'] ?? {}),
    isRetouch: json['isRetouch'] ?? false,
    originalSessionId: json['originalSessionId'],
    anatomyDrawing: json['anatomyDrawing'] != null ? AnatomyDrawing.fromJson(json['anatomyDrawing']) : null,
    visits: (json['visits'] as List?)?.map((v) => CosmeticVisit.fromJson(v)).toList().cast<CosmeticVisit>(),
    beforeImagePaths: List<String>.from(json['beforeImagePaths'] ?? []),
    afterImagePaths: List<String>.from(json['afterImagePaths'] ?? []),
    patientName: json['patientName'] ?? 'Patient',
  );
}

class FillerSession extends CosmeticSession {
  final double volume;
  final String batchNumber;
  final List<String> injectionPoints;
  final String brand;
  final AnatomyDrawing? anatomyDrawing;

  FillerSession({
    required super.id,
    required super.patientId,
    required super.date,
    required super.priceIQD,
    required super.priceUSD,
    super.paidIQD,
    super.paidUSD,
    required super.doctorId,
    super.notes,
    required this.volume,
    required this.batchNumber,
    required this.injectionPoints,
    required this.brand,
    this.anatomyDrawing,
    super.visits,
    super.beforeImagePaths,
    super.afterImagePaths,
    super.patientName,
  }) : super(type: CosmeticServiceType.filler);

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'date': date.toIso8601String(),
    'priceIQD': priceIQD,
    'priceUSD': priceUSD,
    'paidIQD': paidIQD,
    'paidUSD': paidUSD,
    'doctorId': doctorId,
    'notes': notes,
    'type': type.name,
    'volume': volume,
    'batchNumber': batchNumber,
    'injectionPoints': injectionPoints,
    'brand': brand,
    'anatomyDrawing': anatomyDrawing?.toJson(),
    'visits': visits.map((v) => v.toJson()).toList(),
    'beforeImagePaths': beforeImagePaths,
    'afterImagePaths': afterImagePaths,
  };

  factory FillerSession.fromJson(Map<String, dynamic> json) => FillerSession(
    id: json['id'],
    patientId: json['patientId'],
    date: DateTime.parse(json['date']),
    priceIQD: json['priceIQD'].toDouble(),
    priceUSD: json['priceUSD'].toDouble(),
    paidIQD: (json['paidIQD'] ?? 0).toDouble(),
    paidUSD: (json['paidUSD'] ?? 0).toDouble(),
    doctorId: json['doctorId'],
    notes: json['notes'],
    volume: json['volume'].toDouble(),
    batchNumber: json['batchNumber'],
    injectionPoints: List<String>.from(json['injectionPoints'] ?? []),
    brand: json['brand'],
    anatomyDrawing: json['anatomyDrawing'] != null ? AnatomyDrawing.fromJson(json['anatomyDrawing']) : null,
    visits: (json['visits'] as List?)?.map((v) => CosmeticVisit.fromJson(v)).toList().cast<CosmeticVisit>(),
    beforeImagePaths: List<String>.from(json['beforeImagePaths'] ?? []),
    afterImagePaths: List<String>.from(json['afterImagePaths'] ?? []),
    patientName: json['patientName'] ?? 'Patient',
  );
}

class SkinCareSession extends CosmeticSession {
  final String treatmentType;
  final String? cocktail;
  final bool isPackageSession;
  final AnatomyDrawing? anatomyDrawing;
  final List<String> injectionPoints;

  SkinCareSession({
    required super.id,
    required super.patientId,
    required super.date,
    required super.priceIQD,
    required super.priceUSD,
    super.paidIQD,
    super.paidUSD,
    required super.doctorId,
    super.notes,
    required this.treatmentType,
    this.cocktail,
    this.isPackageSession = false,
    this.anatomyDrawing,
    this.injectionPoints = const [],
    super.visits,
    super.beforeImagePaths,
    super.afterImagePaths,
    super.patientName,
  }) : super(type: CosmeticServiceType.skinCare);

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'patientName': patientName,
    'date': date.toIso8601String(),
    'priceIQD': priceIQD,
    'priceUSD': priceUSD,
    'paidIQD': paidIQD,
    'paidUSD': paidUSD,
    'doctorId': doctorId,
    'notes': notes,
    'type': type.name,
    'treatmentType': treatmentType,
    'cocktail': cocktail,
    'isPackageSession': isPackageSession,
    'anatomyDrawing': anatomyDrawing?.toJson(),
    'injectionPoints': injectionPoints,
    'visits': visits.map((v) => v.toJson()).toList(),
    'beforeImagePaths': beforeImagePaths,
    'afterImagePaths': afterImagePaths,
  };

  factory SkinCareSession.fromJson(Map<String, dynamic> json) => SkinCareSession(
    id: json['id'],
    patientId: json['patientId'],
    date: DateTime.parse(json['date']),
    priceIQD: json['priceIQD'].toDouble(),
    priceUSD: json['priceUSD'].toDouble(),
    paidIQD: (json['paidIQD'] ?? 0).toDouble(),
    paidUSD: (json['paidUSD'] ?? 0).toDouble(),
    doctorId: json['doctorId'],
    notes: json['notes'],
    treatmentType: json['treatmentType'],
    cocktail: json['cocktail'],
    isPackageSession: json['isPackageSession'] ?? false,
    anatomyDrawing: json['anatomyDrawing'] != null ? AnatomyDrawing.fromJson(json['anatomyDrawing']) : null,
    injectionPoints: List<String>.from(json['injectionPoints'] ?? []),
    visits: (json['visits'] as List?)?.map((v) => CosmeticVisit.fromJson(v)).toList().cast<CosmeticVisit>(),
    beforeImagePaths: List<String>.from(json['beforeImagePaths'] ?? []),
    afterImagePaths: List<String>.from(json['afterImagePaths'] ?? []),
    patientName: json['patientName'] ?? 'Patient',
  );
}


class CosmeticPackage {
  final String id;
  final String patientId;
  final String name; // e.g., "Bride Package"
  final CosmeticServiceType type;
  final int totalSessions;
  int usedSessions;
  final double totalPriceIQD;
  final double totalPriceUSD;
  final DateTime purchaseDate;

  CosmeticPackage({
    required this.id,
    required this.patientId,
    required this.name,
    required this.type,
    required this.totalSessions,
    this.usedSessions = 0,
    required this.totalPriceIQD,
    required this.totalPriceUSD,
    required this.purchaseDate,
  });

  bool get isCompleted => usedSessions >= totalSessions;

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'name': name,
    'type': type.name,
    'totalSessions': totalSessions,
    'usedSessions': usedSessions,
    'totalPriceIQD': totalPriceIQD,
    'totalPriceUSD': totalPriceUSD,
    'purchaseDate': purchaseDate.toIso8601String(),
  };

  factory CosmeticPackage.fromJson(Map<String, dynamic> json) => CosmeticPackage(
    id: json['id'],
    patientId: json['patientId'],
    name: json['name'],
    type: CosmeticServiceType.values.byName(json['type']),
    totalSessions: json['totalSessions'],
    usedSessions: json['usedSessions'],
    totalPriceIQD: json['totalPriceIQD'].toDouble(),
    totalPriceUSD: json['totalPriceUSD'].toDouble(),
    purchaseDate: DateTime.parse(json['purchaseDate']),
  );
}
