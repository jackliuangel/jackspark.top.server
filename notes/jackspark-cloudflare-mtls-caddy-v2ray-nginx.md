# jackspark：Cloudflare 客户端证书保护与 Caddy 分流设计

记录日期：2026-12-05。依据本次服务器只读检查、网页代码，以及 Cloudflare 后台截图整理；不包含客户端私钥、代理 UUID 或私有 WebSocket 路径。

> 本文描述新服务器 `56.70.82.46`。当前实际代理进程为 **V2Ray**，不是旧服务器的 Xray。旧文档中的 `v.jackspark.top`、Xray 后端端口 `34428` 等参数不适用于这里。

## 一、整体架构

```text
网站访问者（可以有或没有客户端证书）
    │
    ▼
Cloudflare：网站 HTTPS 入口、客户端证书验证、WAF 访问控制
    │ 通过规则后，转发至源站
    ▼
Caddy：源站公网 :443，终止 TLS，按域名和路径分流
    ├─ jackspark.top、files.jackspark.top 等网站域名
    │      └─ HTTPS → Nginx 127.0.0.1:8443
    │                    └─ 网页、文件目录、/webmcp/auth
    │
    └─ a.jasondev.top + 配置的私有 WebSocket 路径
           └─ WebSocket → V2Ray 127.0.0.1:56582
```

代理客户端使用 `a.jasondev.top:443`；其入口仍由 Caddy 接收。上图不表示代理域名一定经过 Cloudflare，代理域名是否开启橙云应以 DNS 配置为准。

## 二、Cloudflare 用客户端证书保护什么

### 2.1 证书与域名配置

位置：Cloudflare → `jackspark.top` → **SSL/TLS → 客户端证书**。

截图显示：

- 已为 `jackspark.top` 和 `files.jackspark.top` 启用 mTLS。
- 有效客户端证书为 `CN=jack-mtls-client`，到期日为 2036-09-02。
- 另外两张旧客户端证书已撤销。

客户端必须持有有效证书及对应私钥，浏览器才能在 TLS 握手时证明身份。私钥不应上传到网站、写入前端代码或记录在本文中。

**客户端证书与网站证书不同：**前者证明访问者身份；后者证明网站身份。Cloudflare 的边缘证书、源站证书，以及 Nginx 的 Let's Encrypt 证书，都不能代替访问者的客户端证书。

启用 mTLS 验证不等于自动封锁整个网站。具体拦截哪些请求，由 WAF 规则决定。

### 2.2 两条 WAF 规则

位置：Cloudflare → **安全性 → 安全规则 → 自定义规则**。

| 保护对象 | 规则作用 | 动作 |
|---|---|---|
| `files.jackspark.top` | 没有有效客户端证书时阻止文件站请求；截图显示排除了 `/.well-known/acme-challenge/` | 阻止 |
| `/webmcp/auth` | 客户端证书验证结果不是 `true` 时阻止权限检查请求 | 阻止 |

Cloudflare 内部用于判断证书验证结果的字段是：

```text
cf.tls_client_auth.cert_verified
```

上述为截图可见的规则语义，不是完整表达式备份。第一条的完整例外条件、第二条是否限定 hostname，需要打开规则详情核对；不能只凭规则名称推断。

### 2.3 为什么没证书也能打开首页，但只能看到一个 WebMCP

首页与权限检查是两个独立的 HTTP 请求。

```text
请求一：GET https://jackspark.top/
    └─ 首页公开，不要求客户端证书
           └─ JavaScript 立即注册 intro

请求二：首页 JavaScript 自动 GET /webmcp/auth
    ├─ 没有有效证书
    │      └─ Cloudflare 阻止该请求（通常 403）
    │             └─ 页面保留 1 个工具：intro
    └─ 有有效证书
           └─ Cloudflare 放行 → Caddy → Nginx
                  └─ 返回 {"verified":true}
                         └─ 再注册 getPersonalInfo、showPages
                                └─ 页面共有 3 个工具
```

因此，“无证书时阻止”只针对权限检查 URL，并不是禁止打开首页。

### 2.4 检测结果如何到达网页

Cloudflare **没有在这套配置中自动把内部验证字段复制进 JSON 响应**。它先决定放行还是阻止；请求放行后，Nginx 返回固定响应：

```nginx
location = /webmcp/auth {
    default_type application/json;
    add_header Cache-Control "no-store";
    return 200 '{"verified":true}';
}
```

