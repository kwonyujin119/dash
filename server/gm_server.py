# -*- coding: utf-8 -*-
r"""
공마일(0mile) PC 서버 — 메모 · 폴더 파일 · 갤러리 사진을 이 PC의 폴더(공마일DB)에 두고, 폰과 다른 PC가 같이 본다.
파이썬 표준 라이브러리만 쓴다. 뼈대(설정 · 로그인 · 자동 업데이트 · 공개 주소)는 유진·아름 사진 저장소 서버와 같다.

  폴더 구성
    data\config.json   설정(포트 · 접속코드 해시 · 허용 주소 · DB 폴더)
    data\gm.db         항목 목록(SQLite)
    D:\1. 공마일DB\     실제 파일. 윈도우에 D드라이브가 있으면 여기가 기본, 없으면 server\공마일DB (config.json 의 db_dir 로 바꿈)
        갤러리\  폴더\다운로드\  폴더\작업중\  폴더\정리\  메모장\<묶음>\<제목>.txt  휴지통\

  실행: start.bat (자동 업데이트 포함)  /  접속코드 바꾸기: set-code.bat 또는 --set-code 새코드
  화면: https://kwonyujin119.github.io/dash/ 가 이 서버를 찾아 붙는다
        같은 PC: http://localhost:4849  /  폰 · 다른 PC: cloudflared 가 만드는 공개 주소(서버가 저장소의 server-url.json 에 적어 둠)
"""
import datetime, hashlib, json, os, re, secrets, shutil, sqlite3, sys, threading, time, urllib.parse
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

VERSION = '1.7'
BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data')
CONF_PATH = os.path.join(DATA, 'config.json')
os.makedirs(DATA, exist_ok=True)

SESSION_DAYS = 180                    # 로그인 유지(쓸 때마다 연장)
LOGIN_FAILS, LOGIN_WINDOW = 8, 600    # 10분에 8번 틀리면 잠금
CODE_SALT = b'gongmile-pc-db'
FAILS, FAILS_LOCK = {}, threading.Lock()
NOWIN = 0x08000000 if os.name == 'nt' else 0   # CREATE_NO_WINDOW: 도우미 프로그램을 창 없이 실행


def code_hash(code):
    code = re.sub(r'[\s\-]', '', str(code or '')).lower()
    return hashlib.pbkdf2_hmac('sha256', code.encode('utf-8'), CODE_SALT, 200000).hex()


# ---------------------------------------------------------------- 설정
CONF_LOCK = threading.Lock()


def load_conf():
    defaults = {
        'port': 4849,
        'code_hash': '',                                # 접속코드(해시로만 저장). 비어 있으면 처음 켤 때 8자리 코드를 만들어 창과 data\접속코드.txt 에 보여 준다
        'db_dir': '',                                   # 실제 파일이 저장되는 폴더. 비우면 기본(윈도우 D드라이브: D:\1. 공마일DB, 아니면 server\공마일DB)
        'max_store_mb': 51200,                          # 파일 총량(MB)
        'file_max_mb': 95,                              # 파일 한 개(MB). 공개 주소(cloudflared)는 100MB 까지만 지나간다
        'allowed_origins': ['https://kwonyujin119.github.io'],   # 화면(github.io)에서 오는 요청 허용
        'auto_update': True,                            # GitHub 의 server/gm_server.py 가 새 버전이면 스스로 교체하고 다시 켬
        'update_url': 'https://raw.githubusercontent.com/kwonyujin119/dash/main/server/gm_server.py',
        'update_check_min': 10,
        'tunnel': 'auto',                               # auto: 이 폴더(또는 상위)에 cloudflared.exe 가 있으면 공개 주소를 만든다 / off: 안 만든다
        'github_token': '',                             # github-token-setup.bat 으로 넣음. 공개 주소를 저장소의 server-url.json 에 적는 데만 씀
        'github_repo': 'kwonyujin119/dash',             # 화면이 있는 저장소
    }
    conf = {}
    try:
        with open(CONF_PATH, encoding='utf-8-sig') as f:
            conf = json.load(f)
        if not isinstance(conf, dict):
            conf = {}
    except (OSError, ValueError):
        conf = {}
    changed = False
    for k, v in defaults.items():
        if k not in conf:
            conf[k] = v
            changed = True
    if changed:
        write_conf(conf)
    return conf


def write_conf(conf):
    with CONF_LOCK:
        tmp = CONF_PATH + '.tmp'
        with open(tmp, 'w', encoding='utf-8') as f:
            json.dump(dict(conf), f, ensure_ascii=False, indent=2)
        os.replace(tmp, CONF_PATH)


CONF = load_conf()


def conf_disk(key):
    """서버가 켜진 채로 set-code.bat 이 고친 값을 바로 쓰도록 config.json 에서 그 항목만 다시 읽는다."""
    try:
        with open(CONF_PATH, encoding='utf-8-sig') as f:
            d = json.load(f)
        if key in d:
            with CONF_LOCK:
                CONF[key] = d[key]
    except (OSError, ValueError):
        pass
    return CONF.get(key)


def default_db_dir():
    if os.name == 'nt' and os.path.isdir('D:\\'):
        return 'D:\\1. 공마일DB'
    return os.path.join(BASE, '공마일DB')


DBDIR = os.path.abspath(str(CONF.get('db_dir') or '') or default_db_dir())
SUB = {'gallery': '갤러리', 'dl': os.path.join('폴더', '다운로드'), 'work': os.path.join('폴더', '작업중'), 'done': os.path.join('폴더', '정리')}
TRASH, NOTES, INBOX = '휴지통', '메모장', '_받는중'
for _d in list(SUB.values()) + [TRASH, NOTES, INBOX]:
    os.makedirs(os.path.join(DBDIR, _d), exist_ok=True)

# ---------------------------------------------------------------- DB
DB_LOCK = threading.Lock()
FILE_LOCK = threading.RLock()
DB = sqlite3.connect(os.path.join(DATA, 'gm.db'), check_same_thread=False)
DB.row_factory = sqlite3.Row
DB.executescript("""
PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;
CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, kind TEXT NOT NULL, data TEXT NOT NULL DEFAULT '{}', deleted INTEGER NOT NULL DEFAULT 0, seq INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS items_seq ON items(seq);
CREATE TABLE IF NOT EXISTS paths(id TEXT PRIMARY KEY, path TEXT NOT NULL, size INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, who TEXT, created REAL, seen REAL, ip TEXT);
CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT);
""")
DB.commit()


def q(sql, args=(), one=False, commit=False):
    with DB_LOCK:
        cur = DB.execute(sql, args)
        if commit:
            DB.commit()
            return cur.lastrowid
        rows = cur.fetchall()
    return (rows[0] if rows else None) if one else rows


def th(token):
    return hashlib.sha256(token.encode()).hexdigest()


def to_int(s, default=None, lo=0, hi=2 ** 53):
    try:
        v = int(str(s).strip())
        return v if lo <= v <= hi else default
    except (TypeError, ValueError):
        return default


MAGIC = [(b'\xff\xd8\xff', 'image/jpeg', '.jpg'), (b'\x89PNG\r\n\x1a\n', 'image/png', '.png'), (b'GIF8', 'image/gif', '.gif')]




