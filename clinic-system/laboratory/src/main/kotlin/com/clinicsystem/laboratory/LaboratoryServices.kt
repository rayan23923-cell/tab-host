package com.clinicsystem.laboratory

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class LabTestService(private val tests: LabTestRepository) {
    suspend fun createTest(
        clinicId: String,
        name: String,
        department: String,
        category: String,
        sampleType: String,
        unit: String,
        normalRange: String,
        price: Double,
        inputType: String,
        extraJson: String,
        id: String? = null,
    ): LabTest {
        if (id != null && tests.findById(id) != null) {
            throw AppException.Conflict(code = "LAB_TEST_ID_TAKEN", message = "A lab test with this id already exists")
        }
        val test = LabTest(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            department = department,
            category = category,
            sampleType = sampleType,
            unit = unit,
            normalRange = normalRange,
            price = price,
            inputType = inputType,
            extraJson = extraJson,
        )
        tests.insert(test)
        return test
    }

    suspend fun getTest(id: String): LabTest = tests.findById(id)
        ?: throw AppException.NotFound(code = "LAB_TEST_NOT_FOUND", message = "Lab test not found")

    suspend fun listTests(clinicId: String): List<LabTest> = tests.listForClinic(clinicId)

    suspend fun updateTest(id: String, mutate: (LabTest) -> LabTest): LabTest {
        val existing = getTest(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        tests.update(updated)
        return updated
    }

    suspend fun deleteTest(id: String) {
        getTest(id)
        tests.delete(id)
    }
}

class LabGroupService(private val groups: LabGroupRepository) {
    suspend fun createGroup(
        clinicId: String,
        name: String,
        type: String,
        price: Double,
        description: String,
        testIdsJson: String,
        id: String? = null,
    ): LabGroup {
        if (id != null && groups.findById(id) != null) {
            throw AppException.Conflict(code = "LAB_GROUP_ID_TAKEN", message = "A lab group with this id already exists")
        }
        val group = LabGroup(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            type = type,
            price = price,
            description = description,
            testIdsJson = testIdsJson,
        )
        groups.insert(group)
        return group
    }

    suspend fun getGroup(id: String): LabGroup = groups.findById(id)
        ?: throw AppException.NotFound(code = "LAB_GROUP_NOT_FOUND", message = "Lab group not found")

    suspend fun listGroups(clinicId: String): List<LabGroup> = groups.listForClinic(clinicId)

    suspend fun updateGroup(id: String, mutate: (LabGroup) -> LabGroup): LabGroup {
        val existing = getGroup(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        groups.update(updated)
        return updated
    }

    suspend fun deleteGroup(id: String) {
        getGroup(id)
        groups.delete(id)
    }
}

class LabRequestService(private val requests: LabRequestRepository) {
    suspend fun createRequest(
        clinicId: String,
        patientId: String,
        patientName: String,
        testIdsJson: String,
        groupId: String?,
        groupName: String?,
        type: String,
        date: String,
        requestedByDoctorId: String?,
        requestedByDoctorName: String?,
        basePrice: Double,
        totalPrice: Double,
        discount: Double,
        id: String? = null,
    ): LabRequest {
        if (id != null && requests.findById(id) != null) {
            throw AppException.Conflict(code = "LAB_REQUEST_ID_TAKEN", message = "A lab request with this id already exists")
        }
        val now = Instant.now().toString()
        val request = LabRequest(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            patientName = patientName,
            testIdsJson = testIdsJson,
            groupId = groupId,
            groupName = groupName,
            type = type,
            status = "pending",
            date = date,
            sentToAccountantDate = null,
            technicianNotes = null,
            sampleType = null,
            resultsJson = "{}",
            totalPrice = totalPrice,
            basePrice = basePrice,
            discount = discount,
            requestedByDoctorId = requestedByDoctorId,
            requestedByDoctorName = requestedByDoctorName,
            sentToAccountant = false,
            paymentStatus = "unpaid",
            paidAmount = 0.0,
            createdAt = now,
            updatedAt = now,
        )
        requests.insert(request)
        return request
    }

    suspend fun getRequest(id: String): LabRequest = requests.findById(id)
        ?: throw AppException.NotFound(code = "LAB_REQUEST_NOT_FOUND", message = "Lab request not found")

    suspend fun listRequests(clinicId: String): List<LabRequest> = requests.listForClinic(clinicId)

    suspend fun updateRequest(id: String, mutate: (LabRequest) -> LabRequest): LabRequest {
        val existing = getRequest(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            patientId = existing.patientId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        requests.update(updated)
        return updated
    }

    suspend fun deleteRequest(id: String) {
        getRequest(id)
        requests.delete(id)
    }
}
