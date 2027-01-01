# Zhendong 设备网络

`ZdHeadscale` 插件把一个 Xboard 主账号映射到一个 Headscale 用户。每个用户有一把可轮换、可重复使用且长期有效的预授权密钥。插件将密钥用 Xboard 的应用密钥加密保存。客户端只把 Headscale 生成的短期注册请求交给面板，面板核验当前账号、套餐和设备数后批准请求。客户端、控制台、订阅和备份中均不包含永久密钥。

## 通信路径

| 用途 | 路径 | 约束 |
| --- | --- | --- |
| 控制与注册 | 客户端 → 所选代理节点 → `net.zhendong.gay:18443` | 仅允许指定代理出口；保留 TLS 主机名、校验证书并使用源站地址 |
| 中继 | 两端各自通过所选代理，与 `speedtest.zdk.cool:18444` 或 `speedtest2.zdk.cool:18444` 连接 | 校验出口、节点公钥、账号有效性和套餐权限 |
| 设备直连 | UDP 探测及设备之间的加密连接 | STUN 使用 UDP 3478；端到端可达时无需经过中继 |
| 管理 | Xboard 后台同域名下的 `/api/v1/zd-headscale/console` | 管理员会话；Headscale 管理 API 仅供本机使用 |

需要 [Headscale 0.29.9](https://github.com/juanfont/headscale/releases/tag/v0.29.9)、带 OpenSSL 与 cURL 的 PHP 8.2、Xboard 的 Redis 锁及调度器。使用 [deploy](deploy/) 中的示例前，核对实际的节点 ID、域名、证书路径、面板数据卷和容器组 ID。源站 IP 和允许的域名也固定在客户端补丁中。修改这些地址需同步更新客户端。

## 面板与控制服务

1. 备份 Xboard 数据库、应用密钥、插件目录和 Nginx 配置。为 Headscale 创建独立的无登录系统用户 `headscale`，将核验过官方校验值的二进制安装到 `/usr/local/bin/headscale`。将 `config.yaml`、`policy.hujson` 和 `derp.yaml` 放在 `/etc/headscale`，属主为 root，组为 headscale，权限 0640。使用 `headscale configtest` 验证后安装并启用 `headscale.service`。
2. 保持 [同账号访问策略](https://headscale.net/stable/ref/policy/) 和专用 [DERP 映射](https://headscale.net/stable/ref/derp/)。不要启用公共 DERP、默认放行策略或把管理 API 暴露到公网。控制服务和指标只监听本机。
3. 在 Xboard 数据卷下创建 `.docker/.data/zd-headscale`，属主为 root，组为 PHP 进程所属组，目录权限 0710。容器内必须能从 Xboard 项目根目录访问这个相对路径。分别用 `openssl rand -hex 32` 生成三个独立凭据，保存为 `gateway`、`relay-901` 和 `relay-902`。这些文件及 `relays.json` 使用相同属主和组，权限 0640。只把各中继自己的凭据传到对应服务器。
4. 用 `headscale apikeys create` 生成管理 API 密钥，记录到期日并提前轮换。在 `/etc/headscale/nginx-auth.inc` 中写入 `proxy_set_header Authorization "Bearer <管理 API 密钥>";`，在 `/etc/headscale/nginx-gateway.inc` 写入 `proxy_set_header X-Zd-Gateway "<gateway 文件内容>";`。两个文件均只允许 root 读取。不要在日志或工单里输出这些内容。
5. 部署 `zd-headscale.conf`，替换 `/srv/xboard` 为实际挂载路径，并核对本机面板端口。按 [反向代理要求](https://headscale.net/stable/ref/integration/reverse-proxy/) 保留 HTTP Upgrade。设备请求在网关内改写到 Xboard 用户路由，沿用面板自己的会话校验。执行 `nginx -t` 后重载。不要将 `control.sock` 挂到其他容器。
6. 在插件管理中上传发行版的 `ZdHeadscale-1.0.0.zip`，安装并启用，重载 Octane。确认 `php artisan schedule:list` 有 `zd_headscale_sync`，且每分钟运行 Laravel 调度器。登录管理后台后在同一域名打开管理页，点击「同步账号」。新账号也会在首次请求和周期任务中自动分配。停用会撤销密钥并让现有设备过期。单独轮换密钥保留现有设备。

## 中继服务

发行版提供 Linux amd64 和 arm64 程序。从源码编译时，在本目录使用 `go.mod` 指定的 Go 工具链。

```bash
go mod verify
go vet ./...
go test -race ./...
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -buildvcs=false -ldflags="-s -w" -o zd-derp .
```

1. 创建独立的无登录系统用户 `zd-derp`。将程序安装到 `/usr/local/bin/zd-derp`。使用 `deploy/relay.json` 作为 `/etc/zd-derp/config.json`，权限 0640，属组为 zd-derp。美国优化联通使用区域 901 和 `speedtest.zdk.cool`，美国直连使用 902 和 `speedtest2.zdk.cool`。
2. 将该区域的独立凭据保存为 `/etc/zd-derp/token`，权限 0600。修改 `zd-derp.service` 的证书链和私钥路径后安装服务。systemd 通过 `LoadCredential` 提供凭据，运行用户不需要读取证书目录。保护好 `/var/lib/zd-derp` 中的节点身份和待上报批次。
3. 开放 UDP 3478，TCP 18444 仅供批准的代理出口访问。启用服务后检查管理页的最近上报。Certbot 使用 `certbot-deploy` 续期钩子；另一台机器用 `zd-derp-cert.path` 监控写入的证书和密钥，并通过同名 service 运行 `/usr/local/libexec/zd-derp-cert`。核对脚本中的主机名和证书路径。证书更新后需重启对应服务以刷新凭据。

## 倍率、配额和验收

- `relays.json` 的 `routes` 将实际出口 IPv4 映射到允许使用的面板节点 ID。同一出口的所有可用节点必须有相同的当前倍率。倍率冲突时该出口停止接受中继。新增节点、变更倍率或切换出口前应先更新映射。不同倍率使用独立出口。
- 原代理照常统计流量。中继仅就认证成功的连接再计一份双向 TLS 字节，按出口同倍率节点计入主账号，合计为前置倍率的两倍。设备直连不产生这笔补计。批次按区域签名，回执与扣量同一事务提交。失败批次保留在本机重试，超过 28 天的批次需人工核对；面板保留回执 30 天。
- 中继每 20 秒刷新成员快照，超过 70 秒的快照不可用于授权。设备限额按有效注册数计算，包含离线设备。禁用、过期、流量耗尽或降档由定时任务处理。使用独立测试账号核对同账号互通、跨账号不可见、超限拒绝、改名和删除。再分别验证设备直连与强制中继，检查两台中继的心跳、代理倍率与同一批次重试后的账单。
- 回退前先停止两台中继并保留未上报批次。停用插件、关闭专用网关及 Headscale 后，保留面板数据、应用密钥和 Headscale 的数据库、Noise 密钥以便恢复。卸载插件会移除映射表，需先备份。
