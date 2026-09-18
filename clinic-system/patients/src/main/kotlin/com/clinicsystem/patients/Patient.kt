package com.clinicsystem.patients

/**
 * Core, typed patient fields — everything the API, RBAC, and any future query/filter/report
 * needs to reason about directly. Everything else (dental chart, tooth surfaces, radiograph
 * tags, anamnesis entries, treatment plans, ratings, follow-ups, image/drive references — the
 * deeply nested, schema-flexible clinical detail the Flutter client already stores as one JSON
 * blob even in its own local SQLite cache) lives in [clinicalDataJson] as an opaque JSON object,
 * for exactly the same reason the client itself never normalized it: there is no relational
 * access pattern over that data, only "load the whole chart for this one patient".
 *
 * `clinicId` is a plain string, not a foreign key to `clinics` — this module depends only on
 * `:core`/`:database`, never on `:identity`, so the two bounded contexts never couple to each
 * other's schema (the same rule the tab-host `server/` project's audit log follows).
 */
data class Patient(
    val id: String,
    val clinicId: String,
    val name: String,
    val age: String,
    val sex: String,
    val phone: String,
    val address: String,
    val email: String,
    val medicalHistory: String,
    val allergies: String,
    val currentMedications: String,
    val chiefComplaint: String,
    val diagnosis: String,
    val additionalExamNotes: String,
    val maritalStatus: String,
    val isPregnant: Boolean,
    val occupation: String,
    val referralDoctor: String,
    val drugSensitivity: String,
    val appointmentDoctor: String,
    val appointmentDoctorId: String?,
    val appointmentStatus: String,
    val appointmentNotes: String,
    val appointmentRoom: String?,
    val isArchived: Boolean,
    val createdById: String?,
    /** Doctors (other than [appointmentDoctorId]/[createdById]) explicitly granted collaborative
     * access to this case — the client's own doctor-scoped visibility filter treats this the same
     * as being the assigned/creating doctor. See [com.clinicsystem.patients.PatientService.shareWithDoctors]. */
    val sharedWithDoctorIds: List<String>,
    val nextVisit: String?,
    val nextVisitEnd: String?,
    /** Opaque JSON object: dental chart, anamnesis, treatment plans, ratings, follow-ups, etc. */
    val clinicalDataJson: String,
    val createdAt: String,
    val updatedAt: String,
)
