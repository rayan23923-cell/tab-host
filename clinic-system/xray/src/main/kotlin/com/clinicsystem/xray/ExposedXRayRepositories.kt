package com.clinicsystem.xray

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

class ExposedXRayTypeRepository(private val database: Database) : XRayTypeRepository {
    override suspend fun insert(type: XRayType) {
        query(database) {
            XRayTypesTable.insert {
                it[id] = type.id
                it[clinicId] = type.clinicId
                it[name] = type.name
                it[category] = type.category
                it[modality] = type.modality
                it[basePrice] = type.basePrice
                it[reportPrice] = type.reportPrice
                it[extraJson] = type.extraJson
            }
        }
    }

    override suspend fun findById(id: String): XRayType? = query(database) {
        XRayTypesTable.selectAll().where { XRayTypesTable.id eq id }.map(::toType).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<XRayType> = query(database) {
        XRayTypesTable.selectAll().where { XRayTypesTable.clinicId eq clinicId }.map(::toType)
    }

    override suspend fun update(type: XRayType) {
        query(database) {
            XRayTypesTable.update({ XRayTypesTable.id eq type.id }) {
                it[name] = type.name
                it[category] = type.category
                it[modality] = type.modality
                it[basePrice] = type.basePrice
                it[reportPrice] = type.reportPrice
                it[extraJson] = type.extraJson
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { XRayTypesTable.deleteWhere { XRayTypesTable.id eq id } }
    }

    private fun toType(row: ResultRow) = XRayType(
        id = row[XRayTypesTable.id],
        clinicId = row[XRayTypesTable.clinicId],
        name = row[XRayTypesTable.name],
        category = row[XRayTypesTable.category],
        modality = row[XRayTypesTable.modality],
        basePrice = row[XRayTypesTable.basePrice],
        reportPrice = row[XRayTypesTable.reportPrice],
        extraJson = row[XRayTypesTable.extraJson],
    )
}

class ExposedXRayRequestRepository(private val database: Database) : XRayRequestRepository {
    override suspend fun insert(request: XRayRequest) {
        query(database) {
            XRayRequestsTable.insert {
                it[id] = request.id
                it[clinicId] = request.clinicId
                it[patientId] = request.patientId
                it[patientName] = request.patientName
                it[xrayTypeId] = request.xrayTypeId
                it[xrayTypeName] = request.xrayTypeName
                it[category] = request.category
                it[modality] = request.modality
                it[side] = request.side
                it[teethJson] = request.teethJson
                it[arch] = request.arch
                it[notes] = request.notes
                it[status] = request.status
                it[date] = request.date
                it[sentToAccountantDate] = request.sentToAccountantDate
                it[resultFilePathsJson] = request.resultFilePathsJson
                it[technicianNotes] = request.technicianNotes
                it[withReport] = request.withReport
                it[totalPrice] = request.totalPrice
                it[basePrice] = request.basePrice
                it[discount] = request.discount
                it[requestedByDoctorId] = request.requestedByDoctorId
                it[requestedByDoctorName] = request.requestedByDoctorName
                it[isManualSend] = request.isManualSend
                it[sentToAccountant] = request.sentToAccountant
                it[paymentStatus] = request.paymentStatus
                it[paidAmount] = request.paidAmount
                it[manualSendNotes] = request.manualSendNotes
                it[createdAt] = request.createdAt
                it[updatedAt] = request.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): XRayRequest? = query(database) {
        XRayRequestsTable.selectAll().where { XRayRequestsTable.id eq id }.map(::toRequest).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<XRayRequest> = query(database) {
        XRayRequestsTable.selectAll()
            .where { XRayRequestsTable.clinicId eq clinicId }
            .orderBy(XRayRequestsTable.date, SortOrder.DESC)
            .map(::toRequest)
    }

    override suspend fun update(request: XRayRequest) {
        query(database) {
            XRayRequestsTable.update({ XRayRequestsTable.id eq request.id }) {
                it[side] = request.side
                it[teethJson] = request.teethJson
                it[arch] = request.arch
                it[notes] = request.notes
                it[status] = request.status
                it[sentToAccountantDate] = request.sentToAccountantDate
                it[resultFilePathsJson] = request.resultFilePathsJson
                it[technicianNotes] = request.technicianNotes
                it[withReport] = request.withReport
                it[totalPrice] = request.totalPrice
                it[basePrice] = request.basePrice
                it[discount] = request.discount
                it[isManualSend] = request.isManualSend
                it[sentToAccountant] = request.sentToAccountant
                it[paymentStatus] = request.paymentStatus
                it[paidAmount] = request.paidAmount
                it[manualSendNotes] = request.manualSendNotes
                it[updatedAt] = request.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { XRayRequestsTable.deleteWhere { XRayRequestsTable.id eq id } }
    }

    private fun toRequest(row: ResultRow) = XRayRequest(
        id = row[XRayRequestsTable.id],
        clinicId = row[XRayRequestsTable.clinicId],
        patientId = row[XRayRequestsTable.patientId],
        patientName = row[XRayRequestsTable.patientName],
        xrayTypeId = row[XRayRequestsTable.xrayTypeId],
        xrayTypeName = row[XRayRequestsTable.xrayTypeName],
        category = row[XRayRequestsTable.category],
        modality = row[XRayRequestsTable.modality],
        side = row[XRayRequestsTable.side],
        teethJson = row[XRayRequestsTable.teethJson],
        arch = row[XRayRequestsTable.arch],
        notes = row[XRayRequestsTable.notes],
        status = row[XRayRequestsTable.status],
        date = row[XRayRequestsTable.date],
        sentToAccountantDate = row[XRayRequestsTable.sentToAccountantDate],
        resultFilePathsJson = row[XRayRequestsTable.resultFilePathsJson],
        technicianNotes = row[XRayRequestsTable.technicianNotes],
        withReport = row[XRayRequestsTable.withReport],
        totalPrice = row[XRayRequestsTable.totalPrice],
        basePrice = row[XRayRequestsTable.basePrice],
        discount = row[XRayRequestsTable.discount],
        requestedByDoctorId = row[XRayRequestsTable.requestedByDoctorId],
        requestedByDoctorName = row[XRayRequestsTable.requestedByDoctorName],
        isManualSend = row[XRayRequestsTable.isManualSend],
        sentToAccountant = row[XRayRequestsTable.sentToAccountant],
        paymentStatus = row[XRayRequestsTable.paymentStatus],
        paidAmount = row[XRayRequestsTable.paidAmount],
        manualSendNotes = row[XRayRequestsTable.manualSendNotes],
        createdAt = row[XRayRequestsTable.createdAt],
        updatedAt = row[XRayRequestsTable.updatedAt],
    )
}
