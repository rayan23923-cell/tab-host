package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyStockOperationResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyDrug
import com.clinicsystem.pharmacy.PharmacyDrugService
import com.clinicsystem.pharmacy.PharmacyStockService
import com.clinicsystem.pharmacy.PharmacySupplierService
import com.clinicsystem.pharmacy.PharmacyTransactionService
import com.clinicsystem.pharmacy.ReceiveLine
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receiveText
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.post
import java.time.LocalDate
import java.time.YearMonth
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/**
 * A supplier's sales invoice ("قائمة المبيعات") posted as JSON — typed by hand, read off a photo by an
 * AI chat, or sent by another program. Drugs are matched by barcode, then by name; missing ones are
 * created (unless createMissing is false), the supplier is found or created, and the whole invoice is
 * received as one purchase. `?dryRun=true` only reports what would happen.
 *
 * The JSON is the same the app's "paste invoice" screen takes:
 * { "supplier": "...", "invoiceNumber": "...", "invoiceDate": "2026-11-24", "paymentMethod": "credit",
 *   "invoiceTotal": 169000, "items": [ { "name": "...", "form": "Syrup", "manufacturer": "...",
 *   "expiry": "2029-03-01", "quantity": 4, "bonus": 0, "price": 8450, "total": 33800 } ] }
 * Numbers may be strings ("11,950"); dates may be dd/MM/yyyy or yyyy-MM.
 */
