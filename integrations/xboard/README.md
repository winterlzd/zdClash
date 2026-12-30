# zdClash 服务器绑定

在 Xboard 管理后台的「插件管理」中上传 `ZdMachineBindings.zip`，安装并启用「zdClash 服务器绑定」。下载自 Android 测试构建的 ZIP 可以直接上传。插件使用 Xboard 的 `Server::machine()` 关联，无需修改 NodeTelemetry 或数据库。启用前请确认服务器名称适合向有权使用相应节点的用户展示。

重新打开客户端的「代理」页，或在该页等待一次 30 秒刷新。客户端按每个策略组内的服务器 ID 合并卡片，标题保留后台服务器的完整名称。后台明确标为未绑定的节点保持独立。如果节点和遥测接口均未提供绑定字段，客户端会按已知的旧线路名称识别美国直连、美国优化联通、日本-GCP 和台湾-GCP 的协议变体。其他线路需要面板提供绑定关系。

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
