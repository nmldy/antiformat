package com.garnet.antiformat;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStreamReader;
import java.security.MessageDigest;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {

    private static final String CLI = "sh /data/adb/modules/antiformat/bin/antiformat ";
    private final ExecutorService pool = Executors.newSingleThreadExecutor();
    private WebView web;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);

        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        }

        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setAllowContentAccess(false);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setDisplayZoomControls(false);
        web.setVerticalScrollBarEnabled(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.setBackgroundColor(0xFF0B0F14);
        web.setWebViewClient(new WebViewClient());
        web.addJavascriptInterface(new Bridge(), "AF");

        setContentView(web);
        web.loadUrl("file:///android_asset/index.html");
        web.post(new Runnable() {
            @Override
            public void run() {
                applyImmersive();
            }
        });

        startMonitor();
    }

    private void applyImmersive() {
        try {
            Window w = getWindow();
            w.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
            w.setStatusBarColor(0x00000000);
            View decor = w.getDecorView();
            if (Build.VERSION.SDK_INT >= 30) {
                w.setDecorFitsSystemWindows(false);
                WindowInsetsController c = decor.getWindowInsetsController();
                if (c != null) {
                    c.hide(WindowInsets.Type.statusBars());
                    c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                }
            } else {
                decor.setSystemUiVisibility(View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_FULLSCREEN);
            }
        } catch (Throwable ignored) {
        }
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            applyImmersive();
        }
    }

    private void startMonitor() {
        try {
            startForegroundService(new Intent(this, MonitorService.class));
        } catch (Exception ignored) {
        }
    }

    private String readAll(File f) throws Exception {
        FileInputStream in = new FileInputStream(f);
        ByteArrayOutputStream bo = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            bo.write(buf, 0, n);
        }
        in.close();
        return bo.toString("UTF-8");
    }

    private static String sha256Hex(String s) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] d = md.digest(s.getBytes("UTF-8"));
            StringBuilder sb = new StringBuilder();
            for (byte x : d) {
                String h = Integer.toHexString(x & 0xff);
                if (h.length() == 1) sb.append('0');
                sb.append(h);
            }
            return sb.toString();
        } catch (Exception e) {
            return "";
        }
    }

    private String execSuRaw(String cmd) {
        try {
            Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
            StringBuilder sb = new StringBuilder();
            String l;
            while ((l = r.readLine()) != null) {
                sb.append(l);
            }
            p.waitFor();
            return sb.toString().trim();
        } catch (Exception e) {
            return "";
        }
    }

    /** 密钥只存在 /data/adb（root 私有），这里通过 su 读一次并缓存 */
    private String getSecret() {
        SharedPreferences sp = getSharedPreferences("af", MODE_PRIVATE);
        String s = sp.getString("secret", null);
        if (s != null && s.length() >= 32) {
            return s;
        }
        String k = execSuRaw("cat /data/adb/antiformat/secret");
        if (k != null && k.length() >= 32) {
            sp.edit().putString("secret", k).apply();
            return k;
        }
        return null;
    }

    private String readStatus() {
        try {
            File dir = getExternalFilesDir(null);
            if (dir == null) {
                return "{\"error\":\"nostatus\",\"age\":-1,\"sig_state\":\"unknown\"}";
            }
            File f = new File(dir, "status.json");
            if (!f.exists()) {
                return "{\"error\":\"nostatus\",\"age\":-1,\"sig_state\":\"unknown\"}";
            }
            String text = readAll(f);
            JSONObject o = new JSONObject(text);
            o.put("age", System.currentTimeMillis() / 1000 - f.lastModified() / 1000);

            String sigState = "unknown";
            try {
                File sf = new File(dir, "status.sig");
                if (sf.exists()) {
                    String sig = readAll(sf).trim();
                    String key = getSecret();
                    if (key != null && sig.length() > 0) {
                        sigState = sha256Hex(key + text).equalsIgnoreCase(sig) ? "ok" : "bad";
                    }
                }
            } catch (Exception ignored) {
            }
            o.put("sig_state", sigState);
            return o.toString();
        } catch (Exception e) {
            String m = e.getMessage() == null ? "读取失败" : e.getMessage();
            return "{\"error\":\"" + m.replace("\"", "'") + "\",\"age\":-1,\"sig_state\":\"unknown\"}";
        }
    }

    private String runSu(String args) {
        try {
            Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", CLI + args});
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
            StringBuilder sb = new StringBuilder();
            String l;
            while ((l = r.readLine()) != null) {
                sb.append(l).append('\n');
            }
            p.waitFor();
            String out = sb.toString().trim();
            return out.isEmpty() ? "已完成" : out;
        } catch (Exception e) {
            return "ERR: " + (e.getMessage() == null ? "无法执行" : e.getMessage());
        }
    }

    private class Bridge {

        @JavascriptInterface
        public String status() {
            return readStatus();
        }

        @JavascriptInterface
        public void run(final String cmd) {
            if (!cmd.equals("start") && !cmd.equals("stop") && !cmd.equals("lock")
                    && !cmd.equals("unlock") && !cmd.equals("sentinel_on")
                    && !cmd.equals("sentinel_off")) {
                return;
            }
            pool.execute(new Runnable() {
                @Override
                public void run() {
                    String c = cmd;
                    if (cmd.equals("sentinel_on")) c = "sentinel on";
                    if (cmd.equals("sentinel_off")) c = "sentinel off";
                    final String out = runSu(c);
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            try {
                                web.evaluateJavascript("window.afResult&&window.afResult("
                                        + JSONObject.quote(out) + ")", null);
                            } catch (Exception ignored) {
                            }
                        }
                    });
                }
            });
        }
        @JavascriptInterface
        public String query(String cmd) {
            return runSu(cmd);
        }

        @JavascriptInterface
        public String appVersion() {
            try {
                return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            } catch (Exception e) {
                return "?";
            }
        }
        public void startService() {
            startMonitor();
        }
    }
}
