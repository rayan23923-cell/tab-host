package com.clinicsystem.api.dto

import com.clinicsystem.api.printing.PrintJobRecord
import com.clinicsystem.api.printing.ServerPrinter
import kotlinx.serialization.Serializable

@Serializable
data class PrinterTransportResponse(val kind: String, val labelAr: String, val labelEn: String, val supportsPdf: Boolean)

@Serializable
data class ServerPrintersResponse(
    val printers: List<ServerPrinter>,
    val defaultReceiptId: String?,
    val defaultDocumentId: String?,
    val transports: List<PrinterTransportResponse>,
    val recentJobs: List<PrintJobRecord>,
)

@Serializable
data class DiscoveredPrinterResponse(val kind: String, val address: String, val name: String, val detail: String)

@Serializable
data class SetDefaultPrinterRequest(val role: String, val printerId: String? = null)
