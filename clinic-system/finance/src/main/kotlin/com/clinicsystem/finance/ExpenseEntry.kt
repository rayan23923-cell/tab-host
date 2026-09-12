package com.clinicsystem.finance

/**
 * Matches the Flutter client's `Expense` model. [category]/[paymentMethod] are the client
 * enum's name (e.g. `"supplies"`, `"cash"`), not its index — indices aren't stable across app
 * versions if the client ever reorders the enum, names are.  [attachmentPathsJson] is a JSON
 * array of local file paths the client attached; the server never interprets them.
 */
data class ExpenseEntry(
    val id: String,
    val clinicId: String,
    val description: String,
    val amount: Double,
    val date: String,
    val category: String,
    val paymentMethod: String,
    val notes: String,
    val attachmentPathsJson: String,
    val department: String?,
    val staffId: String?,
    val createdAt: String,
    val updatedAt: String,
)
