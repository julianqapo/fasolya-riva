// apps/staff-android/.../MainActivity.java — the Android staff app (owner, 2026-12-22; docs/staff-android/README.md): one window showing the
// staff app that the shop PC itself serves at https://<slug>.local.fasolya.com, reached also with no internet. No screen of the staff
// app is in here: an update of the shop PC is an update of what this app shows.
//   - The first screen (assets/start/) asks once which shop; it also says what is wrong when the PC cannot be found.
//   - The page is reached through ShopProxy at the address ShopFinder proved, so it is always encrypted up to the shop PC. The
//     unprotected emergency page never opens in here: plain http is refused (network_security_config.xml), and so is any other place.
//   - What a browser does and this window does not by itself is added here: the camera (scanning), choosing a photo, saving a QR
//     code, printing, a phone number tapped, the bars in the app's own colour (assets/page.js tells it).
//   - The switch "Notifications on this device" is the page's; what it turns on is here (alerts, AlertService).
package com.fasolya.staff;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.net.http.SslError;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.Settings;
import android.util.Base64;
import android.util.Log;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.PermissionRequest;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.SslErrorHandler;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.window.OnBackInvokedDispatcher;
import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.ProxyConfig;
import androidx.webkit.ProxyController;
import androidx.webkit.ScriptHandler;
import androidx.webkit.WebMessageCompat;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Collections;
import java.util.Set;
import org.json.JSONException;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static final String TAG = "Fasolya", START = "file:///android_asset/start/index.html", BRIDGE = "fasolyaApp";
    private static final int ASK_CAMERA = 1, CHOOSE_FILE = 2, SAVE_FILE = 3, ASK_ALERTS = 4;
    /** In the intent of a tapped alert: open the Online orders page (the push sender's own address for it, message.ts). */
    static final String ORDERS = "orders";
    private static final String ORDERS_PAGE = "/online-orders/";
    private static final int MAX_SAVED = 20 * 1024 * 1024;

    private SharedPreferences kept;
    private ShopNetwork network;
    private FrameLayout root;
    private WebView web;

    // the shop this window is open for
    private String shop;                 // its link name; null: none chosen
    private ShopFinder finder;
    private ShopProxy door;
    private ScriptHandler script;
    private boolean shown;               // a page of the shop PC was drawn since it was opened
    private boolean fresh;               // the shop was just opened: Back must not lead to the first screen or another shop
    private int look;                    // counts the searches: only the newest one may answer

    // what a page is waiting for
    private PermissionRequest camera;
    private ValueCallback<Uri[]> chosen;
    private byte[] toSave;
    private Runnable toRing;             // turns the alerts on once Android's own question is answered
    private boolean atSettings;          // the person went to the notification settings from here, to allow them
    private boolean toOrders;            // the app was opened by a tapped alert

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        kept = getSharedPreferences("shop", MODE_PRIVATE);
        network = new ShopNetwork(getApplicationContext());
        toOrders = state == null && getIntent().getBooleanExtra(ORDERS, false);
        network.onChange(() -> { ShopFinder f = finder; if (f != null) f.recheck(); });
        root = new FrameLayout(this);
        web = newWindow();
        root.addView(web);
        setContentView(root);
        fitBars();
        startBars();
        if (Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
        String name = LinkName.of(kept.getString("name", null));
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) start("old", null);
        else if (name == null) start("ask", null);
        else open(name);
    }

    @SuppressLint("SetJavaScriptEnabled")   // the staff app is a program; only the shop PC's page and our own first screen ever open here
    private WebView newWindow() {
        WebView w = new WebView(this);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);                    // the login, theme and language of this device
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        s.setMediaPlaybackRequiresUserGesture(false);    // the scanner's camera picture starts by itself
        // how the staff app knows it is in here (shared/ui/install.ts: inAndroidApp)
        s.setUserAgentString(s.getUserAgentString() + " FasolyaAndroid/" + BuildConfig.VERSION_NAME);
        WebView.setWebContentsDebuggingEnabled((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0);
        w.setWebViewClient(new Pages());
        w.setWebChromeClient(new Asks());
        w.setBackgroundColor(Color.TRANSPARENT);         // the window's own colour shows until the page is drawn: no white flash
        return w;
    }

    // ------------------------------------------------------------------ the shop

    /** Opens this shop's staff app. The page's own offline copy opens too when the PC is off, and says so itself. */
    private void open(String name) {
        closeShop();
        String host = LinkName.host(name), origin = "https://" + host;
        ShopFinder f = network.finder(name);
        try { door = new ShopProxy(host, 443, f::connect); } catch (IOException e) {
            Log.e(TAG, "the app's own door did not open", e);
            start("unreachable", name);
            return;
        }
        shop = name;
        finder = f;
        shown = false;
        fresh = true;
        Set<String> page = Collections.singleton(origin);
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            WebViewCompat.addWebMessageListener(web, BRIDGE, page, (view, message, from, main, reply) -> { if (main) asked(message, reply); });
            if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) script = WebViewCompat.addDocumentStartJavaScript(web, asset("page.js"), page);
        }
        ProxyConfig.Builder way = new ProxyConfig.Builder().addProxyRule("127.0.0.1:" + door.port());
        // only the shop's name goes through the door; on an older WebView everything does, and the door leads to the shop PC only
        if (WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE_REVERSE_BYPASS)) way.addBypassRule(host).setReverseBypassEnabled(true);
        ProxyController.getInstance().setProxyOverride(way.build(), this::runOnUiThread, () -> {
            if (!name.equals(shop) || web == null || isDestroyed()) return;
            web.loadUrl(origin + (toOrders ? ORDERS_PAGE : "/"));
            toOrders = false;
        });
    }

    /** An alert was tapped while the app was open: its page opens, as a push does in a browser (apps/staff/public/sw.js). */
    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        if (!i.getBooleanExtra(ORDERS, false)) return;
        if (shop != null && web != null && !atStart()) web.loadUrl("https://" + LinkName.host(shop) + ORDERS_PAGE); else toOrders = true;
    }

    private void closeShop() {
        if (door != null) door.close();
        if (script != null) script.remove();
        if (shop != null && web != null && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) WebViewCompat.removeWebMessageListener(web, BRIDGE);
        door = null; script = null; shop = null; finder = null;
    }

    /** Looks for the shop's PC, then opens it and remembers the shop; else the first screen says what is wrong.
     *  again: it was open before (the first screen asks again every few seconds), so its words are "not answering", not "check the name". */
    private void find(String name, boolean again) {
        int mine = ++look;
        ShopFinder f = network.finder(name);
        Thread t = new Thread(() -> {
            String wrong = null;
            try { f.where(null); } catch (ShopFinder.NotFound e) { wrong = e.stranger ? (again ? "refused" : "stranger") : again ? "unreachable" : "missing"; }
            catch (RuntimeException e) { Log.e(TAG, "looking for the shop PC", e); wrong = again ? "unreachable" : "missing"; }
            String said = wrong;
            runOnUiThread(() -> {
                if (mine != look || isDestroyed()) return;   // another name was written meanwhile
                if (said != null) { start(said, name); return; }
                String prev = kept.getString("name", null);
                if (prev != null && !prev.equals(name)) AlertService.off(this);
                kept.edit().putString("name", name).apply();
                if (atStart()) start("looking", name);   // clears start.js's 25 s retry timer before navigating away
                open(name);
            });
        }, "find-shop");
        t.setDaemon(true);
        t.start();
    }

    /** The app's own first screen, in one of its states (assets/start/start.js). */
    private void start(String state, String name) {
        startBars();
        if (web == null) return;
        String at = web.getUrl();
        if (at != null && at.startsWith(START)) {
            web.evaluateJavascript("show(" + JSONObject.quote(state) + "," + (name == null ? "null" : JSONObject.quote(name)) + ")", null);
            return;
        }
        web.loadUrl(START + "?state=" + state + (name == null ? "" : "&name=" + name));
    }
    private boolean atStart() { String at = web == null ? null : web.getUrl(); return at != null && at.startsWith(START); }

    /** fasolya-app://… — the first screen's buttons; from the shop's own page only "shop" (choose another shop) is heard. */
    private void command(Uri u) {
        String what = u.getHost();
        if ("shop".equals(what)) { String name = kept.getString("name", null); look++; AlertService.pause(this); closeShop(); start("ask", name); return; }
        if (!atStart() || what == null) return;
        switch (what) {
            case "open": {
                String name = LinkName.of(u.getQueryParameter("name"));
                if (name == null) start("wrong", null); else find(name, false);
                break;
            }
            case "retry": {
                String name = LinkName.of(u.getQueryParameter("name"));
                if (name != null) find(name, true);
                break;
            }
            case "cancel": look++; break;
            case "update": outside(Uri.parse("https://play.google.com/store/apps/details?id=com.google.android.webview")); break;
            default: break;
        }
    }

    // ------------------------------------------------------------------ the page

    private final class Pages extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
            Uri u = r.getUrl();
            if ("fasolya-app".equals(u.getScheme())) { command(u); return true; }
            if (shop != null && "https".equals(u.getScheme()) && LinkName.host(shop).equals(u.getHost()) && (u.getPort() == -1 || u.getPort() == 443)) return false;
            outside(u);
            return true;
        }
        @Override public void onPageStarted(WebView v, String url, Bitmap icon) { shown = false; }
        @Override public void onPageCommitVisible(WebView v, String url) { shown = !url.startsWith(START); }
        @Override public void onPageFinished(WebView v, String url) { if (fresh && !url.startsWith(START)) { fresh = false; v.clearHistory(); } }
        @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
            if (!r.isForMainFrame() || shop == null) return;
            String name = shop;
            closeShop();
            start("unreachable", name);
        }
        /** A certificate that is not the shop's: never let through, whatever a person would say. */
        @Override public void onReceivedSslError(WebView v, SslErrorHandler h, SslError e) {
            h.cancel();
            if (finder != null) finder.recheck();
            if (shown || shop == null) return;       // one request of a page that works: the page says what failed
            String name = shop;
            closeShop();
            start("refused", name);
        }
        /** Android ended the page's program (too little memory): the window is made again, the app goes on. */
        @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
            Log.e(TAG, "the page's program ended; made again");
            root.removeAllViews();
            v.destroy();
            recreate();
            return true;
        }
    }

    private final class Asks extends WebChromeClient {
        @Override public void onPermissionRequest(PermissionRequest r) {
            Uri origin = r.getOrigin();
            boolean ours = shop != null && origin != null && "https".equals(origin.getScheme()) && LinkName.host(shop).equals(origin.getHost());
            if (!ours || !Arrays.asList(r.getResources()).contains(PermissionRequest.RESOURCE_VIDEO_CAPTURE)) { r.deny(); return; }
            if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) { giveCamera(r); return; }
            if (camera != null) camera.deny();
            camera = r;
            requestPermissions(new String[] {Manifest.permission.CAMERA}, ASK_CAMERA);
        }
        @Override public void onPermissionRequestCanceled(PermissionRequest r) { if (r.equals(camera)) camera = null; }
        @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> answer, FileChooserParams p) {
            if (chosen != null) chosen.onReceiveValue(null);   // the page always gets an answer, or it never asks again
            chosen = answer;
            try { startActivityForResult(p.createIntent(), CHOOSE_FILE); return true; } catch (ActivityNotFoundException e) { chosen = null; return false; }
        }
    }
    private static void giveCamera(PermissionRequest r) { r.grant(new String[] {PermissionRequest.RESOURCE_VIDEO_CAPTURE}); }

    @Override public void onRequestPermissionsResult(int what, String[] names, int[] answers) {
        super.onRequestPermissionsResult(what, names, answers);
        if (what == ASK_ALERTS) {
            Runnable r = toRing;
            toRing = null;
            if (answers.length > 0) kept.edit().putBoolean("alerts_asked", true).apply();
            if (r != null) r.run();
            return;
        }
        if (what != ASK_CAMERA || camera == null) return;
        PermissionRequest r = camera;
        camera = null;
        if (answers.length > 0 && answers[0] == PackageManager.PERMISSION_GRANTED) giveCamera(r); else r.deny();
    }

    @Override protected void onActivityResult(int what, int result, Intent data) {
        super.onActivityResult(what, result, data);
        if (what == CHOOSE_FILE && chosen != null) {
            chosen.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result, data));
            chosen = null;
        } else if (what == SAVE_FILE) {
            byte[] b = toSave;
            toSave = null;
            Uri to = data == null ? null : data.getData();
            if (result != RESULT_OK || b == null || to == null) return;
            try (OutputStream out = getContentResolver().openOutputStream(to)) { if (out != null) out.write(b); } catch (IOException | RuntimeException e) { Log.e(TAG, "a file was not saved", e); }
        }
    }

    /** What the page asks of the device (assets/page.js). Only the shop PC's own page can; anything else in it is left alone. */
    private void asked(WebMessageCompat message, JavaScriptReplyProxy reply) {
        try {
            JSONObject m = new JSONObject(String.valueOf(message.getData()));
            switch (m.optString("do")) {
                case "look": bars(m.getString("color")); break;
                case "alerts": alerts(m, reply); break;
                case "print": {
                    String title = web.getTitle() == null ? "Fasolya" : web.getTitle();
                    getSystemService(PrintManager.class).print(title, web.createPrintDocumentAdapter(title), new PrintAttributes.Builder().build());
                    break;
                }
                case "save": {
                    if (m.getString("data").length() > MAX_SAVED) return;
                    toSave = Base64.decode(m.getString("data"), Base64.DEFAULT);
                    startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(m.optString("type", "application/octet-stream")).putExtra(Intent.EXTRA_TITLE, m.optString("name", "fasolya")), SAVE_FILE);
                    break;
                }
                default: break;
            }
        } catch (JSONException | RuntimeException e) { Log.e(TAG, "a wish of the page was not done", e); }
    }

    /** The page's switch "Notifications on this device" (shared/services/android-push.ts). want: "state"; "on", with the login of who is signed in; "follow",
     *  another login or language while it is on; "pause", signed out; "off"; "settings", Android's own page of this app's notifications.
     *  Every wish is answered with how it is now: {"alerts": "on" | "off" | "blocked", "id": the wish's}. */
    private void alerts(JSONObject m, JavaScriptReplyProxy reply) {
        String token = m.optString("token"), language = m.optString("language", "en"), name = shop;
        Runnable answer = () -> reply.postMessage("{\"alerts\":\"" + (!AlertService.allowed(this) ? mayAsk() ? "off" : "blocked" : AlertService.wanted(this) ? "on" : "off") + "\",\"id\":" + m.optInt("id") + "}");
        boolean login = name != null && OrderWatch.isLogin(token);
        Runnable on = () -> { if (login && AlertService.allowed(this)) { AlertService.on(this, name, token, language); stayAwake(); } };
        switch (m.optString("want")) {
            case "on":
                if (mayAsk()) {
                    toRing = () -> { on.run(); answer.run(); };
                    requestPermissions(new String[] {"android.permission.POST_NOTIFICATIONS"}, ASK_ALERTS);
                    return;
                }
                on.run();
                break;
            case "follow": if (login) AlertService.follow(this, name, token, language); break;
            case "pause": AlertService.pause(this); break;
            case "off": AlertService.off(this); break;
            case "settings":
                toRing = on;
                atSettings = true;
                try {
                    startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
                } catch (ActivityNotFoundException e) {
                    atSettings = false;
                    toRing = null;
                    Log.w(TAG, "this Android has no notification settings window");
                }
                break;
            default: break;
        }
        answer.run();
    }

    /** From Android 13 on an app must ask before it notifies, and may ask until the person said no; before, it was allowed from the start. */
    private boolean mayAsk() {
        return Build.VERSION.SDK_INT >= 33 && !kept.getBoolean("alerts_asked", false) && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED;
    }

    /** Asks once more, in Android's own window, that it lets the app work with the screen off; a "no" only means an order may ring late. */
    @SuppressLint("BatteryLife")   // for the Play Store's rules; hearing the shop PC all day is what the switch is for
    private void stayAwake() {
        if (getSystemService(PowerManager.class).isIgnoringBatteryOptimizations(getPackageName())) return;
        try { startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + getPackageName()))); } catch (ActivityNotFoundException e) { Log.w(TAG, "this Android has no such window"); }
    }

    /** Back from the notification settings: allowed there, the alerts are on at once; the page asks how it is now by itself. */
    @Override protected void onResume() {
        super.onResume();
        if (!atSettings) return;
        atSettings = false;
        Runnable r = toRing;
        toRing = null;
        if (r != null) r.run();
    }

    /** A link that is not the staff app: a phone number in the phone, a web page in the browser. Never the shop PC's unprotected page:
     *  a browser would open it and ask for a password there. */
    private void outside(Uri u) {
        String s = u.getScheme(), host = u.getHost();
        if (s == null) return;
        boolean plain = "http".equals(s) && host != null && (host.endsWith(".local") || host.matches("[0-9.]+"));
        if (plain || !Arrays.asList("https", "http", "tel", "mailto", "geo").contains(s)) return;
        try { startActivity(new Intent("tel".equals(s) ? Intent.ACTION_DIAL : Intent.ACTION_VIEW, u)); } catch (ActivityNotFoundException e) { Log.w(TAG, "nothing here opens " + s); }
    }

    // ------------------------------------------------------------------ the window

    /** Android 15 and newer draw an app under the clock and the navigation bar: the page is moved in from them, and up from the keyboard. */
    private void fitBars() {
        if (Build.VERSION.SDK_INT < 30) return;
        root.setOnApplyWindowInsetsListener((v, all) -> {
            Insets i = all.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            v.setPadding(i.left, i.top, i.right, i.bottom);
            return WindowInsets.CONSUMED;
        });
    }

    /** The bars as the first screen is (start.css: bg-canvas), until the shop's page says its own colour. */
    private void startBars() {
        boolean dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        bars(dark ? "#252933" : "#F2F2F7");
    }

    /** The bars in the page's own colour, their icons dark on a light one. */
    @SuppressWarnings("deprecation")   // the only way before Android 11 (the icons) and before 15 (the colours)
    private void bars(String color) {
        int c;
        try { c = Color.parseColor(color) | 0xff000000; } catch (RuntimeException e) { return; }
        boolean light = Color.luminance(c) > 0.4;
        Window w = getWindow();
        root.setBackgroundColor(c);
        w.setStatusBarColor(c);
        w.setNavigationBarColor(c);
        if (Build.VERSION.SDK_INT >= 30) {
            int icons = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            WindowInsetsController i = w.getInsetsController();
            if (i != null) i.setSystemBarsAppearance(light ? icons : 0, icons);
        } else {
            w.getDecorView().setSystemUiVisibility(light ? View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0);
        }
    }

    /** Back: the page before; on the first one the app steps aside, it does not end. */
    private void back() { if (web != null && web.canGoBack() && !atStart()) web.goBack(); else moveTaskToBack(true); }
    @SuppressWarnings("deprecation")   // Android 12 and older
    @Override public void onBackPressed() { back(); }

    private String asset(String file) {
        try (InputStream in = getAssets().open(file)) {
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            byte[] b = new byte[8_192];
            for (int n; (n = in.read(b)) >= 0; ) all.write(b, 0, n);
            return new String(all.toByteArray(), StandardCharsets.UTF_8);
        } catch (IOException e) { throw new IllegalStateException(file + " is part of the app", e); }
    }

    @Override protected void onDestroy() {
        look++;
        closeShop();
        network.close();
        root.removeAllViews();
        if (web != null) { web.destroy(); web = null; }
        super.onDestroy();
    }
}
