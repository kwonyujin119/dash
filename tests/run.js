#!/usr/bin/env node
/* 0mile 자동 검사 묶음.
   돌리기:  node tests/run.js            (전부)
            node tests/run.js 빠른       (이름에 그 말이 든 것만)
   필요한 것: Node 18+, Playwright(크롬). 있으면 더 검사: python3(서버), mcs(윈도우 연결의 C# 문법).
   인터넷은 쓰지 않는다. SAIL:41(Supabase) · 윈도우 연결 도우미 · 실시간 통로는 모두 가짜로 흉내 낸다.
   그래서 "화면이 약속대로 움직이는가"는 잡지만, 실제 윈도우 · 실제 서버 · 실제 폰에서의 동작은 잡지 못한다. */
const { chromium, devices } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const http = require('http'), fs = require('fs'), path = require('path'), os = require('os');

const ROOT = path.resolve(__dirname, '..');
const only = process.argv[2] || '';
const MIME = { html: 'text/html; charset=utf-8', js: 'text/javascript', json: 'application/json', webmanifest: 'application/manifest+json', png: 'image/png', webp: 'image/webp', css: 'text/css', cmd: 'application/octet-stream' };
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAFElEQVR42mNkYPj/n4EIwDiqEAwAH1sCAfQ1F1sAAAAASUVORK5CYII=', 'base64');
const day = n => { const d = new Date(); d.setDate(d.getDate() + n); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); };
const ME = { id: '1234', pin: '5678', name: '시험자' };
const BASE_STATE = { ev: [], trash: [], folders: [{ id: 'f0', name: '내 문서' }], notes: [], ui: { fs: false } };

