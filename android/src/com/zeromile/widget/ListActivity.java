package com.zeromile.widget;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONObject;

import java.util.List;

/** 목록 화면: 줄을 누르면 고치기 · 지우기 창이 열린다. */
public class ListActivity extends Activity {
  String kind;
  LinearLayout rows;
  TextView st;
  int dp;

  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    kind = getIntent().getStringExtra("kind");
    if (kind == null) kind = "schedule";
    dp = (int) getResources().getDisplayMetrics().density;
    int p = 16 * dp;
    LinearLayout box = new LinearLayout(this);
    box.setOrientation(LinearLayout.VERTICAL);
    box.setPadding(p, p * 2, p, p);

    TextView h = new TextView(this);
    h.setText("SAIL:41 " + Api.name(kind));
    h.setTextSize(22);
    h.setTypeface(null, Typeface.BOLD);
    box.addView(h);

    LinearLayout bar = new LinearLayout(this);
    bar.setPadding(0, p / 2, 0, p / 2);
    Button add = new Button(this);
    add.setText("schedule".equals(kind) ? "+ 일정 추가" : "+ 업무 추가");
    add.setOnClickListener(new View.OnClickListener() {
      @Override public void onClick(View v) { startActivity(new Intent(ListActivity.this, EditActivity.class).putExtra("kind", kind)); }
    });
    bar.addView(add);
    Button re = new Button(this);
    re.setText("새로고침");
    re.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { load(); } });
    bar.addView(re);
    box.addView(bar);

    st = new TextView(this);
    st.setTextSize(15);
    box.addView(st);

    rows = new LinearLayout(this);
    rows.setOrientation(LinearLayout.VERTICAL);
    box.addView(rows);

    ScrollView sv = new ScrollView(this);
    sv.addView(box);
    setContentView(sv);
  }

  @Override protected void onResume() { super.onResume(); load(); }

  void load() {
    st.setText("불러오는 중…");
    final SharedPreferences sp = Api.sp(this);
    new Thread(new Runnable() {
      @Override public void run() {
        try {
          final List<JSONObject> l = Api.list(sp, kind);
          Api.sort(kind, l);
          runOnUiThread(new Runnable() { @Override public void run() { show(l); } });
        } catch (final Exception e) {
          runOnUiThread(new Runnable() { @Override public void run() { st.setText(Api.err(e)); } });
        }
      }
    }).start();
  }

  void show(List<JSONObject> l) {
    rows.removeAllViews();
    String today = Api.day(0), from = Api.day(-7);
    int n = 0;
    for (final JSONObject x : l) {
      String top, sub;
      if ("schedule".equals(kind)) {
        String d = x.optString("date", ""), e = Api.endOf(x);
        if (!Api.isDate(d) || e.compareTo(from) < 0) continue;   // 일주일보다 오래된 일정은 줄인다
        top = Api.shortDate(d) + (e.compareTo(d) > 0 ? " ~ " + Api.shortDate(e) : "") + (d.equals(today) ? "  · 오늘" : "");
        sub = Api.scheduleLine(x) + (x.optString("place", "").isEmpty() ? "" : "\n" + x.optString("place", ""));
      } else {
        String due = x.optString("due", ""), dd = Api.dday(x, today);
        top = x.optString("status", "") + (dd.isEmpty() ? "" : " · " + dd) + (Api.isDate(due) ? "  (기한 " + due + ")" : "");
        sub = x.optString("title", "제목 없음") + (x.optString("owner", "").isEmpty() ? "" : " · " + x.optString("owner", ""));
      }
      TextView t = new TextView(this);
      t.setText(top + "\n" + sub);
      t.setTextSize(16);
      t.setLineSpacing(4 * dp, 1f);
      t.setPadding(14 * dp, 12 * dp, 14 * dp, 12 * dp);
      t.setBackgroundColor(n % 2 == 0 ? 0xFFF2F4F8 : 0xFFFFFFFF);
      t.setTextColor("완료".equals(x.optString("status", "")) ? 0xFF8A93A5 : 0xFF1B2230);
      t.setOnClickListener(new View.OnClickListener() {
        @Override public void onClick(View v) { startActivity(new Intent(ListActivity.this, EditActivity.class).putExtra("kind", kind).putExtra("item", x.toString())); }
      });
      rows.addView(t);
      n++;
    }
    st.setText(n == 0 ? "항목이 없습니다. 위의 추가 단추로 넣어 보세요." : n + "건 · 줄을 누르면 고치거나 지울 수 있습니다");
  }
}
