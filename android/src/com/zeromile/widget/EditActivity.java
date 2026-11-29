package com.zeromile.widget;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.DatePickerDialog;
import android.app.TimePickerDialog;
import android.content.DialogInterface;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.DatePicker;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.TimePicker;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

/** 추가 · 고치기 · 지우기 · 완료 처리. 고칠 때는 원래 자료에 바뀐 칸만 덮어써서 사진 같은 다른 정보가 없어지지 않게 한다. */
public class EditActivity extends Activity {
  String kind;
  JSONObject old;
  LinearLayout box;
  TextView st;
  EditText title, date, endDate, start, end, place, owner, note, due, detail;
  Spinner tag, status, category;
  Button save;

  TextView label(String s) { TextView t = new TextView(this); t.setText(s); t.setTextSize(13); t.setPadding(0, 18, 0, 0); box.addView(t); return t; }

  EditText text(String lab, String val, int max) {
    label(lab);
    EditText e = new EditText(this);
    e.setSingleLine(true);
    e.setText(val);
    e.setFilters(new android.text.InputFilter[] {new android.text.InputFilter.LengthFilter(max)});
    box.addView(e);
    return e;
  }

  /** 누르면 달력(또는 시계)이 뜨는 칸. 길게 누르면 비운다. */
  EditText pick(String lab, String val, final boolean isDate) {
    label(lab + (isDate ? "" : " (비우면 종일)") + " · 길게 누르면 지움");
    final EditText e = new EditText(this);
    e.setInputType(InputType.TYPE_NULL);
    e.setFocusable(false);
    e.setText(val);
    e.setHint(isDate ? "날짜 고르기" : "시간 고르기");
    e.setOnClickListener(new View.OnClickListener() {
      @Override public void onClick(View v) {
        Calendar c = Calendar.getInstance();
        String cur = e.getText().toString();
        if (isDate) {
          if (Api.isDate(cur)) c.set(Integer.parseInt(cur.substring(0, 4)), Integer.parseInt(cur.substring(5, 7)) - 1, Integer.parseInt(cur.substring(8, 10)));
          new DatePickerDialog(EditActivity.this, new DatePickerDialog.OnDateSetListener() {
            @Override public void onDateSet(DatePicker d, int y, int m, int day) { e.setText(String.format(Locale.US, "%04d-%02d-%02d", y, m + 1, day)); }
          }, c.get(Calendar.YEAR), c.get(Calendar.MONTH), c.get(Calendar.DAY_OF_MONTH)).show();
        } else {
          int h = 9, mi = 0;
          if (cur.matches("\\d{1,2}:\\d{2}")) { h = Integer.parseInt(cur.split(":")[0]); mi = Integer.parseInt(cur.split(":")[1]); }
          new TimePickerDialog(EditActivity.this, new TimePickerDialog.OnTimeSetListener() {
            @Override public void onTimeSet(TimePicker t, int hh, int mm) { e.setText(String.format(Locale.US, "%02d:%02d", hh, mm)); }
          }, h, mi, true).show();
        }
      }
    });
    e.setOnLongClickListener(new View.OnLongClickListener() { @Override public boolean onLongClick(View v) { e.setText(""); return true; } });
    box.addView(e);
    return e;
  }

  Spinner spin(String lab, String[] opts, String val) {
    label(lab);
    List<String> l = new ArrayList<String>(Arrays.asList(opts));
    if (val != null && !val.isEmpty() && !l.contains(val)) l.add(0, val);   // 직접 넣은 구분도 잃지 않게
    Spinner s = new Spinner(this);
    ArrayAdapter<String> a = new ArrayAdapter<String>(this, android.R.layout.simple_spinner_item, l);
    a.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
    s.setAdapter(a);
    int i = l.indexOf(val);
    if (i >= 0) s.setSelection(i);
    box.addView(s);
    return s;
  }

  static String v(EditText e) { return e.getText().toString().trim(); }

  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    kind = getIntent().getStringExtra("kind");
    if (kind == null) kind = "schedule";
    try { String it = getIntent().getStringExtra("item"); if (it != null) old = new JSONObject(it); } catch (Exception e) { old = null; }
    final boolean sch = "schedule".equals(kind);
    int p = (int) (18 * getResources().getDisplayMetrics().density);
    box = new LinearLayout(this);
    box.setOrientation(LinearLayout.VERTICAL);
    box.setPadding(p, p * 2, p, p);

    TextView h = new TextView(this);
    h.setText(Api.name(kind) + (old == null ? " 추가" : " 고치기"));
    h.setTextSize(22);
    h.setTypeface(null, Typeface.BOLD);
    box.addView(h);

