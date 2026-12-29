#!/bin/bash
# 西游记 Pi 生态 HTTPS 反代安装脚本 (适用: 西游记部署机 Debian 13, root 运行)
# 版本: v1.0
# 日期: 2026-12-28
# 作者: wen 与 Muse
# 作用: 安装 Caddy, 把域名 HTTPS 反代到本机 FluffOS 8888, 自动签 Let's Encrypt 证书
#       /validation-key.txt /privacy /tos 由静态目录提供, 其余流量反代游戏
# 菜单: 1 安装/更新 2 卸载(恢复原 Caddyfile) 3 查看状态 0 退出
set -uo pipefail
DOMAIN="${DOMAIN:-xyj450.duckdns.org}"
STATIC_DIR="/var/www/xyj"
CADDYFILE="/etc/caddy/Caddyfile"
BACKUP="/etc/caddy/Caddyfile.before-xyj"

need_root() { [ "$(id -u)" = "0" ] || { echo "错误: 请用 root 执行"; return 1; }; }

do_install() {
    need_root || return 1
    local input
    read -r -p "域名 [$DOMAIN]: " input
    [ -n "$input" ] && DOMAIN="$input"
    echo "先确认 DNS: $DOMAIN 应解析到本机公网 IP"
    getent hosts "$DOMAIN" || echo "警告: 暂时解析不到, 证书签发会失败, 先等 DNS 生效"
    if ! command -v caddy >/dev/null 2>&1; then
        apt-get update && apt-get install -y caddy || { echo "Caddy 安装失败"; return 1; }
    fi
    mkdir -p "$STATIC_DIR"
    [ -f "$STATIC_DIR/validation-key.txt" ] || echo "placeholder" > "$STATIC_DIR/validation-key.txt"
    cat > "$STATIC_DIR/privacy.html" <<'HTMLEOF'
<!doctype html><html lang="zh"><head><meta charset="utf-8"><title>隐私政策 - 西游记 MUD</title></head>
<body><h1>隐私政策</h1><p>本游戏免费运营。Pi 登录仅用于确认身份并映射游戏角色,我们只保存 Pi 用户 ID 与游戏 ID 的对应关系及游戏存档,不收集助记词、钱包私钥或支付信息,不向第三方出售数据。删除角色或联系管理员可删除对应数据。</p></body></html>
HTMLEOF
    cat > "$STATIC_DIR/tos.html" <<'HTMLEOF'
<!doctype html><html lang="zh"><head><meta charset="utf-8"><title>服务条款 - 西游记 MUD</title></head>
<body><h1>服务条款</h1><p>本游戏为免费怀旧文字 MUD,按现状提供,不保证不间断运行。禁止利用漏洞破坏游戏、骚扰他人或冒充管理员;违规角色可被冻结或删除。游戏数据可能因维护回档,请勿在游戏中存放重要信息。</p></body></html>
HTMLEOF
    [ -f "$CADDYFILE" ] && [ ! -f "$BACKUP" ] && cp -a "$CADDYFILE" "$BACKUP"
    cat > "$CADDYFILE" <<EOF
$DOMAIN {
    encode gzip
    header {
        X-Content-Type-Options nosniff
        X-Frame-Options SAMEORIGIN
        Referrer-Policy no-referrer
    }
    @static path /validation-key.txt /privacy /privacy.html /tos /tos.html
    handle @static {
        root * $STATIC_DIR
        try_files {path} {path}.html
        file_server
    }
    handle {
        reverse_proxy 127.0.0.1:8888
    }
}
EOF
    caddy validate --config "$CADDYFILE" || { echo "配置校验失败, 未重启"; return 1; }
    systemctl enable --now caddy
    systemctl reload caddy || systemctl restart caddy
    echo "完成。验证: curl -I https://$DOMAIN/ 和 https://$DOMAIN/validation-key.txt"
    echo "把 Pi 后台给的 validation key 写进 $STATIC_DIR/validation-key.txt 后再点验证"
}

do_uninstall() {
    need_root || return 1
    if [ -f "$BACKUP" ]; then
        cp -a "$BACKUP" "$CADDYFILE"
        systemctl reload caddy || systemctl restart caddy
        echo "已恢复原 Caddyfile"
    else
        systemctl disable --now caddy
        echo "无原配置备份, 已停用 Caddy"
    fi
}

do_status() {
    systemctl status caddy --no-pager -l | head -15
    echo "--- 监听 ---"; ss -tlnp | grep -E ':80 |:443 |:8888 ' || true
    echo "--- 本机验证 ---"; curl -skI --max-time 8 "https://$DOMAIN/" | head -5
}

menu() {
    while true; do
        echo; echo "===== 西游记 HTTPS 反代 ($DOMAIN) ====="
        echo "1. 安装/更新"; echo "2. 卸载"; echo "3. 查看状态"; echo "0. 退出"
        read -r -p "请选择: " c
        case "$c" in
            1) do_install ;; 2) do_uninstall ;; 3) do_status ;;
            0) echo "退出"; return 0 ;; *) echo "无效选择" ;;
        esac
    done
}
case "${1:-menu}" in
    install) DOMAIN="${2:-$DOMAIN}"; do_install ;;
    uninstall) do_uninstall ;; status) do_status ;; menu) menu ;;
    *) echo "用法: bash $0 [install|uninstall|status]"; exit 1 ;;
esac