前端先检查 HTTP 成功状态，再读取 JSON 中的 `verified`：

```javascript
fetch('/webmcp/auth', { credentials: 'same-origin' })
    .then(res => {
        if (!res.ok) throw new Error('not authorized');
        return res.json();
    })
    .then(data => {
        if (data.verified !== true) throw new Error('not authorized');
        // 注册 getPersonalInfo 和 showPages。
    })
    .catch(() => {
        // 不注册另外两个工具，intro 仍然可用。
    });
```

这里的 `verified:true` 来自 Nginx 的固定响应，依赖“Cloudflare 已验证且请求不能绕过 Cloudflare”的前提；不是 Nginx 自己完成了客户端证书检查。

### 2.5 文件站的保护

`files.jackspark.top` 的规则保护文件站请求，而不是仅保护一个权限检查接口。正常通过 Cloudflare 访问时，无有效证书的请求应被阻止；有有效证书的请求才到达 Nginx。

Nginx 提供目录列表的配置包括：

```nginx
server_name files.jackspark.top;
root /tmp/video_download/congliulyc@gmail.com;
autoindex on;
```

证书验证在 Cloudflare 执行；Nginx 的 `autoindex` 仅负责列出目录，不承担身份验证。文件放在 `/tmp` 存在被清理的风险，需要长期保存时应另行迁移到持久目录。

## 三、Caddy 同时代理 V2Ray 和 Nginx

### 3.1 服务职责与端口

| 组件 | 当前监听 | 职责 |
|---|---|---|
| Caddy | 公网 `:443` | TLS 入口，按配置的域名、路径分流 |
| Nginx | `127.0.0.1:8443` | 网站 HTTPS 后端 |
| V2Ray | `127.0.0.1:56582` | VLESS + WebSocket 代理后端 |
| Nginx | `:80` | 保留既有 HTTP 配置；按用户设置，由 Lightsail 防火墙关闭公网 TCP 80 |

Caddy 不会识别“是否翻墙”，不会自动读取 Nginx 支持的 URL，也不会先尝试网站再回退到代理；它只按照显式配置路由。

### 3.2 配置文件分工

| 服务器路径 | 用途 |
|---|---|
| `/etc/caddy/Caddyfile` | Caddy 全局参数、导入配置 |
| `/etc/caddy/233boy/` | 脚本生成的代理域名与 WebSocket 路由 |
| `/etc/caddy/sites/jackspark.conf` | 网站域名到 Nginx 的转发 |
| `/etc/nginx/nginx.conf` | 主站、文件站等 Nginx 配置 |
| `/etc/nginx/sites-enabled/` | 已启用的其他网站配置链接 |
| `/etc/v2ray/conf/` | V2Ray 代理入站配置 |

因此，`/etc/caddy/233boy/` 中没有 `jackspark.top` 内容是正常的：网站配置在 `/etc/caddy/sites/`，两者都由主配置导入。

当前 Caddy 全局配置：

```caddyfile
{
    admin off
    https_port 443
    http_port 8941
    auto_https disable_redirects
}
import /etc/caddy/233boy/*.conf
import /etc/caddy/sites/*.conf
```

`http_port 8941` 不表示 Caddy 会将请求转发给 Nginx 80；当前关闭自动 HTTP 重定向，也未观察到 Caddy 监听 8941。Nginx 80 的保留与公网防火墙封锁是独立设置。

### 3.3 网站转发示例

```caddyfile
files.jackspark.top:443 {
    tls /etc/letsencrypt/live/files.jackspark.top/fullchain.pem /etc/letsencrypt/live/files.jackspark.top/privkey.pem
    reverse_proxy https://127.0.0.1:8443 {
        header_up Host {host}
        transport http {
            tls_server_name files.jackspark.top
        }
    }
}
```

- `Host` 让 Nginx 选中正确的虚拟主机。
- `tls_server_name` 设置后端 TLS 的 SNI 与证书校验名称。
- 不使用 `tls_insecure_skip_verify`。
- Nginx 对应站点监听 `127.0.0.1:8443 ssl`，不能再与 Caddy 抢占 443。
- 当前 Caddy 使用普通 HTTPS 连接后端，Nginx 的监听不能带 `proxy_protocol`，否则会把 TLS 数据当 PROXY protocol 解析并断开连接。

### 3.4 代理转发示意

```caddyfile
a.jasondev.top:443 {
    reverse_proxy /<私有-WebSocket-路径> 127.0.0.1:56582
    # 保留脚本生成的其他配置。
}
```