def meta_get(k, default=''):
    r = q('SELECT v FROM meta WHERE k=?', (k,), one=True)
    return r['v'] if r else default


def meta_set(k, v):
    q('INSERT INTO meta(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v', (k, str(v)), commit=True)


if not meta_get('sid'):
    meta_set('sid', secrets.token_hex(8))   # 이 DB 의 이름표: 화면이 다른 DB 로 바뀐 것을 알아챈다
SID = meta_get('sid')


def next_seq():
    n = int(meta_get('seq', '0') or 0) + 1
    meta_set('seq', n)
    return n


# ---------------------------------------------------------------- 실제 파일(탐색기에서 보이는 것)
BAD_NAME = re.compile(r'[\\/:*?"<>|\x00-\x1f]')
RESERVED = {'con', 'prn', 'aux', 'nul'} | {f'com{i}' for i in range(1, 10)} | {f'lpt{i}' for i in range(1, 10)}


def safe_name(name, fallback='이름 없음'):
    n = BAD_NAME.sub(' ', str(name or '')).strip().strip('.').strip()
    n = re.sub(r'\s+', ' ', n)[:90].strip().strip('.')
    if not n:
        n = fallback
    if n.split('.')[0].lower() in RESERVED:
        n = '_' + n
    return n


def inside(path):
    root = os.path.realpath(DBDIR)
    p = os.path.realpath(path)
    return p == root or p.startswith(root + os.sep)


def free_path(folder, name, keep=None):
    """folder 안에서 name 과 안 겹치는 경로. keep(지금 그 파일의 경로)이면 그대로 쓴다."""
    os.makedirs(folder, exist_ok=True)
    stem, ext = os.path.splitext(name)
    p = os.path.join(folder, name)
    i = 2
    while os.path.exists(p) and not (keep and os.path.normcase(os.path.abspath(p)) == os.path.normcase(os.path.abspath(keep))):
        p = os.path.join(folder, f'{stem} ({i}){ext}')
        i += 1
    return p


def path_of(item_id):
    r = q('SELECT path FROM paths WHERE id=?', (item_id,), one=True)
    return os.path.join(DBDIR, r['path']) if r else None


def path_set(item_id, full, size=None):
    rel = os.path.relpath(full, DBDIR)
    if size is None:
        try:
            size = os.path.getsize(full)
        except OSError:
            size = 0
    q('INSERT INTO paths(id,path,size) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET path=excluded.path, size=excluded.size', (item_id, rel, int(size)), commit=True)


def path_drop(item_id, remove=True):
    p = path_of(item_id)
    if p and remove and inside(p):
        try:
            os.remove(p)
        except OSError:
            pass
    q('DELETE FROM paths WHERE id=?', (item_id,), commit=True)


def move_to(item_id, want):
    cur = path_of(item_id)
    if not cur or not os.path.isfile(cur):
        return
    if os.path.normcase(os.path.abspath(cur)) == os.path.normcase(os.path.abspath(want)):
        return
    try:
        os.makedirs(os.path.dirname(want), exist_ok=True)
        shutil.move(cur, want)
        path_set(item_id, want)
    except OSError as e:
        print('[공마일] 파일 옮기기 실패:', str(e)[:100], flush=True)


def place_file(item_id, d):
    """파일 항목의 내용이 있어야 할 자리(갤러리 · 폴더\… · 휴지통)로 옮긴다."""
    cur = path_of(item_id)
    if not cur:
        return
    fkey = str(d.get('f') or 'dl')
    sub = TRASH if d.get('del') else SUB.get(fkey, SUB['dl'])
    folder = os.path.join(DBDIR, sub)
    if not d.get('del') and fkey not in SUB and d.get('fn'):
        folder = os.path.join(DBDIR, '폴더', safe_name(d.get('fn'), '폴더'))   # 1.7: 화면에서 직접 만든 폴더
    if not d.get('del') and str(d.get('f') or '') == 'gallery' and d.get('gn'):
        folder = os.path.join(folder, safe_name(d.get('gn'), '폴더'))   # 1.5: 갤러리 폴더(앨범)는 갤러리 안의 하위 폴더로
    move_to(item_id, free_path(folder, safe_name(d.get('name'), '파일'), keep=cur))


def place_note(item_id):
    """메모를 메모장/묶음/제목.txt 로 적는다(지웠으면 파일도 지운다)."""
    r = q('SELECT data, deleted FROM items WHERE id=?', (item_id,), one=True)
    if not r or r['deleted']:
        return path_drop(item_id)
    try:
        d = json.loads(r['data'] or '{}')
    except ValueError:
        d = {}
    fr = q('SELECT data, deleted FROM items WHERE id=?', ('d:' + str(d.get('f') or 'f0'),), one=True)
    fname = '내 문서'
    if fr and not fr['deleted']:
        try:
            fname = json.loads(fr['data'] or '{}').get('name') or fname
        except ValueError:
            pass
    cur = path_of(item_id)
    want = free_path(os.path.join(DBDIR, NOTES, safe_name(fname, '묶음')), safe_name(d.get('t'), '제목 없음') + '.txt', keep=cur)
    try:
        with open(want + '.tmp', 'w', encoding='utf-8-sig', newline='\r\n') as f:
            f.write(str(d.get('b') or ''))
        os.replace(want + '.tmp', want)
        if cur and os.path.normcase(os.path.abspath(cur)) != os.path.normcase(os.path.abspath(want)) and inside(cur):
            try:
                os.remove(cur)
                os.rmdir(os.path.dirname(cur))   # 비었으면 묶음 폴더도 치운다(안 비었으면 그대로 남는다)
            except OSError:
                pass
        path_set(item_id, want)
    except OSError as e:
        print('[공마일] 메모 파일 쓰기 실패:', str(e)[:100], flush=True)


def store_bytes():
    r = q('SELECT COALESCE(SUM(size),0) AS s FROM paths', one=True)
    return int(r['s'] or 0)


def apply_items(items):
    """화면이 보낸 항목들을 저장하고 실제 파일을 맞춘다. 돌려주는 값: 마지막 순번."""
    with FILE_LOCK:
        touched_folders, touched_notes = set(), set()
        for it in items:
            iid, kind = str(it.get('id') or ''), str(it.get('kind') or '')
            if not re.fullmatch(r'[a-z]:[A-Za-z0-9_\-]{1,80}', iid) or not re.fullmatch(r'[a-z]{1,12}', kind):
                raise ValueError('잘못된 항목입니다')
            deleted = 1 if it.get('deleted') else 0
            d = it.get('data') if isinstance(it.get('data'), dict) and not deleted else {}
            q('INSERT INTO items(id,kind,data,deleted,seq) VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET kind=excluded.kind, data=excluded.data, deleted=excluded.deleted, seq=excluded.seq',
              (iid, kind, json.dumps(d, ensure_ascii=False), deleted, next_seq()), commit=True)
            if kind == 'file':
                if deleted:
                    path_drop(iid)
                else:
                    place_file(iid, d)
            elif kind == 'note':
                touched_notes.add(iid)
            elif kind == 'nfolder':
                touched_folders.add(iid[2:])
        for r in q("SELECT id, data FROM items WHERE kind='note' AND deleted=0") if touched_folders else []:
            try:
                if str(json.loads(r['data'] or '{}').get('f') or 'f0') in touched_folders:
                    touched_notes.add(r['id'])
            except ValueError:
                pass
        for nid in touched_notes:
            place_note(nid)
        return int(meta_get('seq', '0') or 0)



