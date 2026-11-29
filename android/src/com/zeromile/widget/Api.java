package com.zeromile.widget;

import android.content.Context;
import android.content.SharedPreferences;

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
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** SAIL:41 서버와 주고받는 부분. 0mile 화면(웹)과 같은 함수 · 같은 자료 모양을 쓴다. */
final class Api {
  static final String SITE = "https://kwonyujin119.github.io/dash/";
  static final String CONFIG = "https://kwonyujin119.github.io/test2/config.js";
  static final String[] KINDS = {"schedule", "tasks", "personal"};
  static final String[] KNAMES = {"일정표", "주요업무", "개인업무"};
  static final String[] SCATS = {"주요업무", "ICTC", "지휘역량팀", "시민체험팀", "사고자", "교육", "평가", "회의", "방문", "출장", "기타"};
  static final String[] TCATS = {"ICTC", "지휘역량팀", "시민체험팀", "교육운영", "행정", "시설장비", "대외협력", "예산", "기타"};
  static final String[] TSTAT = {"예정", "진행중", "완료", "보류"};

  private Api() {}

  static SharedPreferences sp(Context c) { return c.getSharedPreferences("w", Context.MODE_PRIVATE); }

  static int idx(String kind) { for (int i = 0; i < KINDS.length; i++) if (KINDS[i].equals(kind)) return i; return 0; }

  static String name(String kind) { return KNAMES[idx(kind)]; }

  static String http(String url, String key, String body) throws Exception {
    HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
    h.setConnectTimeout(6000);
    h.setReadTimeout(8000);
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
    if (in != null) { byte[] buf = new byte[8192]; int n; while ((n = in.read(buf)) > 0) { b.write(buf, 0, n); if (b.size() > 6000000) break; } in.close(); }
    String s = b.toString("UTF-8");
    if (code >= 400) throw new java.io.IOException("HTTP " + code + " " + s);
    return s;
  }

  static String one(String src, String name) {
    Matcher m = Pattern.compile(name + "\\s*:\\s*[\"']([^\"']+)[\"']").matcher(src);
    return m.find() ? m.group(1) : "";
  }

  /** 접속 정보(주소 · 공개 키)는 SAIL:41 사이트의 config.js 에서 하루에 한 번 읽어 둔다. */
  static String[] cfg(SharedPreferences sp) throws Exception {
    String url = sp.getString("url", ""), key = sp.getString("key", "");
    if (url.isEmpty() || key.isEmpty() || System.currentTimeMillis() - sp.getLong("cfgAt", 0) > 86400000L) {
      try {
        String js = http(CONFIG + "?t=" + System.currentTimeMillis(), null, null);
        String u = one(js, "supabaseUrl"), k = one(js, "supabaseAnonKey");
        if (u.startsWith("https://") && !k.isEmpty()) { url = u; key = k; sp.edit().putString("url", u).putString("key", k).putLong("cfgAt", System.currentTimeMillis()).apply(); }
      } catch (Exception e) { if (url.isEmpty()) throw e; }
    }
    if (url.isEmpty() || key.isEmpty()) throw new java.io.IOException("config");
    return new String[] {url, key};
  }

  static String rpc(SharedPreferences sp, String fn, JSONObject body) throws Exception {
    String[] c = cfg(sp);
    return http(c[0] + "/rest/v1/rpc/" + fn, c[1], body.toString());
  }

  static void need(SharedPreferences sp, String kind) throws Exception {
    if ("personal".equals(kind)) { if (sp.getString("uid", "").isEmpty() || sp.getString("upin", "").isEmpty()) throw new java.io.IOException("NO_ME"); }
    else if (sp.getString("pin", "").isEmpty()) throw new java.io.IOException("NO_PIN");
  }

  static List<JSONObject> list(SharedPreferences sp, String kind) throws Exception {
    need(sp, kind);
    JSONObject q = new JSONObject();
    String res;
    if ("personal".equals(kind)) { q.put("p_id", sp.getString("uid", "")); q.put("p_pin", sp.getString("upin", "")); res = rpc(sp, "ictc_personal_list", q); }
    else { q.put("p_pin", sp.getString("pin", "")); q.put("p_kind", kind); q.put("p_board", "main"); res = rpc(sp, "ictc_list", q); }
    JSONArray rows = new JSONArray(res);
    List<JSONObject> out = new ArrayList<JSONObject>();
    for (int i = 0; i < rows.length(); i++) { JSONObject x = rows.getJSONObject(i).optJSONObject("data"); if (x != null && !x.optString("id", "").isEmpty()) out.add(x); }
    return out;
  }

  static void save(SharedPreferences sp, String kind, JSONObject item) throws Exception {
    need(sp, kind);
    JSONObject q = new JSONObject();
    if ("personal".equals(kind)) { q.put("p_id", sp.getString("uid", "")); q.put("p_pin", sp.getString("upin", "")); q.put("p_item", item); rpc(sp, "ictc_personal_save", q); }
    else { q.put("p_pin", sp.getString("pin", "")); q.put("p_kind", kind); q.put("p_item", item); q.put("p_board", "main"); rpc(sp, "ictc_save", q); }
  }