    JSONObject o = old == null ? new JSONObject() : old;
    title = text(sch ? "일정 이름" : "업무 이름", o.optString("title", ""), 80);
    if (sch) {
      date = pick("날짜", old == null ? Api.day(0) : o.optString("date", ""), true);
      String ed = Api.endOf(o);
      endDate = pick("끝나는 날 (하루면 비움)", old != null && ed.compareTo(o.optString("date", "")) > 0 ? ed : "", true);
      start = pick("시작", o.optString("start", ""), false);
      end = pick("종료", o.optString("end", ""), false);
      tag = spin("구분", Api.SCATS, old == null ? "기타" : o.optString("tag", "기타"));
      owner = text("담당", o.optString("owner", ""), 30);
      place = text("장소", o.optString("place", ""), 60);
      note = text("메모", o.optString("note", ""), 300);
    } else {
      status = spin("상태", Api.TSTAT, old == null ? "예정" : o.optString("status", "예정"));
      category = spin("분류", Api.TCATS, old == null ? "교육운영" : o.optString("category", "기타"));
      due = pick("기한", o.optString("due", ""), true);
      if ("tasks".equals(kind)) owner = text("담당", o.optString("owner", ""), 30);
      detail = text("내용", o.optString("detail", ""), 500);
    }

    st = new TextView(this);
    st.setTextSize(15);
    st.setPadding(0, p / 2, 0, p / 2);
    st.setText("personal".equals(kind) ? "내 개인업무로 저장됩니다." : "SAIL:41 을 쓰는 모두에게 보입니다.");
    box.addView(st);

    save = new Button(this);
    save.setText("저장");
    save.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { doSave(null); } });
    box.addView(save);

    if (old != null && !sch) {
      final boolean done = "완료".equals(old.optString("status", ""));
      Button d = new Button(this);
      d.setText(done ? "진행중으로 되돌리기" : "완료 처리");
      d.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { doSave(done ? "진행중" : "완료"); } });
      box.addView(d);
    }
    if (old != null) {
      Button del = new Button(this);
      del.setText("삭제");
      del.setTextColor(0xFFD92D20);
      del.setOnClickListener(new View.OnClickListener() {
        @Override public void onClick(View v) {
          new AlertDialog.Builder(EditActivity.this).setTitle("삭제").setMessage("「" + old.optString("title", "") + "」을(를) SAIL:41 에서 지울까요?" + ("personal".equals(kind) ? "" : "\n팀 모두의 화면에서 사라집니다."))
              .setPositiveButton("삭제", new DialogInterface.OnClickListener() { @Override public void onClick(DialogInterface di, int w) { doDelete(); } })
              .setNegativeButton("취소", null).show();
        }
      });
      box.addView(del);
    }
    Button cancel = new Button(this);
    cancel.setText("취소");
    cancel.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { finish(); } });
    box.addView(cancel);

    ScrollView sv = new ScrollView(this);
    sv.addView(box);
    setContentView(sv);
  }

  void doSave(String forceStatus) {
    try {
      if (v(title).isEmpty()) { st.setText("이름을 넣어 주세요."); return; }
      final JSONObject it = old == null ? new JSONObject() : new JSONObject(old.toString());
      if (old == null) { it.put("id", Api.uid()); it.put("created", Api.day(0)); it.put("files", new JSONArray()); }
      it.put("title", v(title));
      if ("schedule".equals(kind)) {
        String d = v(date), e = v(endDate), s = v(start), en = v(end), tg = String.valueOf(tag.getSelectedItem());
        if (!Api.isDate(d)) { st.setText("날짜를 골라 주세요."); return; }
        if (!Api.isDate(e)) e = d;
        if (e.compareTo(d) < 0) { st.setText("끝나는 날이 시작보다 빠릅니다."); return; }
        if (!s.isEmpty() && !en.isEmpty() && en.compareTo(s) < 0) { st.setText("종료 시간이 시작보다 빠릅니다."); return; }
        it.put("date", d); it.put("endDate", e); it.put("start", s); it.put("end", en);
        it.put("place", v(place)); it.put("owner", v(owner)); it.put("note", v(note));
        if (old == null || !tg.equals(old.optString("tag", "")) || it.optJSONArray("tags") == null) it.put("tags", new JSONArray().put(tg));
        it.put("tag", tg);
        if (old == null) { it.put("cancelled", false); it.put("cancelReason", ""); }
      } else {
        it.put("status", forceStatus != null ? forceStatus : String.valueOf(status.getSelectedItem()));
        it.put("category", String.valueOf(category.getSelectedItem()));
        it.put("due", Api.isDate(v(due)) ? v(due) : "");
        it.put("detail", v(detail));
        if ("tasks".equals(kind)) it.put("owner", v(owner)); else if (old == null) it.put("owner", "");
      }
      run(new Job() { @Override public void go(SharedPreferences sp) throws Exception { Api.save(sp, kind, it); } }, "저장하는 중…");
    } catch (Exception e) { st.setText("저장하지 못했습니다."); }
  }

  void doDelete() {
    final String id = old.optString("id", "");
    run(new Job() { @Override public void go(SharedPreferences sp) throws Exception { Api.delete(sp, kind, id); } }, "지우는 중…");
  }

  interface Job { void go(SharedPreferences sp) throws Exception; }

  void run(final Job job, String msg) {
    st.setText(msg);
    save.setEnabled(false);
    final SharedPreferences sp = Api.sp(this);
    new Thread(new Runnable() {
      @Override public void run() {
        try {
          job.go(sp);
          runOnUiThread(new Runnable() { @Override public void run() { TodayWidget.refreshAll(EditActivity.this); finish(); } });
        } catch (final Exception e) {
          runOnUiThread(new Runnable() { @Override public void run() { st.setText(Api.err(e)); save.setEnabled(true); } });
        }
      }
    }).start();
  }
}
