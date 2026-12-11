package com.clinichost.app.service

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SmsCommandParserTest {
    @Test
    fun `arabic and english commands with the code`() {
        assertEquals(SmsCommand.START, SmsCommandParser.parse("تشغيل 4821", "4821"))
        assertEquals(SmsCommand.START, SmsCommandParser.parse("  azo START 4821 ", "4821"))
        assertEquals(SmsCommand.STOP, SmsCommandParser.parse("إيقاف ٤٨٢١", "4821"))
        assertEquals(SmsCommand.RESTART, SmsCommandParser.parse("إعادة تشغيل 4821", "4821"))
        assertEquals(SmsCommand.STATUS, SmsCommandParser.parse("حالة 4821", "4821"))
        assertEquals(SmsCommand.STATUS, SmsCommandParser.parse("ازو حاله 4821", "4821"))
    }

    @Test
    fun `wrong code, no code or ordinary messages are ignored`() {
        assertNull(SmsCommandParser.parse("تشغيل 1111", "4821"))
        assertNull(SmsCommandParser.parse("تشغيل", "4821"))
        assertNull(SmsCommandParser.parse("تشغيل 4821", null))
        assertNull(SmsCommandParser.parse("مرحبا كيف الحال 4821 اليوم", "4821"))
        assertNull(SmsCommandParser.parse("4821 تشغيل", "4821"))
    }

    @Test
    fun `allowed numbers match with or without country code`() {
        assertTrue(SmsCommandParser.senderAllowed("+9647701234567", ""))
        assertTrue(SmsCommandParser.senderAllowed("+9647701234567", "07701234567"))
        assertTrue(SmsCommandParser.senderAllowed("07701234567", "07801111111، +964 770 123 4567"))
        assertFalse(SmsCommandParser.senderAllowed("+9647709999999", "07701234567"))
        assertFalse(SmsCommandParser.senderAllowed(null, "07701234567"))
    }
}
