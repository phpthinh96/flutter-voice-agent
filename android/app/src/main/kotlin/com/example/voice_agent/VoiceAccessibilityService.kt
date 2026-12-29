package com.example.voice_agent

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.GestureResultCallback
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * AccessibilityService exposing device-control primitives to the Dart side
 * via [AccessibilityPlugin].
 *
 * The user must enable this service once from system settings; see
 * `res/xml/accessibility_service_config.xml` for the granted capabilities.
 */
class VoiceAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: VoiceAccessibilityService? = null
            private set
    }

    val isRunning: Boolean get() = instance === this

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        // Not needed for the current command-based API.
    }

    override fun onInterrupt() {
        // Not needed for the current command-based API.
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }

    /** Resolves [packageName] to a launchable activity and starts it. */
    fun launchApp(packageName: String): Boolean {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        if (launchIntent != null) {
            return startActivity(launchIntent) != null
        }
        // Fall back to resolving the launch component through an explicit intent.
        val queryIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
            setPackage(packageName)
        }
        val candidates = packageManager.queryIntentActivities(queryIntent, 0)
        val activity = candidates.firstOrNull()?.activityInfo ?: return false
        val resolved = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setClassName(packageName, activity.name)
        return startActivity(resolved) != null
    }

    /**
     * Returns the visible text nodes of the active window as a map with a
     * `nodes` list; parsing into Dart [ScreenNode]s happens on the Dart side.
     */
    fun readScreenPayload(): Map<String, Any?> {
        val root = rootInActiveWindow
        val nodes = root?.let { nodeToMap(it) } ?: emptyList<Map<String, Any?>>()
        return mapOf("nodes" to nodes)
    }

    private fun nodeToMap(node: AccessibilityNodeInfo): Map<String, Any?> {
        val children = (0 until node.childCount).mapNotNull { index ->
            val child = node.getChild(index)
            child?.let { nodeToMap(it) }
        }
        return mapOf(
            "text" to node.text?.toString().orEmpty(),
            "visible" to (Build.VERSION.SDK_INT >= 30 && node.isVisibleToUser()),
            "children" to children,
        )
    }

    /** Taps the screen at [x], [y]. */
    fun tap(x: Double, y: Double): Boolean {
        val path = Path().apply { moveTo(x.toFloat(), y.toFloat()) }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0L, 100L))
            .build()
        return performGestureSync(gesture)
    }

    /** Swipes from [x1], [y1] to [x2], [y2]. */
    fun swipe(x1: Double, y1: Double, x2: Double, y2: Double): Boolean {
        val path = Path().apply {
            moveTo(x1.toFloat(), y1.toFloat())
            lineTo(x2.toFloat(), y2.toFloat())
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0L, 300L))
            .build()
        return performGestureSync(gesture)
    }

    private fun performGestureSync(gesture: GestureDescription): Boolean {
        var dispatched = false
        val latch = CountDownLatch(1)
        dispatchGesture(gesture, object : GestureResultCallback() {
            override fun onCompleted(description: GestureDescription) {
                dispatched = true
                latch.countDown()
            }

            override fun onCancelled(description: GestureDescription) {
                dispatched = false
                latch.countDown()
            }
        }, null)
        // Block until the platform reports the gesture result so callers get
        // an accurate success/failure answer.
        latch.await(5, TimeUnit.SECONDS)
        return dispatched
    }

    /** Types [text] into the currently focused accessibility node. */
    fun typeText(text: String): Boolean {
        val focused = rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
            ?: return false
        val arguments = Bundle().apply {
            putString(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_TEXT.id.toString(), text)
        }
        return focused.performAction(
            AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_TEXT.id,
            arguments,
        )
    }
}