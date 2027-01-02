# zdClash

[简体中文](README_zh_CN.md) · [Releases](https://github.com/winterlzd/zdClash/releases) · [Issues](https://github.com/winterlzd/zdClash/issues) · [GPL-3.0](LICENSE)

zdClash is a proxy client for Android, Windows, macOS and Linux. It is an independent fork of
[FlClash](https://github.com/concord-net/FlClash), based on [v0.9.7, commit 3bd22c49](https://github.com/concord-net/FlClash/commit/3bd22c49).
It uses Flutter for the interface and [Concord](https://github.com/concord-net/concord) for Clash profiles, routing and connections.

## Using the client

zdClash works with **Xboard-rev** and **V2bX-rust**. Sign in with an account from a compatible Xboard service to sync your subscription. Select a proxy group and node before connecting. Available plans, device limits, traffic records and account actions depend on your provider.

- **Dashboard** — Select Edit and drag cards in place or between columns in wide windows. Tap the minus button to hide a card and add it back under Available to add. Select Done to finish. Compact and wide layouts save separately. Reset restores the current layout. Connection status and subscription details stay available.
- **Route map** — Drag horizontally to explore subscription regions. On connection or a node change, the client traces the route from the device network to the exit IP. It sends the device’s public IP, the exit IP and public hop IPs to IP.SB for approximate locations. Unanswered and unlocated hops have no map marker. Hide the map to disable automatic tracing for that layout.
- **Personal center** — View your plan, balance and expiry together. Expand passkeys, sessions, subscription tokens or reports to manage them. Keep subscription links private.
- **Switch service endpoint** — Select the current domain at sign-in, in Settings or in the personal center. Choose **Other** and enter your Xboard domain (e.g. `panel.example.com`). The API and subscription URLs must use HTTPS on that domain. Confirming a change while signed in disconnects the proxy and signs you out.
- **Location and Maps** — Rule mode blocks dedicated Google location history and Maps hosts, including those used by embedded maps. Pages at `www.google.com/maps` share a host with Search and can still open.
- **Android app routing** — On first launch, allow access to the installed app list to enable smart selection. The client identifies domestic apps locally and excludes them from the proxy. You can decline and configure routing later in App access control. The switch is saved immediately. Save changes to the app list before leaving the editor.

If a previous selection excluded ChatGPT, remove it from the bypass list or run smart selection again and save. Upgrading preserves manual lists.

## Subscription and app updates

The app starts with your valid cached subscription. It refreshes the subscription and checks GitHub Releases every five hours while running, catching up on resume. The top-right refresh button runs both checks through the active proxy when connected. Network failures leave the cached subscription and installed version available.

The first manual refresh requests notification permission where needed. Each new version triggers one notification. In About, you can check for updates and download the package for your platform and architecture. The app checks it against `SHA256SUMS` before offering installation or saving the file.

## Tailscale

Open **Settings → Tailscale**. New configurations select **Zhendong Proxy** and leave the connection off. Sign in, start the proxy service, choose an upstream node on the Tailscale page and enable the connection. Your device registers automatically. Registration, control connections and DERP traffic require that node. Devices can exchange traffic directly when a peer connection succeeds.

A relay costs twice the selected node's traffic multiplier. For example, a 1.25× upstream costs 2.5× on a relayed path. Use **Manage devices** to rename or remove a device on your account. Offline devices still count toward the plan limit until they expire or are removed.

Existing official Tailscale keys keep their service. Select **Tailscale** to use an official auth key and manage devices on the official site. Switching services turns off the connection and clears the key and exit node. See [Headscale and DERP deployment](integrations/derp/README.md) for server configuration.

## Tsubasa

The shared core implements [Tsubasa v2](https://github.com/AFK-in-RL/tsubasa/blob/main/PROTOCOL.md) independently. TCP negotiates Stream Mode by default, with receive-side FEC and retransmission. A direct connection can use a second UDP path. Legacy servers fall back to packet mode. Set `mode: packet` to force that mode. UDP and tunneled DNS still require a server that forwards IPv4 packets.

Example node for a Clash profile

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

If your server supports port hopping, add `ports: 16000-16999` and `hop-interval: 30` to the node, or append `&ports=16000-16999&hop-interval=30` before the fragment in a share link. Use one inclusive UDP range and an interval of 5 to 86400 seconds (default 30). Keep the fixed port in `port`. Omit both hopping fields for a single-port server.

Equivalent subscription entry

```text
tsubasa://replace-me@server.example:15300?obfs=tls&ip=10.9.0.2/24&dns=1.1.1.1#Home
```

Use your server's password and percent-encode special characters in links. `ip` is the assigned client address. For multi-client servers a subnet such as `10.9.0.0/24` selects a random host, reserving the first host for the gateway. Assign unique addresses to avoid collisions.

`obfs` accepts `tls` (default), `random` or `none`. `tls` changes the packet prefix. It does not establish a TLS session or hide the server address. IPv6 payloads, relay chains, fake TCP and QUIC look are unsupported.

Tsubasa resolves destination names through the tunnel. `dns` takes one to four IPv4 addresses reachable from the gateway, separated by commas in a link. The default is `1.1.1.1`. Failed lookups do not fall back to the device resolver. DNS on port 53 beyond the gateway is visible to the gateway and resolver. Use a trusted resolver inside the tunnel when available. A server hostname needs a separate lookup before connection. Set `server` to an IP address to avoid it. Panel profiles use DoH for bootstrap and domestic fallback. Traffic outside the proxy, including excluded apps, follows its own DNS settings. Share links contain the password.

## Build from source

Use Flutter 3.50.3, the [pinned Rust toolchain](concord/rust-toolchain.toml), the exact Go toolchain from [tsnet's go.mod](concord/crates/tsnet/go/go.mod) and a C compiler for the target. See [platform dependencies](.agents/project.md#build-dependencies). On Windows, use Git Bash for the preparation step.

```bash
git clone https://github.com/winterlzd/zdClash.git
cd zdClash
git -c url.https://github.com/.insteadOf=git@github.com: submodule update --init --recursive
bash tool/prepare_concord.sh
flutter pub get
dart tool/package.dart
```

The preparation script applies the QuickJS security update and Tsubasa support to the pinned Concord submodule. Run it after a fresh checkout or submodule update, before building or testing. It can be run repeatedly. CI runs it automatically. For Android, install the Android SDK and NDK and use `dart tool/package.dart android --arch arm64`. Packages go to `dist/`.

### Check Tsubasa interoperability

With an upstream `tsubasa-server` executable on your `PATH`, run the following in Bash. The test starts the server on loopback with firewall changes disabled and sends UDP and TCP traffic to an in-memory echo server. The peer used during development was [9d26211](https://github.com/AFK-in-RL/tsubasa/commit/9d26211).

```bash
cd concord
TSUBASA_SERVER="$(command -v tsubasa-server)" cargo test --locked -p concord-config -p concord-proxy --lib tsubasa -- --include-ignored --skip streams_round_trip
```

## License and credits

zdClash is distributed under the [GNU General Public License v3.0](LICENSE). Credit goes to the FlClash contributors, the Concord team and [prism_ui](https://github.com/chen08209/prism_ui). Third-party components retain their own licenses. The Tsubasa implementation follows the public wire specification and does not bundle the upstream Go implementation.
