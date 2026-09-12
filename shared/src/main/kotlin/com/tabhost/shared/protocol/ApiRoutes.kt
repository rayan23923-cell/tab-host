package com.tabhost.shared.protocol

/** REST + discovery constants shared by host, client, and TV apps. */
object ApiRoutes {
    const val SERVICE_TYPE = "_tabhost._tcp"
    const val DEFAULT_PORT = 8765

    const val PATIENTS = "/api/patients"
    const val APPOINTMENTS = "/api/appointments"
    const val FILES = "/api/files"
    const val FILE_UPLOAD = "/api/files/upload"
    fun fileDownload(fileId: String) = "/api/files/$fileId"

    const val WEBSOCKET = "/ws"
}
