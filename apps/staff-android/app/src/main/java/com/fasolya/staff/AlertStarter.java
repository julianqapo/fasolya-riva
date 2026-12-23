// apps/staff-android/.../AlertStarter.java — the alerts go on by themselves after the tablet restarts or this app is updated (AlertService). Why: nobody
// thinks of opening the app after a power cut. Example: the power comes back at 19:00, the counter's tablet starts, and the
// first order rings although no one touched it.
package com.fasolya.staff;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public final class AlertStarter extends BroadcastReceiver {
    @Override public void onReceive(Context c, Intent i) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(i.getAction()) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(i.getAction())) AlertService.start(c);
    }
}
