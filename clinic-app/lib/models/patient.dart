import 'treatment_plan.dart';
import 'service_rating.dart';
import 'follow_up.dart';
import 'patient_anamnesis.dart';
import 'ortho_record.dart';
import 'perio_exam.dart';

class Patient {
  final String id;
  final String name;
  final String age;
  final String sex;
  final String phone;
  final String address;
  final String email;
  final String medicalHistory;
  final String allergies;
  final String currentMedications;
  final List<String> imagePaths;
  final List<String> radiographPaths;
  /// 3D models (STL scans): local file paths or clinic-system file references, like [imagePaths].
  final List<String> modelPaths;
  /// ModelPath -> the file name to show for it (a remote reference only carries an id).
  final Map<String, String> modelNames;
  final Map<String, String> imageDriveIds;
  final Map<String, String> radiographDriveIds;
  final Map<String, String> dentalChart; // ToothID -> Status
  final Map<String, List<String>> dentalSurfaces; // ToothID -> List of Surfaces (M, D, B, L, O)
  final Map<String, List<String>> radiographTags; // RadiographPath -> List of ToothIDs
  final Map<String, String> photoTemplateTags; // ImagePath -> guided-capture template label (e.g. "Smile Frontal")
  final Map<String, String> photoCaseTags; // ImagePath -> free-text case/treatment label (e.g. "Invisalign"), set once per capture session
  final Map<String, Map<String, String>> surfaceStatuses; // ToothID -> { Surface -> Status }
  final Map<String, String> toothDoctors; // ToothID -> Doctor Name
  final List<PatientAnamnesis> anamnesis;
  final DateTime createdAt;
  final DateTime? nextVisit;
  final DateTime? nextVisitEnd;
  final List<String> primaryTeeth; // List of ToothIDs marked as primary
  final List<String> serviceIds; // IDs of performed services
  final List<TreatmentPlan> treatmentPlans;
  final List<ServiceRating> ratings;
  final List<FollowUp> followUps;
  /// Periodontal chart exams, oldest first (see `models/perio_exam.dart`).
  final List<PerioExam> perioExams;

  /// Orthodontic visits (see `models/ortho_record.dart`).
  final OrthoRecord orthoRecord;
  
  // New Oral Examination Fields
  final Map<String, String> oralExamination; // Item -> Status (healthy, pathological, attention)
  final String chiefComplaint;
  final String diagnosis;
  final String additionalExamNotes;
  
  // Marital and Pregnancy Status
  final String maritalStatus; // Single, Married, Other
  final bool isPregnant;
  
  // Oral Diseases and Conditions
  final List<PatientAnamnesis> oralAnamnesis;
  final String occupation;
  final String referralDoctor;
  final String drugSensitivity;
  final String appointmentDoctor;
  final String? appointmentDoctorId;
  final String appointmentStatus;
  final String appointmentNotes;
  final String? appointmentRoom;
  final bool isArchived;
  final String clinicId;
  final String? createdById; // Track who registered the patient
  /// Doctors (other than the assigned/creating doctor) explicitly granted collaborative access to
  /// this case — see `PatientProvider.shareWithDoctors`.
  final List<String> sharedWithDoctorIds;
  final bool isSynced;

