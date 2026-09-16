package com.clinicsystem.api.routes

import com.clinicsystem.ai.AiTool
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.patients.PatientService
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

private val aiToolJson = Json { encodeDefaults = true }

/** Deliberately not the full [com.clinicsystem.patients.Patient] — leaves out
 * `clinicalDataJson` (dental chart, treatment plans, ...) and internal ids/audit fields that
 * don't help answer a spoken question and would just spend tokens. */
@Serializable
private data class PatientSummaryForAi(
    val id: String,
    val name: String,
    val age: String,
    val sex: String,
    val phone: String,
    val chiefComplaint: String,
    val diagnosis: String,
    val appointmentDoctor: String,
    val appointmentStatus: String,
    val nextVisit: String?,
)

private const val MAX_SEARCH_RESULTS = 5

/**
 * Builds the tool set the AI assistant may use for one specific request. Every tool here is
 * gated on [caller]'s own permissions via [ClinicUser.canAccess] — the exact same check every
 * other REST endpoint in this codebase already makes — so the assistant can never look up data
 * this account couldn't already pull through the normal API. As more domains get a tool, add
 * them here behind their own domain's existing permission code; nothing else needs to change.
 */
fun buildAiTools(caller: ClinicUser, clinicId: String, patients: PatientService): List<AiTool> {
    val tools = mutableListOf<AiTool>()

    if (caller.canAccess("patients")) {
        tools += AiTool(
            name = "search_patients",
            description = "Search this clinic's (non-archived) patients by full or partial name, case-insensitive. " +
                "Returns up to $MAX_SEARCH_RESULTS matches with basic info (contact, chief complaint, diagnosis, " +
                "appointment status). Use this whenever the user asks about a specific patient by name.",
            properties = mapOf(
                "query" to mapOf("type" to "string", "description" to "Full or partial patient name to search for"),
            ),
            required = listOf("query"),
        ) { input ->
            val query = (input["query"] as? String)?.trim().orEmpty()
            if (query.isEmpty()) {
                "[]"
            } else {
                val matches = patients.listPatients(clinicId)
                    .asSequence()
                    .filter { !it.isArchived && it.name.contains(query, ignoreCase = true) }
                    .take(MAX_SEARCH_RESULTS)
                    .map {
                        PatientSummaryForAi(
                            id = it.id,
                            name = it.name,
                            age = it.age,
                            sex = it.sex,
                            phone = it.phone,
                            chiefComplaint = it.chiefComplaint,
                            diagnosis = it.diagnosis,
                            appointmentDoctor = it.appointmentDoctor,
                            appointmentStatus = it.appointmentStatus,
                            nextVisit = it.nextVisit,
                        )
                    }
                    .toList()
                aiToolJson.encodeToString(matches)
            }
        }
    }

    return tools
}
