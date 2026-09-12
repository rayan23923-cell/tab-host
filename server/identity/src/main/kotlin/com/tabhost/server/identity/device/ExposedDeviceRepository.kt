package com.tabhost.server.identity.device

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedDeviceRepository(private val database: Database) : DeviceRepository {

    override suspend fun findById(id: String): Device? = query {
        DevicesTable.selectAll().where { DevicesTable.id eq id }.map(::toDevice).singleOrNull()
    }

    override suspend fun insert(device: Device) {
        query {
            DevicesTable.insert {
                it[id] = device.id
                it[userId] = device.userId
                it[deviceType] = device.deviceType.name
                it[deviceName] = device.deviceName
                it[appVersion] = device.appVersion
                it[osVersion] = device.osVersion
                it[lastSeenAt] = device.lastSeenAt
                it[createdAt] = device.createdAt
            }
        }
    }

    override suspend fun touchLastSeen(id: String, lastSeenAt: String) {
        query {
            DevicesTable.update({ DevicesTable.id eq id }) {
                it[DevicesTable.lastSeenAt] = lastSeenAt
            }
        }
    }

    override suspend fun listForUser(userId: String): List<Device> = query {
        DevicesTable.selectAll().where { DevicesTable.userId eq userId }.map(::toDevice)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toDevice(row: ResultRow) = Device(
        id = row[DevicesTable.id],
        userId = row[DevicesTable.userId],
        deviceType = DeviceType.valueOf(row[DevicesTable.deviceType]),
        deviceName = row[DevicesTable.deviceName],
        appVersion = row[DevicesTable.appVersion],
        osVersion = row[DevicesTable.osVersion],
        lastSeenAt = row[DevicesTable.lastSeenAt],
        createdAt = row[DevicesTable.createdAt],
    )
}