# ---------------------------------------------------------------- HTTP
class H(BaseHTTPRequestHandler):
    server_version = 'Gongmile/' + VERSION
    sys_version = ''
    protocol_version = 'HTTP/1.1'
    timeout = 60

    def log_message(self, fmt, *args):
        pass

    def ip(self):
        peer = self.client_address[0]
        if peer in ('127.0.0.1', '::1'):
            return self.headers.get('CF-Connecting-IP') or self.headers.get('X-Forwarded-For', '').split(',')[0].strip() or peer
        return peer

    def clen(self):
        v = self.headers.get('Content-Length')
        if v is None or v == '':
            return 0
        n = to_int(v, -1)
        if n < 0:
            self.close_connection = True
        return n

    def drain(self):
        if getattr(self, '_body_read', False):
            return
        self._body_read = True
        n = self.clen()
        if n <= 0:
            return
        if n > 1024 * 1024:
            self.close_connection = True
            return
        try:
            self.rfile.read(n)
        except Exception:
            self.close_connection = True

    def cors_origin(self):
        o = (self.headers.get('Origin') or '').rstrip('/')
        allowed = [str(x).rstrip('/') for x in (CONF.get('allowed_origins') or [])]
        return o if o and o in allowed else None

    def end_headers(self):
        o = self.cors_origin()
        if o:
            self.send_header('Access-Control-Allow-Origin', o)
            self.send_header('Vary', 'Origin')
            self.send_header('Access-Control-Expose-Headers', 'Content-Range, Accept-Ranges, Content-Length')
        super().end_headers()

    def send(self, status, body=b'', ctype='application/json; charset=utf-8', extra=None):
        self.drain()
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode('utf-8')
        elif isinstance(body, str):
            body = body.encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Cache-Control', (extra or {}).get('Cache-Control', 'no-store'))
        for k, v in (extra or {}).items():
            if k != 'Cache-Control':
                self.send_header(k, v)
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def err(self, status, msg):
        self.send(status, {'ok': False, 'error': msg})

    def body_json(self, limit=20000):
        n = self.clen()
        if n < 0 or n > limit:
            self.close_connection = True
            raise ValueError('요청이 너무 큽니다')
        raw = self.rfile.read(n) if n else b''
        self._body_read = True
        try:
            obj = json.loads(raw.decode('utf-8') or '{}')
        except Exception:
            raise ValueError('잘못된 요청입니다')
        return obj if isinstance(obj, dict) else {}

    def send_file(self, fp, mime, disposition, cache):
        try:
            size = os.path.getsize(fp)
        except OSError:
            return self.err(404, '파일이 없습니다')
        start, end, status = 0, size - 1, 200
        rng = self.headers.get('Range')
        if rng:
            m = re.fullmatch(r'bytes=(\d*)-(\d*)', rng.strip())
            if not m or (m.group(1) == '' and m.group(2) == ''):
                return self.send(416, b'', 'text/plain', {'Content-Range': f'bytes */{size}'})
            if m.group(1) == '':
                start = max(0, size - int(m.group(2)))
            else:
                start = int(m.group(1))
                if m.group(2):
                    end = min(size - 1, int(m.group(2)))
            if start > end or start >= size:
                return self.send(416, b'', 'text/plain', {'Content-Range': f'bytes */{size}'})
            status = 206
        self.drain()
        self.send_response(status)
        self.send_header('Content-Type', mime)
        self.send_header('Content-Length', str(end - start + 1))
        self.send_header('Accept-Ranges', 'bytes')
        if status == 206:
            self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Disposition', disposition)
        self.send_header('Cache-Control', cache)
        self.end_headers()
        if self.command == 'HEAD':
            return
        left = end - start + 1
        with open(fp, 'rb') as fh:
            fh.seek(start)
            while left > 0:
                chunk = fh.read(min(256 * 1024, left))
                if not chunk:
                    break
                self.wfile.write(chunk)
                left -= len(chunk)


    # --- 인증
    def token(self):
        a = re.fullmatch(r'Bearer ([A-Za-z0-9_\-]{20,})', (self.headers.get('Authorization') or '').strip())
        if a:
            return a.group(1)
        t = urllib.parse.parse_qs(self.path.partition('?')[2]).get('t', [''])[0]
        return t if re.fullmatch(r'[A-Za-z0-9_\-]{20,}', t) else None

    def auth(self):
        tok = self.token()
        if not tok:
            return None
        r = q('SELECT * FROM sessions WHERE token=?', (th(tok),), one=True)
        if not r:
            return None
        now = time.time()
        if now - (r['seen'] or 0) > SESSION_DAYS * 86400:
            q('DELETE FROM sessions WHERE token=?', (r['token'],), commit=True)
            return None
        if now - (r['seen'] or 0) > 600:
            q('UPDATE sessions SET seen=? WHERE token=?', (now, r['token']), commit=True)
        return {'who': r['who'] or '', 'token': r['token'], 'admin': bool(r['admin'] if 'admin' in r.keys() else 0)}


    # --- 라우팅
    def do_OPTIONS(self):
        self._body_read = False
        if not self.cors_origin():
            return self.send(403, b'', 'text/plain')
        return self.send(204, b'', 'text/plain', {'Access-Control-Allow-Methods': 'GET, POST, HEAD',
                                                  'Access-Control-Allow-Headers': 'X-GM, Content-Type, Authorization, Range',
                                                  'Access-Control-Allow-Private-Network': 'true',
                                                  'Access-Control-Max-Age': '600'})

    def guard(self):
        return self.headers.get('X-GM') == '1'

    def args(self):
        return {k: v[0] for k, v in urllib.parse.parse_qs(self.path.partition('?')[2]).items()}

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        self._body_read = False
        try:
            path = self.path.partition('?')[0]
            if path == '/':
                return self.send(200, '공마일 서버 ' + VERSION + ' — 화면은 https://kwonyujin119.github.io/dash/ 에서 엽니다.', 'text/plain; charset=utf-8')
            if path == '/api/gm/ping':
                return self.send(200, {'ok': True, 'app': 'gongmile', 'version': VERSION, 'sid': SID, 'auth': bool(self.auth()),
                                       'public': bool(TUNNEL_URL[0]), 'tunnel': TUNNEL_STATE['msg'], 'token': bool(CONF.get('github_token')), 'published': PUBLISH_STATE['msg']})   # 1.3: 밖에서 접속 상태(주소 자체는 넣지 않는다)
            if not path.startswith('/api/gm/'):
                return self.err(404, '없는 주소입니다')
            u = self.auth()
            if not u:
                return self.err(401, '접속코드가 필요합니다')
            a = self.args()
            if path == '/api/gm/blob':   # 파일 내용(주소에 ?t=토큰 으로도 받는다)
                p = path_of(str(a.get('id') or ''))
                if not p or not inside(p) or not os.path.isfile(p):
                    return self.err(404, '파일이 없습니다')
                return self.send_file(p, 'application/octet-stream', 'attachment', 'no-store')
            if not self.guard():
                return self.err(400, '잘못된 요청입니다')
            if path == '/api/gm/pull':
                since = to_int(a.get('since'), 0)
                rows = q('SELECT id, kind, data, deleted, seq FROM items WHERE seq>? ORDER BY seq LIMIT 2000', (since,))
                out = [{'id': r['id'], 'kind': r['kind'], 'data': json.loads(r['data'] or '{}'), 'deleted': bool(r['deleted']), 'has': bool(r['kind'] != 'file' or path_of(r['id']))} for r in rows]
                return self.send(200, {'ok': True, 'rows': out, 'cursor': rows[-1]['seq'] if rows else since, 'more': len(rows) == 2000, 'sid': SID})
            if path == '/api/gm/status':
                n = q('SELECT COUNT(*) AS c FROM items WHERE deleted=0', one=True)['c']
                return self.send(200, {'ok': True, 'version': VERSION, 'db_dir': DBDIR, 'items': n, 'bytes': store_bytes(), 'public_url': TUNNEL_URL[0], 'tunnel': TUNNEL_STATE['msg'],
                                       'published': PUBLISH_STATE['msg'], 'has_token': bool(CONF.get('github_token'))})
            return self.err(404, '없는 주소입니다')
        except (BrokenPipeError, ConnectionError):
            self.close_connection = True
        except Exception as e:
            print('[공마일] 요청 처리 오류:', str(e)[:160], flush=True)
            try:
                self.err(500, '서버 오류')
            except Exception:
                self.close_connection = True

    def do_POST(self):
        self._body_read = False
        try:
            path = self.path.partition('?')[0]
            if not path.startswith('/api/gm/') or not self.guard():
                return self.err(400, '잘못된 요청입니다')
            if path == '/api/gm/login':
                return self.login()
            u = self.auth()
            if not u:
                return self.err(401, '접속코드가 필요합니다')
            if path == '/api/gm/logout':
                q('DELETE FROM sessions WHERE token=?', (u['token'],), commit=True)
                return self.send(200, {'ok': True})
            if path == '/api/gm/ghtoken':
                # 1.6: 서버가 켜진 PC에서 연 화면만(공개 주소를 거치지 않고) GitHub 토큰을 넣을 수 있다. 토큰은 data\\config.json 에만 남고 화면으로 돌려주지 않는다
                host = (self.headers.get('Host') or '').split(':')[0].lower()
                if self.client_address[0] not in ('127.0.0.1', '::1') or host not in ('localhost', '127.0.0.1') or self.headers.get('CF-Connecting-IP') or self.headers.get('CF-Ray') or self.headers.get('X-Forwarded-For'):
                    return self.err(403, '토큰은 서버가 켜진 PC에서만 넣을 수 있습니다')
                m = re.fullmatch(r'\s*(github_pat_[A-Za-z0-9_]{20,}|ghp_[A-Za-z0-9]{20,})\s*', str(self.body_json().get('token') or ''))
                if not m:
                    return self.err(400, 'github_pat_ 또는 ghp_ 로 시작하는 토큰을 붙여 넣으세요')
                CONF['github_token'] = m.group(1)
                write_conf(CONF)
                print('[주소] GitHub 토큰을 화면에서 받아 저장했습니다', flush=True)
                PUBLISH_STATE['msg'] = '공개 주소가 생기면 등록합니다'
                if TUNNEL_URL[0]:
                    publish_url(TUNNEL_URL[0])
                return self.send(200, {'ok': True, 'registered': PUBLISH_STATE.get('url') == TUNNEL_URL[0] and bool(TUNNEL_URL[0]), 'msg': PUBLISH_STATE['msg']})
            if path == '/api/gm/push':
                b = self.body_json(limit=8 * 1024 * 1024)
                items = b.get('items')
                if not isinstance(items, list) or len(items) > 500:
                    return self.err(400, '잘못된 요청입니다')
                try:
                    cur = apply_items([x for x in items if isinstance(x, dict)])
                except ValueError as e:
                    return self.err(400, str(e))
                return self.send(200, {'ok': True, 'cursor': cur})
            if path == '/api/gm/blob':
                return self.blob_put(str(self.args().get('id') or ''))
            return self.err(404, '없는 주소입니다')
        except ValueError as e:
            return self.err(400, str(e))
        except (BrokenPipeError, ConnectionError):
            self.close_connection = True
        except Exception as e:
            print('[공마일] 요청 처리 오류:', str(e)[:160], flush=True)
            try:
                self.err(500, '서버 오류')
            except Exception:
                self.close_connection = True

    def login(self):
        ip = self.ip()
        now = time.time()
        with FAILS_LOCK:
            lst = [t for t in FAILS.get(ip, []) if now - t < LOGIN_WINDOW]
            FAILS[ip] = lst
            if len(lst) >= LOGIN_FAILS:
                return self.err(429, '여러 번 틀려 10분간 잠겼습니다. 잠시 후 다시 시도하세요')
        b = self.body_json()
        code = str(b.get('code') or '')
        h = str(conf_disk('code_hash') or '')
        if not (h and re.sub(r'[\s\-]', '', code) and secrets.compare_digest(code_hash(code), h)):
            with FAILS_LOCK:
                FAILS.setdefault(ip, []).append(now)
            print(f'[공마일] 접속코드 틀림 ({ip})', flush=True)
            return self.send(401, {'ok': False, 'error': '접속코드가 맞지 않습니다'})
        token = secrets.token_urlsafe(32)
        q('INSERT INTO sessions(token,who,created,seen,ip) VALUES(?,?,?,?,?)', (th(token), '', now, now, ip), commit=True)
        q('DELETE FROM sessions WHERE seen<?', (now - SESSION_DAYS * 86400,), commit=True)
        print(f'[공마일] 로그인 ({ip})', flush=True)
        return self.send(200, {'ok': True, 'token': token, 'sid': SID})

    def blob_put(self, iid):
        """파일 내용 받기(요청 본문 그대로). 항목 정보가 이미 있으면 제자리에, 없으면 _받는중 에 두었다가 정보가 오면 옮긴다."""
        if not re.fullmatch(r'f:[A-Za-z0-9_\-]{1,80}', iid):
            return self.err(400, '잘못된 요청입니다')
        n = self.clen()
        limit = int(to_int(CONF.get('file_max_mb'), 95, 1, 4096)) * 1024 * 1024
        if n <= 0:
            return self.err(400, '빈 파일입니다')
        if n > limit:
            self.close_connection = True
            self._body_read = True
            return self.err(413, '파일이 너무 큽니다')
        if store_bytes() + n > int(to_int(CONF.get('max_store_mb'), 51200, 1)) * 1024 * 1024:
            self.close_connection = True
            self._body_read = True
            return self.err(507, '공마일DB 저장 공간이 가득 찼습니다')
        tmp = os.path.join(DBDIR, INBOX, iid[2:] + '.part')
        left = n
        try:
            with open(tmp, 'wb') as f:
                while left > 0:
                    chunk = self.rfile.read(min(left, 1024 * 1024))
                    if not chunk:
                        break
                    f.write(chunk)
                    left -= len(chunk)
        finally:
            self._body_read = True
        if left:
            try:
                os.remove(tmp)
            except OSError:
                pass
            self.close_connection = True
            return self.err(400, '전송이 끊겼습니다')
        with FILE_LOCK:
            path_drop(iid)
            dest = os.path.join(DBDIR, INBOX, iid[2:])
            os.replace(tmp, dest)
            path_set(iid, dest, n)
            r = q('SELECT data, deleted FROM items WHERE id=?', (iid,), one=True)
            if r and not r['deleted']:
                try:
                    place_file(iid, json.loads(r['data'] or '{}'))
                except ValueError:
                    pass
        return self.send(200, {'ok': True, 'size': n})


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        pass



