package com.zeromile.widget;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.text.TextPaint;
import android.text.TextUtils;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

/** 홈 화면 위젯(스케줄러): 이번 주 일정표를 시간표 그림으로 보여 준다. 좁게 놓으면 오늘부터 사흘만 그린다. */
public class WeekWidget extends AppWidgetProvider {
  static final int H0 = 8, H1 = 19;   // 그리는 시간대
  // SAIL:41 의 구분 색(어두운 화면용)과 같다: 주요업무 · ICTC · 지휘역량팀 · 시민체험팀 · 사고자 · 교육 · 평가 · 회의 · 방문 · 출장 · 기타
  static final int[] COLORS = {0xFFF2CD55, 0xFF7FA6FF, 0xFFA5B4FC, 0xFF4FD1C5, 0xFFF08A8A, 0xFF38C4E0, 0xFFFF6B76, 0xFFA99BFF, 0xFF4CC38A, 0xFFFFB347, 0xFF9AA4B8};

  /** 일정의 색: 붙은 구분 가운데 순서가 가장 앞선 것. */
  static int colorOf(JSONObject x) {
    int best = 10;
    JSONArray tg = x.optJSONArray("tags");
    if (tg != null && tg.length() > 0) { for (int i = 0; i < tg.length(); i++) best = Math.min(best, idx(tg.optString(i, ""))); }
    else best = idx(x.optString("tag", ""));
    return COLORS[best];
  }

  static int idx(String g) { for (int i = 0; i < Api.SCATS.length; i++) if (Api.SCATS[i].equals(g)) return i; return 10; }

  @Override public void onAppWidgetOptionsChanged(Context c, AppWidgetManager m, int id, Bundle o) { draw(c, cached(c), null); }

  @Override public void onReceive(final Context ctx, Intent in) {
    super.onReceive(ctx, in);
    String a = in == null ? null : in.getAction();
    if (!TodayWidget.REFRESH.equals(a) && !AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(a)) return;
    if (AppWidgetManager.getInstance(ctx).getAppWidgetIds(new ComponentName(ctx, WeekWidget.class)).length == 0) return;
    final SharedPreferences sp = Api.sp(ctx);
    draw(ctx, cached(ctx), null);   // 먼저 지난번 내용
    final BroadcastReceiver.PendingResult pr = goAsync();
    new Thread(new Runnable() {
      @Override public void run() {
        try {
          List<JSONObject> l = Api.list(sp, "schedule");
          JSONArray arr = new JSONArray();
          for (JSONObject x : l) arr.put(x);
          sp.edit().putString("json_schedule", arr.toString()).apply();
          draw(ctx, l, null);
        } catch (Exception e) {
          String m = String.valueOf(e.getMessage());
          draw(ctx, cached(ctx), m.contains("NO_") || m.contains("VIEW_PIN") ? Api.err(e) : "연결하지 못했습니다 · 새로고침을 눌러 보세요");
        } finally { pr.finish(); }
      }
    }).start();
  }

  static List<JSONObject> cached(Context c) {
    List<JSONObject> l = new ArrayList<JSONObject>();
    try { JSONArray a = new JSONArray(Api.sp(c).getString("json_schedule", "[]")); for (int i = 0; i < a.length(); i++) l.add(a.getJSONObject(i)); } catch (Exception e) { /* 비어 있음 */ }
    return l;
  }