这里只是脱敏示意，不应覆盖现有代理文件。客户端使用 TLS；Caddy 终止 TLS 后，将 WebSocket 转给本机 V2Ray。V2Ray 后端配置 `security: none` 并不等于公网明文传输，因为该段只在 loopback 上运行。

## 四、安全边界与已知限制

1. **Cloudflare 的 WAF 只保护经过 Cloudflare 的请求。** 橙云隐藏源站地址，不等于源站防火墙已禁止直连。
2. **源站当前没有独立的客户端证书检查。** 本机请求 Caddy 的 `/webmcp/auth`，不带客户端证书也会返回 `verified:true`。这证明本机链路没有校验，不单独证明公网直连一定可行。
3. **不能不加评估地将整个 443 限制为仅 Cloudflare 可访问。** 代理服务也共用这个端口，可能因此中断；应按网站设计源站保护，例如适当作用域的源站连接认证或独立入口。
4. **WebMCP 注册开关不是数据访问控制。** 当前个人资料和页面列表直接写在公开首页 JavaScript 中，即使工具未注册，查看源码也能获取。若这些数据需要保密，应移到服务端受保护接口，验证成功后才返回。
5. **真实 IP 与证书验证是两回事。** Nginx 的残留 `real_ip_header proxy_protocol` 不会验证客户端证书；日志真实 IP 需要单独配置可信代理链，不能无条件信任外部请求头。
6. **证书续期需要另行维护。** Cloudflare 客户端证书、Cloudflare 边缘证书、Caddy 代理域名证书、Nginx/网站 Let's Encrypt 证书是不同对象。公网 80 封锁时，现有 webroot HTTP-01 续期链路需要检查；替换网站证书后还需让使用静态证书文件的 Caddy 加载新证书。

## 五、检查与排障

### 5.1 监听与服务状态

在服务器执行：

```bash
sudo ss -ltnp '( sport = :443 or sport = :8443 or sport = :56582 )'
sudo systemctl status caddy nginx v2ray --no-pager -l
sudo nginx -t
sudo /usr/local/bin/caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
```

期望：Caddy 占用 443；Nginx 只在本机 8443 提供网站 HTTPS；V2Ray 在本机 56582 接收代理转发。配置校验成功不等于端口无冲突或完整访问链路成功。

### 5.2 分层测试网站

以下命令在服务器上执行，保留真实域名与 TLS 校验，但绕过公共 DNS：

```bash
# 第一层：直接测 Nginx。
curl --noproxy '*' --resolve files.jackspark.top:8443:127.0.0.1 \
  https://files.jackspark.top:8443/

# 第二层：测本机 Caddy → Nginx。
curl --noproxy '*' --resolve files.jackspark.top:443:127.0.0.1 \
  https://files.jackspark.top/

# 第三层：正常域名入口，检查 Cloudflare 链路。
curl --noproxy '*' -i https://jackspark.top/webmcp/auth
```

第三层使用不带客户端证书的 curl，预期该认证路径被 Cloudflare 阻止；首页 `/` 仍可访问。浏览器持有效证书时，认证路径预期返回 `200` 与 `{"verified":true}`。不要将本机绕过 Cloudflare 的测试结果当成 WAF 无效。

### 5.3 现象与定位

| 现象 | 优先检查 |
|---|---|
| 首页可访问，但只有 1 个工具 | 浏览器是否提供客户端证书；`/webmcp/auth` 状态码；Cloudflare 规则 |
| 首页有 3 个工具 | 权限接口是否返回成功；注意此结果依赖当前认证链的安全性 |
| files 经 Cloudflare 被拒绝，但本机能列目录 | 无证书时可能是预期行为；检查客户端证书与 WAF 事件 |
| Caddy 启动报端口占用 | Nginx 是否仍监听公网 443；是否有 HTTP 端口冲突 |
| Caddy 到 Nginx 连接重置 | 是否残留 `listen ... proxy_protocol` |
| files 显示主站首页 | Caddy 转发的 Host、TLS SNI、Nginx server_name |
| 单个网站 502 | 该站点后端进程、端口及日志；不一定是 Caddy 整体故障 |

可查看 `/var/log/nginx/error.log`、文件站独立错误日志，以及 `journalctl -u caddy`。Caddy 运行日志不等于 HTTP access log；历史错误也不一定代表当前故障。排障时避免把代理私有路径、UUID、私钥和认证材料贴入日志或公共文档。
