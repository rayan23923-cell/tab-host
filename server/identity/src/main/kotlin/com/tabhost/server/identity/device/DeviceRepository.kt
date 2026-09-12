package com.tabhost.server.identity.device

interface DeviceRepository {
    suspend fun findById(id: String): Device?
    suspend fun insert(device: Device)
    suspend fun touchLastSeen(id: String, lastSeenAt: String)
    suspend fun listForUser(userId: String): List<Device>
}
