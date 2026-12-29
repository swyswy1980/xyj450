#!/bin/bash
# 西游记 Pi 登录网关安装 (部署机 Debian 13, root 运行)
# 版本: v0.4
# 日期: 2026-12-28 15:50 CST
# 更新: v0.4 /play与ws须Pi登录; v1.3 同步网关 v1.6; v1.2 根路径介绍页+/play 终端; v1.1 去 X-Frame-Options
# 作者: wen 与 Muse
# 菜单: 1 安装/更新 2 卸载 3 状态 0 退出
set -uo pipefail
DIR=/opt/xyj/pi-login
CADDYFILE=/etc/caddy/Caddyfile

need_root() { [ "$(id -u)" = "0" ] || { echo "错误: 请用 root 执行"; return 1; }; }

do_install() {
    need_root || return 1
    mkdir -p "$DIR"
    cp /opt/xyj/pi-login-gateway.py "$DIR/pi-login-gateway.py"
    chown -R muse:muse "$DIR"
    cat > /etc/systemd/system/pi-login.service <<EOF
[Unit]
Description=Xiyouji Pi login gateway
After=network.target
[Service]
User=muse
WorkingDirectory=$DIR
Environment=PI_SANDBOX=true
ExecStart=/usr/bin/python3 $DIR/pi-login-gateway.py
Restart=always
[Install]
WantedBy=multi-user.target
EOF
    if ! grep -q "18080" "$CADDYFILE"; then
        cp -a "$CADDYFILE" "$CADDYFILE.before-pi-login"
        python3 - <<'PYEOF'
p="/etc/caddy/Caddyfile"; s=open(p).read()
old="    handle {\n        reverse_proxy 127.0.0.1:8888\n    }"
new=("    @pi path /pi /pi/*\n"
     "    handle @pi {\n        reverse_proxy 127.0.0.1:18080\n    }\n" + old)
assert old in s, "Caddyfile pattern not found"
open(p,"w").write(s.replace(old,new)); print("Caddyfile patched")
PYEOF
    fi
    sed -i '/X-Frame-Options/d' "$CADDYFILE"
    if ! grep -q "@root" "$CADDYFILE"; then
        python3 - <<'PYEOF2'
p="/etc/caddy/Caddyfile"; s=open(p).read()
old="    handle {\n        reverse_proxy 127.0.0.1:8888\n    }"
new=("    @ws header Connection *Upgrade*\n"
     "    handle @ws {\n        reverse_proxy 127.0.0.1:8888\n    }\n"
     "    @root path /\n"
     "    handle @root {\n        reverse_proxy 127.0.0.1:18080\n    }\n"
     "    @play path /play\n"
     "    handle @play {\n        rewrite * /index.html\n        reverse_proxy 127.0.0.1:8888\n    }\n" + old)
assert old in s, "Caddyfile handle pattern not found"
open(p,"w").write(s.replace(old,new)); print("root landing patched")
PYEOF2
    fi
    if ! grep -q "forward_auth" "$CADDYFILE"; then
        python3 - <<'PYEOF3'
p="/etc/caddy/Caddyfile"; s=open(p).read()
s=s.replace("    handle @ws {\n        reverse_proxy 127.0.0.1:8888\n    }",
            "    handle @ws {\n        forward_auth 127.0.0.1:18080 {\n            uri /pi/check\n        }\n        reverse_proxy 127.0.0.1:8888\n    }")
s=s.replace("    handle @play {\n        rewrite * /index.html",
            "    handle @play {\n        forward_auth 127.0.0.1:18080 {\n            uri /pi/check\n        }\n        rewrite * /index.html")
open(p,"w").write(s); print("play gate patched")
PYEOF3
    fi
    caddy validate --config "$CADDYFILE" || { echo "Caddy 配置校验失败"; return 1; }
    systemctl daemon-reload
    systemctl enable pi-login
    systemctl restart pi-login
    systemctl reload caddy || systemctl restart caddy
    sleep 2
    curl -s http://127.0.0.1:18080/pi/health; echo
    echo "完成。Pi Browser 打开 https://xyj450.duckdns.org/pi 测试登录"
}

do_uninstall() {
    need_root || return 1
    systemctl disable --now pi-login 2>/dev/null
    rm -f /etc/systemd/system/pi-login.service
    [ -f "$CADDYFILE.before-pi-login" ] && cp -a "$CADDYFILE.before-pi-login" "$CADDYFILE"
    systemctl daemon-reload; systemctl reload caddy || systemctl restart caddy
    echo "已卸载 (映射数据库保留在 $DIR)"
}

do_status() {
    systemctl status pi-login --no-pager | head -8
    curl -s http://127.0.0.1:18080/pi/health; echo
}

while true; do
    echo "===== 西游记 Pi 登录网关 ====="
    echo "1 安装/更新  2 卸载  3 状态  0 退出"
    read -r -p "选择: " c
    case "$c" in
        1) do_install ;; 2) do_uninstall ;; 3) do_status ;; 0) exit 0 ;;
        *) echo "无效选择" ;;
    esac
done
