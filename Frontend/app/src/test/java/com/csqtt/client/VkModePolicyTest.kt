package com.csqtt.client

import org.junit.Assert.assertEquals
import org.junit.Test

class VkModePolicyTest {
    @Test
    fun workspaceDoesNotUseVkCallsHashesOrAccount() {
        val workspace = CsqttConstants.VkAuth.MODE_WORKSPACE
        val manual = CsqttConstants.VkAutoHash.MODE_MANUAL
        val autoJs = CsqttConstants.VkAutoHash.MODE_AUTO_JS
        assertEquals(VkModeSelection(workspace, manual), normalizeVkModeSelection(workspace, autoJs, true))
        assertEquals(manual, vkHashModeForAuthMode(workspace, autoJs, hasVkToken = true))
        assertEquals(CsqttConstants.VkAuth.MODE_CALLS, vkAuthModeForHashMode(manual, workspace))
    }

    @Test
    fun autoVkHashSelectsAutoVkWorkMode() {
        assertEquals(
            CsqttConstants.VkAuth.MODE_AUTO_JS,
            vkAuthModeForHashMode(
                CsqttConstants.VkAutoHash.MODE_AUTO_JS,
                CsqttConstants.VkAuth.MODE_CALLS,
            ),
        )
    }

    @Test
    fun autoVkWorkModeSelectsAutoVkHashes() {
        assertEquals(
            CsqttConstants.VkAutoHash.MODE_AUTO_JS,
            vkHashModeForAuthMode(
                CsqttConstants.VkAuth.MODE_AUTO_JS,
                CsqttConstants.VkAutoHash.MODE_AUTO_API,
                hasVkToken = true,
            ),
        )
    }

    @Test
    fun autoApiHashLeavesAutoVkWorkMode() {
        assertEquals(
            CsqttConstants.VkAuth.MODE_CALLS,
            vkAuthModeForHashMode(
                CsqttConstants.VkAutoHash.MODE_AUTO_API,
                CsqttConstants.VkAuth.MODE_AUTO_JS,
            ),
        )
    }

    @Test
    fun autoWorkModeMovesAutoVkHashesToAvailableNonVkMode() {
        assertEquals(
            CsqttConstants.VkAutoHash.MODE_AUTO_API,
            vkHashModeForAuthMode(
                CsqttConstants.VkAuth.MODE_CALLS,
                CsqttConstants.VkAutoHash.MODE_AUTO_JS,
                hasVkToken = true,
            ),
        )
        assertEquals(
            CsqttConstants.VkAutoHash.MODE_MANUAL,
            vkHashModeForAuthMode(
                CsqttConstants.VkAuth.MODE_CALLS,
                CsqttConstants.VkAutoHash.MODE_AUTO_JS,
                hasVkToken = false,
            ),
        )
    }

    @Test
    fun manualHashLeavesAutoVkWorkMode() {
        assertEquals(
            CsqttConstants.VkAuth.MODE_CALLS,
            vkAuthModeForHashMode(
                CsqttConstants.VkAutoHash.MODE_MANUAL,
                CsqttConstants.VkAuth.MODE_AUTO_JS,
            ),
        )
    }

    @Test
    fun unavailableManualHashStaysInCurrentProcessWhileAutoHashIsReplaced() {
        assertEquals(
            false,
            shouldReplaceUnavailableVkHash(CsqttConstants.VkAutoHash.MODE_MANUAL),
        )
        assertEquals(
            true,
            shouldReplaceUnavailableVkHash(CsqttConstants.VkAutoHash.MODE_AUTO_API),
        )
        assertEquals(
            true,
            shouldReplaceUnavailableVkHash(CsqttConstants.VkAutoHash.MODE_AUTO_JS),
        )
    }

    @Test
    fun autoVkWarningAppearsOnlyWhenEnteringTheModeWithoutAcknowledgement() {
        assertEquals(
            true,
            shouldConfirmAutoJsMode(
                currentMode = CsqttConstants.VkAuth.MODE_CALLS,
                requestedMode = CsqttConstants.VkAuth.MODE_AUTO_JS,
                warningAcknowledged = false,
            ),
        )
        assertEquals(
            false,
            shouldConfirmAutoJsMode(
                currentMode = CsqttConstants.VkAuth.MODE_AUTO_JS,
                requestedMode = CsqttConstants.VkAuth.MODE_AUTO_JS,
                warningAcknowledged = false,
            ),
        )
        assertEquals(
            false,
            shouldConfirmAutoJsMode(
                currentMode = CsqttConstants.VkAuth.MODE_CALLS,
                requestedMode = CsqttConstants.VkAuth.MODE_AUTO_JS,
                warningAcknowledged = true,
            ),
        )
    }
}