fun Route.pharmacyInvoiceImportRoutes(
    drugs: PharmacyDrugService,
    suppliers: PharmacySupplierService,
    transactions: PharmacyTransactionService,
    stock: PharmacyStockService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    post("/api/v1/clinics/{clinicId}/pharmacy-invoice-import") {
        val caller = call.requirePermission(jwtService, clinicUsers, "pharmacy")
        val clinicId = call.pharmacyClinicId()
        call.requireClinicAccess(caller, clinicId)
        val dryRun = call.request.queryParameters["dryRun"] == "true"
        val invoice = InvoiceImportParser.parse(call.receiveText())

        val warnings = invoice.warnings.toMutableList()
        val clinicDrugs = drugs.listDrugs(clinicId)
        val existingSupplier = invoice.supplier?.let { name ->
            val key = InvoiceImportParser.normalizeName(name)
            suppliers.listSuppliers(clinicId).firstOrNull { InvoiceImportParser.normalizeName(it.name) == key }
        }
        if (existingSupplier != null && invoice.invoiceNumber != null && !invoice.allowDuplicate) {
            val seen = transactions.listTransactions(clinicId).any {
                it.type == "purchase" && it.supplierId == existingSupplier.id && it.invoiceNumber?.trim() == invoice.invoiceNumber
            }
            if (seen) {
                throw AppException.Conflict(
                    "PHARMACY_INVOICE_ALREADY_IMPORTED",
                    "Invoice ${invoice.invoiceNumber} from ${existingSupplier.name} was already received (send \"allowDuplicate\": true to receive it again)",
                )
            }
        }

        // Match every line first so a dry run shows the same answer as the real import.
        val planned = invoice.items.mapIndexed { index, item ->
            val byCode = item.barcode?.let { stock.findDrugByBarcode(clinicId, it) }
            val drug = byCode ?: InvoiceImportParser.matchByName(item, clinicDrugs)
            val match = when {
                byCode != null -> "barcode"
                drug != null -> "name"
                invoice.createMissing -> "new"
                else -> "skipped"
            }
            index to (item to (drug to match))
        }

        var created = 0
        // Two lines of one new drug (two expiry dates) make one drug with two batches.
        val createdByName = mutableMapOf<String, PharmacyDrug>()
        val plannedNew = mutableSetOf<String>()
        var supplierId = existingSupplier?.id
        var supplierCreated = false
        val receiveLines = mutableListOf<ReceiveLine>()
        val lines = planned.map { (index, pair) ->
            val (item, matched) = pair
            var (drug, match) = matched
            val lineWarnings = item.warnings.toMutableList()
            val upp = drug?.unitsPerPack ?: item.unitsPerPack
            if (item.expiry == null) lineWarnings += "no expiry date"
            val key = InvoiceImportParser.normalizeName(item.name)
            if (drug == null && match == "new") {
                val earlier = createdByName[key]
                if (earlier != null) {
                    drug = earlier
                    match = "name"
                } else if (key in plannedNew) {
                    match = "name"
                }
            }
            if (match == "new") plannedNew += key
            if (!dryRun && match != "skipped") {
                if (drug == null) {
                    drug = drugs.createDrug(
                        clinicId = clinicId, name = item.name, category = "Other",
                        formCategory = InvoiceImportParser.formCategory(item.form), batchNumber = null, expirationDate = null,
                        quantity = 0, purchasePrice = item.effectivePrice, sellingPrice = item.sellingPrice(invoice.marginPercent),
                        barcode = item.barcode, manufacturer = item.manufacturer, box = null, boxPosition = null,
                        lowStockThreshold = 2, supplierId = null, code = null, strength = null, usageAr = null,
                        unitsPerPack = item.unitsPerPack,
                    )
                    createdByName[key] = drug!!
                    created++
                } else if (!item.barcode.isNullOrBlank() && drug.barcode.isNullOrBlank()) {
                    // Matched by name: keep the invoice's barcode so the drug scans next time.
                    val code = item.barcode
                    drug = drugs.updateDrug(drug.id) { it.copy(barcode = code) }
                }
                receiveLines += ReceiveLine(
                    drugId = drug.id, batchNumber = item.batch, expiryDate = item.expiry,
                    quantity = item.totalPacks * upp, purchasePrice = item.effectivePrice,
                    sellingPrice = item.explicitSellingPrice ?: if (match == "new") null else invoice.marginPercent?.let { item.sellingPrice(it) },
                )
            }
            PharmacyInvoiceImportLine(
                index = index, name = item.name, drugId = drug?.id, drugName = drug?.name, match = match,
                quantity = item.packs, bonus = item.bonus, unitsPerPack = upp, invoicePrice = item.price,
                purchasePrice = item.effectivePrice, lineTotal = item.lineTotal, expiryDate = item.expiry,
                batchNumber = item.batch, warnings = lineWarnings,
            )
        }
        val total = invoice.items.sumOf { it.lineTotal }
        if (invoice.invoiceTotal != null && kotlin.math.abs(invoice.invoiceTotal - total) > 1.0) {
            warnings += "items add up to $total but the invoice total is ${invoice.invoiceTotal}"
        }

        var receipt: PharmacyStockOperationResponse? = null
        if (!dryRun) {
            if (receiveLines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_RECEIPT", "No invoice line matched a drug")
            if (supplierId == null && invoice.supplier != null) {
                supplierId = suppliers.createSupplier(clinicId, invoice.supplier, null, null, null, null).id
                supplierCreated = true
            }
            receipt = stock.receive(
                clinicId = clinicId, actor = caller.toActor(), lines = receiveLines, supplierId = supplierId,
                invoiceNumber = invoice.invoiceNumber, date = invoice.invoiceDate, id = invoice.id,
                paymentMethod = if (supplierId == null) "cash" else invoice.paymentMethod,
            ).toOperationResponse(drugs)
        }
        call.respond(
            if (dryRun) HttpStatusCode.OK else HttpStatusCode.Created,
            PharmacyInvoiceImportResponse(
                dryRun = dryRun, supplierId = supplierId, supplierName = existingSupplier?.name ?: invoice.supplier,
                supplierCreated = supplierCreated, supplierIsNew = existingSupplier == null && invoice.supplier != null,
                invoiceNumber = invoice.invoiceNumber, invoiceDate = invoice.invoiceDate,
                paymentMethod = if (invoice.supplier == null) "cash" else invoice.paymentMethod,
                total = total, invoiceTotal = invoice.invoiceTotal, createdDrugs = created,
                lines = lines, warnings = warnings, receipt = receipt,
            ),
        )
    }
}

@Serializable
data class PharmacyInvoiceImportLine(
    val index: Int,
    val name: String,
    val drugId: String?,
    val drugName: String?,
    /** barcode, name, new (created, or would be on a dry run) or skipped. */
    val match: String,
    /** Packs bought and free packs, as on the invoice. */
    val quantity: Int,
    val bonus: Int,
    val unitsPerPack: Int,
    val invoicePrice: Double,
    /** Cost of one pack once the free packs are spread over the line. */
    val purchasePrice: Double,
    val lineTotal: Double,
    val expiryDate: String?,
    val batchNumber: String?,
    val warnings: List<String>,
)

@Serializable
data class PharmacyInvoiceImportResponse(
    val dryRun: Boolean,
    val supplierId: String?,
    val supplierName: String?,
    val supplierCreated: Boolean,
    val supplierIsNew: Boolean,
    val invoiceNumber: String?,
    val invoiceDate: String?,
    val paymentMethod: String,
    val total: Double,
    val invoiceTotal: Double?,
    val createdDrugs: Int,
    val lines: List<PharmacyInvoiceImportLine>,
    val warnings: List<String>,
    val receipt: PharmacyStockOperationResponse?,
)

/** One invoice line, read leniently. */
data class ImportedInvoiceItem(
    val name: String,
    val form: String?,
    val manufacturer: String?,
    val barcode: String?,
    val batch: String?,
    val expiry: String?,
    val packs: Int,
    val bonus: Int,
    val price: Double,
    val total: Double?,
    val unitsPerPack: Int,
    val explicitSellingPrice: Double?,
    val warnings: List<String>,
) {
    val totalPacks: Int get() = packs + bonus
    val lineTotal: Double get() = total ?: (price * packs)
    /** Free packs lower the cost of every pack in the line; what is owed stays the line total. */
    val effectivePrice: Double get() = if (totalPacks > 0) lineTotal / totalPacks else price
    fun sellingPrice(marginPercent: Double?): Double =
        explicitSellingPrice ?: (marginPercent?.let { kotlin.math.round(price * (1 + it / 100)) } ?: price)
}

data class ImportedInvoice(
    val id: String?,
    val supplier: String?,
    val invoiceNumber: String?,
    val invoiceDate: String?,
    val paymentMethod: String,
    val invoiceTotal: Double?,
    val marginPercent: Double?,
    val createMissing: Boolean,
    val allowDuplicate: Boolean,
    val items: List<ImportedInvoiceItem>,
    val warnings: List<String>,
)

object InvoiceImportParser {
    private val json = Json { isLenient = true; ignoreUnknownKeys = true }

    private fun JsonObject.pick(vararg keys: String): JsonElement? {
        for (k in keys) {
            val v = this[k] ?: entries.firstOrNull { it.key.equals(k, ignoreCase = true) }?.value
            if (v != null && v !is JsonNull) return v
        }
        return null
    }

    private fun JsonElement.text(): String? = when (this) {
        is JsonPrimitive -> contentOrNull?.trim()?.ifEmpty { null }
        is JsonObject -> (this["name"] as? JsonPrimitive)?.contentOrNull?.trim()?.ifEmpty { null }
        else -> null
    }

    fun parse(body: String): ImportedInvoice {
        val trimmed = stripFences(body)
        val root = runCatching { json.parseToJsonElement(trimmed) }.getOrElse {
            throw AppException.Validation("PHARMACY_INVOICE_JSON_INVALID", "The invoice is not valid JSON: ${it.message}")
        }
        val obj = when (root) {
            is JsonObject -> root
            is JsonArray -> JsonObject(mapOf("items" to root))
            else -> throw AppException.Validation("PHARMACY_INVOICE_JSON_INVALID", "Expected a JSON object with items")
        }
        val rawItems = (obj.pick("items", "lines", "drugs", "products") as? JsonArray)
            ?: throw AppException.Validation("PHARMACY_INVOICE_NO_ITEMS", "The invoice has no items list")
        val warnings = mutableListOf<String>()
        val items = rawItems.mapIndexedNotNull { i, el ->
            val o = el as? JsonObject ?: return@mapIndexedNotNull null
            val name = o.pick("name", "drugName", "drug", "item", "product")?.text()
            if (name == null) {
                warnings += "line ${i + 1} has no name and was left out"
                return@mapIndexedNotNull null
            }
            val lineWarnings = mutableListOf<String>()
            val expiryRaw = o.pick("expiry", "expiryDate", "expirationDate", "exp")?.text()
            val expiry = expiryRaw?.let { parseDate(it) }
            if (expiryRaw != null && expiry == null) lineWarnings += "could not read expiry \"$expiryRaw\""
            val packs = number(o.pick("quantity", "qty", "packs", "cartons", "count"))?.toInt() ?: 0
            val price = number(o.pick("price", "unitPrice", "purchasePrice", "cost")) ?: 0.0
            val total = number(o.pick("total", "lineTotal", "amount", "subtotal"))
            if (packs <= 0) lineWarnings += "quantity is missing"
            if (total != null && price > 0 && packs > 0 && kotlin.math.abs(total - price * packs) > 1.0) {
                lineWarnings += "price × quantity (${price * packs}) differs from the line total ($total)"
            }
            ImportedInvoiceItem(
                name = name,
                form = o.pick("form", "type", "dosageForm")?.text(),
                manufacturer = o.pick("manufacturer", "company")?.text(),
                barcode = o.pick("barcode", "ean", "code")?.text(),
                batch = o.pick("batch", "batchNumber", "lot")?.text(),
                expiry = expiry,
                packs = packs,
                bonus = number(o.pick("bonus", "free", "freeQuantity"))?.toInt() ?: 0,
                price = price,
                total = total,
                unitsPerPack = (number(o.pick("unitsPerPack", "packSize"))?.toInt() ?: 1).coerceAtLeast(1),
                explicitSellingPrice = number(o.pick("sellingPrice", "salePrice", "retailPrice")),
                warnings = lineWarnings,
            )
        }
        if (items.isEmpty()) throw AppException.Validation("PHARMACY_INVOICE_NO_ITEMS", "The invoice has no readable items")
        val payment = obj.pick("paymentMethod", "payment")?.text()?.lowercase()
        return ImportedInvoice(
            id = obj.pick("id")?.text(),
            supplier = obj.pick("supplier", "supplierName", "vendor", "store")?.text(),
            invoiceNumber = obj.pick("invoiceNumber", "invoiceNo", "number")?.text(),
            invoiceDate = obj.pick("invoiceDate", "date")?.text()?.let { parseDate(it) },
            paymentMethod = if (payment == "cash" || payment == "نقد" || payment == "نقدي") "cash" else "credit",
            invoiceTotal = number(obj.pick("invoiceTotal", "total", "grandTotal")),
            marginPercent = number(obj.pick("marginPercent", "margin")),
            createMissing = (obj.pick("createMissing") as? JsonPrimitive)?.booleanOrNull ?: true,
            allowDuplicate = (obj.pick("allowDuplicate") as? JsonPrimitive)?.booleanOrNull ?: false,
            items = items,
            warnings = warnings,
        )
    }

    /** AI chats wrap JSON in ```json fences and add a sentence or two around it. */
    fun stripFences(body: String): String {
        val s = body.trim()
        val start = s.indexOfFirst { it == '{' || it == '[' }
        val end = s.indexOfLast { it == '}' || it == ']' }
        return if (start >= 0 && end > start) s.substring(start, end + 1) else s
    }

    private val arabicDigits = "٠١٢٣٤٥٦٧٨٩"

    fun number(el: JsonElement?): Double? {
        val p = el as? JsonPrimitive ?: return null
        if (!p.isString) return p.doubleOrNull
        var s = p.content.map { c -> arabicDigits.indexOf(c).let { if (it >= 0) '0' + it else c } }.joinToString("")
            .replace('٫', '.').replace('٬', ',').replace(Regex("[^0-9.,\\-]"), "")
        if (s.isEmpty()) return null
        s = when {
            s.contains('.') && s.contains(',') -> s.replace(",", "")
            // "11,950" is eleven thousand; "2,5" is two and a half.
            s.contains(',') -> if (Regex(",\\d{3}(,|$)").containsMatchIn(s)) s.replace(",", "") else s.replace(',', '.')
            else -> s
        }
        return s.toDoubleOrNull()
    }

    /** yyyy-MM-dd, yyyy-MM, dd/MM/yyyy, MM/yyyy (two-digit years are 20xx). Returns yyyy-MM-dd. */
    fun parseDate(raw: String): String? {
        val v = raw.trim().replace(Regex("\\s+"), "")
        fun year(y: String) = y.toInt().let { if (it < 100) 2000 + it else it }
        return runCatching {
            Regex("^(\\d{4})[-/.](\\d{1,2})[-/.](\\d{1,2})").find(v)?.let { m ->
                return LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt()).toString()
            }
            Regex("^(\\d{4})[-/.](\\d{1,2})$").find(v)?.let { m ->
                return YearMonth.of(m.groupValues[1].toInt(), m.groupValues[2].toInt()).atEndOfMonth().toString()
            }
            Regex("^(\\d{1,2})[-/.](\\d{1,2})[-/.](\\d{2,4})$").find(v)?.let { m ->
                return LocalDate.of(year(m.groupValues[3]), m.groupValues[2].toInt(), m.groupValues[1].toInt()).toString()
            }
            Regex("^(\\d{1,2})[-/.](\\d{2,4})$").find(v)?.let { m ->
                return YearMonth.of(year(m.groupValues[2]), m.groupValues[1].toInt()).atEndOfMonth().toString()
            }
            null
        }.getOrNull()
    }

    fun normalizeName(name: String): String =
        name.lowercase().replace(Regex("[^\\p{L}\\p{N}]+"), " ").trim().replace(Regex("\\s+"), " ")

    fun matchByName(item: ImportedInvoiceItem, drugs: List<PharmacyDrug>): PharmacyDrug? {
        val key = normalizeName(item.name)
        val compact = key.replace(" ", "")
        return drugs.firstOrNull { normalizeName(it.name) == key }
            ?: drugs.firstOrNull { normalizeName(it.name).replace(" ", "") == compact }
            ?: drugs.firstOrNull { d -> d.strength != null && normalizeName("${d.name} ${d.strength}").replace(" ", "") == compact }
    }

    /** The app's built-in dosage forms, from what invoices write ("tab", "sus", "Syrup"...). */
    fun formCategory(form: String?): String {
        val f = form?.lowercase()?.trim() ?: return "Other"
        return when {
            f.startsWith("tab") || f.contains("قرص") || f.contains("حبوب") -> "Tablet"
            f.startsWith("cap") || f.contains("كبسول") -> "Capsule"
            f.startsWith("sus") || f.contains("معلق") -> "Suspension"
            f.startsWith("syr") || f.contains("شراب") -> "Syrup"
            f.startsWith("inj") || f.startsWith("amp") || f.startsWith("vial") || f.contains("حقن") -> "Injection"
            f.startsWith("cream") || f.contains("كريم") -> "Cream"
            f.startsWith("oint") || f.contains("مرهم") -> "Ointment"
            f.startsWith("drop") || f.contains("قطرة") -> "Drops"
            else -> "Other"
        }
    }
}
