# Surge VLESS Bridge

在 Surge Mac 中通过一个本地 mihomo 进程使用多个 VLESS 节点。九个 Surge
`external` 策略共享同一个核心，同时保留独立、固定的 SOCKS5 TCP/UDP 端口。

## 一键安装

要求：macOS、Surge Mac，以及能够读取私有 `Echo777o/Loon_Scripts` 仓库的
Fine-grained GitHub token。安装器会检查 Homebrew、mihomo 和 Ruby；缺失的
依赖会交互式安装。

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Echo777o/Surge-VLESS-Bridge/main/install.sh)"
```

安装器会：

1. 自动识别 Apple Silicon 或 Intel Homebrew 路径。
2. 安装到 `~/Library/Application Support/Surge/VLESS Bridge`。
3. 创建稳定入口 `/usr/local/bin/surge-vless-bridge`。
4. 隐藏输入并验证 GitHub token，然后写入 macOS Keychain。
5. 拉取私有 VLESS YAML、生成并校验 mihomo 配置。
6. 下载、校验并切换 `https://sub.calxx.com/surge` 托管配置。

安装器不会把 token、节点 UUID、生成配置或缓存写入本仓库。

## 工作方式

```text
应用 → Surge → 127.0.0.1:17891–17899 → 一个 mihomo → 远程 VLESS
```

- Surge 首次使用任意 VLESS 策略时启动 Bridge。
- 启动时同步一次私有 GitHub YAML。
- 运行期间每 48 小时检查一次；变化经过 mihomo 校验后使用 Unix Socket 热加载。
- GitHub 暂时不可用时继续使用最后一次有效缓存，并在 15 分钟后重试。
- 启动锁、同步锁、PID 归属和 TCP/UDP 监听都经过检查。
- Controller Socket 位于权限为 `700` 的 state 目录，不暴露 TCP API。

## 固定端口

| Surge 策略 | 本地端口 |
|---|---:|
| 🇯🇵 DMIT VLESS | 17891 |
| 🇯🇵 KDDI VLESS | 17892 |
| 🇺🇸 DMIT Proxy VLESS | 17893 |
| 🇺🇸 DMIT qqpw VLESS | 17894 |
| 🇯🇵 RFC LITE VLESS | 17895 |
| 🇯🇵 GOMAMI VLESS | 17896 |
| 🇭🇰 GOMAMI VLESS | 17897 |
| 🇭🇰 DMIT Victoria VLESS | 17898 |
| 🇭🇰 RFC HKCO VLESS | 17899 |

## 运维命令

```bash
surge-vless-bridge status
surge-vless-bridge sync
surge-vless-bridge check
surge-vless-bridge diagnose
surge-vless-bridge upgrade
surge-vless-bridge stop
surge-vless-bridge uninstall
```

`sync` 会立即检查远程源，配置变化时热加载且保持 mihomo PID 不变。

彻底卸载并移除托管配置与钥匙串项：

```bash
surge-vless-bridge uninstall --purge
```

默认卸载会把程序和运行状态移动到废纸篓，并保留托管配置和 Keychain token。

## 升级

```bash
surge-vless-bridge upgrade
```

升级保留 Keychain token 和最后一次有效缓存，重新校验私有源与托管配置。

## 安全边界

不要从终端使用节点 ID 手动启动 Bridge。正常路径应由 Surge `external` 启动，
以便 Surge 对 external 及其子进程应用 DIRECT 防回环规则。手动执行
`sync`、`status`、`check`、`diagnose`、`upgrade`、`stop` 是安全的。

公开仓库中的测试节点全部使用 RFC 5737 保留地址和虚构 UUID。

## 开发测试

```bash
bash -n install.sh scripts/uninstall.sh
zsh -n bin/surge-vless-bridge bin/surge-vless-bridge-launcher
ruby tests/test_generator.rb tests/fixtures/source.yaml config/nodes.tsv /tmp/svb-test.yaml
bash tests/test_public_tree.sh
```

## License

MIT
