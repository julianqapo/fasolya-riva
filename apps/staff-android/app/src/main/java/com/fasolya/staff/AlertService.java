// apps/staff-android/.../AlertService.java — rings for a new online order also with the screen off or another app open (owner, 2026-12-22:
// "option one", docs/staff-android/README.md, Alerts). A web page in this app cannot (Android's web window has no Web Push), so this part
// stays connected to the shop PC by itself (OrderWatch) and makes the sound. Nothing goes through Google or our cloud.
//   - Android lets an app work with the screen off only while it shows a small permanent notice; it says whether the shop PC is heard.
//     Its kind is "connected device": the shop PC on this network. (The kind for copying data is stopped after 6 hours a day.)
//   - It keeps the tablet's processor awake (never the screen), so it uses some battery; a tablet on its charger notices nothing.
//   - It works with the login of whoever is signed in on this device, given by the staff app's own page (MainActivity). Signed out: it stops. The
//     login over (12 hours, or switched off): it stops and says "Log in again to hear new orders", without a sound.
//   - After the tablet restarts, or this app is updated, it goes on by itself (AlertStarter).
package com.fasolya.staff;

import android.annotation.SuppressLint;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.util.Log;
import java.io.IOException;
import javax.net.ssl.SSLSocketFactory;

public final class AlertService extends Service {
    private static final String TAG = "Fasolya", KEPT = "alerts";
    // the two rows in Android's own settings of this app. A channel keeps what the person chose there, so its id never changes
    private static final String ORDERS = "orders", NOTICE = "notice";
    private static final int NOTICE_ID = 1, ORDER_ID = 2, ENDED_ID = 3;

    // ------------------------------------------------------------------ what the page asks (MainActivity)

    private static SharedPreferences kept(Context c) { return c.getSharedPreferences(KEPT, MODE_PRIVATE); }

    static boolean wanted(Context c) { return kept(c).getBoolean("wanted", false); }

    /** Turned on, by this login. */
    static void on(Context c, String shop, String token, String language) {
        SharedPreferences.Editor e = kept(c).edit().putBoolean("wanted", true);
        if (!shop.equals(kept(c).getString("shop", null))) e.remove("seen");   // another shop's orders say nothing about this one's
        if (!token.equals(kept(c).getString("token", null))) e.putString("token", token).putLong("got", System.currentTimeMillis());
        e.putString("shop", shop).putString("language", language).apply();
        start(c);
    }

    /** Someone signed in on this device, or changed the language: if it is on, it goes on for them. */
    static void follow(Context c, String shop, String token, String language) { if (wanted(c)) on(c, shop, token, language); }

    /** Signed out: nothing more rings here until the next person signs in; the switch stays as it was. */
    static void pause(Context c) {
        kept(c).edit().remove("token").apply();
        c.stopService(new Intent(c, AlertService.class));
        c.getSystemService(NotificationManager.class).cancelAll();
    }

    static void off(Context c) { pause(c); kept(c).edit().clear().apply(); }

    /** Goes on where it was, if it was on and someone is signed in. */
    static void start(Context c) {
        if (!wanted(c) || kept(c).getString("token", null) == null) return;
        try { c.startForegroundService(new Intent(c, AlertService.class)); } catch (IllegalStateException e) { Log.w(TAG, "Android did not let the alerts start now", e); }
    }

    /** Whether this device lets the app ring: notifications as a whole, and "New orders" among them. */
    static boolean allowed(Context c) {
        NotificationManager n = c.getSystemService(NotificationManager.class);
        NotificationChannel orders = n.getNotificationChannel(ORDERS);
        return n.areNotificationsEnabled() && (orders == null || orders.getImportance() != NotificationManager.IMPORTANCE_NONE);
    }

    // ------------------------------------------------------------------ the service

    private final Handler window = new Handler(Looper.getMainLooper());
    private NotificationManager notices;
    private PowerManager.WakeLock awake;
    private ShopNetwork network;
    private OrderWatch watch;
    private String login, shop, language;    // what `watch` works with

    @Override public IBinder onBind(Intent i) { return null; }

