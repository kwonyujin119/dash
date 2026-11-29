package com.zeromile.widget;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** 설정 화면: SAIL:41 조회 PIN 을 이 폰에만 저장한다. 위젯이 그 PIN 으로 오늘 일정을 읽는다. */
public class MainActivity extends Activity {
  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    final SharedPreferences sp = getSharedPreferences("w", MODE_PRIVATE);
    int p = (int) (20 * getResources().getDisplayMetrics().density);
    LinearLayout box = new LinearLayout(this);
    box.setOrientation(LinearLayout.VERTICAL);
    box.setPadding(p, p * 2, p, p);

    TextView h = new TextView(this);
    h.setText("0mile 위젯");
    h.setTextSize(24);
    h.setTypeface(null, android.graphics.Typeface.BOLD);
    box.addView(h);

    TextView d = new TextView(this);
    d.setText("홈 화면 위젯에 SAIL:41 오늘 일정을 보여 줍니다.\n\n1. 아래에 SAIL:41 조회 PIN 을 넣고 저장\n2. 홈 화면 빈 곳을 길게 누르기 → 위젯 → 0mile 위젯\n\nPIN 은 이 폰 안에만 저장됩니다.");
    d.setTextSize(16);
    d.setPadding(0, p / 2, 0, p);
    box.addView(d);

    final EditText pin = new EditText(this);
    pin.setHint("SAIL:41 조회 PIN");
    pin.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
    pin.setText(sp.getString("pin", ""));
    box.addView(pin);

    final TextView st = new TextView(this);
    st.setTextSize(15);
    st.setPadding(0, p / 2, 0, p / 2);

    Button save = new Button(this);
    save.setText("저장하고 위젯 새로고침");
    save.setOnClickListener(new View.OnClickListener() {
      @Override public void onClick(View v) {
        sp.edit().putString("pin", pin.getText().toString().trim()).remove("text").apply();
        TodayWidget.refreshAll(MainActivity.this);
        st.setText("저장했습니다. 위젯이 곧 바뀝니다.");
      }
    });
    box.addView(save);
    box.addView(st);

    Button open = new Button(this);
    open.setText("0mile 열기");
    open.setOnClickListener(new View.OnClickListener() {
      @Override public void onClick(View v) {
        try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(TodayWidget.SITE))); } catch (Exception e) { st.setText("브라우저를 열지 못했습니다."); }
      }
    });
    box.addView(open);

    ScrollView sv = new ScrollView(this);
    sv.addView(box);
    setContentView(sv);
  }
}
