# Douyin Assistant 卡密验证平台

独立的 Node.js 24 服务与中文管理控制台，界面参考 Djúpsjór Transport 的侧边栏、浅色卡片与绿色操作按钮。无第三方运行依赖，使用 SQLite 持久化。

## 功能

- 批量生成周卡、月卡、季卡、年卡、永久卡或自定义套餐；一次最多 100 张，最多绑定 20 台设备。
- 首次激活开始计时，同一卡密的设备共用到期时间。重复激活同一设备不额外占位，也不延长有效期。
- 完整卡密只在生成结果中展示，可复制、导出 CSV；数据库只存储 HMAC-SHA256 哈希。
- 管理员可续期、启停、删除卡密，解绑单台设备、重置全部绑定，查看激活与操作日志。
- 管理员密码使用 scrypt 哈希，登录使用 HttpOnly / SameSite 会话，管理写操作检查 Origin 与 CSRF 令牌。
- 插件接收 RSA-2048 / SHA-256 签名的授权凭证，核对应用、设备码、请求随机数及卡密有效期。私钥仅保存在服务器。

## 本地运行

```sh
cd license-platform
node scripts/setup.mjs --url http://127.0.0.1:3210
node server.mjs
```

打开 `http://127.0.0.1:3210`，初始凭据见 `.license-data/initial-admin.txt`。首次初始化会随机生成管理员密码；重复执行初始化保留现有账户、密钥和卡密。

```sh
node --test test/*.test.mjs
```

## 插件接入

`src/License/DKLicenseConfig.h` 保存平台 HTTPS 地址和 RSA 公钥，不包含私钥。

初始化生产服务时使用 `--header /path/to/DKLicenseConfig.h` 导出配置，再将文件放到插件对应目录。更换平台密钥后需重新编译并分发插件。

IP 连接使用独立的 Network.framework TLS 传输，避免宿主应用的 ATS 配置限制 IP 请求。连接仍以系统根证书及精确 IP 的 SSL 策略验证证书链和主机匹配，最低 TLS 1.2，不放宽宿主应用网络配置。HTTP 响应设有大小、超时与完整性检查。

插件启动时从 Keychain 读取设备码和签名授权凭证，并核对凭证中的设备码。未激活时仅保留设置框架与激活入口，功能 Hook 的构造函数不安装；启动后立即显示卡密验证弹窗。激活成功后须完全退出并重新打开抖音。授权凭证在本机离线生效至卡密到期，不再每 5 分钟或回到前台联网复验；停用、解绑和更换授权状态需用户手动联网验证后更新，离线期间不会即时生效。卡密到期仍由本机按凭证中的到期时间关闭功能。

共享开关读取在授权失效后关闭功能判断；已安装的部分界面 Hook 与视图缓存需重启抖音才能彻底复原。离线回拨系统时间检测用于减少缓存滥用，越狱设备上无法保证抵御二进制补丁或 Keychain 篡改。

设备码是为当前安装随机生成、保存在 Keychain 中的 256 位标识，并非硬件唯一 ID。同一 Keychain 安全域内重装通常可保留；更换签名、重置 Keychain 或应用安全域会生成新设备码，需要管理员解绑旧记录。

### 客户端 API

`POST /api/v1/activate`：

```json
{"card":"RITA-XXXXXXXX-XXXXXXXX-XXXXXXXX-XXXXXXXX","device":"64位小写十六进制设备码","nonce":"64位小写十六进制随机数","label":"iPhone"}
```

新生成的卡密使用 `RITA-` 前缀；服务端继续兼容历史 `DYK-` 卡密。

成功返回 `receipt` 和 `activation_token`；`receipt` 格式为 `DK1.<base64url JSON>.<base64url RSA 签名>`，签名覆盖前两段及中间的点。

`POST /api/v1/verify` 使用 `Authorization: Bearer <activation_token>`，正文为 `device` 和全新 `nonce`。授权失败也返回已签名的状态；客户端不会仅凭未签名的响应内容授予或撤销授权。

`GET /api/health` 用于健康检查。`GET /api/v1/config` 提供公开接入信息；客户端内置公钥，不能自动信任网络返回的新公钥。

## 当前生产部署

- 地址：`https://64.83.22.211:8443`
- 程序：`/opt/douyin-license`
- 数据与密钥：`/var/lib/douyin-license`，权限 `0700`
- 后台服务：`douyin-license.service`，专用用户运行，监听 `127.0.0.1:3210`
- Nginx：8443 端口提供 HTTPS；80 端口按 IP 匹配 ACME 验证及 HTTPS 跳转
- 证书工具：`/opt/douyin-license-certbot`，与其他站点的证书配置隔离
- 证书配置：`/etc/douyin-license-acme`
- 续期：`douyin-license-renew.timer` 每 6 小时检查，续期成功后校验并重载 Nginx
- 初始管理员：`admin`；随机初始密码见服务器 `/var/lib/douyin-license/initial-admin.txt`

`deploy/provision.sh` 是当前服务器对应的部署脚本。迁移服务器时，修改脚本和 Nginx 模板的 IP、Node 路径、配置目录，再运行。服务器须已安装 Node.js 24、Nginx、Python venv，并能访问 ACME 服务。脚本会为 IP 申请受信任的短期证书、配置独立服务与定时续期，不使用自签证书或关闭客户端证书校验。

## 维护与备份

```sh
systemctl status douyin-license
journalctl -u douyin-license -n 100 --no-pager
systemctl list-timers douyin-license-renew.timer
systemctl start douyin-license-renew.service
```

备份 `/var/lib/douyin-license` 时需同时保留数据库、`hash-secret` 和 `signing-private.pem`。复制运行中的 SQLite 文件应使用 SQLite 备份 API，或先停止服务再完整复制数据目录；不要只复制正在写入的 `.sqlite` 主文件。恢复后将目录权限设回专用用户 `0700`，文件设为 `0600`。这些文件不可提交到 Git、放入网站静态目录或传给用户。

可在系统设置中修改管理员密码，所有旧会话会被撤销。平台不提供密码找回接口。验证日志最多保留最近 10,000 条；卡密和设备记录不会随日志清理而删除。
