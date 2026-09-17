package com.clinichost.app.service

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

private const val TAG = "TailscaleReconnect"

/**
 * Taps Tailscale's own "Connect" button whenever its UI shows the disconnected state — found no
 * other way to make Tailscale resume automatically after this tablet reboots (see
 * MainActivity's "Remote access" section and its accompanying investigation): the OS's own
 * Always-on VPN toggle is locked out by the manufacturer on this hardware, and Android has no
 * cross-app API for one app to start another app's VPN tunnel — that permission grant is scoped
 * to the VPN app itself, deliberately, so nothing else can silently turn a VPN on. An
 * AccessibilityService that only ever looks at Tailscale's own screen (see
 * tailscale_reconnect_service.xml's packageNames restriction) is the one remaining lever: it
 * doesn't bypass that restriction, it just does what a person would do — read the button's own
 * label and tap it.
 *
 * Requires the person to enable this once under Settings → Accessibility, same as any
 * accessibility service; [TailscaleStatus.isAccessibilityServiceEnabled] reports whether that's
 * been done, surfaced in the Remote access section rather than silently doing nothing.
 */
class TailscaleReconnectAccessibilityService : AccessibilityService() {

    private val handler = Handler(Looper.getMainLooper())

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // A burst of window-content-change events fires while Tailscale's own UI is still
        // animating/loading right after launch — the "Connect" button isn't in the tree yet on
        // the first few, and by the time it settles no further event fires to give us another
        // look. So instead of acting only on the event that just fired, re-check a few times over
        // the following couple of seconds — cheap, and tolerant of that settling delay.
        handler.removeCallbacksAndMessages(null)
        for (delayMs in listOf(0L, 300L, 700L, 1200L, 2000L)) {
            handler.postDelayed({ tryClickConnect() }, delayMs)
        }
    }

    private fun tryClickConnect() {
        if (TailscaleStatus.connectedAddress() != null) return // already connected, nothing to do
        val root = rootInActiveWindow ?: return
        // NOT AccessibilityNodeInfo.findAccessibilityNodeInfosByText(): confirmed directly on
        // device that it returns zero matches even while a manual walk of the very same tree
        // (below) finds the "Connect" TextView every time — some indexing quirk with this
        // Compose-based UI, not worth chasing further when a plain recursive walk works.
        val match = findNodeByExactText(root, "Connect") ?: return
        var target: AccessibilityNodeInfo? = match
        while (target != null && !target.isClickable) {
            target = target.parent
        }
        if (target != null) {
            Log.d(TAG, "clicking Tailscale's Connect button")
            target.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
    }

    private fun findNodeByExactText(node: AccessibilityNodeInfo, target: String): AccessibilityNodeInfo? {
        if (node.text?.toString() == target) return node
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            val found = findNodeByExactText(child, target)
            if (found != null) return found
        }
        return null
    }

    override fun onInterrupt() {}
}
