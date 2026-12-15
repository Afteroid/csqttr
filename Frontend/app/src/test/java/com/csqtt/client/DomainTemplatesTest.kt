package com.csqtt.client

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DomainTemplatesTest {
    @Test
    fun acceptsDomainLinesAndRejectsAnInvalidResponse() {
        assertTrue(DomainTemplates.validList("# template\nexample.com\nпример.рф\n"))
        assertFalse(DomainTemplates.validList("# empty\n"))
        assertFalse(DomainTemplates.validList("<html>\nexample.com\n</html>"))
        assertFalse(DomainTemplates.validList("https://example.com/"))
    }
}