/* ── 작은 정적 서버: 저장소를 /dash/ 로, SAIL:41 설정과 견본 사이트를 가짜로 ── */
function serve() {
  return new Promise(res => {
    const s = http.createServer((q, r) => {
      const u = decodeURIComponent(q.url.split('?')[0]);
      if (u === '/test2/config.js') { r.writeHead(200, { 'Content-Type': MIME.js }); return r.end("window.ICTC_CONFIG={supabaseUrl:'https://fake.supabase.co',supabaseAnonKey:'anon'};"); }
      if (u.startsWith('/test0/')) { r.writeHead(200, { 'Content-Type': MIME.html }); return r.end('<!doctype html><title>견본</title><h1 id="x">견본 사이트</h1><a href="b.html">다음</a>'); }
      if (!u.startsWith('/dash/')) { r.writeHead(404); return r.end(); }
      let f = path.join(ROOT, u.slice(6)); if (u.endsWith('/')) f = path.join(f, 'index.html');
      if (!f.startsWith(ROOT) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
      r.writeHead(200, { 'Content-Type': MIME[f.split('.').pop()] || 'application/octet-stream', 'Last-Modified': fs.statSync(f).mtime.toUTCString(), 'Cache-Control': 'no-store' }); fs.createReadStream(f).pipe(r);
    });
    s.listen(0, '127.0.0.1', () => res(s));
  });
}

let browser, server, ORIGIN, results = [];
const tests = [];
const test = (name, fn) => tests.push({ name, fn });
const ok = (cond, msg) => { if (!cond) throw new Error(msg); };
const eq = (a, b, msg) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}\n      기대: ${JSON.stringify(b)}\n      실제: ${JSON.stringify(a)}`); };

/* 화면 하나 열기. db = 가짜 SAIL:41 자료(저장 · 삭제가 반영된다), helper = 가짜 윈도우 연결의 판 번호(없으면 꺼짐) */
async function open(o = {}) {
  const db = Object.assign({ schedule: [], tasks: [], personal: [], chat: [], zm: [], usage: null, plan: [], gone: [] }, o.db || {});
  const cx = o.cx || await browser.newContext(Object.assign({ viewport: { width: 1600, height: 900 }, serviceWorkers: 'block' }, o.phone ? devices['Galaxy S9+'] : {}, o.win ? { userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130 Safari/537.36' } : {}));
  const rpc = [], hp = [], errors = [], up = (k, it) => { const i = db[k].findIndex(x => x.id === it.id); if (i < 0) db[k].push(it); else db[k][i] = it; };
  if (!o.cx) {
    await cx.route('https://fake.supabase.co/rest/**', r => {
      const fn = r.request().url().split('/rpc/')[1], b = JSON.parse(r.request().postData() || '{}'); rpc.push([fn, b]);
      const H = { 'Access-Control-Allow-Origin': '*' }, json = x => r.fulfill({ status: 200, contentType: 'application/json', headers: H, body: JSON.stringify(x) }), empty = () => r.fulfill({ status: 200, headers: H, body: '' });
      if (b.p_pin && b.p_pin !== '1234' && !/personal|user|zm_/.test(fn)) return r.fulfill({ status: 400, contentType: 'application/json', headers: H, body: JSON.stringify({ message: 'VIEW_PIN_INVALID' }) });
      if (fn === 'ictc_list') return json(db[b.p_kind].map(x => ({ data: x })));
      if (fn === 'ictc_personal_list') return json(db.personal.map(x => ({ data: x })));
      if (fn === 'ictc_save') { up(b.p_kind, b.p_item); return empty(); }
      if (fn === 'ictc_personal_save') { up('personal', b.p_item); return empty(); }
      if (fn === 'ictc_delete') { db[b.p_kind] = db[b.p_kind].filter(x => x.id !== b.p_id); return empty(); }
      if (fn === 'ictc_personal_delete') { db.personal = db.personal.filter(x => x.id !== b.p_item_id); return empty(); }
      if (fn === 'ictc_zm_list') return o.noZm ? r.fulfill({ status: 404, contentType: 'application/json', headers: H, body: JSON.stringify({ code: 'PGRST202', message: 'Could not find the function public.ictc_zm_list' }) }) : json(db.zm.map(x => ({ data: x })));
      if (fn === 'ictc_zm_save') { for (const it of b.p_items) up('zm', it); return json(b.p_items.length); }
      if (fn === 'ictc_usage') return db.usage ? json(db.usage) : r.fulfill({ status: 404, contentType: 'application/json', headers: H, body: JSON.stringify({ message: 'Could not find the function' }) });
      if (/ictc_purge/.test(fn) && b.p_edit_pin !== '9999') return r.fulfill({ status: 400, contentType: 'application/json', headers: H, body: JSON.stringify({ message: 'PIN_INVALID' }) });
      if (fn === 'ictc_purge_plan') return json(db.plan.filter(x => !x.used || b.p_old_days >= 90));
      if (fn === 'ictc_purge_done') return json(db.gone.length);
      if (fn === 'ictc_chat_rooms') return json([{ id: 'room1', name: '시험 톡방', sort: 1 }]);
      if (fn === 'ictc_chat_join') return b.p_code === '5948' ? json('시험 톡방') : r.fulfill({ status: 400, contentType: 'application/json', headers: H, body: JSON.stringify({ message: 'CHAT_CODE_INVALID' }) });
      if (fn === 'ictc_chat_list') return json(db.chat.map(x => ({ data: x })));
      if (fn === 'ictc_chat_save') { up('chat', b.p_item); return empty(); }
      json([]);
    });
    await cx.route('https://fake.supabase.co/storage/**', r => r.request().method() === 'OPTIONS' ? r.fulfill({ status: 204, headers: { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS' } }) : r.request().method() === 'DELETE' ? (db.gone.push(...JSON.parse(r.request().postData()).prefixes), r.fulfill({ status: 200, contentType: 'application/json', headers: { 'Access-Control-Allow-Origin': '*' }, body: '[]' })) : r.request().method() === 'POST' ? r.fulfill({ status: 200, contentType: 'application/json', headers: { 'Access-Control-Allow-Origin': '*' }, body: '{"Key":"x"}' }) : r.fulfill({ status: 200, contentType: 'image/png', body: PNG }));
    await cx.route('http://localhost:41041/**', async r => {
      const q = r.request(), u = new URL(q.url()), H = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };
      if (!o.helper) return r.abort();
      if (q.method() === 'OPTIONS') return r.fulfill({ status: 204, headers: H });
      hp.push(u.pathname + u.search);
      const body = u.pathname === '/ping' ? { ok: true, v: o.helper, cur: false, tb: true } : u.pathname === '/wins' ? { w: [{ h: '77', t: '보고서 - 한글', n: 'Hwp', k: 0 }] } : u.pathname === '/icon' ? { i: PNG.toString('base64') } : u.pathname === '/open' ? { ok: true, fresh: true, m: '1' } : u.pathname === '/opened' ? { m: '1', size: 1 } : { ok: true, app: true, known: false };
      r.fulfill({ status: 200, contentType: 'application/json', headers: H, body: JSON.stringify(body) });
    });
    await cx.route('http://localhost:4849/**', r => r.abort());
    await cx.route(/raw\.githubusercontent\.com|cdn\.jsdelivr\.net/, r => r.abort());
  }
  const p = await cx.newPage(); p.setDefaultTimeout(7000);
  p.on('pageerror', e => errors.push(e.message)); p.on('dialog', d => d.accept(o.answers && o.answers.length ? o.answers.shift() : ''));
  await p.goto(ORIGIN + '/dash/');
  await p.evaluate(a => { localStorage.clear(); if (a.sail !== false) { localStorage.setItem('gm0.sail.view', JSON.stringify('1234')); localStorage.setItem('gm0.sail.me', JSON.stringify(a.me)); } for (const k in a.ls || {}) localStorage.setItem(k, a.ls[k]); localStorage.setItem('gm0.v1', JSON.stringify(a.state)); },
    { sail: o.sail, me: ME, ls: o.ls, state: Object.assign({}, BASE_STATE, o.state, { ui: Object.assign({}, BASE_STATE.ui, (o.state || {}).ui, o.ui) }) });
  await p.reload(); await p.waitForTimeout(o.wait || 1800);
  return { p, cx, db, rpc, hp, errors, saved: fn => rpc.filter(x => x[0] === fn).map(x => x[1]) };
}
const closeWin = (p, k) => p.evaluate(k => { const w = document.querySelector('#w-' + k); if (w) w.remove(); }, k);

/* ════════ 화면 검사 ════════ */
test('기본: 오류 없이 뜨고 탭 · 아이콘 줄 · 메뉴가 있다', async () => {
  const { p, errors, cx } = await open();
  eq(await p.locator('#p-tabs [data-tab]').count(), 3, '탭 세 개');
  eq(await p.locator('#dock .slot').count(), 10, '아이콘 칸 10개');
  ok((await p.locator('#nav [data-app]').count()) >= 7, '메뉴 항목');
  ok(!(await p.locator('#lock').isVisible()), '잠금 창은 뜨지 않는다');
  eq(errors, [], '화면 오류'); await cx.close();
});

test('맞추기 지문: 계산식이 바뀌면 기기 간 맞추기가 깨진다', async () => {
  const { p, cx } = await open();
  eq(await p.evaluate(() => syHash('note', { t: 'a' })), '1e9d9d84', 'syHash 값'); await cx.close();
});

test('달력: SAIL:41 일정이 구분 색으로, 오늘 것에 보더 빔', async () => {
  const { p, cx, errors } = await open({ db: { schedule: [{ id: 's1', title: '교육', date: day(0), start: '09:00', end: '10:00', tag: '교육', tags: ['교육'], owner: '시험자' }, { id: 's2', title: '회의+ICTC', date: day(0), start: '11:00', end: '12:00', tag: '회의', tags: ['회의', 'ICTC'] }, { id: 's3', title: '종일', date: day(0) }] } });
  const ev = await p.locator('.cal .ev').evaluateAll(a => a.map(e => [e.innerText.split('\n')[0], getComputedStyle(e).getPropertyValue('--c').trim(), e.classList.contains('tdy')]));
  eq(ev, [['교육 · 시험자', '#0E7490', true], ['회의+ICTC', '#123A8C', true]], '일정 블록과 색');
  eq(await p.locator('#ad .chip.tdy').count(), 1, '종일 줄');
  eq(errors, [], '화면 오류'); await cx.close();
});

test('탭: 같은 탭을 다시 누르면 달력 ↔ 목록, 고른 것을 기억', async () => {
  const { p, cx } = await open({ db: { schedule: [{ id: 's1', title: '일정', date: day(0), start: '10:00', end: '11:00' }], tasks: [{ id: 't1', title: '업무', status: '진행중', due: day(0), owner: '시험자' }] } });
  ok(await p.locator('.cal').isVisible(), '처음은 달력');
  await p.click('#p-tabs [data-tab=schedule]'); await p.waitForTimeout(600);
  ok(await p.locator('#hubv').isVisible(), '목록으로'); eq(await p.locator('#hubv .hl li b').allInnerTexts(), ['일정'], '일정 목록');
  await p.click('#p-tabs [data-tab=tasks]'); await p.waitForTimeout(600); eq(await p.locator('#hubv .hl li b').allInnerTexts(), ['업무'], '주요업무 목록');
  await p.click('#p-tabs [data-tab=tasks]'); await p.waitForTimeout(400); ok(await p.locator('.cal').isVisible(), '다시 달력'); eq(await p.locator('#ad .chip').allInnerTexts(), ['업무 · 시험자'], '달력에는 주요업무만');
  await p.reload(); await p.waitForTimeout(1500); ok((await p.locator('#p-tabs .on').innerText()).startsWith('Attention'), '탭 기억'); await cx.close();
});

test('빠른 일정 입력: 말에서 날짜 · 시간 · 장소 · 구분을 뽑는다', async () => {
  const { p, cx, saved } = await open();
  const got = await p.evaluate(() => { const B = new Date(2026, 10, 30, 10, 0), g = s => { const q = quickParse(s, B); return `${q.date} ${q.start || '종일'}${q.end ? '-' + q.end : ''} [${q.title}]${q.place ? ' @' + q.place : ''} #${q.tag}`; };
    return ['내일 14시 본부 회의 @회의실', '금요일 9시~11시 신임교육 #교육', '12월 3일 지휘역량팀 출장 #출장', '다음주 화요일 오후 3시 반 평가회의 1시간', '모레 오전 10시 30분 회의실에서 주간 회의', '12/24 종무식', '오후 2시~4시 워크숍', '15일 14:00-15:30 보고', '점심 약속', '오늘 9시 방문 접견 30분간'].map(g); });
  eq(got, ['2026-12-01 14:00-15:00 [본부 회의] @회의실 #회의', '2026-12-04 09:00-11:00 [신임교육] #교육', '2026-12-03 종일 [지휘역량팀 출장] #출장', '2026-12-08 15:30-16:30 [평가회의] #평가', '2026-12-02 10:30-11:30 [주간 회의] @회의실 #회의', '2026-12-24 종일 [종무식] #기타', '2026-11-30 14:00-16:00 [워크숍] #기타', '2026-12-15 14:00-15:30 [보고] #기타', '2026-11-30 종일 [점심 약속] #기타', '2026-11-30 09:00-09:30 [방문 접견] #방문'], '해석 결과');
  await p.keyboard.press('q'); await p.fill('#qk-i', '오늘 15시 시험 일정 @본관'); await p.click('#qk-f button.pri'); await p.waitForTimeout(900);
  const it = saved('ictc_save')[0].p_item; eq([it.title, it.start, it.end, it.place, it.owner, it.tags, it.cancelled, Array.isArray(it.files)], ['시험 일정', '15:00', '16:00', '본관', '시험자', ['기타'], false, true], 'SAIL:41 에 보내는 모양'); await cx.close();
});

