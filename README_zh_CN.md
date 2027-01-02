# zdClash

[English](README.md) · [版本下载](https://github.com/winterlzd/zdClash/releases) · [问题反馈](https://github.com/winterlzd/zdClash/issues) · [GPL-3.0](LICENSE)

zdClash 是由 [FlClash](https://github.com/concord-net/FlClash) 衍生的独立代理客户端，基于 [v0.9.7，提交 3bd22c49](https://github.com/concord-net/FlClash/commit/3bd22c49) 开发。支持 Android、Windows、macOS 和 Linux，使用 Flutter 构建界面，由 [Concord](https://github.com/concord-net/concord) 解析 Clash 配置、匹配规则并建立连接。

## 使用说明

zdClash 可搭配 **Xboard-rev** 和 **V2bX-rust** 使用。用兼容的 Xboard 服务账号登录并同步订阅，选择代理组和节点后即可连接。套餐、设备限制、流量记录及账号功能以服务商提供的内容为准。

- **仪表盘**　点击工具栏中的「编辑」，直接拖动卡片排序，宽屏下可跨栏拖动。点减号隐藏卡片，在底部「可添加」中加回，点「完成」退出编辑。宽屏和窄屏分别保存布局，「重置」只恢复当前布局。连接状态和订阅信息保留显示。
- **线路地图**　横向拖动可循环查看订阅地区。连接或切换节点后，客户端会从设备网络探测到出口 IP 的路径，并向 IP.SB 查询本机公网 IP、出口 IP 和沿途公网 IP 的大致位置。无响应或无法定位的跳点不会标在地图上。隐藏地图可关闭该布局的自动追踪。
- **个人中心**　顶部集中显示账号、余额、套餐和到期时间。通行密钥、在线会话、子订阅令牌和报告可以分别展开管理。请妥善保管订阅链接。
- **切换服务端点**　在登录页、设置或个人中心点击当前域名，选择「其他」并输入 Xboard 域名（如 `panel.example.com`）。API 与订阅链接须使用该域名的 HTTPS 地址。已登录时，确认切换会断开代理并退出当前账号。
- **定位与地图**　规则模式会拦截 Google 定位历史和地图专用域名。与搜索共用域名的 `www.google.com/maps` 页面仍可打开。依赖 Google 地图的嵌入式地图也会受影响。
- **Android 应用分流**　首次启动时，允许读取应用列表即可启用智能选择。客户端在本机识别国内应用，让这些应用绕过代理。拒绝后可在「应用访问控制」中手动配置。开关立即保存，编辑应用名单后请在离开页面前保存更改。

升级会保留手动名单。如果旧版曾将 ChatGPT 加入绕过名单，请移除它，或重新执行智能选择并保存。

## 订阅和软件更新

启动时优先使用有效的本地订阅。应用运行期间每 5 小时刷新订阅并检查 GitHub Releases，休眠期间错过的检查会在恢复时补做。点击右上角刷新可立即执行这两项操作，已连接时通过代理请求。网络故障不会强制升级或清除有效缓存。

首次手动刷新时，若系统需要授权，应用会请求通知权限。发现新版后，每个版本提醒一次。在「关于」里可手动检查版本，下载与当前系统和架构匹配的安装包。下载后会核对 `SHA256SUMS`，安装由你确认。

## Tailscale

在「设置 → Tailscale」选择服务。新配置默认选择「Zhendong 代理」，首次使用需要主动开启。登录账号、启动代理服务，直接在 Tailscale 页面选择一条可用的前置节点，开启后会自动注册设备。注册、控制连接和 DERP 中继都经过该节点，前置代理不可用时会停止连接。两台设备可以直接通信时，设备间的数据不经过中继。

中继流量按所选节点倍率的两倍计费，例如 1.25 倍的节点通过中继传输时合计 2.5 倍。每个账号只能看到自己的设备。点「管理设备」可改名或移除设备。离线但仍有效的设备占用名额，达到套餐上限时可先移除旧设备。

已配置有效官方密钥的用户保留原服务。选择「Tailscale 官方」时使用官方认证密钥，设备由官方控制台管理。切换服务会停用当前连接并清除已填写的密钥和出口节点。服务器部署和维护见 [Headscale 与 DERP](integrations/derp/README.md)。

## Tsubasa 节点

各平台共用的内核依据 [Tsubasa v2 公开规范](https://github.com/AFK-in-RL/tsubasa/blob/main/PROTOCOL.md) 独立实现了流模式和数据包模式。TCP 默认协商 Stream Mode，支持接收端 FEC 恢复和丢包重传。直连节点时可使用第二条 UDP 路径。旧服务端自动回退到数据包模式，也可以用 `mode: packet` 强制指定。UDP 和隧道内 DNS 仍需服务端转发 IPv4 数据包。

Clash 配置示例

```yaml
proxies:
  - name: Home
    type: tsubasa
    server: server.example
    port: 15300
    password: 'replace-me'
    ip: 10.9.0.2/24
    dns: [1.1.1.1]
    obfs: tls
    udp: true
```

服务端启用端口跳跃后，在节点中加入 `ports: 16000-16999` 和 `hop-interval: 30`，或者在分享链接的 `#` 前加上 `&ports=16000-16999&hop-interval=30`。范围包含首尾端口，间隔为 5 到 86400 秒，默认 30 秒。`port` 保留服务端的固定端口。只支持固定端口时省略两个跳跃字段。

对应的订阅链接

```text
tsubasa://replace-me@server.example:15300?obfs=tls&ip=10.9.0.2/24&dns=1.1.1.1#Home
```

请替换服务端地址、端口和密码。链接中的密码若包含特殊字符，需要进行百分号编码。`ip` 填写服务端分配的客户端地址。多人共用时，也可填写 `10.9.0.0/24` 这样的网段，客户端会保留首个主机地址给网关，并随机选择其他可用地址。为避免冲突，建议为每台设备单独分配地址。

`obfs` 可选 `tls`（默认）、`random` 或 `none`。`tls` 只改变报文前缀，不建立 TLS 会话，也无法隐藏服务器地址。暂不支持隧道内 IPv6、链式中继、Fake TCP 和 QUIC look。

Tsubasa 通过隧道解析目标域名。`dns` 支持 1 到 4 个网关可达的 IPv4 地址，分享链接中用逗号分隔，默认使用 `1.1.1.1`。解析失败时不会回退到设备的解析器。网关出口的 53 端口查询对网关和解析服务可见，建议优先使用可信的隧道内 DNS。连接前仍需单独解析节点域名，直接填写服务器 IP 可免去这次查询。面板配置的启动解析和国内备用解析使用 DoH。绕过代理的应用和其他直连流量仍按各自的 DNS 设置运行。分享链接包含密码，请勿公开。

## 从源码构建

准备 Flutter 3.50.3、[指定版本的 Rust](concord/rust-toolchain.toml)、[tsnet 的 go.mod](concord/crates/tsnet/go/go.mod) 中 `toolchain` 指定的 Go 版本，以及目标平台的 C 编译器。其他依赖见[构建环境说明](.agents/project.md#build-dependencies)。Windows 下可使用 Git Bash 执行准备脚本。

```bash
git clone https://github.com/winterlzd/zdClash.git
cd zdClash
git -c url.https://github.com/.insteadOf=git@github.com: submodule update --init --recursive
bash tool/prepare_concord.sh
flutter pub get
dart tool/package.dart
```

准备脚本会将 QuickJS 安全更新和 Tsubasa 补丁应用到指定版本的 Concord 子模块。首次检出或更新子模块后，请在构建、测试前执行。脚本可以重复运行，CI 会自动执行。构建 Android 版本还需安装 Android SDK 和 NDK，打包命令为 `dart tool/package.dart android --arch arm64`。产物位于 `dist/`。

### 验证 Tsubasa 互通

将上游 `tsubasa-server` 可执行文件加入 `PATH` 后，在 Bash 中运行以下命令。测试会在本机回环地址启动服务端，关闭防火墙调整，通过内存中的回显服务验证 UDP 和 TCP 收发。开发时使用的上游版本为 [9d26211](https://github.com/AFK-in-RL/tsubasa/commit/9d26211)。

```bash
cd concord
TSUBASA_SERVER="$(command -v tsubasa-server)" cargo test --locked -p concord-config -p concord-proxy --lib tsubasa -- --include-ignored --skip streams_round_trip
```

## 许可证与致谢

zdClash 采用 [GNU 通用公共许可证第 3 版（GPL-3.0）](LICENSE) 开源。感谢 FlClash 贡献者、Concord 团队和 [prism_ui](https://github.com/chen08209/prism_ui) 项目。第三方组件保留各自的许可证。Tsubasa 支持依据公开协议规范独立实现，未打包上游 Go 实现。
