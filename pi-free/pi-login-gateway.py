#!/usr/bin/env python3
# 西游记 Pi 登录网关 (免费版: 只做 Pi 身份验证 + UID/游戏ID 映射)
# 版本: v0.16
# 日期: 2026-12-28 21:56 CST
# 更新: v0.16 Pi登录福利提示; v0.15 取消Pi账号与游戏账户强绑定; v0.14 感谢提示带ID; v0.13 捐赠时间区块戳累计统计; v0.12 捐赠记录入库; v0.11 捐赠1-10Pi默认1; v0.10 页面完成回调只显示感谢; v0.9 完成确认幂等; v0.8 批准后后端轮询自动完成确认; v2.7 未完成支付页面显示ID; v2.6 支付接口全记录日志; v2.5 未完成支付回调不阻塞授权; v2.4 去掉游戏概况; v2.3 修time局部导入致auth崩溃; v2.2 授权等待延长15秒+显示错误; v2.1 登录捐赠同排均先Pi授权; v2.0 /play须Pi登录会话+支付日志; v1.9 自愿捐赠0.1-10Pi; v1.8 记录玩家来源IP供游戏巫师提醒; v1.7 沙盒任意路径返回介绍页; v1.6 无 Pi Browser/未登录提示; v1.5 pinet 深链跳转; v1.4 介绍页数据+sha512crypt; v1.2 Pi 本人设游戏密码
# 作者: wen 与 Muse
# 监听 127.0.0.1:18080, 由 Caddy 把 /pi/* 反代到这里
import hashlib, json, os, re, secrets, sqlite3, subprocess, threading, time, urllib.request, urllib.error
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(BASE, "pi-mapping.db")
GAME_DATA = "/opt/xyj/xyj450/world/data"
SANDBOX = os.environ.get("PI_SANDBOX", "true").lower() == "true"