test('업무 추가 창: SAIL:41 구분(여러 개)으로 일정표에 올린다', async () => {
  const { p, cx, saved } = await open({ ls: { 'ictc.customCats': JSON.stringify(['특별점검']) } });
  await p.click('#add'); ok(await p.locator('#f-scats').isVisible(), 'SAIL 구분이 보인다'); eq(await p.locator('#f-scats label').count(), 12, '11가지 + 직접 만든 것');
  await p.click('#f-scats label:has-text("회의")'); await p.click('#f-scats label:has-text("ICTC")'); await p.click('#f-scats label:has-text("기타")');
  await p.fill('#f-title', '구분 시험'); await p.click('#dlg button.pri'); await p.waitForTimeout(900);
  const it = saved('ictc_save')[0]; eq([it.p_kind, it.p_item.tag, it.p_item.tags], ['schedule', 'ICTC', ['ICTC', '회의']], '구분 순서'); await cx.close();
});

test('목록: 추가 · 고치기(다른 칸 보존) · 완료 · 삭제 · 되돌리기', async () => {
  const { p, cx, db } = await open({ db: { tasks: [{ id: 't1', title: '원래 업무', status: '예정', due: day(2), owner: '시험자', category: '행정', files: [{ u: 1 }], extra: '보존' }] } });
  await p.keyboard.press('2'); await p.waitForTimeout(700);
  await p.click('#hubv [data-a=add]'); await p.fill('#hubv [name=title]', '새 업무'); await p.click('#hubv form[data-f=hubadd] button.pri'); await p.waitForTimeout(900); eq(db.tasks.length, 2, '추가');
  await p.locator('#hubv .hl li', { hasText: '원래 업무' }).locator('[data-a=edit]').click(); await p.waitForTimeout(300);
  await p.fill('#hubv [name=title]', '고친 업무'); await p.click('#hubv form[data-f=hubadd] button.pri'); await p.waitForTimeout(900);
  const t1 = db.tasks.find(x => x.id === 't1'); eq([t1.title, t1.extra, t1.files, t1.category], ['고친 업무', '보존', [{ u: 1 }], '행정'], '고쳐도 다른 칸은 그대로');
  await p.locator('#hubv .hl li', { hasText: '고친 업무' }).locator('[data-a=done]').click(); await p.waitForTimeout(900); eq(db.tasks.find(x => x.id === 't1').status, '완료', '완료 처리');
  await p.locator('#hubv .hl li', { hasText: '고친 업무' }).locator('[data-a=del]').click(); await p.waitForTimeout(900); eq(db.tasks.length, 1, '삭제');
  await p.click('#toast button'); await p.waitForTimeout(1200); eq(db.tasks.length, 2, '되돌리기'); await cx.close();
});

test('목록 정렬: 진행 → 보류 → 완료, 그 안에서는 최근 기한이 위', async () => {
  const T = (id, status, due) => ({ id, title: id, status, due, owner: '시험자' });
  const { p, cx } = await open({ db: { personal: [T('완10', '완료', '2026-10-25'), T('진11', '예정', '2026-11-30'), T('완11', '완료', '2026-11-04'), T('진없음', '예정', ''), T('진12', '진행중', '2026-12-31'), T('보류', '보류', '2026-12-01')] } });
  await p.keyboard.press('3'); await p.waitForTimeout(500); if (!(await p.locator('#hubv').isVisible())) { await p.click('#p-tabs [data-tab=personal]'); await p.waitForTimeout(600); }
  eq(await p.locator('#hubv .hl li b').allInnerTexts(), ['진12', '진11', '진없음', '보류', '완11', '완10'], '순서'); await cx.close();
});

