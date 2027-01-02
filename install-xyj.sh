#!/bin/bash
# 西游记MUD 一键安装
# 作者: wen 与 Muse
# 日期: 2026-12-29
#
# 适用环境:
#   - Debian 12 / 13 (trixie 已实测: 1核 / 966MB内存 / 25G磁盘 VPS)
#   - root 权限, systemd, apt 包管理
#   - 能出网访问 GitHub、Debian apt 源; Debian 13 还需访问
#     #   - 端口 5555 / 6666 / 8888 未被占用 (5555/6666 telnet, 8888 网页客户端)
#   - 内存不足 1G 且无 swap 时脚本临时加 2G swap 编译, 完后自动删除
#   - 不适用于: 无 systemd 的容器、非 apt 系发行版、国内出网受限机器
#
# 驱动为 FluffOS v2026.1202.0, 用 PCRE2 (libpcre2-dev), Debian 12/13 都有。
#
# 用法: 在 VPS 上以 root 执行  bash install-xyj.sh
# 做什么:
#   1. 建专用运行账号 xyj (无登录权限), 游戏文件限于 /opt/xyj
#   2. 拉取 swyswy1980/xyj450 (master 修改版, 含 2026-12-26 三轮修复)
#      + 编译 FluffOS v2026.1202.0 驱动, systemd 开机自启
#   3. 每日备份玩家存档 (保留28天)
set -e

[ "$(id -u)" = "0" ] || { echo "请用 root 执行: bash install-xyj.sh"; exit 1; }

INSTALL_DIR=/opt/xyj
MUD_USER=xyj

echo "==> 1/7 建专用运行账号 xyj (无登录)"
id "$MUD_USER" >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin "$MUD_USER"
mkdir -p "$INSTALL_DIR"
chown "$MUD_USER:$MUD_USER" "$INSTALL_DIR"

echo "==> 2/7 小内存保护: 内存不足1G且无swap时, 临时加2G swap供编译"
SWAP_ADDED=0
MEM_MB=$(free -m | awk '/^Mem:/{print $2}')
SWAP_MB=$(free -m | awk '/^Swap:/{print $2}')
if [ "$MEM_MB" -lt 1024 ] && [ "$SWAP_MB" -eq 0 ] && [ ! -f /swapfile-xyj ]; then
  fallocate -l 2G /swapfile-xyj
  chmod 600 /swapfile-xyj
  mkswap /swapfile-xyj >/dev/null
  swapon /swapfile-xyj
  SWAP_ADDED=1
  echo "    已临时启用 /swapfile-xyj, 编译完自动删除"
fi

echo "==> 3/7 安装编译依赖"
apt update
apt install -y build-essential cmake bison libicu-dev libssl-dev \
  libpcre2-dev libevent-dev zlib1g-dev git telnet curl ca-certificates

echo "==> 4/7 拉取源码 (xyj450 mudlib + FluffOS v2026.1202.0 驱动)"
cd "$INSTALL_DIR"
[ -d xyj450 ] || git clone --depth 1 https://github.com/swyswy1980/xyj450.git
git config --global --add safe.directory "$INSTALL_DIR/xyj450" 2>/dev/null || true
[ -d fluffos ] || git clone --depth 1 --branch v2026.1202.0 \
  https://github.com/fluffos/fluffos.git

echo "==> 5/7 编译驱动 (1核约3-5分钟, 请耐心等)"
cd "$INSTALL_DIR/fluffos"
mkdir -p build && cd build
cmake -DCMAKE_BUILD_TYPE=Release -DUSE_JEMALLOC=OFF -DPACKAGE_DB=OFF \
  -DPACKAGE_FFI=OFF -DPACKAGE_JSBRIDGE=OFF ..
make -j1

if [ "$SWAP_ADDED" = "1" ]; then
  swapoff /swapfile-xyj && rm -f /swapfile-xyj
  echo "    临时 swap 已删除"
fi

echo "==> 6/7 目录权限 + systemd 服务 (开机自启, 崩溃自动拉起)"
chown -R "$MUD_USER:$MUD_USER" "$INSTALL_DIR/xyj450"
cat > /etc/systemd/system/xyj.service <<EOF
[Unit]
Description=XiYouJi MUD
After=network.target

[Service]
Type=simple
User=$MUD_USER
WorkingDirectory=$INSTALL_DIR/xyj450
ExecStart=$INSTALL_DIR/fluffos/build/src/driver config.ini
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now xyj
# 若 ufw 防火墙开着, 放行游戏端口
if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
  ufw allow 6666/tcp >/dev/null
  ufw allow 8888/tcp >/dev/null
  echo "    ufw 已放行 6666/8888"
fi

echo "==> 7/7 每日备份玩家存档 (保留28天)"
cat > /etc/cron.daily/xyj-backup <<EOF
#!/bin/bash
mkdir -p $INSTALL_DIR/backup
tar czf $INSTALL_DIR/backup/data-\$(date +%F).tar.gz -C $INSTALL_DIR/xyj450/world data
find $INSTALL_DIR/backup -name 'data-*.tar.gz' -mtime +28 -delete
EOF
chmod +x /etc/cron.daily/xyj-backup

sleep 3
echo
echo "================ 完成 ================"
systemctl --no-pager status xyj | head -5
PUBIP=$(curl -4 -s --max-time 5 ifconfig.me || hostname -I | awk '{print $1}')
echo
echo "本机公网IP: $PUBIP"
echo "浏览器打开 http://$PUBIP:8888 进游戏, 或 telnet $PUBIP 6666"
echo "若外网连不上, 去 VPS 控制台安全组放行 6666 和 8888 端口"
echo "巫师账号: 改 world/adm/etc/wizlist 后重启服务"
