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

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** 홈 화면 위젯(일정표). 주요업무 · 개인업무 위젯은 이 클래스를 물려받아 종류만 바꾼다. */
public class TodayWidget extends AppWidgetProvider {
  static final String REFRESH = "com.zeromile.widget.REFRESH";
  static final Class<?>[] ALL = {TodayWidget.class, TasksWidget.class, PersonalWidget.class};

  String kind() { return "schedule"; }

  static void refreshAll(Context c) { for (Class<?> k : ALL) c.sendBroadcast(new Intent(c, k).setAction(REFRESH)); c.sendBroadcast(new Intent(c, WeekWidget.class).setAction(REFRESH)); }

  @Override public void onReceive(final Context ctx, Intent in) {
    super.onReceive(ctx, in);
    String a = in == null ? null : in.getAction();
    if (!REFRESH.equals(a) && !AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(a)) return;
    final String kind = kind();
    final Class<?> me = getClass();
    final SharedPreferences sp = Api.sp(ctx);
    if (AppWidgetManager.getInstance(ctx).getAppWidgetIds(new ComponentName(ctx, me)).length == 0) return;
    render(ctx, me, kind, sp.getString("text_" + kind, ctx.getString(R.string.loading)));   // 먼저 지난번 내용을 보여 준다
    final BroadcastReceiver.PendingResult pr = goAsync();
    new Thread(new Runnable() {
      @Override public void run() {
        try {
          String t = Api.summary(kind, Api.list(sp, kind));
          sp.edit().putString("text_" + kind, t).apply();
          render(ctx, me, kind, t);
        } catch (Exception e) {
          String m = String.valueOf(e.getMessage());
          if (m.contains("NO_") || m.contains("VIEW_PIN") || m.contains("USER_")) render(ctx, me, kind, Api.err(e) + "\n(여기를 누르면 설정이 열립니다)");
          else { String old = sp.getString("text_" + kind, ""); render(ctx, me, kind, (old.isEmpty() ? "" : old + "\n") + "(연결하지 못했습니다 · 새로고침을 눌러 보세요)"); }
        } finally { pr.finish(); }
      }
    }).start();
  }

  static PendingIntent act(Context c, int code, Intent i) {
    return PendingIntent.getActivity(c, code, i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }

  static void render(Context c, Class<?> cls, String kind, String body) {
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    int[] ids = m.getAppWidgetIds(new ComponentName(c, cls));
    if (ids == null || ids.length == 0) return;
    int k = Api.idx(kind) * 10;
    SharedPreferences sp = Api.sp(c);
    boolean ready = "personal".equals(kind) ? !sp.getString("uid", "").isEmpty() : !sp.getString("pin", "").isEmpty();
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget);
    v.setTextViewText(R.id.title, Api.name(kind) + " · " + new SimpleDateFormat("M. d. (E)", Locale.KOREAN).format(new Date()));
    v.setTextViewText(R.id.body, body);
    v.setTextViewText(R.id.b1, "schedule".equals(kind) ? "+ 일정 추가" : "+ 업무 추가");
    v.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(c, k + 1, new Intent(c, cls).setAction(REFRESH), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    Intent list = ready ? new Intent(c, ListActivity.class).putExtra("kind", kind).setData(Uri.parse("zm://list/" + kind)) : new Intent(c, MainActivity.class);
    Intent add = ready ? new Intent(c, EditActivity.class).putExtra("kind", kind).setData(Uri.parse("zm://add/" + kind)) : new Intent(c, MainActivity.class);
    v.setOnClickPendingIntent(R.id.body, act(c, k + 2, list));
    v.setOnClickPendingIntent(R.id.b1, act(c, k + 3, add));
    v.setOnClickPendingIntent(R.id.b2, act(c, k + 4, list));
    v.setOnClickPendingIntent(R.id.b3, PendingIntent.getActivity(c, k + 5, new Intent(Intent.ACTION_VIEW, Uri.parse(Api.SITE + "?go=" + kind)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    m.updateAppWidget(ids, v);
  }
}