# ---------------------------------------------------------------- 자동 업데이트(GitHub의 새 버전을 받아 스스로 교체하고 종료 코드 75로 끝냄 → start.bat이 다시 켬)
def ver_tuple(v):
    return tuple(int(x) for x in re.findall(r'\d+', str(v)))


ALT_BASE = 'https://kwonyujin119.github.io/dash'   # 1.8: raw.githubusercontent.com이 막힌 망에서는 Pages에서 받는다(같은 파일)
PS_OK = [None]   # 2.1: 이 PC에서 파이썬 HTTPS가 인증서 오류로 막히면 PowerShell(윈도우 인증서 저장소 사용)로 대신 받는다


def _is_ssl_err(e):
    t = (str(e) + ' ' + type(e).__name__).lower()
    return 'certificate' in t or 'ssl' in t


def curl_http(url, method='GET', headers=None, body=None, out_file=None, timeout=60):
    """2.8: curl.exe(윈도우 10부터 기본 포함, 윈도우 인증서 저장소 사용)로 HTTP 요청. 본문은 파일로 받는다."""
    import subprocess, tempfile
    exe = shutil.which('curl') or (r'C:\Windows\System32\curl.exe' if os.name == 'nt' else None)
    if not exe or not os.path.exists(exe):
        raise RuntimeError('curl 없음')
    tmp_out = out_file or tempfile.NamedTemporaryFile('wb', suffix='.bin', delete=False, dir=DATA).name
    tmp_body = None
    args = [exe, '-sS', '-L', '--fail', '--ssl-no-revoke', '--max-time', str(int(timeout)), '-X', method, '-o', tmp_out, '-A', 'gongmile-server']
    for k, v in (headers or {}).items():
        args += ['-H', f'{k}: {v}']
    if body is not None:
        tmp_body = tempfile.NamedTemporaryFile('wb', suffix='.json', delete=False, dir=DATA)
        tmp_body.write(body if isinstance(body, bytes) else body.encode('utf-8'))
        tmp_body.close()
        args += ['-H', 'Content-Type: application/json', '--data-binary', '@' + tmp_body.name]
    args.append(url)
    try:
        cp = subprocess.run(args, capture_output=True, timeout=timeout + 30, creationflags=NOWIN)
        if cp.returncode != 0:
            raise RuntimeError('curl 실패: ' + cp.stderr.decode('utf-8', 'replace').strip()[:160])
        if out_file:
            return b''
        with open(tmp_out, 'rb') as f:
            return f.read()
    finally:
        for f in ((None if out_file else tmp_out), tmp_body.name if tmp_body else None):
            try:
                if f:
                    os.remove(f)
            except OSError:
                pass


