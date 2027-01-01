# zdClash 服务器绑定

在 Xboard 管理后台的「插件管理」中上传 `ZdMachineBindings.zip`，安装并启用「zdClash 服务器绑定」。下载自 Android 测试构建的 ZIP 可以直接上传。插件使用 Xboard 的 `Server::machine()` 关联，无需修改 NodeTelemetry 或数据库。启用前请确认服务器名称适合向有权使用相应节点的用户展示。

在 Xboard 给每条线路设置唯一的节点名，并绑定到所属服务器。同步订阅后，客户端在每个策略组内按 `machine_id` 合并卡片，标题使用 `machine_name`。同名的不同服务器保持独立。缺少有效绑定、服务器名称或无法唯一对应的节点单独显示。新增协议无需遵循特定的节点命名格式。只修改服务器名称或绑定时，重新打开「代理」页或等待 30 秒刷新即可。

## 核对接口

使用普通用户登录，在浏览器的网络面板检查 `GET /api/v1/user/server/fetch`。插件仅扩展该接口已返回的节点。下面是同一台服务器的两个节点示例。

```json
{
  "data": [
    {"id": 1, "name": "日本 电信直连", "machine_id": 11, "machine_name": "日本-GCP", "protocol_tags": ["Reality"]},
    {"id": 2, "name": "日本 hy2", "machine_id": 11, "machine_name": "日本-GCP", "protocol_tags": []}
  ]
}
```

两条线路显示为一张「日本-GCP」卡片，菜单列出 `VLESS Reality` 和 `Hysteria2`。`machine_id` 为 `null` 时请检查后台绑定。缺少这三个字段时请检查插件是否启用，以及面板版本是否支持服务器绑定。旧版 `machine-binding.patch` 仅在遥测接口补充服务器 ID 和名称，使用本插件时无需应用该补丁。

在插件管理中禁用插件即可停止扩展节点列表。插件不更改订阅、节点配置或绑定关系。

## Headscale 设备网络

`ZdHeadscale` 插件需要独立的 Headscale、受限的控制网关和带认证计费的 DERP。部署顺序、密钥权限、节点倍率与验收步骤见 [Headscale 与 DERP](../derp/README.md)。登录同域名管理后台后，打开 `/api/v1/zd-headscale/console` 查看设备、启停账号、轮换密钥或检查两个中继的上报状态。

## Tsubasa 订阅

[V2bX-rust 0.4.0 的原生扩展](https://github.com/winterlzd/V2bX-rust/tree/rust-nodes/xboard/native) 支持端口跳跃。先在节点本地设置 `AllowedHopPorts`、`HopInterface` 并放行该段 UDP，再在面板设置端口范围、固定的 `server_port` 和 `hop_interval` 秒数。`ServerService` 下发固定的 `port` 和可选的 `ports`，订阅把间隔写入 `hop-interval`。单端口配置不要求跳跃字段。升级工具会同步更新已识别的旧版订阅补丁。若 `ClashMeta.php` 已含 Tsubasa 的 `ports` 与 `hop-interval`，无需重复打补丁。

已经安装 V2bX 原生 Tsubasa 扩展的 Xboard 可在面板根目录用 `patch -p1` 应用 `clashmeta-tsubasa.patch`。扩展需提供 `Server::TYPE_TSUBASA`，并由 `ServerService` 为有权限的用户分配 `tun_ip` 和 `password`。新客户端请求 `flag=clashmeta&zdclash=1` 时，面板将 Tsubasa 加入 YAML 和模板匹配的策略组。普通 ClashMeta 请求沿用原协议列表。

使用 RuleStudio 子订阅时，若 `plugins/RuleStudio/routes/api.php` 仍用主账号查询节点，配套应用 `rulestudio-subscription.patch`。该版本需已通过 `server.users.get` 向节点同步子账号的 `virtual_uid` 和 UUID。补丁用子账号生成各协议的凭据和专属 Tsubasa 地址，保留主账号的规则与区域限制。

Docker 部署需持久化修改后的文件，并在更新后重新加载 Octane。检查订阅时确认 Tsubasa 的 `ip` 与当前账号分配的隧道地址一致，切勿将订阅链接、密码或完整配置写入日志。