  static void delete(SharedPreferences sp, String kind, String id) throws Exception {
    need(sp, kind);
    JSONObject q = new JSONObject();
    if ("personal".equals(kind)) { q.put("p_id", sp.getString("uid", "")); q.put("p_pin", sp.getString("upin", "")); q.put("p_item_id", id); rpc(sp, "ictc_personal_delete", q); }
    else { q.put("p_pin", sp.getString("pin", "")); q.put("p_kind", kind); q.put("p_id", id); q.put("p_board", "main"); rpc(sp, "ictc_delete", q); }
  }

  static String err(Exception e) {
    String m = String.valueOf(e.getMessage());
    if (m.contains("NO_PIN")) return "0mile 위젯 앱에서 SAIL:41 조회 PIN 을 넣어 주세요.";
    if (m.contains("NO_ME")) return "0mile 위젯 앱에서 개인업무 번호와 비밀번호를 넣어 주세요.";
    if (m.contains("VIEW_PIN")) return "조회 PIN 이 맞지 않습니다. 0mile 위젯 앱에서 다시 넣어 주세요.";
    if (m.contains("USER_PIN") || m.contains("USER_NOT_FOUND")) return "개인업무 번호나 비밀번호가 맞지 않습니다.";
    if (m.contains("BOARD_NOT_FOUND")) return "SAIL:41 대시보드를 찾지 못했습니다.";
    return "연결하지 못했습니다. 인터넷을 확인하고 다시 해 보세요.";
  }

  static String uid() {
    String r = Long.toString((long) (Math.random() * 60466176L), 36);
    while (r.length() < 5) r = "0" + r;
    return Long.toString(System.currentTimeMillis(), 36) + r;
  }

  static String day(int add) {
    Calendar c = Calendar.getInstance();
    c.add(Calendar.DAY_OF_MONTH, add);
    return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(c.getTime());
  }

  static boolean isDate(String s) { return s != null && s.matches("\\d{4}-\\d{2}-\\d{2}"); }

  static String shortDate(String d) {
    try { return new SimpleDateFormat("M. d. (E)", Locale.KOREAN).format(new SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(d)); } catch (Exception e) { return d; }
  }

  static long dnum(String d) {
    try { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(d).getTime() / 86400000L; } catch (Exception e) { return 0; }
  }

  static String endOf(JSONObject x) { String d = x.optString("date", ""), e = x.optString("endDate", ""); return isDate(e) && e.compareTo(d) > 0 ? e : d; }

  /** 목록 · 위젯 공통 정렬: 일정은 날짜 · 시작 순, 업무는 안 끝난 것 먼저 · 기한 순. */
  static void sort(final String kind, List<JSONObject> l) {
    Collections.sort(l, new Comparator<JSONObject>() {
      @Override public int compare(JSONObject a, JSONObject b) {
        if ("schedule".equals(kind)) { int c = a.optString("date", "").compareTo(b.optString("date", "")); return c != 0 ? c : a.optString("start", "").compareTo(b.optString("start", "")); }
        int ra = rank(a.optString("status", "")), rb = rank(b.optString("status", ""));
        if (ra != rb) return ra - rb;
        String da = a.optString("due", ""), db = b.optString("due", "");
        return (isDate(da) ? da : "9999").compareTo(isDate(db) ? db : "9999");
      }
    });
  }

  static int rank(String s) { return "완료".equals(s) ? 2 : "보류".equals(s) ? 1 : 0; }

  static String dday(JSONObject x, String today) {
    String due = x.optString("due", "");
    if (!isDate(due) || "완료".equals(x.optString("status", ""))) return "";
    long n = dnum(due) - dnum(today);
    return n == 0 ? "오늘" : n > 0 ? "D-" + n : (-n) + "일 지남";
  }

  static String scheduleLine(JSONObject x) {
    String s = x.optString("start", ""), o = x.optString("owner", "");
    return (s.isEmpty() ? "종일" : s) + "  " + (x.optBoolean("cancelled") ? "(취소) " : "") + x.optString("title", "제목 없음") + (o.isEmpty() ? "" : " · " + o);
  }

  static String taskLine(JSONObject x, String today) {
    String dd = dday(x, today), o = x.optString("owner", ""), st = x.optString("status", "");
    return (dd.isEmpty() ? st : dd) + "  " + x.optString("title", "제목 없음") + (o.isEmpty() ? "" : " · " + o);
  }

  /** 위젯에 적을 글. */
  static String summary(String kind, List<JSONObject> rows) {
    String today = day(0), tomorrow = day(1);
    StringBuilder s = new StringBuilder();
    sort(kind, rows);
    if ("schedule".equals(kind)) {
      List<String> a = new ArrayList<String>(), b = new ArrayList<String>();
      for (JSONObject x : rows) {
        String d = x.optString("date", ""), e = endOf(x);
        if (!isDate(d)) continue;
        if (d.compareTo(today) <= 0 && today.compareTo(e) <= 0) a.add(scheduleLine(x));
        else if (d.compareTo(tomorrow) <= 0 && tomorrow.compareTo(e) <= 0) b.add(scheduleLine(x));
      }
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
    int n = 0, left = 0;
    for (JSONObject x : rows) {
      if ("완료".equals(x.optString("status", ""))) continue;
      left++;
      if (n < 9) { s.append(n > 0 ? "\n" : "").append(taskLine(x, today)); n++; }
    }
    if (left == 0) return "남은 " + name(kind) + "가 없습니다";
    if (left > n) s.append("\n외 ").append(left - n).append("건");
    return s.toString();
  }
}
