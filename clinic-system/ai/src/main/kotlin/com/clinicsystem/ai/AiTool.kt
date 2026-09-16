package com.clinicsystem.ai

/**
 * One read-only capability the system assistant can call — e.g. "search patients by name" or
 * "list today's queue". [execute] is whatever the `:api` route wiring actually does (it holds the
 * real domain services this module never depends on); this module only knows how to run a tool
 * loop against whatever tools it's handed.
 *
 * Every tool the assistant is offered for a given question is gated, by the caller — see
 * `AiRoutes.kt`'s tool-building code — on that exact caller's own permissions, the same
 * `ClinicUser.canAccess` check every other endpoint uses. A doctor who can't see finance data
 * server-side never even gets a finance tool to call, so there is no separate "can the AI see
 * this" security boundary to keep in sync with the real one.
 */
data class AiTool(
    val name: String,
    val description: String,
    /** propertyName -> that property's own JSON Schema fragment (`{"type": "string", ...}`) —
     * matches `Tool.InputSchema.Properties`' own shape (one schema per named property) rather
     * than a single opaque top-level schema object. An empty map is a valid no-argument tool. */
    val properties: Map<String, Any> = emptyMap(),
    val required: List<String> = emptyList(),
    /** Runs the real query and returns a short, plain-text (or small-JSON) result for Claude to
     * read — never throws; a failure should be reported back to Claude as the result text so it
     * can tell the user something went wrong rather than silently stopping. */
    val execute: suspend (input: Map<String, Any?>) -> String,
)

/** Turns a free-text staff question into an answer, calling into [tools] as needed. */
fun interface SystemAssistant {
    suspend fun ask(question: String, tools: List<AiTool>): String
}