test('일정 목록: 다가오는 일정 아래에 지난 일정(최근 것이 위)', async () => {
  const E = (id, n) => ({ id, title: id, date: day(n), start: '10:00', end: '11:00' });
  const { p, cx, errors } = await open({ db: { schedule: [E('그제', -2), E('내일', 1), E('어제', -1), E('오늘', 0), E('열흘전', -10)] } });
  await p.click('#p-tabs [data-tab=schedule]'); await p.waitForTimeout(700);
  eq(await p.locator('#hubv .hl li b').allInnerTexts(), ['오늘', '내일', '어제', '그제', '열흘전'], '순서'); eq(await p.locator('#hubv .hl.past li').count(), 3, '지난 일정 묶음');
  ok((await p.locator('#hubv .hpast').innerText()).includes('3건'), '머리글'); eq(errors, [], '화면 오류'); await cx.close();
});

test('41망: 브리핑 카드 · 글 · 첨부 올리기', async () => {
  const brief = '📋 11월 28일(토) 아침 브리핑 · 시험 톡방\n오늘 일정 1건\n 09:00 ★ 종합감사 · 소방학교\n소방 뉴스\n 1. 기사 제목 (언론사) https://news.example.com/a?b=1';
  const { p, cx, db, saved } = await open({ db: { chat: [{ id: 'b1', bot: true, created: new Date(Date.now() - 864e5).toISOString(), text: brief }] }, answers: ['5948'] });
  await p.keyboard.press('4'); await p.waitForTimeout(500); await p.click('#w-hub [data-room]'); await p.waitForTimeout(900);
  eq(await p.locator('#w-hub .brief ol a').count(), 1, '뉴스는 링크 목록'); ok(!(await p.locator('#w-hub .brief').innerText()).includes('https://'), '긴 주소는 숨긴다');
  await p.fill('#w-hub form[data-f=hubsay] input', '안녕하세요'); await p.keyboard.press('Enter'); await p.waitForTimeout(900);
  const m = db.chat[db.chat.length - 1]; eq([m.text, m.name, m.uid, typeof m.dev, typeof m.created], ['안녕하세요', '시험자', '1234', 'string', 'string'], '글 모양'); eq(await p.locator('#w-hub .cm2.me').count(), 1, '내 글은 오른쪽');
  const [fc] = await Promise.all([p.waitForEvent('filechooser'), p.click('#w-hub [data-a=attach]')]); await fc.setFiles([{ name: 'a.png', mimeType: 'image/png', buffer: PNG }]); await p.waitForTimeout(300);
  await p.click('#w-hub form[data-f=hubsay] button.pri'); await p.waitForTimeout(1200);
  const f = db.chat[db.chat.length - 1].files; ok(f && f.length === 1 && /\/storage\/v1\/object\/public\/sail41\/chat\/room1\//.test(f[0].url), '첨부 주소'); eq(await p.locator('#w-hub .cimg').count(), 1, '사진 미리보기'); await cx.close();
});

test('폴더: 새 폴더 · 이름 바꾸기 · 복사 · 잘라내기 · 붙여넣기', async () => {
  const o = await open({ answers: ['보고서 모음', '회의록'] }); const { p, cx } = o;
  await p.evaluate(async () => { openApp('files'); await addFiles([new File(['x'], '원본.txt', { type: 'text/plain' })], 'dl'); }); await p.waitForTimeout(400);
  await p.click('#w-files [data-a=newf]'); await p.waitForTimeout(300); eq(await p.locator('#w-files [data-ff]').count(), 4, '폴더 넷');
  await p.click('#w-files [data-ff=dl]'); await p.click('#w-files [data-fid]', { button: 'right' }); await p.click('#cm button:has-text("이름 바꾸기")'); await p.waitForTimeout(300); eq(await p.locator('#w-files [data-fid] .t').allInnerTexts(), ['회의록.txt'], '확장자를 지켜 이름 변경');
  await p.click('#w-files [data-fid]', { button: 'right' }); await p.click('#cm button:has-text("복사")'); await p.click('#w-files [data-a=paste]'); await p.waitForTimeout(400); eq((await p.locator('#w-files [data-fid] .t').allInnerTexts()).sort(), ['회의록 (복사).txt', '회의록.txt'], '같은 폴더 복사는 이름을 바꿔');
  await p.locator('#w-files [data-fid]').first().click({ button: 'right' }); await p.click('#cm button:has-text("잘라내기")'); await p.locator('#w-files [data-ff]').nth(3).click({ button: 'right' }); await p.click('#cm button:has-text("붙여넣기")'); await p.waitForTimeout(400);
  eq(await p.locator('#w-files [data-fid]').count(), 1, '새 폴더로 옮김'); eq(o.errors, [], '화면 오류'); await cx.close();
});

test('갤러리: 끌어서 여러 장 고르고 폴더로 · 삭제 되돌리기', async () => {
  const { p, cx } = await open({ answers: ['여행'] });
  await p.evaluate(async png => { openApp('gallery'); const b = Uint8Array.from(atob(png), c => c.charCodeAt(0)); await addFiles([1, 2, 3, 4].map(i => new File([b], `p${i}.png`, { type: 'image/png' })), 'gallery'); }, PNG.toString('base64')); await p.waitForTimeout(500);
  await p.click('#w-gallery [data-a=newalb]'); await p.waitForTimeout(200); await p.click('#w-gallery .alb[data-alb=""]'); await p.waitForTimeout(300);
  const bx = async i => { const r = await p.locator('#w-gallery .th').nth(i).boundingBox(); return [r.x + r.width / 2, r.y + r.height / 2]; };
  let a = await bx(0), c = await bx(2); await p.mouse.move(a[0], a[1]); await p.mouse.down(); await p.mouse.move(c[0], c[1], { steps: 8 }); await p.mouse.up(); await p.waitForTimeout(300);
  eq(await p.evaluate(() => selP.size), 3, '세 장 고름');
  a = await bx(1); const al = await p.locator('#w-gallery .alb[data-alb]:not([data-alb=""])').boundingBox(); await p.mouse.move(a[0], a[1]); await p.mouse.down(); await p.mouse.move(al.x + al.width / 2, al.y + al.height / 2, { steps: 8 }); await p.mouse.up(); await p.waitForTimeout(300);
  eq(await p.evaluate(() => FILES.filter(o => o.g).length), 3, '폴더로 옮김');
  await p.locator('#w-gallery .th').nth(3).click({ button: 'right' }); await p.click('#cm button.dan'); await p.waitForTimeout(300); eq(await p.locator('#w-gallery .th').count(), 3, '삭제');
  await p.click('#toast button'); await p.waitForTimeout(300); eq(await p.locator('#w-gallery .th').count(), 4, '되돌리기'); await cx.close();
});

test('배치: 고르기와 끌기로 옮기고 기억, 처음으로 되돌리기', async () => {
  const { p, cx } = await open(); const ui = () => p.evaluate(() => [JSON.stringify(S.ui.pos || {}), S.ui.side, S.ui.dock, S.ui.clock, (S.ui.dord || []).slice(0, 3).join(',')]);
  await p.click('#lyb'); await p.click('#w-layout [data-k=side][data-v=R]'); await p.click('#w-layout [data-k=dock][data-v=B]'); await p.click('#w-layout [data-k="pos:tabs"][data-v="1R"]'); await closeWin(p, 'layout');
  const c = async s => { const r = await p.locator(s).first().boundingBox(); return [r.x + r.width / 2, r.y + r.height / 2]; };
  const drag = async (from, to) => { const a = await c(from); await p.mouse.move(a[0], a[1]); await p.mouse.down(); await p.mouse.move(a[0] + 10, a[1] + 10, { steps: 2 }); await p.mouse.move(to[0], to[1], { steps: 6 }); await p.mouse.up(); await p.waitForTimeout(350); };
  const side = await p.locator('.side').boundingBox(); await drag('#clock', [side.x + side.width / 2, side.y + side.height - 30]);
  const s2 = await p.locator('#dock .slot').nth(0).boundingBox(); await drag('#dock .slot >> nth=8', [s2.x + 4, s2.y + s2.height / 2]);
  eq(await ui(), ['{"tabs":"1R"}', 'R', 'B', 'bot', '8,0,1'], '바뀐 배치');
  ok((await p.locator('.side').boundingBox()).x > 800, '메뉴가 오른쪽'); ok((await p.locator('#dockwrap').boundingBox()).y > 400, '아이콘 줄이 아래');
  await p.reload(); await p.waitForTimeout(1300); ok((await p.locator('.side').boundingBox()).x > 800, '새로고침 뒤에도 유지');
  await p.click('#p-tabs [data-tab=tasks]'); await p.waitForTimeout(300); ok((await p.locator('#p-tabs .on').innerText()).startsWith('Attention'), '옮긴 뒤에도 탭이 눌린다');
  await p.click('#lyb'); await p.click('#w-layout [data-reset]'); await p.waitForTimeout(400); eq((await ui()).slice(0, 4), ['{}', undefined, undefined, undefined].map(x => x === undefined ? null : x), '되돌리기'); await cx.close();
});

test('공마일 브라우저: 탭으로 열고, 막힌 사이트는 밖으로, 즐겨찾기 접기', async () => {
  const { p, cx, errors } = await open({ state: { links: { dpv: ORIGIN + '/test0/' } } });
  await cx.route('https://kwonyujin119.github.io/**', r => r.fulfill({ status: 200, contentType: 'text/html; charset=utf-8', body: '<!doctype html><title>견본</title><h1 id="x">견본 사이트</h1>' }));
  await p.evaluate(() => { S.links.dpv = 'https://kwonyujin119.github.io/test0/'; save(); openApp('kfolder'); }); await p.waitForTimeout(300);
  eq(await p.locator('#w-kfolder [data-ed]').count(), 0, '평소에는 아이콘만'); await p.click('#w-kfolder [data-l=dpv]'); await p.waitForTimeout(900);
  eq(await p.frameLocator('#br-frames iframe').locator('#x').innerText(), '견본 사이트', '0mile 안에서 열림');
  await p.fill('#br-u', 'github.com/x'); await p.keyboard.press('Enter'); await p.waitForTimeout(300); ok((await p.locator('#toast').innerText()).includes('밖에서'), '끼워 넣기를 막은 사이트 안내');
  await p.click('#br-tabs .nw'); await p.waitForTimeout(200); const all = await p.locator('#w-web .bmk').count(); ok(all >= 60, '즐겨찾기 ' + all);
  await p.click('#w-web [data-bfall="1"]'); await p.waitForTimeout(150); eq(await p.locator('#w-web .bmk').evaluateAll(a => a.filter(x => x.offsetParent).length), 0, '모두 접기');
  eq(errors, [], '화면 오류'); await cx.close();
});

test('윈도우 연결: 시작줄에 프로그램, 파일 바로 열기, 옛 판 알림', async () => {
  let o = await open({ win: true, helper: 9, wait: 5500, ui: { helper: true } }); let { p, cx, hp } = o;
  eq(await p.locator('#tb-os button').count(), 1, '윈도우 프로그램 표시'); eq(await p.locator('#tb-os button img').count(), 1, '프로그램 아이콘'); await p.click('#tb-os button'); await p.waitForTimeout(300); ok(hp.some(x => x.startsWith('/focus?h=77')), '눌러서 전환');
  await p.evaluate(async () => { openApp('files'); await addFiles([new File(['x'], '문서.hwpx')], 'dl'); }); await p.waitForTimeout(400); await p.click('#w-files [data-a=open]'); await p.waitForTimeout(700);
  ok(hp.some(x => x.startsWith('/open?')), '원래 프로그램으로 열기 요청'); ok((await p.locator('#toast').innerText()).includes('열었습니다'), '안내'); await cx.close();
  o = await open({ win: true, helper: 6, wait: 2500, ui: { helper: true } }); ok((await o.p.locator('#wnb').innerText()).includes('새로 설치 필요'), '옛 판이면 알려 준다'); await o.cx.close();
});

test('상태 점검: 항목 · 오류 기록 · 진단 글 · 새 판 알림', async () => {
  const { p, cx } = await open({ sail: false });
  await p.click('#nav [data-app=health]'); await p.waitForTimeout(300); const rows = await p.locator('#w-health .hc li').evaluateAll(a => a.map(x => x.className + ':' + x.querySelector('b').textContent));
  ok(rows.includes('bad:SAIL:41 조회') && rows.includes('ok:화면 오류 기록'), '점검 항목 ' + rows.join(' | '));
  await p.evaluate(() => setTimeout(() => { null.x; }, 0)); await p.waitForTimeout(400); ok((await p.locator('#toast').innerText()).includes('문제가 생겼습니다'), '오류 알림');
  const tx = await p.evaluate(() => healthText()); ok(/오류 1건/.test(tx) && !/1234|5678/.test(tx), '진단 글에 오류가 있고 PIN 은 없다');
  await p.evaluate(() => verCheck(true)); ok(!(await p.evaluate(() => VER.new)), '같은 판이면 알리지 않는다');
  await cx.route('**/dash/index.html?v=*', r => r.fulfill({ status: 200, contentType: 'text/html', body: '<!-- 다른 판 -->' })); await p.evaluate(() => verCheck(true)); await p.waitForTimeout(400); ok(await p.evaluate(() => VER.new), '새 판 감지'); await cx.close();
});

test('전체화면 단추: 윈도우가 아니면 윈도우 전용 주소로 가지 않는다', async () => {
  const { p, cx, errors } = await open(); const nav = []; p.on('framenavigated', f => nav.push(f.url())); p.on('requestfailed', r => nav.push(r.url()));
  await p.click('#fsb'); await p.waitForTimeout(800); ok(!nav.some(u => u.startsWith('zeromile:')), '이동: ' + nav.join(',')); ok(await p.evaluate(() => !!document.fullscreenElement), '브라우저 전체화면');
  await p.click('#fsb'); await p.waitForTimeout(500); ok(await p.evaluate(() => !document.fullscreenElement && !S.ui.split), '다시 누르면 풀린다'); eq(errors, [], '화면 오류'); await cx.close();
});

test('메모 맞추기(SAIL:41 저장소): 올리기 · 받기 · 지움 전달, PC 서버 없이', async () => {
  const db = { zm: [{ id: 'n:r1', kind: 'note', data: { f: 'f0', t: '다른 기기 메모', b: '본문', at: 5 } }] };
  const A = await open({ db, state: { notes: [{ id: 'a1', f: 'f0', t: '내 메모', b: '', at: 1 }] }, wait: 4500 });
  eq(await A.p.evaluate(() => S.notes.map(n => n.t).sort()), ['내 메모', '다른 기기 메모'], '받기'); ok(db.zm.some(x => x.id === 'n:a1' && x.data.t === '내 메모') && db.zm.some(x => x.id === 'd:f0'), '올리기');
  await A.p.evaluate(() => { S.notes = S.notes.filter(n => n.id !== 'r1'); save(); }); await A.p.waitForTimeout(3600); ok(db.zm.find(x => x.id === 'n:r1').deleted === true, '지움을 올린다');
  db.zm.find(x => x.id === 'n:a1').data = { f: 'f0', t: '밖에서 고침', b: '', at: 9 }; await A.p.evaluate(() => zmSync()); await A.p.waitForTimeout(500); eq(await A.p.evaluate(() => S.notes.map(n => n.t)), ['밖에서 고침'], '다른 기기가 고친 것을 받는다');
  await A.p.evaluate(() => openApp('notes')); await A.p.waitForTimeout(300); eq(await A.p.locator('#w-notes .syn').count(), 0, 'PC 서버 경고를 띄우지 않는다'); eq(A.errors, [], '화면 오류'); await A.cx.close();
  const B = await open({ noZm: true, wait: 3500 }); await B.p.click('#nav [data-app=health]'); await B.p.waitForTimeout(400);
  ok((await B.p.locator('#w-health .hc li', { hasText: '메모 맞추기' }).innerText()).includes('아직 적용되지'), 'DB 설정 전이면 알려 주고 멈춘다'); eq(B.rpc.filter(x => x[0] === 'ictc_zm_list').length, 1, '되풀이해 묻지 않는다'); await B.cx.close();
});

test('저장소 사용량 · 첨부 정리: 편집 PIN, 내려받고 지우기', async () => {
  const db0 = { usage: { db: 60 * 1048576, st: 800 * 1048576, n: 40, orphan: 9 * 1048576, orphan_n: 3, old: 5 * 1048576, old_n: 2 }, plan: [{ name: 'chat/room1/o1.png', sz: 100, used: false }, { name: 'chat/room1/u1.png', sz: 200, used: true }] };
  const o = await open({ db: db0, answers: ['0000', '9999', '', '9999', ''] }); const { p, db } = o;
  await p.click('#nav [data-app=health]'); await p.waitForTimeout(700); const row = p.locator('#w-health .hc li', { hasText: '저장소 사용량' });
  ok(/warn/.test(await row.getAttribute('class')) && (await row.innerText()).includes('첨부 800.0MB (78%)'), '70% 넘으면 확인 필요: ' + await row.innerText());
  await p.click('#w-health [data-h=purge0]'); await p.waitForTimeout(500); ok((await p.locator('#toast').innerText()).includes('편집 PIN 이 맞지'), '틀린 PIN'); eq(db.gone, [], '아무것도 안 지움');
  await p.click('#w-health [data-h=purge0]'); await p.waitForTimeout(900); eq(db.gone, ['chat/room1/o1.png'], '쓰지 않는 것만');
  db.gone.length = 0; await p.click('#w-health [data-h=purge180]'); await p.waitForTimeout(1500); eq(db.gone.sort(), ['chat/room1/o1.png', 'chat/room1/u1.png'], '오래된 것까지');
  eq(await p.evaluate(() => FILES.filter(f => f.f === (S.ffs.find(x => x.name === '41망 보관') || {}).id).map(f => f.name)), ['room1_u1.png'], '지우기 전에 이 기기에 보관'); eq(o.errors, [], '화면 오류'); await o.cx.close();
});

test('색 뽑기: 화면에서 고른 색을 복사하고 RGB 로 보여 준다', async () => {
  const { p, cx, errors } = await open(); await cx.grantPermissions(['clipboard-read', 'clipboard-write']);
  await p.evaluate(() => { window.EyeDropper = class { open() { return Promise.resolve({ sRGBHex: '#1a2B3c' }); } }; openApp('tools'); }); await p.click('#w-tools [data-pick]'); await p.waitForTimeout(400);
  eq(await p.locator('#w-tools .pick button').innerText(), '#1A2B3C · R 26 G 43 B 60', '색 표시'); eq(await p.evaluate(() => navigator.clipboard.readText()), '#1A2B3C', '복사'); eq(errors, [], '화면 오류'); await cx.close();
});

test('폰: 아래 고정 줄, 뒤로 가기로 하나씩 닫기', async () => {
  const { p, cx, errors } = await open({ phone: true, ui: { pfull: false } });
  ok(await p.locator('#pbar').isVisible(), '아래 줄'); const bar = await p.locator('#pbar').boundingBox(), cal = await p.locator('.cal').boundingBox(); ok(cal.y + cal.height <= bar.y + 1, '달력과 겹치지 않는다');
  await p.evaluate(() => { openApp('notes'); openApp('calc'); }); await p.waitForTimeout(300); eq(await p.locator('#pb-n').innerText(), '2', '창 개수');
  await p.tap('#pbar [data-p=back]'); await p.waitForTimeout(200); eq(await p.locator('.win').count(), 1, '뒤로 = 하나 닫기');
  await p.goBack().catch(() => {}); await p.waitForTimeout(400); eq(await p.locator('.win').count(), 0, '안드로이드 뒤로도 같은 일'); ok(/dash/.test(p.url()), '앱을 나가지 않는다');
  await p.tap('#pbar [data-p=add]'); await p.waitForTimeout(300); await p.tap('#pbar [data-p=back]'); await p.waitForTimeout(200); eq(await p.locator('#veil.on').count(), 0, '입력 창 위에서도 눌린다');
  eq(await p.evaluate(() => document.documentElement.scrollWidth > innerWidth + 2), false, '가로로 넘치지 않는다'); eq(errors, [], '화면 오류'); await cx.close();
});

test('기기 간 즉시 반영: 한쪽에서 저장하면 다른 쪽에 바로', async () => {
  const cx = await browser.newContext({ viewport: { width: 1400, height: 900 }, serviceWorkers: 'block' }); const db = { schedule: [] }, conns = [];
  await cx.route('https://fake.supabase.co/rest/**', r => { const fn = r.request().url().split('/rpc/')[1], b = JSON.parse(r.request().postData() || '{}'), H = { 'Access-Control-Allow-Origin': '*' }; if (fn === 'ictc_save') { db.schedule.push(b.p_item); return r.fulfill({ status: 200, headers: H, body: '' }); } r.fulfill({ status: 200, contentType: 'application/json', headers: H, body: JSON.stringify(fn === 'ictc_list' && b.p_kind === 'schedule' ? db.schedule.map(x => ({ data: x })) : []) }); });
  await cx.routeWebSocket(/fake\.supabase\.co\/realtime/, ws => { const c = { ws, topic: '' }; conns.push(c); ws.onMessage(m => { let j; try { j = JSON.parse(m); } catch (e) { return; } if (j.event === 'phx_join') { c.topic = j.topic; ws.send(JSON.stringify({ topic: j.topic, event: 'phx_reply', payload: { status: 'ok' }, ref: j.ref })); } else if (j.event === 'broadcast') for (const o of conns) if (o !== c && o.topic === j.topic) o.ws.send(JSON.stringify({ topic: j.topic, event: 'broadcast', payload: j.payload })); }); });
  await cx.route('http://localhost:**', r => r.abort()); await cx.route(/raw\.githubusercontent\.com|cdn\.jsdelivr\.net/, r => r.abort());
  const A = (await open({ cx, wait: 2200 })).p, B = (await open({ cx, wait: 2200 })).p;
  ok(await A.evaluate(() => RT.ok) && await B.evaluate(() => RT.ok), '신호 통로');
  await A.keyboard.press('q'); await A.fill('#qk-i', '오늘 15시 기기 간 시험'); const t0 = Date.now(); await A.click('#qk-f button.pri'); await B.waitForSelector('.cal .ev', { timeout: 5000 }); ok(Date.now() - t0 < 5000, '5초 안'); await cx.close();
});

/* ════════ 파일 검사(브라우저 없이) ════════ */
test('파일: 화면 스크립트 문법', async () => {
  const h = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8'), m = [...h.matchAll(/<script>([\s\S]*?)<\/script>/g)]; new Function(m[m.length - 1][1]);
  JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest.webmanifest'), 'utf8'));
});

test('파일: 윈도우 연결 설정(0mile-setup.cmd)', async () => {
  const raw = fs.readFileSync(path.join(ROOT, 'install/0mile-setup.cmd')), t = raw.toString('utf8');
  eq((t.match(/\r\n/g) || []).length, (t.match(/\n/g) || []).length, '줄 끝은 모두 CRLF');
  // 지운 함수를 부르는 줄이 남아 있지 않은지(2026-11-29 에 이 문제로 설정이 중간에 멈췄다)
  const defs = new Set([...t.matchAll(/function ([A-Za-z]+-[A-Za-z]+)/g)].map(m => m[1]));
  const known = new Set(['Access-Control', 'Add-Type', 'Content-Security', 'Content-Type', 'Get-ChildItem', 'Get-CimInstance', 'Get-Date', 'Get-Item', 'Get-ItemProperty', 'Get-Process', 'Join-Path', 'New-Item', 'New-ItemProperty', 'New-Object', 'Out-Null', 'Read-Host', 'Remove-Item', 'Select-Object', 'Set-ItemProperty', 'Start-Process', 'Start-Sleep', 'Stop-Process', 'Test-Path', 'Where-Object', 'Write-Host', 'ForEach-Object', 'Set-Content', 'Add-Content', 'Get-ScheduledTask', 'ConvertTo-Json', 'Sort-Object', 'Get-Content', 'Copy-Item', 'Move-Item', 'Split-Path', 'Resolve-Path']);
  const bad = [...new Set([...t.matchAll(/(?<![\w.\]$-])([A-Z][a-z]+-[A-Z][A-Za-z]+)\b/g)].map(m => m[1]))].filter(x => !defs.has(x) && !known.has(x));
  eq(bad, [], '정의되지 않은 명령');
  // C# 을 담은 @" … "@ 안에는 $ 가 있으면 안 된다(파워쉘이 변수로 바꿔 버린다)
  for (const m of t.matchAll(/\$[a-zA-Z]+ = @"\r\n([\s\S]*?)\r\n"@/g)) ok(!m[1].includes('$'), 'C# 글 안의 $ : ' + m[0].slice(0, 30));
  // 화면이 요구하는 도우미 판 번호와 설정 파일의 판 번호가 같은지
  const need = +(fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8').match(/HELPER_NEED=(\d+)/) || [])[1], have = +(t.match(/ok = \$true; v = (\d+);/) || [])[1];
  eq(have, need, '도우미 판 번호(설정 파일 v = 화면 HELPER_NEED)');
  let mcs = false; try { execFileSync('mcs', ['--version'], { stdio: 'ignore' }); mcs = true; } catch (e) {}
  if (mcs) { const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'zm-cs-')); let n = 0;
    for (const m of t.matchAll(/\$([a-zA-Z]+) = @["']\r\n(using System[\s\S]*?)\r\n["']@/g)) { const f = path.join(tmp, m[1] + '.cs'); fs.writeFileSync(f, m[2].replace(/\r\n/g, '\n')); const forms = /System\.Windows\.Forms/.test(m[2]); const hasMain = /static (int|void) Main/.test(m[2]);
      try { execFileSync('mcs', ['-langversion:5', hasMain ? '-target:winexe' : '-target:library', ...(forms ? ['-r:System.Windows.Forms.dll', '-r:System.Drawing.dll'] : []), '-out:' + f + '.out', f], { stdio: 'pipe' }); n++; } catch (e) { if (forms && /CS0006|could not be found/.test(String(e.stderr))) continue; throw new Error('C# 문법 오류(' + m[1] + '): ' + String(e.stderr || e.message).slice(0, 300)); } }
    ok(n >= 4, 'C# 조각 ' + n + '개 검사'); }
});

test('파일: PC 서버 — 문법, 설치 파일과 같은 판, 로그인 · 올리기 · 폴더에 저장', async () => {
  let py = false; try { execFileSync('python3', ['--version'], { stdio: 'ignore' }); py = true; } catch (e) {}
  if (!py) return 'python3 가 없어 건너뜀';
  const srv = path.join(ROOT, 'server/gm_server.py'); execFileSync('python3', ['-c', `import ast,sys;ast.parse(open(sys.argv[1],encoding='utf-8').read())`, srv]);
  const ver = (fs.readFileSync(srv, 'utf8').match(/^VERSION = '([\d.]+)'/m) || [])[1], inst = fs.readFileSync(path.join(ROOT, 'install/0mile-server.cmd'), 'utf8');
  const b64 = execFileSync('python3', ['-c', `import base64,sys;print(base64.b64encode(open(sys.argv[1],'rb').read()).decode()[:4000])`, srv]).toString().trim();
  ok(inst.replace(/\s/g, '').includes(b64.slice(0, 1500)), '설치 파일(0mile-server.cmd)이 지금 서버 파일로 만들어져 있지 않다 → python3 server/build_installer.py');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'zm-srv-')), port = 20000 + Math.floor(Math.random() * 20000); fs.copyFileSync(srv, path.join(tmp, 'gm_server.py')); fs.mkdirSync(path.join(tmp, 'data'));
  fs.writeFileSync(path.join(tmp, 'data/config.json'), JSON.stringify({ port, db_dir: path.join(tmp, 'db'), auto_update: false, tunnel: 'off', allowed_origins: [ORIGIN] }));
  const pr = spawn('python3', ['gm_server.py'], { cwd: tmp, stdio: 'ignore' });
  try {
    const U = `http://127.0.0.1:${port}/api/gm`, H = { 'X-GM': '1', 'Content-Type': 'application/json', Origin: ORIGIN }; let pong = null;
    for (let i = 0; i < 40 && !pong; i++) { await new Promise(r => setTimeout(r, 250)); try { pong = await (await fetch(U + '/ping', { headers: H })).json(); } catch (e) {} }
    ok(pong && pong.app === 'gongmile', '서버가 켜진다'); eq(pong.version, ver, '판 번호');
    const code = (fs.readFileSync(path.join(tmp, 'data/접속코드.txt'), 'utf8').match(/\d{8}/) || [])[0]; ok(code, '접속코드가 만들어진다');
    eq((await fetch(U + '/login', { method: 'POST', headers: H, body: JSON.stringify({ code: '00000000' }) })).status, 401, '틀린 코드는 거부');
    const tok = (await (await fetch(U + '/login', { method: 'POST', headers: H, body: JSON.stringify({ code }) })).json()).token, A = Object.assign({ Authorization: 'Bearer ' + tok }, H);
    eq((await fetch(U + '/pull?since=0', { headers: H })).status, 401, '코드 없이는 못 읽는다');
    eq((await fetch(U + '/blob?id=f:t1', { method: 'POST', headers: Object.assign({}, A, { 'Content-Type': 'application/octet-stream' }), body: '파일 내용' })).status, 200, '파일 내용 올리기');
    eq((await fetch(U + '/push', { method: 'POST', headers: A, body: JSON.stringify({ items: [{ id: 'n:t1', kind: 'note', data: { f: 'f0', t: '시험 메모', b: '내용', at: 1 } }, { id: 'f:t1', kind: 'file', data: { name: '보고.txt', type: 'text/plain', size: 13, at: 1, f: 'u1', fn: '내 폴더' } }] }) })).status, 200, '항목 올리기');
    ok(fs.existsSync(path.join(tmp, 'db/폴더/내 폴더/보고.txt')), '직접 만든 폴더에 실제 파일로 저장'); ok(fs.readdirSync(path.join(tmp, 'db/메모장'), { recursive: true }).some(x => String(x).endsWith('시험 메모.txt')), '메모가 txt 로 저장');
    eq((await fetch(U + '/ghtoken', { method: 'POST', headers: Object.assign({}, A, { 'CF-Connecting-IP': '1.2.3.4' }), body: JSON.stringify({ token: 'github_pat_' + 'A1b2'.repeat(8) }) })).status, 403, '토큰은 밖에서 못 넣는다');
  } finally { pr.kill(); }
});

/* ════════ 돌리기 ════════ */
(async () => {
  server = await serve(); ORIGIN = 'http://127.0.0.1:' + server.address().port; browser = await chromium.launch();
  const list = tests.filter(t => !only || t.name.includes(only)); let fail = 0; const t0 = Date.now();
  for (const t of list) {
    const s = Date.now(); let note = '';
    try { note = await t.fn() || ''; console.log(`  ✔ ${t.name}${note ? ' — ' + note : ''}  (${((Date.now() - s) / 1000).toFixed(1)}초)`); }
    catch (e) { fail++; console.log(`  ✘ ${t.name}\n      ${String(e.message).split('\n').slice(0, 6).join('\n      ')}`); for (const c of browser.contexts()) await c.close().catch(() => {}); }
  }
  console.log(`\n${list.length - fail}/${list.length} 통과 · ${((Date.now() - t0) / 1000).toFixed(0)}초`);
  await browser.close(); server.close(); process.exit(fail ? 1 : 0);
})();