def sh_http(url, method='GET', headers=None, body=None, out_file=None, timeout=60):
    """2.8: 파이썬 HTTPS가 인증서 오류로 막힌 PC용 — curl.exe 먼저, 안 되면 PowerShell. 돌려주는 값: 본문(bytes) 또는 out_file에 저장 뒤 b''."""
    try:
        return curl_http(url, method, headers, body, out_file, timeout)
    except Exception as e1:
        if os.name != 'nt':
            raise
        try:
            return ps_http(url, method, headers, body, out_file, timeout)
        except Exception as e2:
            raise RuntimeError(f'{str(e1)[:90]} / {str(e2)[:90]}')


def ps_http(url, method='GET', headers=None, body=None, out_file=None, timeout=60):
    """PowerShell로 HTTP 요청. 돌려주는 값: 본문(bytes) 또는 out_file에 저장 뒤 b''. 윈도우가 아니면 예외.
    2.8: 본문을 화면 출력 대신 파일로 받는다(RawContentStream 위치 문제로 빈 본문이 오던 것 방지)."""
    import subprocess, tempfile
    if os.name != 'nt':
        raise RuntimeError('PowerShell 없음')
    ret_file = None
    if not out_file:
        ret_file = out_file = tempfile.NamedTemporaryFile('wb', suffix='.bin', delete=False, dir=DATA).name
    hdr = ''.join(f"$h['{k}'] = '{str(v).replace(chr(39), chr(39) + chr(39))}'\n" for k, v in (headers or {}).items())
    tmp_body = None
    lines = ["[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12", "$ProgressPreference = 'SilentlyContinue'", "$h = @{}", hdr]
    if body is not None:
        tmp_body = tempfile.NamedTemporaryFile('wb', suffix='.json', delete=False, dir=DATA)
        tmp_body.write(body if isinstance(body, bytes) else body.encode('utf-8'))
        tmp_body.close()
        lines.append(f"$b = [IO.File]::ReadAllText('{tmp_body.name}', [Text.Encoding]::UTF8)")
    bpart = ' -Body $b -ContentType "application/json"' if body is not None else ''
    lines.append(f"Invoke-WebRequest -Uri '{url}' -Method {method} -Headers $h{bpart} -OutFile '{out_file}.part' -UseBasicParsing -TimeoutSec {int(timeout)}")
    ps = tempfile.NamedTemporaryFile('w', suffix='.ps1', delete=False, dir=DATA, encoding='utf-8-sig')
    ps.write('\n'.join(lines) + '\n')
    ps.close()
    try:
        cp = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ps.name], capture_output=True, timeout=timeout + 30, creationflags=NOWIN)
        if cp.returncode != 0:
            raise RuntimeError('PowerShell 실패: ' + cp.stderr.decode('utf-8', 'replace').strip()[:160])
        os.replace(out_file + '.part', out_file)
        if not ret_file:
            return b''
        with open(ret_file, 'rb') as f:
            return f.read()
    finally:
        for f in (ps.name, tmp_body.name if tmp_body else None, ret_file):
            try:
                if f:
                    os.remove(f)
            except OSError:
                pass


def http_get(url, limit, timeout=30, headers=None):
    """urllib로 받고, 인증서 오류면 PowerShell로 다시 시도한다(윈도우). 돌려주는 값: bytes."""
    import urllib.request
    hdr = dict({'User-Agent': 'gongmile-server'}, **(headers or {}))
    if PS_OK[0] is not True:
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=hdr), timeout=timeout) as r:
                return r.read(limit)
        except Exception as e:
            if not _is_ssl_err(e) or os.name != 'nt':
                raise
            print('[망] 파이썬 인증서 오류 → curl/PowerShell로 대신 받습니다', flush=True)
    data = sh_http(url, 'GET', hdr, timeout=timeout)
    PS_OK[0] = True
    return data[:limit]


