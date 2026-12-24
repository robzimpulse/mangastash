/**
 * Android entry activity of Manga Stash.
 *
 * It is a `FlutterFragmentActivity`, because the system question for
 * fingerprint, face or passcode (local_auth, issue #301) needs one; that also
 * needs an AppCompat parent of `LaunchTheme`, or Android before 9 crashes.
 *
 * Besides hosting the Flutter engine it exposes two platform channels.
 *
 * `com.robzimpulse.mangastash/preview` has the method `setHidden` (bool):
 * core_environment's `AppLockManager` hides the app in the app switcher with it
 * while the app lock is on, see `setPreviewHidden` and `updateCover`.
 *
 * `com.robzimpulse.mangastash/webview_renderer` has the methods `terminate`
 * and `release`. Every WebView of an Android app shares ONE renderer process, so
 * a JS source script that never returns (`while(true){}`) keeps spinning after
 * its headless webview is disposed and every later webview call times out
 * until the app is killed (issue #115). flutter_inappwebview exposes no way to
 * stop that renderer for a headless webview (`onRenderProcessUnresponsive`
 * needs input events), so `terminate` calls
 * `WebView.getWebViewRenderProcess().terminate()` (API 29+) on the live
 * headless webviews; the next webview gets a fresh renderer.
 *
 * Visible webviews (issue #306): Android kills the whole app when the renderer
 * ends under a WebView that does not handle `onRenderProcessGone`. The
 * activity therefore remembers every WebView it sees in the window and
 * applies one rule before a termination:
 *  - disposed by the plugin (`channelDelegate` is null), but maybe still
 *    attached to the renderer: destroyed first, see `forgetClosedWebViews`;
 *  - open and handles the event (`customSettings.useOnRenderProcessGone`, set
 *    by the plugin when Dart registers `onRenderProcessGone`, as the log_box
 *    webview screen does since v0.0.2): does not block, the page shows that
 *    it was stopped;
 *  - any other: the renderer is NOT terminated.
 *
 * Usage: core_network's `HeadlessWebviewManager` invokes `terminate` (returns
 * true when a renderer was terminated, false when none was running or the
 * platform is older than API 29) right after a script run times out, and
 * disposes the webview only after its `onRenderProcessGone` arrived. It
 * invokes `release` (argument `id`, the `HeadlessInAppWebView.id`) before it
 * disposes any headless webview; a running termination is waited for between
 * the two calls.
 *
 * Why `release` (issue #241): a disposed headless webview stays attached to
 * the renderer until its `about:blank` load finishes, but the plugin has
 * already replaced its client with a plain `WebViewClient`, whose
 * `onRenderProcessGone` returns false — terminating the renderer in that
 * window makes Chromium kill the whole app (seen on API 35). The plugin also
 * drops the webview from its map on dispose, so `release` remembers it here
 * (weakly) and `terminate` destroys every released webview that is no longer
 * in the map first, which detaches it from the renderer.
 *
 * Compat: `terminateRenderers`, `release` and the rule for visible webviews
 * reach into flutter_inappwebview_android 1.2.0-beta.3 internals
 * (`headlessInAppWebViewManager.webViews`, whose values are null for disposed
 * webviews, and the two `InAppWebView` fields named above); the Dart
 * side pins `flutter_inappwebview: ^6.2.0-beta.3` (core_network/pubspec.yaml). A
 * renamed member is a compile error, and a missing `webViews` map logs a
 * warning and returns false — runaway scripts then can no longer be
 * terminated. A changed MEANING is silent: if `InAppWebView.dispose()` stops
 * clearing `channelDelegate`, a closed page counts as open and the app can be
 * killed again. Re-read that method and re-verify this channel on every
 * plugin upgrade.
 */
package com.robzimpulse.mangastash

