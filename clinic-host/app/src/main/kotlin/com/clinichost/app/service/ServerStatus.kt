package com.clinichost.app.service

sealed class ServerStatus {
    data object Stopped : ServerStatus()
    data object Starting : ServerStatus()
    data class Running(val port: Int, val lanAddresses: List<String>) : ServerStatus()
    data class Failed(val message: String) : ServerStatus()
}
