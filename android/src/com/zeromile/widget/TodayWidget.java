package com.zeromile.widget;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** 홈 화면 위젯: SAIL:41 일정표에서 오늘(과 내일) 일정을 읽어 보여 준다. 읽기만 한다. */
public class TodayWidget extends AppWidgetProvider {
  static final String SITE = "https://kwonyujin119.github.io/dash/";
  static final String CONFIG = "https://kwonyujin119.github.io/test2/config.js";
  static final String REFRESH = "com.zeromile.widget.REFRESH";

  static void refreshAll(Context c) { c.sendBroadcast(new Intent(c, TodayWidget.class).setAction(REFRESH)); }

  @Override public void onReceive(final Context ctx, Intent in) {
    super.onReceive(ctx, in);
    String a = in == null ? null : in.getAction();
    if (!REFRESH.equals(a) && !AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(a)) return;
    final SharedPreferences sp = ctx.getSharedPreferences("w", Context.MODE_PRIVATE);
    render(ctx, sp.getString("text", ctx.getString(R.string.loading)));   // 먼저 지난번 내용을 보여 준다
    final BroadcastReceiver.PendingResult pr = goAsync();
    new Thread(new Runnable() {
      @Override public void run() {
        try {
          String t = load(sp);
          sp.edit().putString("text", t).apply();
          render(ctx, t);
        } catch (Exception e) {
          String old = sp.getString("text", "");
          render(ctx, (old.isEmpty() ? "" : old + "\n") + "(연결하지 못했습니다 · 새로고침을 눌러 보세요)");
        } finally { pr.finish(); }
      }
    }).start();
  }