    @SuppressLint("WakelockTimeout")         // until it is turned off, or the login ends: that is what it is for
    @Override public void onCreate() {
        super.onCreate();
        notices = getSystemService(NotificationManager.class);
        network = new ShopNetwork(getApplicationContext());
        network.onChange(() -> { OrderWatch w = watch; if (w != null) w.networkChanged(); });
        awake = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "fasolya:alerts");
        awake.setReferenceCounted(false);
        awake.acquire();
    }

    @Override public int onStartCommand(Intent i, int flags, int id) {
        SharedPreferences k = kept(this);
        String newLogin = k.getString("token", null), newShop = LinkName.of(k.getString("shop", null)), newLanguage = k.getString("language", "en");
        channels(newLanguage);
        try {
            // Android ends an app that asked to start this and does not show its notice within seconds, so it comes first
            Notification n = notice(newLanguage, AlertWords.LOOKING);
            if (Build.VERSION.SDK_INT >= 29) startForeground(NOTICE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE); else startForeground(NOTICE_ID, n);
        } catch (RuntimeException e) {
            Log.w(TAG, "Android did not let the alerts go on", e);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (!k.getBoolean("wanted", false) || newShop == null || !OrderWatch.isLogin(newLogin)) { stopSelf(); return START_NOT_STICKY; }
        notices.cancel(null, ENDED_ID);
        if (watch != null && newLogin.equals(login) && newShop.equals(shop) && newLanguage.equals(language)) return START_STICKY;
        stopWatch();
        login = newLogin; shop = newShop; language = newLanguage;
        try { watch = watch(k, k.getLong("got", 0)); } catch (IOException | RuntimeException e) {
            Log.e(TAG, "the alerts did not start", e);
            stopSelf();
            return START_NOT_STICKY;
        }
        Thread t = new Thread(watch::run, "alerts");
        t.setDaemon(true);
        t.start();
        return START_STICKY;                 // ended by Android (too little memory): started again when there is room
    }

    private OrderWatch watch(SharedPreferences k, long got) throws IOException {
        String lang = language;
        OrderWatch[] me = new OrderWatch[1];
        me[0] = new OrderWatch(network.finder(shop), (SSLSocketFactory) SSLSocketFactory.getDefault(), LinkName.host(shop), 443, login, got, new OrderWatch.Ear() {
            @Override public void newOrder(String key, String type, int dishes) { ring(key, AlertWords.in(lang, AlertWords.NEW_ORDER), AlertWords.newOrder(lang, type, dishes)); }
            @Override public void ready(String key, String type, long bill) { ring(key, AlertWords.in(lang, AlertWords.READY), AlertWords.ready(lang, type, bill)); }
            @Override public void gone(String key) { notices.cancel(key, ORDER_ID); }
            @Override public void connected(boolean yes) { window.post(() -> { if (watch == me[0]) notices.notify(NOTICE_ID, notice(lang, yes ? AlertWords.ON : AlertWords.LOOKING)); }); }
            @Override public void ended() { window.post(() -> { if (watch == me[0]) loginOver(k, lang); }); }
        }, new OrderWatch.Memory() {
            @Override public String read() { return k.getString("seen", null); }
            @Override public void write(String seen) { k.edit().putString("seen", seen).apply(); }
        }, new OrderWatch.Pace());
        return me[0];
    }

    private void loginOver(SharedPreferences k, String lang) {
        k.edit().remove("token").apply();
        stopSelf();
        notices.notify(ENDED_ID, base(NOTICE, 0, false).setContentTitle(AlertWords.in(lang, AlertWords.ENDED)).setAutoCancel(true).build());
    }

    /** Closing a connection is network, which Android refuses the window's own thread. */
    private void stopWatch() {
        OrderWatch old = watch;
        watch = null;
        if (old == null) return;
        Thread t = new Thread(old::close, "alerts-end");
        t.setDaemon(true);
        t.start();
    }

    @Override public void onDestroy() {
        stopWatch();
        network.close();
        awake.release();
        super.onDestroy();
    }

    // ------------------------------------------------------------------ what the person sees and hears

    private void channels(String lang) {
        NotificationChannel orders = new NotificationChannel(ORDERS, AlertWords.in(lang, AlertWords.ORDERS_CHANNEL), NotificationManager.IMPORTANCE_HIGH);
        orders.enableVibration(true);
        NotificationChannel notice = new NotificationChannel(NOTICE, AlertWords.in(lang, AlertWords.NOTICE_CHANNEL), NotificationManager.IMPORTANCE_LOW);
        notice.setShowBadge(false);
        notices.createNotificationChannel(orders);
        notices.createNotificationChannel(notice);
    }

    /** orders: tapped, it opens the Online orders page; else the app as it was. Nothing in them is private: no name, phone or price. */
    private Notification.Builder base(String channel, int code, boolean orders) {
        Intent open = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra(MainActivity.ORDERS, orders);
        return new Notification.Builder(this, channel).setSmallIcon(R.drawable.alert).setColor(0xffcc4b0b).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(PendingIntent.getActivity(this, code, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    }

    private Notification notice(String lang, String[] words) { return base(NOTICE, 0, false).setContentTitle(AlertWords.in(lang, words)).setOngoing(true).setShowWhen(false).build(); }

    private void ring(String key, String title, String line) {
        notices.notify(key, ORDER_ID, base(ORDERS, 1, true).setContentTitle(title).setContentText(line).setCategory(Notification.CATEGORY_EVENT).setAutoCancel(true).build());
    }
}
