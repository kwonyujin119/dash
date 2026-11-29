package com.zeromile.widget;

import android.app.Activity;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** 설정 화면: 조회 PIN(일정표 · 주요업무)과 개인업무 번호 · 비밀번호를 이 폰에만 저장하고, 위젯 세 가지를 홈 화면에 올린다. */
public class MainActivity extends Activity {
  LinearLayout box;
  TextView st;

  EditText num(String hint, String val) {
    EditText e = new EditText(this);
    e.setHint(hint);
    e.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
    e.setText(val);
    box.addView(e);
    return e;
  }

  Button btn(String s, View.OnClickListener l) { Button b = new Button(this); b.setText(s); b.setOnClickListener(l); box.addView(b); return b; }

  void head(String s) { TextView t = new TextView(this); t.setText(s); t.setTextSize(17); t.setTypeface(null, Typeface.BOLD); t.setPadding(0, 36, 0, 8); box.addView(t); }

  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    final SharedPreferences sp = Api.sp(this);
    int p = (int) (20 * getResources().getDisplayMetrics().density);
    box = new LinearLayout(this);
    box.setOrientation(LinearLayout.VERTICAL);
    box.setPadding(p, p * 2, p, p);

    TextView h = new TextView(this);
    h.setText("0mile 위젯");
    h.setTextSize(24);
    h.setTypeface(null, Typeface.BOLD);
    box.addView(h);

    TextView d = new TextView(this);
    d.setText("홈 화면 위젯으로 SAIL:41 일정표 · 주요업무 · 개인업무를 보고, 추가 · 고치기 · 지우기를 합니다. 아래 번호들은 이 폰 안에만 저장됩니다.");
    d.setTextSize(15);
    d.setPadding(0, p / 2, 0, 0);
    box.addView(d);

    head("1. 접속 정보");
    final EditText pin = num("SAIL:41 조회 PIN (일정표 · 주요업무)", sp.getString("pin", ""));
    final EditText uid = num("개인업무 번호 4자리 (쓰는 경우만)", sp.getString("uid", ""));
    final EditText upin = num("개인업무 비밀번호 4자리", sp.getString("upin", ""));
    st = new TextView(this);
    st.setTextSize(15);
    st.setPadding(0, p / 2, 0, p / 2);
    btn("저장하고 위젯 새로고침", new View.OnClickListener() {
      @Override public void onClick(View v) {
        sp.edit().putString("pin", pin.getText().toString().trim()).putString("uid", uid.getText().toString().trim()).putString("upin", upin.getText().toString().trim())
            .remove("text_schedule").remove("text_tasks").remove("text_personal").apply();
        TodayWidget.refreshAll(MainActivity.this);
        st.setText("저장했습니다. 위젯이 곧 바뀝니다.");
      }
    });
    box.addView(st);

    head("2. 홈 화면에 위젯 추가");
    for (int i = 0; i < Api.KINDS.length; i++) {
      final Class<?> cls = TodayWidget.ALL[i];
      btn(Api.KNAMES[i] + " 위젯 추가", new View.OnClickListener() { @Override public void onClick(View v) { pinWidget(cls); } });
    }

    btn("스케줄러 위젯 추가 (주간 시간표)", new View.OnClickListener() { @Override public void onClick(View v) { pinWidget(WeekWidget.class); } });

    head("3. 바로 열기");
    for (int i = 0; i < Api.KINDS.length; i++) {
      final String kind = Api.KINDS[i];
      btn(Api.KNAMES[i] + " 목록 (추가 · 고치기 · 지우기)", new View.OnClickListener() {
        @Override public void onClick(View v) { startActivity(new Intent(MainActivity.this, ListActivity.class).putExtra("kind", kind)); }
      });
    }
    btn("0mile 열기", new View.OnClickListener() {
      @Override public void onClick(View v) {
        try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(Api.SITE))); } catch (Exception e) { st.setText("브라우저를 열지 못했습니다."); }
      }
    });

    ScrollView sv = new ScrollView(this);
    sv.addView(box);
    setContentView(sv);
  }

  /** 위젯 목록에서 찾지 않아도 되게: 홈 화면이 "위젯을 추가할까요?" 창을 바로 띄운다 (안드로이드 8 이상). */
  void pinWidget(Class<?> cls) {
    try {
      AppWidgetManager m = AppWidgetManager.getInstance(this);
      Class<?> c = AppWidgetManager.class;
      boolean ok = (Boolean) c.getMethod("isRequestPinAppWidgetSupported").invoke(m);
      if (!ok) { st.setText("이 홈 화면은 바로 추가를 지원하지 않습니다. 홈 화면 빈 곳을 길게 눌러 위젯 목록에서 0mile 을 찾아 주세요."); return; }
      c.getMethod("requestPinAppWidget", ComponentName.class, Bundle.class, PendingIntent.class).invoke(m, new ComponentName(this, cls), null, null);
      st.setText("추가 창이 뜨면 「추가」를 눌러 주세요.");
    } catch (Exception e) { st.setText("추가하지 못했습니다: " + e); }
  }
}