  static void draw(Context c, List<JSONObject> rows, String note) {
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    int[] ids = m.getAppWidgetIds(new ComponentName(c, WeekWidget.class));
    if (ids == null) return;
    float den = c.getResources().getDisplayMetrics().density;
    boolean ready = !Api.sp(c).getString("pin", "").isEmpty();
    for (int id : ids) {
      Bundle o = m.getAppWidgetOptions(id);
      int wdp = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0), hdp = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0);
      if (wdp < 120) wdp = 320;
      if (hdp < 120) hdp = 260;
      float sc = Math.min(den, 2.5f);
      int w = Math.min(1800, (int) ((wdp - 24) * sc)), h = Math.min(1600, (int) ((hdp - 96) * sc));   // 여백 · 제목 줄 · 단추 줄을 뺀 그림 자리
      if (w < 200) w = 200;
      if (h < 140) h = 140;
      RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget_week);
      v.setTextViewText(R.id.title, "SAIL:41 스케줄러 · " + new SimpleDateFormat("M월", Locale.KOREAN).format(new java.util.Date()));
      try { v.setImageViewBitmap(R.id.grid, paint(rows, w, h, sc, wdp < 300 ? 3 : 7, ready ? note : "여기를 눌러 SAIL:41 조회 PIN 을 넣어 주세요")); } catch (Throwable t) { /* 그림을 못 만들면 빈 채로 둔다 */ }
      Intent list = ready ? new Intent(c, ListActivity.class).putExtra("kind", "schedule").setData(Uri.parse("zm://wlist")) : new Intent(c, MainActivity.class);
      Intent add = ready ? new Intent(c, EditActivity.class).putExtra("kind", "schedule").setData(Uri.parse("zm://wadd")) : new Intent(c, MainActivity.class);
      v.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(c, 41, new Intent(c, WeekWidget.class).setAction(TodayWidget.REFRESH), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
      v.setOnClickPendingIntent(R.id.grid, TodayWidget.act(c, 42, list));
      v.setOnClickPendingIntent(R.id.b1, TodayWidget.act(c, 43, add));
      v.setOnClickPendingIntent(R.id.b2, TodayWidget.act(c, 44, list));
      v.setOnClickPendingIntent(R.id.b3, PendingIntent.getActivity(c, 45, new Intent(Intent.ACTION_VIEW, Uri.parse(Api.SITE + "?go=schedule")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
      m.updateAppWidget(id, v);
    }
  }

  static int mins(String s) { try { String[] p = s.split(":"); return Integer.parseInt(p[0]) * 60 + Integer.parseInt(p[1]); } catch (Exception e) { return -1; } }

  static String fit(String s, TextPaint p, float w) { return TextUtils.ellipsize(s, p, Math.max(1, w), TextUtils.TruncateAt.END).toString(); }

  /** 시간표 그림. days = 7 이면 이번 주(월~일), 3 이면 오늘부터 사흘. */
  static Bitmap paint(List<JSONObject> rows, int w, int h, float sc, int days, String note) {
    Bitmap bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
    Canvas cv = new Canvas(bmp);
    Paint line = new Paint(Paint.ANTI_ALIAS_FLAG), fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    TextPaint tx = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    SimpleDateFormat ymd = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
    Calendar cal = Calendar.getInstance();
    String today = ymd.format(cal.getTime());
    if (days == 7) { int back = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7; cal.add(Calendar.DAY_OF_MONTH, -back); }
    String[] key = new String[days], lab = new String[days];
    String[] wd = {"일", "월", "화", "수", "목", "금", "토"};
    for (int i = 0; i < days; i++) { key[i] = ymd.format(cal.getTime()); lab[i] = wd[cal.get(Calendar.DAY_OF_WEEK) - 1] + " " + cal.get(Calendar.DAY_OF_MONTH); cal.add(Calendar.DAY_OF_MONTH, 1); }

    float gut = 30 * sc, head = 22 * sc, chip = 15 * sc, colW = (w - gut) / days;
    // 날마다: 종일 일정과 시간 일정으로 나눈다
    List<List<JSONObject>> allDay = new ArrayList<List<JSONObject>>(), timed = new ArrayList<List<JSONObject>>();
    int maxAll = 0;
    for (int i = 0; i < days; i++) {
      List<JSONObject> a = new ArrayList<JSONObject>(), t = new ArrayList<JSONObject>();
      for (JSONObject x : rows) {
        String d = x.optString("date", ""), e = Api.endOf(x);
        if (!Api.isDate(d) || key[i].compareTo(d) < 0 || key[i].compareTo(e) > 0) continue;
        if (e.compareTo(d) > 0 || mins(x.optString("start", "")) < 0) a.add(x); else t.add(x);
      }
      Api.sort("schedule", t);
      allDay.add(a); timed.add(t);
      maxAll = Math.max(maxAll, a.size());
    }
    int allRows = Math.min(maxAll, 3);
    float top = head + (allRows > 0 ? allRows * (chip + 2 * sc) + 4 * sc : 0), hourH = (h - top - 2 * sc) / (H1 - H0);

    // 바탕 줄
    line.setColor(0x33FFFFFF); line.setStrokeWidth(Math.max(1, sc * 0.5f));
    tx.setColor(0xFF9AA6BD); tx.setTextSize(9.5f * sc);
    for (int hr = H0; hr <= H1; hr++) {
      float y = top + (hr - H0) * hourH;
      cv.drawLine(gut, y, w, y, line);
      if (hr < H1 && hourH > 11 * sc || hr % 2 == 0 && hr < H1) cv.drawText(String.format(Locale.US, "%02d", hr), 4 * sc, y + 10 * sc, tx);
    }
    for (int i = 0; i < days; i++) {
      float x = gut + i * colW;
      boolean td = key[i].equals(today);
      if (td) { fill.setColor(0x222E6BFF); cv.drawRect(x, 0, x + colW, h, fill); }
      cv.drawLine(x, head, x, h, line);
      tx.setTextSize(11.5f * sc); tx.setColor(td ? 0xFF9DB8FF : 0xFFE6EAF2); tx.setTypeface(td ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
      String s = fit(lab[i], tx, colW - 4 * sc);
      cv.drawText(s, x + (colW - tx.measureText(s)) / 2, 15 * sc, tx);
    }
    tx.setTypeface(Typeface.DEFAULT);

    // 종일 일정
    for (int i = 0; i < days; i++) {
      List<JSONObject> a = allDay.get(i);
      float x = gut + i * colW;
      for (int k = 0; k < a.size() && k < allRows; k++) {
        JSONObject e = a.get(k);
        float y = head + k * (chip + 2 * sc);
        boolean more = k == allRows - 1 && a.size() > allRows;
        fill.setColor(more ? 0x55FFFFFF : (colorOf(e) & 0x00FFFFFF) | 0xCC000000);
        cv.drawRoundRect(new RectF(x + 2 * sc, y, x + colW - 2 * sc, y + chip), 4 * sc, 4 * sc, fill);
        tx.setColor(more ? 0xFFFFFFFF : 0xFF10151F); tx.setTextSize(9.5f * sc);
        cv.drawText(fit(more ? "+" + (a.size() - allRows + 1) + "건" : (e.optBoolean("cancelled") ? "(취소) " : "") + e.optString("title", ""), tx, colW - 9 * sc), x + 5 * sc, y + 11 * sc, tx);
      }
    }
    // 시간 일정: 겹치면 칸을 나눈다
    for (int i = 0; i < days; i++) {
      List<JSONObject> t = timed.get(i);
      int n = t.size();
      int[] s = new int[n], e = new int[n], lane = new int[n];
      List<Integer> ends = new ArrayList<Integer>();
      for (int k = 0; k < n; k++) {
        s[k] = Math.max(H0 * 60, mins(t.get(k).optString("start", "")));
        int en = mins(t.get(k).optString("end", ""));
        e[k] = Math.min(H1 * 60, en > s[k] ? en : s[k] + 60);
        if (e[k] <= s[k]) { lane[k] = -1; continue; }   // 그리는 시간대 밖
        int L = -1;
        for (int j = 0; j < ends.size(); j++) if (ends.get(j) <= s[k]) { L = j; break; }
        if (L < 0) { ends.add(e[k]); L = ends.size() - 1; } else ends.set(L, e[k]);
        lane[k] = L;
      }
      int lanes = Math.max(1, ends.size());
      float x0 = gut + i * colW + 2 * sc, lw = (colW - 4 * sc) / lanes;
      for (int k = 0; k < n; k++) {
        if (lane[k] < 0) continue;
        JSONObject ev = t.get(k);
        float y1 = top + (s[k] - H0 * 60) / 60f * hourH + sc, y2 = top + (e[k] - H0 * 60) / 60f * hourH - sc, x1 = x0 + lane[k] * lw;
        int col = colorOf(ev);
        fill.setColor(ev.optBoolean("cancelled") ? 0x66808A9C : (col & 0x00FFFFFF) | 0xDD000000);
        cv.drawRoundRect(new RectF(x1, y1, x1 + lw - sc, y2), 5 * sc, 5 * sc, fill);
        boolean off = ev.optBoolean("cancelled");
        tx.setColor(off ? 0xFFFFFFFF : 0xFF10151F); tx.setTextSize(9.5f * sc); tx.setTypeface(Typeface.DEFAULT_BOLD);
        float tw = lw - 7 * sc;
        if (tw > 8 * sc && y2 - y1 > 11 * sc) {
          cv.drawText(fit(ev.optString("title", ""), tx, tw), x1 + 3 * sc, y1 + 10.5f * sc, tx);
          tx.setTypeface(Typeface.DEFAULT);
          if (y2 - y1 > 24 * sc) { tx.setColor(off ? 0xCCFFFFFF : 0xCC10151F); tx.setTextSize(8.5f * sc); cv.drawText(fit(ev.optString("start", ""), tx, tw), x1 + 3 * sc, y1 + 21 * sc, tx); }
        }
      }
    }
    // 지금 시각 줄
    Calendar now = Calendar.getInstance();
    int nm = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE);
    for (int i = 0; i < days; i++) if (key[i].equals(today) && nm >= H0 * 60 && nm <= H1 * 60) {
      float y = top + (nm - H0 * 60) / 60f * hourH, x = gut + i * colW;
      fill.setColor(0xFFE5484D); cv.drawRect(x, y - sc, x + colW, y + sc, fill); cv.drawCircle(x, y, 3 * sc, fill);
    }
    if (note != null && !note.isEmpty()) {
      fill.setColor(0xDD141A26); cv.drawRoundRect(new RectF(8 * sc, h - 30 * sc, w - 8 * sc, h - 6 * sc), 8 * sc, 8 * sc, fill);
      tx.setColor(0xFFFFD27A); tx.setTextSize(11 * sc); cv.drawText(fit(note, tx, w - 32 * sc), 16 * sc, h - 13 * sc, tx);
    }
    return bmp;
  }
}
