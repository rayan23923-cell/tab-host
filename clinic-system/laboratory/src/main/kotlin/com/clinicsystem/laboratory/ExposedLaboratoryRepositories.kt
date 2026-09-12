package com.clinicsystem.laboratory

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedLabTestRepository(private val database: Database) : LabTestRepository {
    override suspend fun insert(test: LabTest) {
        query(database) {
            LabTestsTable.insert {
                it[id] = test.id
                it[clinicId] = test.clinicId
                it[name] = test.name
                it[department] = test.department
                it[category] = test.category
                it[sampleType] = test.sampleType
                it[unit] = test.unit
                it[normalRange] = test.normalRange
                it[price] = test.price
                it[inputType] = test.inputType
                it[extraJson] = test.extraJson
            }
        }
    }

    override suspend fun findById(id: String): LabTest? = query(database) {
        LabTestsTable.selectAll().where { LabTestsTable.id eq id }.map(::toTest).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<LabTest> = query(database) {
        LabTestsTable.selectAll().where { LabTestsTable.clinicId eq clinicId }.map(::toTest)
    }

    override suspend fun update(test: LabTest) {
        query(database) {
            LabTestsTable.update({ LabTestsTable.id eq test.id }) {
                it[name] = test.name
                it[department] = test.department
                it[category] = test.category
                it[sampleType] = test.sampleType
                it[unit] = test.unit
                it[normalRange] = test.normalRange
                it[price] = test.price
                it[inputType] = test.inputType
                it[extraJson] = test.extraJson
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { LabTestsTable.deleteWhere { LabTestsTable.id eq id } }
    }

    private fun toTest(row: ResultRow) = LabTest(
        id = row[LabTestsTable.id],
        clinicId = row[LabTestsTable.clinicId],
        name = row[LabTestsTable.name],
        department = row[LabTestsTable.department],
        category = row[LabTestsTable.category],
        sampleType = row[LabTestsTable.sampleType],
        unit = row[LabTestsTable.unit],
        normalRange = row[LabTestsTable.normalRange],
        price = row[LabTestsTable.price],
        inputType = row[LabTestsTable.inputType],
        extraJson = row[LabTestsTable.extraJson],
    )
}

class ExposedLabGroupRepository(private val database: Database) : LabGroupRepository {
    override suspend fun insert(group: LabGroup) {
        query(database) {
            LabGroupsTable.insert {
                it[id] = group.id
                it[clinicId] = group.clinicId
                it[name] = group.name
                it[type] = group.type
                it[price] = group.price
                it[description] = group.description
                it[testIdsJson] = group.testIdsJson
            }
        }
    }

    override suspend fun findById(id: String): LabGroup? = query(database) {
        LabGroupsTable.selectAll().where { LabGroupsTable.id eq id }.map(::toGroup).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<LabGroup> = query(database) {
        LabGroupsTable.selectAll().where { LabGroupsTable.clinicId eq clinicId }.map(::toGroup)
    }

    override suspend fun update(group: LabGroup) {
        query(database) {
            LabGroupsTable.update({ LabGroupsTable.id eq group.id }) {
                it[name] = group.name
                it[type] = group.type
                it[price] = group.price
                it[description] = group.description
                it[testIdsJson] = group.testIdsJson
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { LabGroupsTable.deleteWhere { LabGroupsTable.id eq id } }
    }

    private fun toGroup(row: ResultRow) = LabGroup(
        id = row[LabGroupsTable.id],
        clinicId = row[LabGroupsTable.clinicId],
        name = row[LabGroupsTable.name],
        type = row[LabGroupsTable.type],
        price = row[LabGroupsTable.price],
        description = row[LabGroupsTable.description],
        testIdsJson = row[LabGroupsTable.testIdsJson],
    )
}

class ExposedLabRequestRepository(private val database: Database) : LabRequestRepository {
    override suspend fun insert(request: LabRequest) {
        query(database) {
            LabRequestsTable.insert {
                it[id] = request.id
                it[clinicId] = request.clinicId
                it[patientId] = request.patientId
                it[patientName] = request.patientName
                it[testIdsJson] = request.testIdsJson
                it[groupId] = request.groupId
                it[groupName] = request.groupName
                it[type] = request.type
                it[status] = request.status
                it[date] = request.date
                it[sentToAccountantDate] = request.sentToAccountantDate
                it[technicianNotes] = request.technicianNotes
                it[sampleType] = request.sampleType
                it[resultsJson] = request.resultsJson
                it[totalPrice] = request.totalPrice
                it[basePrice] = request.basePrice
                it[discount] = request.discount
                it[requestedByDoctorId] = request.requestedByDoctorId
                it[requestedByDoctorName] = request.requestedByDoctorName
                it[sentToAccountant] = request.sentToAccountant
                it[paymentStatus] = request.paymentStatus
                it[paidAmount] = request.paidAmount
                it[createdAt] = request.createdAt
                it[updatedAt] = request.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): LabRequest? = query(database) {
        LabRequestsTable.selectAll().where { LabRequestsTable.id eq id }.map(::toRequest).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<LabRequest> = query(database) {
        LabRequestsTable.selectAll()
            .where { LabRequestsTable.clinicId eq clinicId }
            .orderBy(LabRequestsTable.date, SortOrder.DESC)
            .map(::toRequest)
    }

    override suspend fun update(request: LabRequest) {
        query(database) {
            LabRequestsTable.update({ LabRequestsTable.id eq request.id }) {
                it[testIdsJson] = request.testIdsJson
                it[groupId] = request.groupId
                it[groupName] = request.groupName
                it[type] = request.type
                it[status] = request.status
                it[sentToAccountantDate] = request.sentToAccountantDate
                it[technicianNotes] = request.technicianNotes
                it[sampleType] = request.sampleType
                it[resultsJson] = request.resultsJson
                it[totalPrice] = request.totalPrice
                it[basePrice] = request.basePrice
                it[discount] = request.discount
                it[sentToAccountant] = request.sentToAccountant
                it[paymentStatus] = request.paymentStatus
                it[paidAmount] = request.paidAmount
                it[updatedAt] = request.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { LabRequestsTable.deleteWhere { LabRequestsTable.id eq id } }
    }

    private fun toRequest(row: ResultRow) = LabRequest(
        id = row[LabRequestsTable.id],
        clinicId = row[LabRequestsTable.clinicId],
        patientId = row[LabRequestsTable.patientId],
        patientName = row[LabRequestsTable.patientName],
        testIdsJson = row[LabRequestsTable.testIdsJson],
        groupId = row[LabRequestsTable.groupId],
        groupName = row[LabRequestsTable.groupName],
        type = row[LabRequestsTable.type],
        status = row[LabRequestsTable.status],
        date = row[LabRequestsTable.date],
        sentToAccountantDate = row[LabRequestsTable.sentToAccountantDate],
        technicianNotes = row[LabRequestsTable.technicianNotes],
        sampleType = row[LabRequestsTable.sampleType],
        resultsJson = row[LabRequestsTable.resultsJson],
        totalPrice = row[LabRequestsTable.totalPrice],
        basePrice = row[LabRequestsTable.basePrice],
        discount = row[LabRequestsTable.discount],
        requestedByDoctorId = row[LabRequestsTable.requestedByDoctorId],
        requestedByDoctorName = row[LabRequestsTable.requestedByDoctorName],
        sentToAccountant = row[LabRequestsTable.sentToAccountant],
        paymentStatus = row[LabRequestsTable.paymentStatus],
        paidAmount = row[LabRequestsTable.paidAmount],
        createdAt = row[LabRequestsTable.createdAt],
        updatedAt = row[LabRequestsTable.updatedAt],
    )
}