  Patient({
    required this.id,
    required this.name,
    required this.age,
    required this.sex,
    this.phone = '',
    this.address = '',
    this.medicalHistory = '',
    this.allergies = '',
    this.currentMedications = '',
    this.imagePaths = const [],
    this.radiographPaths = const [],
    this.modelPaths = const [],
    this.modelNames = const {},
    this.imageDriveIds = const {},
    this.radiographDriveIds = const {},
    this.dentalChart = const {},
    this.dentalSurfaces = const {},
    this.surfaceStatuses = const {},
    this.radiographTags = const {},
    this.photoTemplateTags = const {},
    this.photoCaseTags = const {},
    this.toothDoctors = const {},
    this.primaryTeeth = const [],
    this.anamnesis = const [],
    this.serviceIds = const [],
    this.treatmentPlans = const [],
    this.email = '',
    required this.createdAt,
    this.nextVisit,
    this.nextVisitEnd,
    this.oralExamination = const {},
    this.chiefComplaint = '',
    this.diagnosis = '',
    this.additionalExamNotes = '',
    this.maritalStatus = 'Single',
    this.isPregnant = false,
    this.oralAnamnesis = const [],
    this.occupation = '',
    this.referralDoctor = '',
    this.drugSensitivity = '',
    this.appointmentDoctor = '',
    this.appointmentDoctorId,
    this.appointmentStatus = 'pending',
    this.appointmentNotes = '',
    this.appointmentRoom,
    this.ratings = const [],
    this.followUps = const [],
    this.perioExams = const [],
    this.orthoRecord = OrthoRecord.empty,
    this.isArchived = false,
    this.clinicId = 'main_clinic',
    this.createdById,
    this.sharedWithDoctorIds = const [],
    this.isSynced = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'age': age,
    'sex': sex,
    'phone': phone,
    'address': address,
    'email': email,
    'medicalHistory': medicalHistory,
    'allergies': allergies,
    'currentMedications': currentMedications,
    'imagePaths': imagePaths,
    'radiographPaths': radiographPaths,
    'modelPaths': modelPaths,
    'modelNames': modelNames,
    'imageDriveIds': imageDriveIds.map((k, v) => MapEntry(k.replaceAll('.', '_'), v)),
    'radiographDriveIds': radiographDriveIds.map((k, v) => MapEntry(k.replaceAll('.', '_'), v)),
    'dentalChart': dentalChart,
    'dentalSurfaces': dentalSurfaces,
    'surfaceStatuses': surfaceStatuses,
    'radiographTags': radiographTags,
    'photoTemplateTags': photoTemplateTags,
    'photoCaseTags': photoCaseTags,
    'toothDoctors': toothDoctors,
    'primaryTeeth': primaryTeeth,
    'anamnesis': anamnesis.map((a) => a.toJson()).toList(),
    'serviceIds': serviceIds,
    'treatmentPlans': treatmentPlans.map((t) => t.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'nextVisit': nextVisit?.toIso8601String(),
    'nextVisitEnd': nextVisitEnd?.toIso8601String(),
    'oralExamination': oralExamination,
    'chiefComplaint': chiefComplaint,
    'diagnosis': diagnosis,
    'additionalExamNotes': additionalExamNotes,
    'maritalStatus': maritalStatus,
    'isPregnant': isPregnant,
    'oralAnamnesis': oralAnamnesis.map((a) => a.toJson()).toList(),
    'occupation': occupation,
    'referralDoctor': referralDoctor,
    'drugSensitivity': drugSensitivity,
    'appointmentDoctor': appointmentDoctor,
    'appointmentDoctorId': appointmentDoctorId,
    'appointmentStatus': appointmentStatus,
    'appointmentNotes': appointmentNotes,
    'appointmentRoom': appointmentRoom,
    'ratings': ratings.map((r) => r.toJson()).toList(),
    'followUps': followUps.map((f) => f.toJson()).toList(),
    'perioExams': perioExams.map((e) => e.toJson()).toList(),
    if (!orthoRecord.isEmpty) 'orthoRecord': orthoRecord.toJson(),
    'isArchived': isArchived,
    'clinicId': clinicId,
    'createdById': createdById,
    'sharedWithDoctorIds': sharedWithDoctorIds,
    'isSynced': isSynced,
  };

  factory Patient.fromJson(Map<String, dynamic> json) => Patient(
    id: json['id'],
    name: json['name'],
    age: json['age'],
    sex: json['sex'],
    phone: json['phone'] ?? '',
    address: json['address'] ?? '',
    email: json['email'] ?? '',
    medicalHistory: json['medicalHistory'] ?? '',
    allergies: json['allergies'] ?? '',
    currentMedications: json['currentMedications'] ?? '',
    imagePaths: List<String>.from(json['imagePaths'] ?? []),
    radiographPaths: List<String>.from(json['radiographPaths'] ?? []),
    modelPaths: List<String>.from(json['modelPaths'] ?? []),
    modelNames: Map<String, String>.from(json['modelNames'] ?? {}),
    imageDriveIds: Map<String, String>.from(json['imageDriveIds'] ?? {}),
    radiographDriveIds: Map<String, String>.from(json['radiographDriveIds'] ?? {}),
    dentalChart: Map<String, String>.from(json['dentalChart'] ?? {}),
    dentalSurfaces: (json['dentalSurfaces'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, List<String>.from(v)),
        ) ??
        {},
    surfaceStatuses: (json['surfaceStatuses'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, Map<String, String>.from(v)),
        ) ??
        {},
    radiographTags: (json['radiographTags'] as Map<String, dynamic>?)?.map(
      (k, v) => MapEntry(k, List<String>.from(v)),
    ) ?? {},
    photoTemplateTags: Map<String, String>.from(json['photoTemplateTags'] ?? {}),
    photoCaseTags: Map<String, String>.from(json['photoCaseTags'] ?? {}),
    toothDoctors: Map<String, String>.from(json['toothDoctors'] ?? {}),
    primaryTeeth: List<String>.from(json['primaryTeeth'] ?? []),
    anamnesis: (json['anamnesis'] as List<dynamic>?)
            ?.map((a) => PatientAnamnesis.fromJson(a))
            .toList() ??
        [],
    serviceIds: List<String>.from(json['serviceIds'] ?? []),
    treatmentPlans: (json['treatmentPlans'] as List<dynamic>?)
            ?.map((t) => TreatmentPlan.fromJson(t))
            .toList() ??
        [],
    createdAt: DateTime.parse(json['createdAt']),
    nextVisit: json['nextVisit'] != null ? DateTime.parse(json['nextVisit']) : null,
    nextVisitEnd: json['nextVisitEnd'] != null ? DateTime.parse(json['nextVisitEnd']) : null,
    oralExamination: Map<String, String>.from(json['oralExamination'] ?? {}),
    chiefComplaint: json['chiefComplaint'] ?? '',
    diagnosis: json['diagnosis'] ?? '',
    additionalExamNotes: json['additionalExamNotes'] ?? '',
    maritalStatus: json['maritalStatus'] ?? 'Single',
    isPregnant: json['isPregnant'] ?? false,
    oralAnamnesis: (json['oralAnamnesis'] as List<dynamic>?)
            ?.map((a) => PatientAnamnesis.fromJson(a))
            .toList() ??
        [],
    occupation: json['occupation'] ?? '',
    referralDoctor: json['referralDoctor'] ?? '',
    drugSensitivity: json['drugSensitivity'] ?? '',
    appointmentDoctor: json['appointmentDoctor'] ?? '',
    appointmentDoctorId: json['appointmentDoctorId'],
    appointmentStatus: json['appointmentStatus'] ?? 'pending',
    appointmentNotes: json['appointmentNotes'] ?? '',
    appointmentRoom: json['appointmentRoom'],
    ratings: (json['ratings'] as List<dynamic>?)?.map((r) => ServiceRating.fromJson(r)).toList() ?? [],
    followUps: (json['followUps'] as List<dynamic>?)?.map((f) => FollowUp.fromJson(f)).toList() ?? [],
    perioExams: (json['perioExams'] as List<dynamic>?)
            ?.whereType<Map>()
            .map((e) => PerioExam.fromJson(Map<String, dynamic>.from(e)))
            .toList() ??
        [],
    orthoRecord: OrthoRecord.fromJson(json['orthoRecord']),
    isArchived: json['isArchived'] ?? false,
    clinicId: json['clinicId'] ?? 'main_clinic',
    createdById: json['createdById'],
    sharedWithDoctorIds: List<String>.from(json['sharedWithDoctorIds'] ?? []),
    isSynced: json['isSynced'] ?? false,
  );

  Patient copyWith({
    String? name,
    String? age,
    String? sex,
    String? phone,
    String? address,
    String? email,
    String? medicalHistory,
    String? allergies,
    String? currentMedications,
    List<String>? imagePaths,
    List<String>? radiographPaths,
    List<String>? modelPaths,
    Map<String, String>? modelNames,
    Map<String, String>? dentalChart,
    Map<String, List<String>>? dentalSurfaces,
    Map<String, Map<String, String>>? surfaceStatuses,
    Map<String, List<String>>? radiographTags,
    Map<String, String>? photoTemplateTags,
    Map<String, String>? photoCaseTags,
    Map<String, String>? toothDoctors,
    List<String>? primaryTeeth,
    List<PatientAnamnesis>? anamnesis,
    List<String>? serviceIds,
    List<TreatmentPlan>? treatmentPlans,
    DateTime? nextVisit,
    DateTime? nextVisitEnd,
    Map<String, String>? oralExamination,
    String? chiefComplaint,
    String? diagnosis,
    String? additionalExamNotes,
    String? maritalStatus,
    bool? isPregnant,
    List<PatientAnamnesis>? oralAnamnesis,
    String? occupation,
    String? referralDoctor,
    String? drugSensitivity,
    String? appointmentDoctor,
    String? appointmentDoctorId,
    String? appointmentStatus,
    String? appointmentNotes,
    String? appointmentRoom,
    List<ServiceRating>? ratings,
    List<FollowUp>? followUps,
    List<PerioExam>? perioExams,
    OrthoRecord? orthoRecord,
    Map<String, String>? imageDriveIds,
    Map<String, String>? radiographDriveIds,
    bool? isArchived,
    String? clinicId,
    String? createdById,
    List<String>? sharedWithDoctorIds,
    bool? isSynced,
  }) {
    return Patient(
      id: id,
      name: name ?? this.name,
      age: age ?? this.age,
      sex: sex ?? this.sex,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      email: email ?? this.email,
      medicalHistory: medicalHistory ?? this.medicalHistory,
      allergies: allergies ?? this.allergies,
      currentMedications: currentMedications ?? this.currentMedications,
      imagePaths: imagePaths ?? this.imagePaths,
      radiographPaths: radiographPaths ?? this.radiographPaths,
      modelPaths: modelPaths ?? this.modelPaths,
      modelNames: modelNames ?? this.modelNames,
      imageDriveIds: imageDriveIds ?? this.imageDriveIds,
      radiographDriveIds: radiographDriveIds ?? this.radiographDriveIds,
      dentalChart: dentalChart ?? this.dentalChart,
      dentalSurfaces: dentalSurfaces ?? this.dentalSurfaces,
      surfaceStatuses: surfaceStatuses ?? this.surfaceStatuses,
      radiographTags: radiographTags ?? this.radiographTags,
      photoTemplateTags: photoTemplateTags ?? this.photoTemplateTags,
      photoCaseTags: photoCaseTags ?? this.photoCaseTags,
      toothDoctors: toothDoctors ?? this.toothDoctors,
      primaryTeeth: primaryTeeth ?? this.primaryTeeth,
      anamnesis: anamnesis ?? this.anamnesis,
      serviceIds: serviceIds ?? this.serviceIds,
      treatmentPlans: treatmentPlans ?? this.treatmentPlans,
      createdAt: createdAt,
      nextVisit: nextVisit ?? this.nextVisit,
      nextVisitEnd: nextVisitEnd ?? this.nextVisitEnd,
      oralExamination: oralExamination ?? this.oralExamination,
      chiefComplaint: chiefComplaint ?? this.chiefComplaint,
      diagnosis: diagnosis ?? this.diagnosis,
      additionalExamNotes: additionalExamNotes ?? this.additionalExamNotes,
      maritalStatus: maritalStatus ?? this.maritalStatus,
      isPregnant: isPregnant ?? this.isPregnant,
      oralAnamnesis: oralAnamnesis ?? this.oralAnamnesis,
      occupation: occupation ?? this.occupation,
      referralDoctor: referralDoctor ?? this.referralDoctor,
      drugSensitivity: drugSensitivity ?? this.drugSensitivity,
      appointmentDoctor: appointmentDoctor ?? this.appointmentDoctor,
      appointmentDoctorId: appointmentDoctorId ?? this.appointmentDoctorId,
      appointmentStatus: appointmentStatus ?? this.appointmentStatus,
      appointmentNotes: appointmentNotes ?? this.appointmentNotes,
      appointmentRoom: appointmentRoom ?? this.appointmentRoom,
      ratings: ratings ?? this.ratings,
      followUps: followUps ?? this.followUps,
      perioExams: perioExams ?? this.perioExams,
      orthoRecord: orthoRecord ?? this.orthoRecord,
      isArchived: isArchived ?? this.isArchived,
      clinicId: clinicId ?? this.clinicId,
      createdById: createdById ?? this.createdById,
      sharedWithDoctorIds: sharedWithDoctorIds ?? this.sharedWithDoctorIds,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
