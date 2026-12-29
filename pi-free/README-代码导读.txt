西游记 MUD 网站部分代码导读
作者: wen 与 Muse
日期: 2026-12-28

文件清单
1. pi-login-gateway.py（核心，387 行）
   介绍页 + Pi 账号授权 + Pi 支付捐赠 + 捐赠记录，全部在这一个文件。
2. install-pi-login.sh（100 行）
   root 运行的安装/卸载/状态菜单：装网关服务、改 Caddy 路由。
3. setup-https.sh（97 行）
   装 Caddy、申请 HTTPS 证书、放隐私/条款静态页。
4. privacy.html / tos.html
   隐私政策与服务条款静态页，Pi 后台要填的链接。

pi-login-gateway.py 阅读顺序（按行号）
- 第 1-15 行：文件头，版本与更新记录。
- 第 16-92 行：介绍页网页（HTML+JS），嵌在程序里。
  - 第 35 行：onIncomplete，登录时发现未完成支付自动补确认。
  - 第 51 行：Pi.authenticate，Pi 账号授权入口（要 username+payments 权限）。
  - 第 53 行：授权结果发给后端 /pi/auth 核实。
  - 第 83 行：Pi.createPayment，发起捐赠支付。
  - 第 84 行：onReadyForServerApproval，通知后端批准支付。
  - 第 85 行：onReadyForServerCompletion，支付完成显示感谢。
- 第 94-125 行：小工具。Pi 用户名转游戏 ID（94）、导出绑定名单 pi_ids（110）、
  拿 accessToken 向 Pi 平台核实身份 verify_pi（117）。
- 第 126-158 行：stats，注册数/角色数/在线数统计。
- 第 169-207 行：do_GET，处理网页请求：介绍页、/pi/check、/pi/donations 累计捐赠。
- 第 213-304 行：handle_payment，支付后端核心。
  - 第 226 行：platform，用 API Key 调 Pi 平台接口。
  - 第 233-274 行：批准支付、捐赠入库、后台轮询自动完成确认（含区块时间/高度）。
  - 第 275-304 行：完成确认（幂等，重复确认算成功）。
- 第 305-387 行：do_POST，处理提交：/pi/auth 授权核实与账号映射、
  /pi/set-password 本人设游戏密码、支付两个接口转发。

游戏侧相关（在部署机 /opt/xyj/xyj450/world/）
- adm/daemons/logind.c：登录总控。Pi 登录福利（道行+十年、潜能+2000）、
  账号锁定、巫师登录 IP 提醒都在这里。
- adm/etc/pi_ids：网关导出的 Pi 绑定 ID 名单，游戏靠它发福利。
- adm/etc/pi_last_ip：网关记录的玩家来源 IP。

服务器运行位置
- 网关程序：/opt/xyj/pi-login/pi-login-gateway.py（systemd 服务 pi-login）
- 数据库：/opt/xyj/pi-login/pi-mapping.db（mapping 绑定、donations 捐赠、sessions 会话）
- API Key：/opt/xyj/pi-login/api-key.txt（不要外传）
- 支付日志：/opt/xyj/pi-login/payment.log
