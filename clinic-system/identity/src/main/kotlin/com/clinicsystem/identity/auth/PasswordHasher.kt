package com.clinicsystem.identity.auth

import at.favre.lib.crypto.bcrypt.BCrypt

/**
 * BCrypt password hashing. Cost 12 is a deliberate, slightly-above-default work factor.
 *
 * The original Flutter/Firestore app stored `ClinicUser.password` and `Clinic.adminPassword`
 * in plain text (compared directly in `PermissionProvider`/`AuthService`) — this backend never
 * does that: only [hash] output is ever persisted, and the plain password never reaches a log
 * or the database.
 */
object PasswordHasher {
    private const val COST = 12

    fun hash(plainPassword: String): String =
        BCrypt.withDefaults().hashToString(COST, plainPassword.toCharArray())

    fun verify(plainPassword: String, hash: String): Boolean =
        BCrypt.verifyer().verify(plainPassword.toCharArray(), hash.toCharArray()).verified
}
