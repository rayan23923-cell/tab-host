package com.tabhost.shared

import com.tabhost.shared.model.Patient
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import kotlin.test.Test
import kotlin.test.assertEquals

class WsEnvelopeTest {
    @Test
    fun `patient upsert round trips through json`() {
        val envelope = WsEnvelope(
            type = WsType.PATIENT_UPSERT,
            patient = Patient(id = "p1", fullName = "Test Patient"),
        )

        val decoded = WsEnvelope.decode(envelope.encode())

        assertEquals(envelope, decoded)
    }
}
