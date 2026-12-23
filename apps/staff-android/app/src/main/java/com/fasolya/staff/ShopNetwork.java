// apps/staff-android/.../ShopNetwork.java — keeps the app's connections to the shop PC on the shop's own network: its Wi-Fi, or a cable.
// Why: when the shop's internet is down, Android sends everything through the phone's mobile data instead, because that Wi-Fi "has no
// internet"; the shop PC is only on the Wi-Fi. Example: Omar's phone has mobile data; in an outage a browser on it cannot reach
// Riva's PC two metres away, and this app can.
// Also where the shop PC is asked for: the public record, and its announced name on the Wi-Fi (ways, for ShopFinder). Used by the window
// (MainActivity) and by the alerts (AlertService), each with one of its own.
package com.fasolya.staff;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.wifi.WifiManager;
import android.os.SystemClock;
import java.io.IOException;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.Socket;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import javax.net.ssl.SSLSocketFactory;

final class ShopNetwork extends ConnectivityManager.NetworkCallback {
    private final Context app;
    private final ConnectivityManager networks;
    private final WifiManager wifi;
    private final List<Network> all = new CopyOnWriteArrayList<>();   // the Wi-Fi and the cable the device is on, the newest last
    private volatile Runnable changed = () -> { };

    ShopNetwork(Context app) {
        this.app = app;
        networks = app.getSystemService(ConnectivityManager.class);
        wifi = app.getSystemService(WifiManager.class);
        // with or without internet: the default request does not ask for it
        networks.registerNetworkCallback(new NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI).addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET).build(), this);
    }

    /** What to do when the device joins, leaves or changes a network. */
    void onChange(Runnable r) { changed = r; }

    @Override public void onAvailable(Network n) { all.remove(n); all.add(n); changed.run(); }
    @Override public void onLost(Network n) { all.remove(n); changed.run(); }
    @Override public void onLinkPropertiesChanged(Network n, LinkProperties p) { changed.run(); }

    /** The shop's network; null: none seen, so Android chooses. */
    private Network near() { Object[] now = all.toArray(); return now.length == 0 ? null : (Network) now[now.length - 1]; }

    /** A socket on the shop's network. */
    Socket socket() throws IOException {
        Socket s = new Socket();
        Network n = near();
        // refused when the network has just gone, or a VPN wants everything: then Android's own choice is tried
        if (n != null) try { n.bindSocket(s); } catch (IOException e) { s.close(); return new Socket(); }
        return s;
    }

    /** Finds this shop's PC from here; the address that worked last is kept on the device. */
    ShopFinder finder(String slug) {
        SharedPreferences addresses = app.getSharedPreferences("addresses", Context.MODE_PRIVATE);
        return new ShopFinder(LinkName.host(slug), 443, (SSLSocketFactory) SSLSocketFactory.getDefault(), this::socket, new ShopFinder.Saved() {
            @Override public String read() { return addresses.getString(slug, null); }
            @Override public void write(String a) { addresses.edit().putString(slug, a).apply(); }
        }, ways(slug), SystemClock::elapsedRealtime);
    }

    /** Where to ask for the PC: the public record (the PC writes its address there, https.ts) and its name on the Wi-Fi (emergency.ts). */
    private List<ShopFinder.Way> ways(String slug) {
        return Arrays.asList(
            () -> {
                Network n = near();
                return Arrays.asList(n != null ? n.getAllByName(LinkName.host(slug)) : InetAddress.getAllByName(LinkName.host(slug)));
            },
            () -> {
                // Android lets messages for everyone through only while an app asks for them; the PC's answer is one
                WifiManager.MulticastLock ear = wifi.createMulticastLock("fasolya-shop-pc");
                ear.setReferenceCounted(false);
                ear.acquire();
                try {
                    Network n = near();
                    return MdnsName.look(slug, card(n), s -> { if (n != null) n.bindSocket(s); }, MdnsName.PORT);
                } finally { ear.release(); }
            });
    }

    private NetworkInterface card(Network n) throws IOException {
        LinkProperties p = n == null ? null : networks.getLinkProperties(n);
        return p == null || p.getInterfaceName() == null ? null : NetworkInterface.getByName(p.getInterfaceName());
    }

    void close() { networks.unregisterNetworkCallback(this); }
}