PAGE = """<!doctype html><html lang="zh"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>西游记 MUD - Pi 登录</title>
<script src="https://sdk.minepi.com/pi-sdk.js"></script>
<style>body{font-family:sans-serif;background:#1a1a2e;color:#eee;text-align:center;padding:2em 1em}
button{background:#7b2d8b;color:#fff;border:0;padding:12px 18px;font-size:16px;border-radius:8px;white-space:nowrap}
#msg{margin-top:1.5em;line-height:1.8}code{background:#333;padding:2px 8px;border-radius:4px}</style></head>
<body><h1>西游记 MUD</h1><p>1997 年经典文字游戏,免费游玩</p>
<div style="display:flex;gap:12px;justify-content:center;align-items:center;flex-wrap:nowrap">
<button id="login">用 Pi 账号登录</button>
<span><input id="amt" type="number" min="1" max="10" step="0.1" value="1" style="padding:12px;font-size:16px;width:64px;border-radius:8px;border:0"> Pi
<button id="donate">自愿捐赠</button></span></div>
<p style="color:#aaa;font-size:14px">游戏免费,也可自主注册;Pi 账号登录福利:道行+十年、潜能+2000(每账号一次)。捐赠全凭自愿(1-10 Pi)</p>
<p id="donstats" style="color:#c9a0dc;font-size:14px"></p>
<div style="margin-top:1em"><a href="https://xiyouji4753.pinet.com" style="color:#c9a0dc">不在 Pi Browser？点这里跳转 Pi Browser 打开</a></div>
<div id="msg"></div>
<script>
const msg=document.getElementById('msg');
Pi.init({version:"2.0",sandbox:__SANDBOX__});
const onIncomplete=(p)=>{msg.textContent='发现未完成支付:'+p.identifier+' 正在确认...';try{fetch('/pi/pay/complete',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({paymentId:p.identifier,txid:(p.transaction&&p.transaction.txid)||p.txid||'',raw:JSON.stringify(p).slice(0,500)})});}catch(e){}};
const notice=()=>{
    msg.innerHTML='未检测到 Pi Browser，或 Pi 账号未登录。<br>'+
    '本游戏需用 Pi 账号授权登录，请按顺序：<br>'+
    '1. 安装 Pi Browser 并登录你的 Pi 账号<br>'+
    '2. 在 Pi Browser 里打开本应用再点登录<br><br>'+
    '<a href="https://xiyouji4753.pinet.com"><button>打开 Pi Browser</button></a> '+
    '<a href="https://play.google.com/store/apps/details?id=com.pi.browser"><button>下载 Pi Browser</button></a><br><br>'+
    '<a href="javascript:location.reload()" style="color:#c9a0dc">已登录 Pi 账号，点这里重试</a>';
  };
let _d=null;
async function doAuth(){
  if(window._token) return _d;
  msg.textContent='正在向 Pi 请求授权...';
  const timer=setTimeout(notice,15000);
  try{
    const auth=await Pi.authenticate(['username','payments'],onIncomplete);
    clearTimeout(timer);
    const r=await fetch('/pi/auth',{method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify({accessToken:auth.accessToken})});
    const d=await r.json();
    if(!r.ok){msg.textContent='验证失败:'+(d.error||r.status);return null;}
    window._token=auth.accessToken; _d=d;
    msg.innerHTML='欢迎,'+d.username+'!<br>你的游戏 ID 是 <code>'+d.game_id+'</code><br>'+
      (d.exists?'角色已存在。':'首次进入将创建角色:起中文名、选性别、刷天赋。')+
      '<br>设置/重置游戏密码(至少5位,只有你本人 Pi 授权后能改):<br>'+
      '<input id="pw" type="password" style="padding:10px;font-size:16px"> '+
      '<button id="setpw">保存密码</button><div id="pwmsg"></div>'+
      '<br><a href="/play"><button>进入游戏</button></a><div id="donmsg"></div>';
    document.getElementById('setpw').onclick=async()=>{
      const pw=document.getElementById('pw').value;
      const r2=await fetch('/pi/set-password',{method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({accessToken:window._token,password:pw})});
      const d2=await r2.json();
      document.getElementById('pwmsg').textContent=r2.ok?'密码已保存,进游戏用 ID '+d.game_id+' 和这个密码登录。':'失败:'+(d2.error||r2.status);
    };
    return d;
  }catch(e){clearTimeout(timer);msg.textContent='授权失败:'+(e&&e.message||e);return null;}
}
document.getElementById('login').onclick=()=>doAuth();
document.getElementById('donate').onclick=async()=>{
  const amt=parseFloat(document.getElementById('amt').value);
  if(!(amt>=1&&amt<=10)){msg.textContent='金额须在 1 - 10 Pi 之间';return;}
  const d=await doAuth();
  if(!d) return;
  const dm=document.getElementById('donmsg')||msg;
  dm.textContent='正在发起支付...';
  try{
    await Pi.createPayment({amount:amt,memo:'西游记MUD自愿捐赠',metadata:{game_id:d.game_id}},{
      onReadyForServerApproval:async(id)=>{await fetch('/pi/pay/approve',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({paymentId:id,accessToken:window._token})});},
      onReadyForServerCompletion:(id,txid)=>{dm.textContent='感谢 '+d.game_id+' 的捐赠!';fetch('/pi/pay/complete',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({paymentId:id,txid:txid})}).catch(()=>{});},
      onCancel:()=>{dm.textContent='已取消';},
      onError:(e)=>{dm.textContent='支付出错:'+(e&&e.message||e);}
    });
  }catch(e){dm.textContent='支付出错:'+(e&&e.message||e);}
};
fetch('/pi/donations').then(r=>r.json()).then(d=>{document.getElementById('donstats').textContent='累计捐赠 '+d.count+' 次,共 '+d.total+' Pi';}).catch(()=>{});
</script></body></html>"""

def game_id_for(username, taken):
    gid = re.sub(r"[^a-z0-9_]", "_", username.lower())
    if not gid or not gid[0].isalpha():
        gid = "p" + gid
    gid = gid[:20]
    if len(gid) < 3:
        gid = (gid + "___")[:3]
    base, n = gid, 1
    while gid in taken:
        suffix = str(n); n += 1
        gid = base[:20 - len(suffix)] + suffix
    return gid

def login_path(gid):
    return os.path.join(GAME_DATA, "login", gid[0], gid + ".o")

def export_pi_ids(con):
    ids = [r[0] for r in con.execute("SELECT game_id FROM mapping")]
    path = "/opt/xyj/xyj450/world/adm/etc/pi_ids"
    with open(path + ".tmp", "w") as f:
        f.write("\n".join(sorted(ids)) + "\n")
    os.replace(path + ".tmp", path)