REPO = 'kwonyujin119/dash'
RAW_BASE = 'https://raw.githubusercontent.com/' + REPO + '/main'


def gh_api(path, limit=3_000_000, timeout=30):
    """2.7: GitHub API(api.github.com)로 읽기. 토큰이 있으면 붙인다(시간당 5000번, 없으면 60번)."""
    hdr = {'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28'}
    tok = str(CONF.get('github_token') or '')
    if tok:
        hdr['Authorization'] = 'Bearer ' + tok
    return json.loads(http_get('https://api.github.com' + path, limit, timeout, headers=hdr).decode('utf-8'))


def fetch_repo_file(rel, check=None, limit=20_000_000):
    """저장소(main)의 파일 하나를 받는다. raw → github.io → GitHub API 순서로, check(bytes)가 참인 결과만 믿는다.
    (이 PC처럼 raw·github.io가 차단 페이지로 바뀌어 오는 망에서는 API만 통한다.)"""
    base = str(CONF.get('update_url') or '').rsplit('/server/', 1)[0] or RAW_BASE
    errs = []
    for src in ('base', 'pages', 'api'):
        try:
            if src == 'base':
                data = http_get(f'{base}/{rel}?t={int(time.time())}', limit, 30)
            elif src == 'pages':
                if base.startswith('http://127.0.0.1'):
                    continue
                data = http_get(f'{ALT_BASE}/{rel}?t={int(time.time())}', limit, 30)
            else:
                if base.startswith('http://127.0.0.1'):
                    continue
                import base64
                j = gh_api(f'/repos/{REPO}/contents/{rel}?ref=main')
                if j.get('encoding') == 'base64' and j.get('content'):
                    data = base64.b64decode(j['content'])
                elif j.get('download_url'):
                    data = http_get(j['download_url'], limit, 60)
                else:
                    raise ValueError('API 응답에 내용이 없음')
            if check and not check(data):
                raise ValueError('받은 파일 모양이 아님')
            return data
        except Exception as e:
            errs.append(f'{src}: {str(e)[:60]}')
    raise RuntimeError(' / '.join(errs)[:200])


def fetch_text(url, limit, timeout=30):
    rel = url.split('?')[0].rsplit('/server/', 1)
    if len(rel) == 2:
        return fetch_repo_file('server/' + rel[1], check=lambda d: b"VERSION = '" in d and b'ThreadingHTTPServer' in d, limit=limit).decode('utf-8')
    return http_get(url, limit, timeout).decode('utf-8')


def upd_log(msg):
    try:
        with open(os.path.join(DATA, 'update.log'), 'a', encoding='utf-8') as f:
            f.write(datetime.datetime.now().isoformat(timespec='seconds') + ' ' + msg + '\n')
    except OSError:
        pass
    print('[업데이트]', msg, flush=True)


SRV_REF = [None]
UPDATE_LOCK = threading.Lock()


def check_update(apply=True):
    """GitHub의 서버 파일이 새 버전이면 받아서 교체하고 다시 켠다. 돌려주는 값: 사람이 읽을 결과 문구.
    start.bat으로 켰으면 종료 코드 75(bat이 다시 켬), 아니면 스스로 새 창을 띄우고 끝난다(1.5)."""
    me = os.path.abspath(__file__)
    flag = os.path.join(DATA, 'update_verify.flag')
    with UPDATE_LOCK:
        url = str(CONF.get('update_url') or '')
        if not url.startswith(('https://', 'http://127.0.0.1')):
            return '업데이트 주소가 없음'
        src = fetch_text(url + '?t=' + str(int(time.time())), 2_000_000)
        m = re.search(r"^VERSION = '([0-9.]+)'", src, re.M)
        if not m:
            raise ValueError('받은 파일에 VERSION이 없음')
        new = m.group(1)
        if ver_tuple(new) <= ver_tuple(VERSION):
            return f'지금이 최신({VERSION})'
        if 'def main()' not in src or 'ThreadingHTTPServer' not in src:
            raise ValueError('받은 파일이 서버 파일 같지 않음')
        compile(src, 'gm_server.py', 'exec')
        if not apply:
            return f'새 버전 {new} 있음'
        shutil.copy2(me, me + '.bak')
        with open(me + '.new', 'w', encoding='utf-8', newline='') as f:
            f.write(src)
        os.replace(me + '.new', me)
        with open(flag, 'w', encoding='utf-8') as f:
            f.write(new)
        upd_log(f'새 버전 {new} 받음 — 다시 켭니다')
        threading.Thread(target=restart_self, daemon=True).start()
        return f'새 버전 {new} 받음 — 30초 뒤 새로고침하세요'


def restart_self():
    """답을 보낸 뒤 프로세스를 통째로 끝낸다(os._exit). srv.shutdown()을 먼저 부르면 주 스레드가 먼저 끝나 종료 코드가 0이 되는 문제(1.0~1.4)가 있었다."""
    time.sleep(2)
    try:
        if TUNNEL_PROC[0]:
            TUNNEL_PROC[0].kill()   # 2.5: 옛 공개 주소를 쥔 터널을 끝낸다(새 서버가 새 주소를 만들고 등록)
    except Exception:
        pass
    if os.environ.get('GM_LOOP') == '1':
        os._exit(75)   # start.bat이 바로 다시 켠다
    # start.bat 없이 켠 경우: 새 창에서 스스로 다시 켜고 이 창은 닫는다
    import subprocess
    me = os.path.abspath(__file__)
    try:
        if os.name == 'nt':
            subprocess.Popen([sys.executable, me], cwd=BASE, creationflags=getattr(subprocess, 'CREATE_NEW_CONSOLE', 0))
        else:
            subprocess.Popen([sys.executable, me], cwd=BASE, start_new_session=True)
    except Exception as e:
        upd_log(f'다시 켜기 실패: {str(e)[:100]} — 수동으로 start.bat을 실행해 주세요')
        os._exit(1)
    os._exit(0)


def auto_update_loop(srv):
    SRV_REF[0] = srv
    flag = os.path.join(DATA, 'update_verify.flag')
    if os.path.exists(flag):   # 업데이트 직후: 1분 버티면 성공
        time.sleep(60)
        try:
            os.remove(flag)
        except OSError:
            pass
        upd_log(f'서버 {VERSION}로 업데이트 완료')
    while True:
        try:
            mins = max(5, float(CONF.get('update_check_min') or 10))
        except (TypeError, ValueError):
            mins = 10
        time.sleep(mins * 60)
        if not CONF.get('auto_update'):
            continue
        try:
            check_update()
        except Exception as e:
            upd_log(f'확인 실패(다음에 다시): {str(e)[:120]}')


TUNNEL_URL = ['']
TUNNEL_PROC = [None]


