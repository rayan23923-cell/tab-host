package com.clinicsystem.api.license

import kotlinx.serialization.Serializable

/**
 * Where this server stands with its licence.
 *
 * - [TRIAL]: the free trial is running; everything works.
 * - [ACTIVE]: activated with a code from the licensing portal; everything works.
 * - [EXPIRED]: the trial ended without activation; the apps can read but not change anything.
 * - [STOPPED]: the code was stopped (or released from this machine) in the licensing portal; the apps can only
 *   sign in and see the licence status until it is started again there.
 */
enum class LicenseState { TRIAL, ACTIVE, EXPIRED, STOPPED }

/** The signed licence the portal (`POST /api/v1/offline/activate`) returns, kept exactly as received. */
@Serializable
data class SignedLicense(
    val payload: String,
    val signature: String,
    val publicKey: String,
)

/** The licence file kept next to the database. */
@Serializable
data class LicenseFile(
    val license: SignedLicense? = null,
    /** The portal's key, pinned at the first activation; later licences must be signed by it. */
    val pinnedKey: String? = null,
    /** The portal answered that this code is stopped or no longer on this machine. */
    val stopped: Boolean = false,
    /** When the trial started (epoch ms); also kept in the database so deleting this file does not reset it. */
    val trialStartedAt: Long? = null,
    /** The latest time this server has seen (epoch ms), so turning the clock back does not lengthen the trial. */
    val lastSeenAt: Long? = null,
    /** The last time the portal answered a check-in (epoch ms). */
    val lastCheckAt: Long? = null,
)

/** What the activation payload says, once its signature is checked. */
data class LicenseInfo(
    val code: String,
    val product: String,
    val licensedTo: String,
    val machineId: String,
    val activatedAt: String?,
)

/** What `GET /api/v1/license` and the server page show. */
@Serializable
data class LicenseStatus(
    val state: String,
    val machineId: String,
    val trialDays: Int,
    val trialDaysLeft: Int,
    val trialEndsAt: String?,
    val licensedTo: String? = null,
    val code: String? = null,
    val activatedAt: String? = null,
    val lastCheckAt: String? = null,
    val message: String,
)