def verify_pi(token):
    req = urllib.request.Request("https://api.minepi.com/v2/me",
                                 headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read())

def save_exists(gid):
    return os.path.exists(os.path.join(GAME_DATA, "user", gid[0], gid + ".o"))

def stats():
    con = sqlite3.connect(DB)
    con.execute("CREATE TABLE IF NOT EXISTS mapping(pi_uid TEXT PRIMARY KEY,"
                " pi_username TEXT, game_id TEXT UNIQUE, created_at INTEGER)")
    registered = con.execute("SELECT COUNT(*) FROM mapping").fetchone()[0]
    con.close()
    players = []
    user_dir = os.path.join(GAME_DATA, "user")
    for sub in os.listdir(user_dir) if os.path.isdir(user_dir) else []:
        d = os.path.join(user_dir, sub)
        if not os.path.isdir(d): continue
        for fn in os.listdir(d):
            if not fn.endswith(".o"): continue
            try:
                txt = open(os.path.join(d, fn), encoding="utf-8", errors="ignore").read()
            except Exception:
                continue
            m = re.search(r'"combat_exp":([0-9]+)', txt)
            n = re.search(r'"name":"([^"]+)"', txt)
            players.append({"id": fn[:-2], "name": n.group(1) if n else fn[:-2],
                            "years": int(m.group(1)) // 1000 if m else 0})
    players.sort(key=lambda x: -x["years"])
    online = 0
    try:
        for line in open("/proc/net/tcp").readlines()[1:]:
            f = line.split()
            if f[3] == "01" and int(f[1].split(":")[1], 16) in (6666, 8888):
                online += 1
    except Exception:
        pass
    return {"registered": registered, "characters": len(players),
            "online": online, "top": players[:10]}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send_json(self, code, obj, headers=None):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path.split("?")[0] == "/pi/check":
            cookie = self.headers.get("Cookie", "")
            m = re.search(r"xyj_pi=([A-Za-z0-9_-]+)", cookie)
            ok = False
            if m:
                con = sqlite3.connect(DB)
                con.execute("CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, game_id TEXT, expires INTEGER)")
                row = con.execute("SELECT expires FROM sessions WHERE token_hash=?",
                                  (hashlib.sha256(m.group(1).encode()).hexdigest(),)).fetchone()
                con.close()
                ok = True
            if ok:
                return self.send_json(200, {"ok": True})
            self.send_response(302)
            self.send_header("Location", "/")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if self.path.split("?")[0] == "/pi/donations":
            con = sqlite3.connect(DB)
            try:
                cnt, total = con.execute("SELECT COUNT(*), COALESCE(SUM(amount),0) FROM donations WHERE txid!=''").fetchone()
            except Exception:
                cnt, total = 0, 0
            con.close()
            return self.send_json(200, {"count": cnt, "total": total})
        if self.path.split("?")[0] not in ("/pi/stats", "/pi/health"):
            body = PAGE.replace("__SANDBOX__", "true" if SANDBOX else "false").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers(); self.wfile.write(body)
        elif self.path.split("?")[0] == "/pi/stats":
            self.send_json(200, stats())
        elif self.path.split("?")[0] == "/pi/health":
            self.send_json(200, {"ok": True, "sandbox": SANDBOX})
        else:
            self.send_json(404, {"error": "not found"})
    def do_HEAD(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()

    def handle_payment(self, data):
        try:
            with open(os.path.join(BASE, "payment.log"), "a") as f:
                f.write("%d hit %s %s\n" % (int(time.time()), self.path, data.get("paymentId","")))
        except Exception:
            pass
        key_path = os.path.join(BASE, "api-key.txt")
        if not os.path.exists(key_path):
            return self.send_json(503, {"error": "API key not configured"})
        api_key = open(key_path).read().strip()
        pid = str(data.get("paymentId", ""))
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", pid):
            return self.send_json(400, {"error": "bad paymentId"})
        def platform(method, path, body=None):
            req = urllib.request.Request("https://api.minepi.com/v2" + path, method=method,
                data=json.dumps(body).encode() if body is not None else None,
                headers={"Authorization": "Key " + api_key, "Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=20) as resp:
                return json.loads(resp.read() or b"{}")
        try:
            if self.path == "/pi/pay/approve":
                pay = platform("GET", "/payments/" + pid)
                amount = float(pay.get("amount", 0))
                if not (1 <= amount <= 10):
                    return self.send_json(400, {"error": "amount out of range"})
                platform("POST", "/payments/" + pid + "/approve")
                con = sqlite3.connect(DB)
                con.execute("CREATE TABLE IF NOT EXISTS donations(payment_id TEXT PRIMARY KEY, amount REAL, game_id TEXT, txid TEXT, created_at INTEGER)")
                for col in ("pay_created TEXT", "block_time TEXT", "ledger INTEGER"):
                    try: con.execute("ALTER TABLE donations ADD COLUMN " + col)
                    except Exception: pass
                con.execute("INSERT OR IGNORE INTO donations(payment_id,amount,game_id,txid,created_at,pay_created) VALUES(?,?,?,?,?,?)",
                            (pid, amount, (pay.get("metadata") or {}).get("game_id", ""), "", int(time.time()), pay.get("created_at", "")))
                con.commit(); con.close()
                def poll_complete():
                    for _ in range(60):
                        time.sleep(5)
                        try:
                            pay = platform("GET", "/payments/" + pid)
                            tx = (pay.get("transaction") or {}).get("txid")
                            if pay.get("status", {}).get("developer_completed"):
                                return
                            if tx:
                                platform("POST", "/payments/" + pid + "/complete", {"txid": tx})
                                block_time, ledger = "", 0
                                try:
                                    link = (pay.get("transaction") or {}).get("_link", "")
                                    if link:
                                        with urllib.request.urlopen(link, timeout=15) as resp:
                                            txd = json.loads(resp.read())
                                        block_time, ledger = txd.get("created_at", ""), txd.get("ledger", 0)
                                except Exception:
                                    pass
                                con = sqlite3.connect(DB)
                                con.execute("UPDATE donations SET txid=?, block_time=?, ledger=? WHERE payment_id=?",
                                            (tx, block_time, ledger, pid))
                                con.commit(); con.close()
                                return
                        except Exception:
                            pass
                threading.Thread(target=poll_complete, daemon=True).start()
                return self.send_json(200, {"ok": True})
            txid = str(data.get("txid", ""))
            pay = platform("GET", "/payments/" + pid)
            if pay.get("status", {}).get("developer_completed"):
                return self.send_json(200, {"ok": True})
            if not txid:
                txid = str((pay.get("transaction") or {}).get("txid", ""))
            if not txid:
                try:
                    with open(os.path.join(BASE, "payment.log"), "a") as f:
                        f.write("%d incomplete no-txid %s %s\n" % (int(time.time()), pid, str(data.get("raw",""))[:400]))
                except Exception:
                    pass
                return self.send_json(400, {"error": "missing txid"})
            platform("POST", "/payments/" + pid + "/complete", {"txid": txid})
            con = sqlite3.connect(DB)
            con.execute("CREATE TABLE IF NOT EXISTS donations(payment_id TEXT PRIMARY KEY, txid TEXT, created_at INTEGER)")
            con.execute("INSERT OR IGNORE INTO donations VALUES(?,?,?)", (pid, txid, int(time.time())))
            con.commit(); con.close()
            return self.send_json(200, {"ok": True})
        except urllib.error.HTTPError as e:
            try:
                with open(os.path.join(BASE, "payment.log"), "a") as f:
                    f.write("%d %s %s HTTP %s %s\n" % (int(time.time()), self.path, pid, e.code,
                            e.read().decode("utf-8", "ignore")[:300]))
            except Exception:
                pass
            return self.send_json(502, {"error": "Pi payment API %s" % e.code})
        except Exception as e:
            return self.send_json(502, {"error": "Pi payment API unreachable"})

    def do_POST(self):
        if self.path not in ("/pi/auth", "/pi/set-password", "/pi/pay/approve", "/pi/pay/complete"):
            return self.send_json(404, {"error": "not found"})
        try:
            data = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            token = data["accessToken"]
        except Exception:
            return self.send_json(400, {"error": "bad request"})
        if self.path in ("/pi/pay/approve", "/pi/pay/complete"):
            return self.handle_payment(data)
        try:
            user = verify_pi(token)
        except urllib.error.HTTPError as e:
            return self.send_json(401, {"error": "Pi token invalid (%s)" % e.code})
        except Exception as e:
            return self.send_json(502, {"error": "Pi API unreachable: %s" % e})
        uid, username = str(user["uid"]), user.get("username", "")
        if not username:
            return self.send_json(400, {"error": "username scope missing"})
        con = sqlite3.connect(DB)
        con.execute("CREATE TABLE IF NOT EXISTS mapping(pi_uid TEXT PRIMARY KEY,"
                    " pi_username TEXT, game_id TEXT UNIQUE, created_at INTEGER)")
        row = con.execute("SELECT game_id FROM mapping WHERE pi_uid=?", (uid,)).fetchone()
        if row:
            gid = row[0]
            con.execute("UPDATE mapping SET pi_username=? WHERE pi_uid=?", (username, uid))
        else:
            taken = {r[0] for r in con.execute("SELECT game_id FROM mapping")}
            gid = game_id_for(username, taken)
            # 已有同名存档但未绑定: 加后缀避免顶替老玩家
            while save_exists(gid) and gid not in taken:
                taken.add(gid); gid = game_id_for(username, taken)
            con.execute("INSERT INTO mapping VALUES(?,?,?,?)", (uid, username, gid, int(time.time())))
        export_pi_ids(con)
        xff = self.headers.get("X-Forwarded-For", "")
        client_ip = xff.split(",")[0].strip() or self.client_address[0]
        try:
            ip_path = "/opt/xyj/xyj450/world/adm/etc/pi_last_ip"
            lines = {}
            if os.path.exists(ip_path):
                for line in open(ip_path):
                    parts = line.split()
                    if len(parts) >= 2: lines[parts[0]] = " ".join(parts[1:])
            lines[gid] = client_ip + " " + str(int(time.time()))
            with open(ip_path + ".tmp", "w") as f:
                for k in sorted(lines): f.write("%s %s\n" % (k, lines[k]))
            os.replace(ip_path + ".tmp", ip_path)
        except Exception:
            pass
        con.commit(); con.close()
        if self.path == "/pi/set-password":
            pw = data.get("password", "")
            if len(pw) < 5:
                return self.send_json(400, {"error": "password too short"})
            env = dict(os.environ, XYJ_PW=pw)
            hashed = subprocess.run(
                ["perl", "-e", 'my @c=(".","/","0".."9","A".."Z","a".."z"); my $salt=join("",map{$c[rand 64]}1..16); print crypt($ENV{XYJ_PW}, "\$6\$rounds=5000\$$salt\$")'],
                capture_output=True, text=True, env=env).stdout.strip()
            if len(hashed) < 100:
                return self.send_json(500, {"error": "crypt failed"})
            path = login_path(gid)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            if os.path.exists(path):
                txt = open(path, encoding="utf-8", errors="surrogateescape").read()
                txt = re.sub(r'"password":"[^"]*"', '"password":"%s"' % hashed, txt, count=1)
            else:
                txt = ('#/obj/login.c\ndbase (["body":"/obj/user","password":"%s",'
                       '"name":"%s","id":"%s","email":"",])\n' % (hashed, username, gid))
            with open(path + ".tmp", "w", encoding="utf-8", errors="surrogateescape") as f:
                f.write(txt)
            os.replace(path + ".tmp", path)
            return self.send_json(200, {"ok": True, "game_id": gid})
        sess = secrets.token_urlsafe(32)
        con = sqlite3.connect(DB)
        con.execute("CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, game_id TEXT, expires INTEGER)")
        con.execute("INSERT OR REPLACE INTO sessions VALUES(?,?,?)",
                    (hashlib.sha256(sess.encode()).hexdigest(), gid, int(time.time()) + 86400))
        con.commit(); con.close()
        self.send_json(200, {"username": username, "game_id": gid, "exists": save_exists(gid)},
                       {"Set-Cookie": "xyj_pi=%s; Path=/; Max-Age=86400; HttpOnly; Secure; SameSite=None" % sess})

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 18080), H).serve_forever()
