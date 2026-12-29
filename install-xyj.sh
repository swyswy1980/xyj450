#!/bin/bash
# 西游记MUD 一键安装 (合并版: 受限账号 + 部署)
#
# 适用环境:
#   - Debian 12 / 13 (trixie 已实测: 1核 / 966MB内存 / 25G磁盘 VPS)
#   - root 权限, systemd, apt 包管理
#   - 能出网访问 GitHub、Debian apt 源; Debian 13 还需访问
#     ftp.exim.org 或 SourceForge 下载约 2MB 的 PCRE 源码
#   - 端口 5555 / 6666 / 8888 未被占用 (5555/6666 telnet, 8888 网页客户端)
#   - 内存不足 1G 且无 swap 时脚本临时加 2G swap 编译, 完后自动删除
#   - 不适用于: 无 systemd 的容器、非 apt 系发行版、国内出网受限机器
#
# libpcre3-dev 问题 (2026-12-26 实机踩坑, 已修复):
#   FluffOS v2019 需要 PCRE1 (libpcre3-dev), Debian 13 已移除该包。
#   旧脚本用 apt-cache show 判断包是否存在, 但 trixie 上 show 仍有记录
#   (被其他包引用) 而 Candidate 为 (none), 误判后 apt install 报错。
#   现改查 apt-cache policy 的 Candidate 字段: 无候选版本时自动下载
#   PCRE 8.45 源码、校验 sha256、静态编译链接进驱动, 运行时不依赖
#   系统 libpcre.so.3。同时补齐 zlib1g-dev 依赖 (干净系统 cmake 必需)。
#
# 用法: 在 VPS 上以 root 执行  bash install-xyj.sh
# 做什么:
#   1. 建专用账号 muse, 只允许 Muse 的公钥登录, 权限限于 /opt/xyj
#      + 管理 xyj 服务, 碰不到 OpenVPN 等其他文件; 删账号即可撤销
#   2. 拉取 swyswy1980/xyj450 (master 修改版, 含 2026-12-26 三轮修复)
#      + 编译 FluffOS v2019 驱动, systemd 开机自启
#   3. 每日备份玩家存档 (保留14天)
set -e

[ "$(id -u)" = "0" ] || { echo "请用 root 执行: bash install-xyj.sh"; exit 1; }

PUBKEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE+v3BAnfswpBWybu8Fzg5ft2c3De6Sc5QccrgweVzk9 hatch"
INSTALL_DIR=/opt/xyj
MUD_USER=muse

echo "==> 1/7 建受限账号 muse (只能公钥登录, 无密码)"
id "$MUD_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$MUD_USER"
passwd -l "$MUD_USER" >/dev/null
install -d -m 700 -o "$MUD_USER" -g "$MUD_USER" /home/$MUD_USER/.ssh
echo "no-port-forwarding,no-agent-forwarding,no-X11-forwarding $PUBKEY" \
  > /home/$MUD_USER/.ssh/authorized_keys
chmod 600 /home/$MUD_USER/.ssh/authorized_keys
chown "$MUD_USER:$MUD_USER" /home/$MUD_USER/.ssh/authorized_keys
mkdir -p "$INSTALL_DIR"
chown "$MUD_USER:$MUD_USER" "$INSTALL_DIR"
cat > /etc/sudoers.d/muse <<'EOF'
muse ALL=(root) NOPASSWD: /usr/bin/systemctl start xyj, /usr/bin/systemctl stop xyj, /usr/bin/systemctl restart xyj, /usr/bin/systemctl status xyj, /usr/bin/journalctl -u xyj *
EOF
chmod 440 /etc/sudoers.d/muse
visudo -c -f /etc/sudoers.d/muse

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
# FluffOS v2019 的 pcre 包需要 PCRE1 (libpcre3-dev);
# Debian 13 (trixie) 已移除该包, 只有 PCRE2, 驱动用不了。
# 无 libpcre3-dev 时, 第5步改为从源码编译 PCRE 8.45 静态库自带。
NEED_PCRE1=0
PCRE_PKG=""
# 注意: Debian 13 上 apt-cache show libpcre3-dev 仍有记录(被其他包引用),
# 但 Candidate 为 (none), 必须查 policy 的候选版本, 不能只看 show 成败
PCRE_CANDIDATE=$(apt-cache policy libpcre3-dev 2>/dev/null | awk '/Candidate:/{print $2}')
if [ -n "$PCRE_CANDIDATE" ] && [ "$PCRE_CANDIDATE" != "(none)" ]; then
  PCRE_PKG=libpcre3-dev
