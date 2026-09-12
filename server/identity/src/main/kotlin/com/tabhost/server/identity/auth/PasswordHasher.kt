package com.tabhost.server.identity.auth

import at.favre.lib.crypto.bcrypt.BCrypt

/** BCrypt password hashing. Cost 12 is a deliberate, slightly-above-default work factor. */
object PasswordHasher {
    private const val COST = 12

    fun hash(plainPassword: String): String =
        BCrypt.withDefaults().hashToString(COST, plainPassword.toCharArray())

    fun verify(plainPassword: String, hash: String): Boolean =
        BCrypt.verifyer().verify(plainPassword.toCharArray(), hash.toCharArray()).verified
}