  static PendingIntent view(Context c, int code, String url) {
    return PendingIntent.getActivity(c, code, new Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }

  static void render(Context c, String body) {
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    int[] ids = m.getAppWidgetIds(new ComponentName(c, TodayWidget.class));
    if (ids == null || ids.length == 0) return;
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget);
    v.setTextViewText(R.id.title, "SAIL:41 · " + new SimpleDateFormat("M. d. (E)", Locale.KOREAN).format(new Date()));
    v.setTextViewText(R.id.body, body);
    v.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(c, 1, new Intent(c, TodayWidget.class).setAction(REFRESH), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    boolean noPin = c.getSharedPreferences("w", Context.MODE_PRIVATE).getString("pin", "").isEmpty();
    v.setOnClickPendingIntent(R.id.body, noPin
        ? PendingIntent.getActivity(c, 2, new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE)
        : view(c, 3, SITE));
    v.setOnClickPendingIntent(R.id.b1, view(c, 4, SITE + "?go=schedule"));
    v.setOnClickPendingIntent(R.id.b2, view(c, 5, SITE + "?go=tasks"));
    v.setOnClickPendingIntent(R.id.b3, view(c, 6, SITE + "?go=personal"));
    v.setOnClickPendingIntent(R.id.b4, view(c, 7, SITE + "?go=chat"));
    m.updateAppWidget(ids, v);
  }

  static String http(String url, String key, String body) throws Exception {
    HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
    h.setConnectTimeout(6000);
    h.setReadTimeout(7000);
    h.setUseCaches(false);
    if (body != null) {
      h.setRequestMethod("POST");
      h.setDoOutput(true);
      h.setRequestProperty("Content-Type", "application/json");
      h.setRequestProperty("apikey", key);
      h.setRequestProperty("Authorization", "Bearer " + key);
      OutputStream o = h.getOutputStream();
      o.write(body.getBytes("UTF-8"));
      o.close();
    }
    int code = h.getResponseCode();
    InputStream in = code >= 400 ? h.getErrorStream() : h.getInputStream();
    ByteArrayOutputStream b = new ByteArrayOutputStream();
    if (in != null) { byte[] buf = new byte[8192]; int n; while ((n = in.read(buf)) > 0) { b.write(buf, 0, n); if (b.size() > 4000000) break; } in.close(); }
    String s = b.toString("UTF-8");
    if (code >= 400) throw new java.io.IOException("HTTP " + code + " " + s);
    return s;
  }

  static String one(String src, String name) {
    Matcher m = Pattern.compile(name + "\\s*:\\s*[\"']([^\"']+)[\"']").matcher(src);
    return m.find() ? m.group(1) : "";
  }

  static String day(int add) {
    Calendar c = Calendar.getInstance();
    c.add(Calendar.DAY_OF_MONTH, add);
    return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(c.getTime());
  }

  static String line(JSONObject x) {
    String s = x.optString("start", ""), o = x.optString("owner", "");
    return (s.isEmpty() ? "종일" : s) + "  " + (x.optBoolean("cancelled") ? "(취소) " : "") + x.optString("title", "제목 없음") + (o.isEmpty() ? "" : " · " + o);
  }

  static String load(SharedPreferences sp) throws Exception {
    String pin = sp.getString("pin", "");
    if (pin.isEmpty()) return "여기를 눌러 SAIL:41 조회 PIN 을 넣어 주세요.";
    String url = sp.getString("url", ""), key = sp.getString("key", "");
    if (url.isEmpty() || key.isEmpty() || System.currentTimeMillis() - sp.getLong("cfgAt", 0) > 86400000L) {   // 접속 정보는 SAIL:41 사이트에서 하루에 한 번 읽는다
      String js = http(CONFIG + "?t=" + System.currentTimeMillis(), null, null);
      String u = one(js, "supabaseUrl"), k = one(js, "supabaseAnonKey");
      if (!u.startsWith("https://") || k.isEmpty()) { if (url.isEmpty()) throw new java.io.IOException("config"); }
      else { url = u; key = k; sp.edit().putString("url", u).putString("key", k).putLong("cfgAt", System.currentTimeMillis()).apply(); }
    }
    JSONObject q = new JSONObject();
    q.put("p_pin", pin);
    q.put("p_kind", "schedule");
    q.put("p_board", "main");
    String res;
    try { res = http(url + "/rest/v1/rpc/ictc_list", key, q.toString()); }
    catch (java.io.IOException e) { if (String.valueOf(e.getMessage()).contains("VIEW_PIN")) return "조회 PIN 이 맞지 않습니다. 여기를 눌러 0mile 을 열거나, 0mile 위젯 앱에서 PIN 을 다시 넣어 주세요."; throw e; }
    JSONArray rows = new JSONArray(res);
    String today = day(0), tomorrow = day(1);
    List<String> a = new ArrayList<String>(), b = new ArrayList<String>();
    for (int i = 0; i < rows.length(); i++) {
      JSONObject x = rows.getJSONObject(i).optJSONObject("data");
      if (x == null) continue;
      String d = x.optString("date", ""), e = x.optString("endDate", "");
      if (d.length() != 10) continue;
      if (e.length() != 10 || e.compareTo(d) < 0) e = d;
      if (d.compareTo(today) <= 0 && today.compareTo(e) <= 0) a.add(line(x));
      else if (d.compareTo(tomorrow) <= 0 && tomorrow.compareTo(e) <= 0) b.add(line(x));
    }
    Collections.sort(a);
    Collections.sort(b);
    StringBuilder s = new StringBuilder();
    if (a.isEmpty()) s.append("오늘 일정이 없습니다");
    for (int i = 0; i < a.size() && i < 8; i++) s.append(i > 0 ? "\n" : "").append(a.get(i));
    if (a.size() > 8) s.append("\n외 ").append(a.size() - 8).append("건");
    if (!b.isEmpty()) {
      s.append("\n\n내일");
      for (int i = 0; i < b.size() && i < 4; i++) s.append("\n").append(b.get(i));
      if (b.size() > 4) s.append("\n외 ").append(b.size() - 4).append("건");
    }
    return s.toString();
  }
}
