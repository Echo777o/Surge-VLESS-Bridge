# Surge VLESS Bridge

在 Surge Mac 中通过一个本地 mihomo 进程使用动态数量的 VLESS 节点。Surge
`external` 策略共享同一个核心，同时保留独立的 SOCKS5 TCP/UDP 端口。

## 一键安装

要求：macOS、Surge Mac，以及能够读取远程 VLESS 节点源的 Fine-grained
GitHub token。安装器会检查 Homebrew、mihomo 和 Ruby；缺失的
依赖会交互式安装。

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Echo777o/Surge-VLESS-Bridge/main/install.sh)"
```

安装器会：

1. 自动识别 Apple Silicon 或 Intel Homebrew 路径。
2. 安装到 `~/Library/Application Support/Surge/VLESS Bridge`。
3. 创建稳定入口 `/usr/local/bin/surge-vless-bridge`。
4. 隐藏输入并验证 GitHub token，然后写入 macOS Keychain。
5. 下载远程 Surge 配置，动态提取 Bridge 节点、源节点名和首选端口。
6. 遇到 TCP/UDP 端口占用时自动选择空闲端口，并同步改写本机待加载配置。
7. 拉取私有 VLESS YAML，同时校验 Surge 和 mihomo 配置后切换本机配置。

安装器不会把 token、节点 UUID、生成配置或缓存写入本仓库。

## 工作方式

```text
应用 → Surge → 127.0.0.1:动态端口 → 一个 mihomo → 远程 VLESS
```

- `prepare` 从远程 Surge 配置生成动态映射，本地不再内置固定节点表。
- Surge 首次使用任意 VLESS 策略时启动 Bridge。
- 启动时同步一次私有 GitHub YAML。
- 运行期间每 48 小时检查一次；变化经过 mihomo 校验后使用 Unix Socket 热加载。
- GitHub 暂时不可用时继续使用最后一次有效缓存，并在 15 分钟后重试。
- 启动锁、同步锁、PID 归属和 TCP/UDP 监听都经过检查。
- Controller Socket 位于权限为 `700` 的 state 目录，不暴露 TCP API。

## 节点数量或端口变化

每条 Bridge external 策略必须提供两个 `args`：稳定节点 ID 和私有 YAML 中的
准确节点名称。

```ini
🇯🇵 DMIT VLESS = external, exec = "/usr/local/bin/surge-vless-bridge", args = "jp-dmit", args = "🇯🇵 DMIT", local-port = 17891, udp-relay = true
```

修改远程 VLESS 节点数量、名称或端口后执行：

```bash
surge-vless-bridge prepare
```

`prepare` 会停止当前 Bridge、下载远程 Surge 配置、为冲突端口自动分配
`17891–18999` 中的空闲 TCP/UDP 端口、生成动态映射并校验两套配置。成功后完整
退出并重新打开 Surge。为了防止远程托管更新覆盖本机重分配的端口，准备后的
配置会成为普通本机配置；以后每次远程配置变化都再次运行 `prepare`。

## 运维命令

```bash
surge-vless-bridge status
surge-vless-bridge prepare
surge-vless-bridge sync
surge-vless-bridge check
surge-vless-bridge diagnose
surge-vless-bridge upgrade
surge-vless-bridge stop
surge-vless-bridge uninstall
```

`sync` 只更新当前映射中节点的连接参数，配置变化时热加载且保持 mihomo PID
不变。新增、删除或改名必须使用 `prepare` 并重启 Surge。

## 错误日志

Bridge 只持久化错误，不记录同步成功、定时检查或进程复用信息：

```text
~/Library/Application Support/Surge/VLESS Bridge/state/logs/bridge.log
~/Library/Application Support/Surge/VLESS Bridge/state/logs/mihomo.log
~/Library/Application Support/Surge/VLESS Bridge/state/logs/validation.log
```

每个日志最多 2 MiB，当前文件之外保留 `.1`、`.2`、`.3` 三份历史。mihomo
使用 `error` 日志级别，写入器也会丢弃其 info/warning 输出。首次升级到此版本会
清理旧格式日志。Surge 自己创建的 `/tmp/Surge-External-*` 不由 Bridge
管理，但 Bridge 只向标准错误输出错误信息。

彻底卸载并移除本机准备配置与钥匙串项：

```bash
surge-vless-bridge uninstall --purge
```

默认卸载会把程序和运行状态移动到废纸篓，并保留本机配置和 Keychain token。

## 升级

```bash
surge-vless-bridge upgrade
```

升级保留 Keychain token、动态映射和最后一次有效缓存，并重新运行 `prepare`。

## 安全边界

不要从终端使用节点 ID 手动启动 Bridge。正常路径应由 Surge `external` 启动，
以便 Surge 对 external 及其子进程应用 DIRECT 防回环规则。手动执行
`prepare`、`sync`、`status`、`check`、`diagnose`、`upgrade`、`stop` 是安全的。

公开仓库中的测试节点全部使用 RFC 5737 保留地址和虚构 UUID。

## 开发测试

```bash
bash -n install.sh scripts/uninstall.sh
zsh -n bin/surge-vless-bridge bin/surge-vless-bridge-launcher
SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE=1 ruby lib/prepare_profile.rb tests/fixtures/surge.conf /tmp/svb-profile.conf /tmp/svb-nodes.tsv /usr/local/bin/surge-vless-bridge 17891 18999
ruby tests/test_generator.rb tests/fixtures/source.yaml /tmp/svb-nodes.tsv /tmp/svb-test.yaml
ruby tests/test_prepare_profile.rb
zsh tests/test_prepare_command.sh
zsh tests/test_log_rotation.sh
bash tests/test_public_tree.sh
zsh tests/test_bridge.sh
```

## License

MIT