else
  NEED_PCRE1=1
  echo "    本系统无 libpcre3-dev (如 Debian 13), 将从源码编译 PCRE1 静态库"
fi
# $PCRE_PKG 可能为空, 此处故意不加引号
apt install -y build-essential cmake bison libicu-dev libssl-dev \
  $PCRE_PKG libevent-dev zlib1g-dev git telnet curl ca-certificates

echo "==> 4/7 拉取源码 (xyj450 mudlib + FluffOS v2019 驱动)"
cd "$INSTALL_DIR"
[ -d xyj450 ] || git clone --depth 1 https://github.com/swyswy1980/xyj450.git
[ -d fluffos ] || git clone --depth 1 --branch v2019.20220507 \
  https://github.com/fluffos/fluffos.git

echo "==> 5/7 编译驱动 (1核约3-5分钟, 请耐心等)"
CMAKE_EXTRA=()
if [ "$NEED_PCRE1" = "1" ]; then
  if [ -f "$INSTALL_DIR/pcre1/lib/libpcre.a" ]; then
    echo "    已有自带 PCRE1 静态库, 跳过编译"
  else
    echo "    编译 PCRE 8.45 静态库 (约1分钟)..."
    PCRE_TARBALL="$INSTALL_DIR/pcre-8.45.tar.gz"
    # 官方源 ftp.exim.org, 备用 SourceForge; 两源文件哈希一致, 已钉死校验
    curl -fsSL --max-time 120 -o "$PCRE_TARBALL" \
      https://ftp.exim.org/pub/pcre/pcre-8.45.tar.gz || \
    curl -fsSL --max-time 120 -o "$PCRE_TARBALL" \
      "https://sourceforge.net/projects/pcre/files/pcre/8.45/pcre-8.45.tar.gz/download"
    echo "4e6ce03e0336e8b4a3d6c2b70b1c5e18590a5673a98186da90d4f33c23defc09  $PCRE_TARBALL" \
      | sha256sum -c -
    tar -xzf "$PCRE_TARBALL" -C "$INSTALL_DIR"
    cd "$INSTALL_DIR/pcre-8.45"
    # 静态库: 驱动运行时不依赖系统 libpcre.so.3 (trixie 也没有)
    # utf8 + unicode-properties: mudlib 的 chinese.c 用 \p{Han} 匹配中文
    ./configure --prefix="$INSTALL_DIR/pcre1" \
      --disable-shared --enable-static \
      --enable-utf8 --enable-unicode-properties \
      --disable-cpp >/dev/null
    make -j"$(nproc)" >/dev/null
    make install >/dev/null
    cd "$INSTALL_DIR"
    rm -rf "$INSTALL_DIR/pcre-8.45" "$PCRE_TARBALL"
    echo "    PCRE1 静态库完成: $INSTALL_DIR/pcre1/lib/libpcre.a"
  fi
  CMAKE_EXTRA=(-DCMAKE_PREFIX_PATH="$INSTALL_DIR/pcre1")
fi
cd "$INSTALL_DIR/fluffos"
mkdir -p build && cd build
cmake -DCMAKE_BUILD_TYPE=Release -DUSE_JEMALLOC=OFF -DPACKAGE_DB=OFF \
  "${CMAKE_EXTRA[@]}" ..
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

echo "==> 7/7 每日备份玩家存档 (保留14天)"
cat > /etc/cron.daily/xyj-backup <<EOF
#!/bin/bash
mkdir -p $INSTALL_DIR/backup
tar czf $INSTALL_DIR/backup/data-\$(date +%F).tar.gz -C $INSTALL_DIR/xyj450/world data
find $INSTALL_DIR/backup -name 'data-*.tar.gz' -mtime +14 -delete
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
echo "把上面的 IP 发给 Muse, Muse 即可登录验证并设巫师账号"
echo "撤销 Muse 访问: userdel -r muse && rm /etc/sudoers.d/muse"