def publish_loop():
    """2.5: 공개 주소가 저장소에 적힌 것과 다르면 2분마다 다시 등록을 시도한다(PC를 켠 직후 망이 늦게 붙거나 GitHub가 잠시 안 될 때 대비)."""
    while True:
        time.sleep(120)
        try:
            u = TUNNEL_URL[0]
            if u and PUBLISH_STATE.get('url') != u and CONF.get('github_token'):
                print('[주소] 등록이 안 돼 있어 다시 시도합니다', flush=True)
                publish_url(u)
        except Exception as e:
            print('[주소] 재시도 실패:', str(e)[:100], flush=True)


def find_cloudflared():
    for d in (BASE, os.path.dirname(BASE), 'D:\\사진저장소\\server', 'D:\\사진저장소', os.path.join(os.environ.get('USERPROFILE', ''), 'Downloads')):
        for n in ('cloudflared.exe', 'cloudflared-windows-amd64.exe', 'cloudflared'):
            p = os.path.join(d, n)
            if os.path.isfile(p):
                return p
    return shutil.which('cloudflared')


PUBLISH_STATE = {'msg': '', 'url': ''}   # url: 저장소에 적힌 것으로 아는 주소
TUNNEL_STATE = {'msg': '준비 중'}


def publish_url(url):
    """공개 주소를 GitHub 저장소의 server-url.json에 적는다(화면이 읽어 서버를 찾음). 토큰이 없으면 건너뛴다."""
    import base64, urllib.request
    tok, repo = str(CONF.get('github_token') or ''), str(CONF.get('github_repo') or '')
    if not tok or not re.fullmatch(r'[A-Za-z0-9_\-]+/[A-Za-z0-9_.\-]+', repo):
        PUBLISH_STATE['msg'] = 'GitHub 토큰 없음'
        print('[주소] GitHub 토큰이 없어 server-url.json을 갱신하지 않습니다(github-token-setup.bat 으로 넣습니다).', flush=True)
        return
    api = f'https://api.github.com/repos/{repo}/contents/server-url.json'
    hdr = {'Authorization': 'Bearer ' + tok, 'Accept': 'application/vnd.github+json', 'User-Agent': 'gongmile-server', 'X-GitHub-Api-Version': '2022-11-28'}
    sha = None
    try:
        raw = http_get(api, 1_000_000, 20, headers=hdr)
        cur = json.loads(raw.decode('utf-8'))
        sha = cur.get('sha')
        try:
            old = json.loads(base64.b64decode(cur.get('content') or '').decode('utf-8'))
            if old.get('url') == url:
                PUBLISH_STATE['msg'] = '등록됨'
                PUBLISH_STATE['url'] = url
                print('[주소] server-url.json이 이미 같은 주소입니다.', flush=True)
                return
        except Exception:
            pass
    except Exception as e:
        if '404' not in str(e):
            print('[주소] server-url.json 확인 실패:', str(e)[:120], flush=True)
    body = {'message': '서버 주소 갱신 (' + datetime.datetime.now().strftime('%Y-%m-%d %H:%M') + ')',
            'content': base64.b64encode(json.dumps({'url': url, 'ts': int(time.time())}).encode('utf-8')).decode('ascii')}
    if sha:
        body['sha'] = sha
    try:
        payload = json.dumps(body).encode('utf-8')
        if PS_OK[0] is True:
            sh_http(api, 'PUT', hdr, body=payload, timeout=40)
        else:
            try:
                req = urllib.request.Request(api, data=payload, headers=dict(hdr, **{'Content-Type': 'application/json'}), method='PUT')
                with urllib.request.urlopen(req, timeout=30) as r:
                    r.read()
            except Exception as e1:
                if not _is_ssl_err(e1) or os.name != 'nt':
                    raise
                sh_http(api, 'PUT', hdr, body=payload, timeout=40)
                PS_OK[0] = True
        PUBLISH_STATE['msg'] = '등록됨'
        PUBLISH_STATE['url'] = url
        print('[주소] server-url.json 갱신 완료 — 1~2분 뒤 https://kwonyujin119.github.io/dash/ 가 이 서버로 붙습니다.', flush=True)
    except Exception as e:
        PUBLISH_STATE['msg'] = '서버가 직접 등록 실패(' + str(e)[:60] + ')'
        print('[주소] server-url.json 갱신 실패:', str(e)[:160], '— 2분마다 다시 시도합니다.', flush=True)


def ensure_cloudflared():
    """1.4: Windows에서 cloudflared.exe가 없으면 서버가 직접 내려받는다(PC를 만지지 않아도 공개 주소가 생기게)."""
    exe = find_cloudflared()
    if exe or os.name != 'nt':
        return exe
    import urllib.request
    url = 'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe'
    dst = os.path.join(BASE, 'cloudflared.exe')
    try:
        TUNNEL_STATE['msg'] = 'cloudflared 내려받는 중'
        print('[터널] cloudflared.exe를 내려받습니다(한 번만, 약 1분)…', flush=True)
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'gongmile-server'}), timeout=120) as r, open(dst + '.part', 'wb') as f:
                shutil.copyfileobj(r, f)
        except Exception as e1:
            if not _is_ssl_err(e1):
                raise
            print('[터널] 파이썬 인증서 오류 → curl/PowerShell로 대신 받습니다', flush=True)
            sh_http(url, 'GET', {}, out_file=dst + '.part', timeout=300)
        if os.path.getsize(dst + '.part') < 10_000_000:
            raise ValueError('받은 파일이 너무 작음')
        os.replace(dst + '.part', dst)
        print('[터널] cloudflared.exe 준비됨', flush=True)
        return dst
    except Exception as e:
        TUNNEL_STATE['msg'] = 'cloudflared 내려받기 실패: ' + str(e)[:60]
        print('[터널] cloudflared.exe 내려받기 실패:', str(e)[:120], flush=True)
        try:
            os.remove(dst + '.part')
        except OSError:
            pass
        return None



def tunnel_loop(port):
    """cloudflared로 공개 주소(https://…trycloudflare.com)를 만든다. 서버를 다시 켜면 주소가 바뀐다 → publish_url이 저장소에 적는다."""
    import subprocess
    exe = ensure_cloudflared()
    while not exe:   # 내려받기에 실패해도(인증서 문제 등) server 폴더에 cloudflared.exe를 넣어 주면 30초 안에 시작한다
        TUNNEL_STATE['msg'] = (TUNNEL_STATE['msg'] if 'cloudflared' in TUNNEL_STATE['msg'] else 'cloudflared 없음') + ' — server 폴더에 cloudflared.exe를 넣으면 바로 시작'
        time.sleep(30)
        exe = find_cloudflared()
    TUNNEL_STATE['msg'] = '공개 주소 만드는 중'
    while True:
        try:
            p = subprocess.Popen([exe, 'tunnel', '--no-autoupdate', '--url', f'http://127.0.0.1:{port}'], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding='utf-8', errors='replace', creationflags=NOWIN)
            TUNNEL_PROC[0] = p
            for line in p.stdout:
                m = re.search(r'https://(?!api\.)[a-z0-9\-]+\.trycloudflare\.com', line)
                if m and 'failed' not in line.lower() and not TUNNEL_URL[0]:
                    TUNNEL_URL[0] = m.group(0)
                    try:
                        with open(os.path.join(DATA, 'url.txt'), 'w', encoding='utf-8') as f:
                            f.write(TUNNEL_URL[0] + '\n')
                    except OSError:
                        pass
                    print('=' * 70 + f'\n  바깥(이동통신)에서 여는 주소: {TUNNEL_URL[0]}   (서버를 다시 켜면 바뀜 · data\\url.txt에도 저장)\n' + '=' * 70, flush=True)
                    threading.Thread(target=publish_url, args=(TUNNEL_URL[0],), daemon=True).start()
            p.wait()
        except OSError as e:
            TUNNEL_STATE['msg'] = 'cloudflared 실행 실패'
            print('[터널] cloudflared를 실행할 수 없습니다:', e, flush=True)
            return
        TUNNEL_URL[0] = ''
        TUNNEL_STATE['msg'] = '공개 주소 다시 만드는 중'
        time.sleep(15)



