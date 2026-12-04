package com.garnet.antiformat;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;

/** 前台服务：轮询守护状态，拦截数增加时发高优先级告警 */
public class MonitorService extends Service {

    private static final String CH_SERVICE = "af_service";
    private static final String CH_ALERT = "af_alert";
    private static final int ID_SERVICE = 1;
    private static final int ID_ALERT = 2;

    private final Handler h = new Handler(Looper.getMainLooper());
    private int lastViol = -1;
    private NotificationManager nm;

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            boolean on = true;
            try {
                android.os.PowerManager pm = (android.os.PowerManager) getSystemService(POWER_SERVICE);
                on = pm != null && pm.isInteractive();
            } catch (Exception ignored) {
            }
            if (on) {
                try { check(); } catch (Exception ignored) { }
            }
            h.postDelayed(this, on ? 4000 : 20000);
        }
    };

    @Override
    public void onCreate() {
        super.onCreate();
        nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        if (nm.getNotificationChannel(CH_SERVICE) == null) {
            NotificationChannel c = new NotificationChannel(CH_SERVICE, "防护运行状态",
                    NotificationManager.IMPORTANCE_MIN);
            c.setShowBadge(false);
            nm.createNotificationChannel(c);
        }
        if (nm.getNotificationChannel(CH_ALERT) == null) {
            NotificationChannel c = new NotificationChannel(CH_ALERT, "分区写入告警",
                    NotificationManager.IMPORTANCE_HIGH);
            c.setShowBadge(true);
            c.enableVibration(true);
            nm.createNotificationChannel(c);
        }
        startForeground(ID_SERVICE, buildServiceNotification());
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        h.removeCallbacks(tick);
        h.post(tick);
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        h.removeCallbacks(tick);
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    private Notification buildServiceNotification() {
        PendingIntent pi = PendingIntent.getActivity(this, 0,
                new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this, CH_SERVICE)
                .setContentTitle("AntiFormat 防护运行中")
                .setContentText("正在监控核心分区写入")
                .setSmallIcon(android.R.drawable.stat_sys_warning)
                .setContentIntent(pi)
                .setOngoing(true)
                .build();
    }

    private void check() throws Exception {
        File f = new File(getExternalFilesDir(null), "status.json");
        if (!f.exists()) {
            return;
        }
        FileInputStream in = new FileInputStream(f);
        ByteArrayOutputStream bo = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            bo.write(buf, 0, n);
        }
        in.close();
        JSONObject o = new JSONObject(bo.toString("UTF-8"));

        JSONObject v = o.optJSONObject("violations");
        int count = v == null ? -1 : v.optInt("count", -1);

        if (lastViol >= 0 && count > lastViol) {
            String detail = "检测到分区写入尝试，已终止进程";
            JSONArray ev = o.optJSONArray("events");
            if (ev != null && ev.length() > 0) {
                JSONObject e = ev.optJSONObject(ev.length() - 1);
                if (e != null) {
                    detail = e.optString("detail", detail);
                }
            }
            alert("拦截 " + (count - lastViol) + " 次写入", detail);
        }
        lastViol = count;
    }

    private void alert(String title, String text) {
        PendingIntent pi = PendingIntent.getActivity(this, 0,
                new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        Notification n = new Notification.Builder(this, CH_ALERT)
                .setContentTitle("AntiFormat · " + title)
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setSmallIcon(android.R.drawable.stat_sys_warning)
                .setContentIntent(pi)
                .setAutoCancel(true)
                .setVibrate(new long[]{0, 200, 120, 200})
                .build();
        try {
            nm.notify(ID_ALERT, n);
        } catch (Exception ignored) {
        }
    }
}
