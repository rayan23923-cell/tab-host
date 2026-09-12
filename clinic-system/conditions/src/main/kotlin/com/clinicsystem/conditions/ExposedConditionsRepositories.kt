package com.clinicsystem.conditions

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedMedicalConditionRepository(private val database: Database) : MedicalConditionRepository {
    override suspend fun insert(condition: MedicalCondition) {
        query(database) {
            MedicalConditionsTable.insert {
                it[id] = condition.id
                it[clinicId] = condition.clinicId
                it[name] = condition.name
                it[category] = condition.category
                it[imagePath] = condition.imagePath
                it[isLocked] = condition.isLocked
            }
        }
    }

    override suspend fun findById(id: String): MedicalCondition? = query(database) {
        MedicalConditionsTable.selectAll().where { MedicalConditionsTable.id eq id }.map(::toCondition).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<MedicalCondition> = query(database) {
        MedicalConditionsTable.selectAll().where { MedicalConditionsTable.clinicId eq clinicId }.map(::toCondition)
    }

    override suspend fun update(condition: MedicalCondition) {
        query(database) {
            MedicalConditionsTable.update({ MedicalConditionsTable.id eq condition.id }) {
                it[name] = condition.name
                it[category] = condition.category
                it[imagePath] = condition.imagePath
                it[isLocked] = condition.isLocked
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { MedicalConditionsTable.deleteWhere { MedicalConditionsTable.id eq id } }
    }

    private fun toCondition(row: ResultRow) = MedicalCondition(
        id = row[MedicalConditionsTable.id],
        clinicId = row[MedicalConditionsTable.clinicId],
        name = row[MedicalConditionsTable.name],
        category = row[MedicalConditionsTable.category],
        imagePath = row[MedicalConditionsTable.imagePath],
        isLocked = row[MedicalConditionsTable.isLocked],
    )
}

class ExposedOralConditionRepository(private val database: Database) : OralConditionRepository {
    override suspend fun insert(condition: OralCondition) {
        query(database) {
            OralConditionsTable.insert {
                it[id] = condition.id
                it[clinicId] = condition.clinicId
                it[name] = condition.name
                it[category] = condition.category
                it[imagePath] = condition.imagePath
                it[isLocked] = condition.isLocked
            }
        }
    }

    override suspend fun findById(id: String): OralCondition? = query(database) {
        OralConditionsTable.selectAll().where { OralConditionsTable.id eq id }.map(::toCondition).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<OralCondition> = query(database) {
        OralConditionsTable.selectAll().where { OralConditionsTable.clinicId eq clinicId }.map(::toCondition)
    }

    override suspend fun update(condition: OralCondition) {
        query(database) {
            OralConditionsTable.update({ OralConditionsTable.id eq condition.id }) {
                it[name] = condition.name
                it[category] = condition.category
                it[imagePath] = condition.imagePath
                it[isLocked] = condition.isLocked
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { OralConditionsTable.deleteWhere { OralConditionsTable.id eq id } }
    }

    private fun toCondition(row: ResultRow) = OralCondition(
        id = row[OralConditionsTable.id],
        clinicId = row[OralConditionsTable.clinicId],
        name = row[OralConditionsTable.name],
        category = row[OralConditionsTable.category],
        imagePath = row[OralConditionsTable.imagePath],
        isLocked = row[OralConditionsTable.isLocked],
    )
}