def autostart_path():
    """2.4: 윈도우 '시작프로그램' 폴더의 자동 시작 파일 경로(로그인하면 서버가 켜진다)."""
    if os.name != 'nt':
        return None
    d = os.path.join(os.environ.get('APPDATA', ''), 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup')
    return os.path.join(d, '공마일 서버 자동시작.bat') if os.path.isdir(d) else None


def autostart_get():
    p = autostart_path()
    return bool(p and os.path.exists(p))


def autostart_set(on):
    p = autostart_path()
    if not p:
        raise RuntimeError('윈도우가 아니거나 시작프로그램 폴더를 찾지 못함')
    if on:
        bat = os.path.join(BASE, 'start.bat')
        if not os.path.exists(bat):
            raise RuntimeError('start.bat이 없습니다')
        body = '@echo off\r\nrem 공마일 서버 자동 시작 (끄기: 이 파일 삭제)\r\ntimeout /t 20 /nobreak >nul\r\nstart "" /min "' + bat + '"\r\n'
        with open(p, 'w', encoding='cp949', errors='replace', newline='') as f:
            f.write(body)
        upd_log('자동 시작 켬: ' + p)
    else:
        try:
            os.remove(p)
            upd_log('자동 시작 끔')
        except FileNotFoundError:
            pass
    return autostart_get()


def lan_ip():
    import socket
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(('8.8.8.8', 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        return '127.0.0.1'


def main():
    if '--set-code' in sys.argv:
        new = re.sub(r'[\s\-]', '', ' '.join(sys.argv[sys.argv.index('--set-code') + 1:]))
        if len(new) < 6:
            print('접속코드는 6자 이상으로 정하세요.')
            sys.exit(1)
        CONF['code_hash'] = code_hash(new)
        write_conf(CONF)
        try:
            os.remove(os.path.join(DATA, '접속코드.txt'))
        except OSError:
            pass
        print('접속코드 저장 완료 (config.json 에는 해시로만 저장). 이미 켜진 서버도 다음 로그인부터 새 코드를 씁니다.')
        return
    if '--set-github-token' in sys.argv:
        raw = ' '.join(sys.argv[sys.argv.index('--set-github-token') + 1:])
        m = re.search(r'(github_pat_[A-Za-z0-9_]{20,}|ghp_[A-Za-z0-9]{20,})', raw)
        if not m:
            print('GitHub 토큰을 찾지 못했습니다. github_pat_ 또는 ghp_ 로 시작하는 토큰을 붙여 넣으세요.')
            sys.exit(1)
        CONF['github_token'] = m.group(1)
        write_conf(CONF)
        print('GitHub 토큰 저장 완료 (' + m.group(1)[:14] + '…). 서버를 켜면 공개 주소를 저장소에 자동으로 적습니다.')
        return
    if '--set-db-dir' in sys.argv:
        d = ' '.join(sys.argv[sys.argv.index('--set-db-dir') + 1:]).strip().strip('"')
        if not d:
            print('폴더 경로를 적어 주세요. 예: --set-db-dir "D:\\1. 공마일DB"')
            sys.exit(1)
        os.makedirs(d, exist_ok=True)
        CONF['db_dir'] = d
        write_conf(CONF)
        print('공마일DB 폴더 저장 완료:', d, '(서버를 다시 켜면 적용)')
        return
    first_code = ''
    if not CONF.get('code_hash'):   # 처음 켤 때: 접속코드를 만들어 보여 준다
        first_code = ''.join(secrets.choice('0123456789') for _ in range(8))
        CONF['code_hash'] = code_hash(first_code)
        write_conf(CONF)
        try:
            with open(os.path.join(DATA, '접속코드.txt'), 'w', encoding='utf-8-sig') as f:
                f.write('공마일 접속코드: ' + first_code + '\r\n폰과 PC 의 공마일 화면에 한 번씩 넣습니다. 넣은 뒤에는 이 파일을 지워도 됩니다.\r\n바꾸기: set-code.bat\r\n')
        except OSError:
            pass
    if str(CONF.get('db_dir') or '') != DBDIR:
        CONF['db_dir'] = DBDIR
        write_conf(CONF)
    port = int(to_int(CONF.get('port'), 4849, 1, 65535))
    srv = None
    for attempt in range(15):   # 업데이트로 다시 켤 때 이전 프로세스가 포트를 놓을 때까지 잠깐 기다린다
        try:
            srv = Server(('0.0.0.0', port), H)
            break
        except OSError as e:
            if attempt == 14:
                print('[오류] 서버를 시작하지 못했습니다:', e)
                print(f'  포트 {port}을(를) 다른 프로그램이 쓰고 있을 수 있습니다. data\\config.json 의 port 를 바꿔 보세요.')
                sys.exit(1)
            time.sleep(1)
    line = '=' * 70
    print(line)
    print(f'  공마일 서버 {VERSION}   종료: 이 창에서 Ctrl+C')
    print(f'  화면:             https://kwonyujin119.github.io/dash/   (이 PC 는 바로 붙습니다)')
    print(f'  공마일DB 폴더:    {DBDIR}')
    if first_code:
        print(f'  접속코드:         {first_code}   ← 폰과 PC 의 공마일 화면에 한 번씩 넣으세요 (data\\접속코드.txt 에도 적어 둠)')
    else:
        print(f'  접속코드:         설정됨 (바꾸기: set-code.bat)')
    print(f'  자동 업데이트:    {"켜짐(10분마다 확인)" if CONF.get("auto_update") else "꺼짐"}')
    print(f'  바깥 접속:        ' + ('cloudflared 없음 — start.bat 이 받지 못했으면 server 폴더에 cloudflared.exe 를 넣어 주세요' if not find_cloudflared() else ('공개 주소 만드는 중… (아래에 뜸)' if str(CONF.get('tunnel') or 'auto') != 'off' else '꺼짐')))
    print(line, flush=True)
    print(f'  [정상] 서버 정상 작동 중 — 포트 {port}. 이 창을 닫으면 서버가 꺼집니다(최소화는 됩니다).', flush=True)
    threading.Thread(target=auto_update_loop, args=(srv,), daemon=True).start()
    if str(CONF.get('tunnel') or 'auto') != 'off':
        threading.Thread(target=tunnel_loop, args=(port,), daemon=True).start()
        threading.Thread(target=publish_loop, daemon=True).start()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print('\n종료합니다.')


if __name__ == '__main__':
    main()
