package com.tabhost.server.identity.user

interface UserRepository {
    suspend fun findById(id: String): User?
    suspend fun findByUsername(username: String): User?
    suspend fun insert(user: User)
    suspend fun update(user: User)
    suspend fun listAll(): List<User>
    suspend fun count(): Long
}
