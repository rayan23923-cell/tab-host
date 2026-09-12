package com.tabhost.server.core.id

import java.util.UUID

/** Central place for entity id generation, so the strategy can evolve (e.g. ULIDs) in one spot. */
object Ids {
    fun newId(): String = UUID.randomUUID().toString()
}
