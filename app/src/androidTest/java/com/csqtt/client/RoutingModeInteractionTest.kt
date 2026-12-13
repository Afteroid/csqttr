package com.csqtt.client

import androidx.activity.ComponentActivity
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.csqtt.client.ui.legacy.AppItem
import com.csqtt.client.ui.v2.screens.routing.V2AppsRoutingDialog
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class RoutingModeInteractionTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test fun changingListsPreservesTheOtherSelection() {
        var result: Triple<Set<String>, Set<String>, Boolean>? = null
        val apps = listOf(AppItem("One", "test.one", null, false), AppItem("Two", "test.two", null, false))
        compose.setContent {
            V2AppsRoutingDialog(apps, false, false, setOf("test.one"), setOf("test.two")) { black, white, mode ->
                result = Triple(black, white, mode)
            }
        }
        compose.onNodeWithText("Чёрный список").assertIsEnabled()
        compose.onNodeWithText("Выбрано: 1 (исключено)").assertExists()
        compose.onNodeWithText("Белый список").performClick()
        compose.onNodeWithText("Выбрано: 1 (в туннеле)").assertExists()
        compose.onNodeWithText("Two").performClick()
        compose.onNodeWithText("Выбрано: 0 (в туннеле)").assertExists()
        compose.onNodeWithContentDescription("Закрыть").performClick()
        compose.waitUntil(5000) { result != null }
        assertEquals(Triple(setOf("test.one"), emptySet<String>(), true), result)
    }

    @Test fun routingModeRespondsWhileApplicationsLoad() {
        val loading = mutableStateOf(true)
        var result: Boolean? = null
        compose.setContent {
            V2AppsRoutingDialog(emptyList(), loading.value, false, emptySet(), emptySet()) { _, _, mode ->
                result = mode
            }
        }
        compose.onNodeWithText("Чёрный список").assertIsEnabled()
        compose.onNodeWithText("Белый список").assertIsEnabled().performClick()
        compose.onNodeWithText("Выбрано: 0 (в туннеле)").assertExists()
        compose.runOnIdle { loading.value = false }
        compose.onNodeWithContentDescription("Закрыть").performClick()
        compose.waitUntil(5000) { result != null }
        assertEquals(true, result)
    }
}
