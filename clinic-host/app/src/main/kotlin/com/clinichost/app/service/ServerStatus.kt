package com.clinichost.app.service

import java.time.Instant

sealed class ServerStatus {
    data object Stopped : ServerStatus()
    data object Starting : ServerStatus()
    data class Running(val port: Int, val lanAddresses: List<String>, val startedAt: Instant) : ServerStatus()
    data class Failed(val message: String) : ServerStatus()
}