import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.WebView
import java.util.Collections
import java.util.WeakHashMap
import com.pichillilorenzo.flutter_inappwebview_android.InAppWebViewFlutterPlugin
import com.pichillilorenzo.flutter_inappwebview_android.webview.in_app_webview.InAppWebView
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    /**
     * Process-wide, like the renderer: webviews of a finished activity can
     * still be attached to it. Both sets hold their webviews weakly.
     */
    private companion object {
        /** Headless webviews the Dart side is disposing; see the class doc. */
        val released: MutableSet<WebView> =
            Collections.newSetFromMap(WeakHashMap<WebView, Boolean>())

        /** Webviews seen in the window, not yet closed; see the class doc. */
        val seen: MutableSet<WebView> =
            Collections.newSetFromMap(WeakHashMap<WebView, Boolean>())
    }

    /** Whether the app lock is on, see `setPreviewHidden`. */
    private var isPreviewHidden = false

    /** The launch screen, which looks like the lock page. */
    private val cover by lazy {
        View(this).apply { setBackgroundResource(R.drawable.launch_background) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A page leaves the window as soon as it is closed, so it must be seen
        // while it is open (a page closed before its first frame is not).
        // Android reports the end of a renderer about 100 ms after
        // `terminate()`; the cleanup here makes the risk for a page that is
        // closed in that time smaller, it does not remove it.
        window.decorView.viewTreeObserver.addOnGlobalLayoutListener {
            rememberWebViews(window.decorView)
            forgetClosedWebViews()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.robzimpulse.mangastash/webview_renderer",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "terminate" -> result.success(terminateRenderers(flutterEngine))
                "release" -> {
                    release(flutterEngine, call.argument<String>("id"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.robzimpulse.mangastash/preview",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setHidden" -> {
                    setPreviewHidden(call.arguments == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        updateCover(hasFocus)
    }

    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean) {
        super.onMultiWindowModeChanged(isInMultiWindowMode)
        updateCover()
    }

    /**
     * Covers the app while another window has the focus. The app switcher needs
     * it: opened straight from the app, it shows the running app and not a
     * stored picture. Not in split screen, where the app stays visible while
     * the user works in the other one.
     */
    private fun updateCover(hasFocus: Boolean = hasWindowFocus()) {
        val window = window.decorView as ViewGroup
        if (!isPreviewHidden || hasFocus || isInMultiWindowMode) {
            window.removeView(cover)
        } else if (cover.parent == null) {
            window.addView(cover)
        }
    }

    /**
     * Shows an empty card instead of the stored picture of the app in the app
     * switcher. Before Android 13 only `FLAG_SECURE` can do this; it also
     * blocks screenshots.
     */
    private fun setPreviewHidden(isHidden: Boolean) {
        isPreviewHidden = isHidden
        updateCover()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!isHidden)
        } else if (isHidden) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    /** Remembers the native WebView of headless webview [id] as released. */
    private fun release(flutterEngine: FlutterEngine, id: String?) {
        if (id == null) return
        val plugin = flutterEngine.plugins.get(InAppWebViewFlutterPlugin::class.java)
            as? InAppWebViewFlutterPlugin ?: return
        val webView = plugin.headlessInAppWebViewManager?.webViews?.get(id)
            ?.flutterWebView?.webView ?: return
        released.add(webView)
    }

    /** Terminates the shared WebView renderer via a live headless webview. */
    private fun terminateRenderers(flutterEngine: FlutterEngine): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val plugin = flutterEngine.plugins.get(InAppWebViewFlutterPlugin::class.java)
            as? InAppWebViewFlutterPlugin ?: return false
        // Reach-in contract (see the class doc): when the plugin object exists
        // but its headless map does not, the plugin changed under us — log it
        // loudly instead of silently returning false, which would let a
        // runaway script wedge the shared renderer until the app is
        // force-stopped (review on #194).
        // Disposed entries are null (the plugin's dispose puts null), and a
        // null makes the loop below throw before anything is terminated
        // (issue #241).
        val headlessWebViews = plugin.headlessInAppWebViewManager?.webViews?.values
            ?.filterNotNull()
        if (headlessWebViews == null) {
            Log.w(
                "mangastash/WebviewRenderer",
                "flutter_inappwebview internals changed: headlessInAppWebViewManager" +
                    ".webViews is unavailable; runaway source scripts can no longer " +
                    "be terminated",
            )
            return false
        }
        var terminated = false
        val headlessViews = headlessWebViews.mapNotNull { it.flutterWebView?.webView }
        // A released webview that is still attached no longer handles
        // onRenderProcessGone: destroy it so the termination cannot take the
        // app down with it (issue #241). One still in the plugin's map is not
        // disposed yet and handles the report itself; keep it for the next
        // termination (review on #246).
        for (webView in released.toList()) {
            if (headlessViews.none { it === webView }) {
                webView.destroy()
                released.remove(webView)
            }
        }
        for (headless in headlessWebViews) {
            val webView = headless.flutterWebView?.webView ?: continue
            // Checked per webview, as late as possible: a webview can open or
            // close until the renderer is terminated (review on #194).
            rememberWebViews(window.decorView)
            forgetClosedWebViews()
            if (seen.any(::blocksTermination)) {
                Log.w(
                    "mangastash/WebviewRenderer",
                    "Not terminating the renderer: an open webview does not " +
                        "handle onRenderProcessGone",
                )
                break
            }
            val renderer = webView.webViewRenderProcess ?: continue
            if (renderer.terminate()) terminated = true
        }
        return terminated
    }

    /** Adds every WebView in [view] to [seen]. */
    private fun rememberWebViews(view: View?) {
        if (view is WebView) seen.add(view)
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) rememberWebViews(view.getChildAt(i))
        }
    }

    /**
     * Destroys and forgets every webview in [seen] that the plugin disposed.
     *
     * The plugin replaces the client of a disposed webview, which then no
     * longer handles `onRenderProcessGone`, and destroys the webview only when
     * its `about:blank` load ends; a runaway script prevents that (issue #306).
     */
    private fun forgetClosedWebViews() {
        for (webView in seen.toList()) {
            if (webView is InAppWebView && webView.channelDelegate == null) {
                webView.destroy()
                seen.remove(webView)
            }
        }
    }

    /** Whether Android would kill the app if the renderer of [webView] ended. */
    private fun blocksTermination(webView: WebView): Boolean =
        if (webView is InAppWebView) {
            webView.customSettings.useOnRenderProcessGone != true
        } else {
            webView.isAttachedToWindow
        }
}
