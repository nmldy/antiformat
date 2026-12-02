package com.garnet.antiformat;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 开机 / 应用更新后自动拉起监控服务，并尝试用 root 恢复守护 */
public class BootReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(final Context ctx, Intent intent) {
        String a = intent == null ? "" : String.valueOf(intent.getAction());
        if (!Intent.ACTION_BOOT_COMPLETED.equals(a) && !Intent.ACTION_MY_PACKAGE_REPLACED.equals(a)) {
            return;
        }
        try {
            ctx.startForegroundService(new Intent(ctx, MonitorService.class));
        } catch (Exception ignored) {
        }
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    Runtime.getRuntime().exec(new String[]{
                            "su", "-c",
                            "sh /data/adb/modules/antiformat/bin/antiformat start"
                    }).waitFor();
                } catch (Exception ignored) {
                }
            }
        }).start();
    }
}
