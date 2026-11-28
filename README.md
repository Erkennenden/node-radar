# NodeRadar · 节点雷达

在 Mac 上查看堡垒机后面哪些 Linux 节点还有空闲的摩尔线程 MUSA 卡。首页按空闲卡数和 CPU 占用排序，点节点名可以查看每张卡的编号、利用率和显存。App 同时采样最多四个节点，每台采完就显示。下次刷新会优先检查上次空闲卡较多的节点。

![NodeRadar 选机界面，图中为模拟数据](docs/preview.png)

## 下载

从 [GitHub Releases](https://github.com/Erkennenden/node-radar/releases/latest) 下载 **NodeRadar-macOS-universal.zip**，解压后将 NodeRadar 拖到「应用程序」。支持 macOS 13 及以上的 Apple 芯片和 Intel Mac。使用者无需安装 Homebrew、Python 或 htop。

此版本采用 ad hoc 签名，尚未经过 Apple Developer ID 签名与公证。macOS 可能阻止直接打开下载的 App。你也可以使用下方命令自行构建。[Apple 对下载应用的说明](https://support.apple.com/102445)

## 第一次使用

1. 打开「连接设置」，选择堡垒机类型，填写堡垒机的 SSH 别名或 `user@host`。非默认端口、用户名和密钥路径可以写在自己的 `~/.ssh/config`。
2. 输入自己有权访问的节点，每行一个。选择菜单型堡垒机时，还需填写对应的项目组和节点登录账号。
3. 点「保存并连接」，根据 OpenSSH 的提示核对主机指纹并完成身份验证。之后，在同一个 App 会话里直接点「刷新采样」即可。

| 连接方式 | 支持的环境 | 节点填写示例 |
|---|---|---|
| 标准 SSH 跳板 | 堡垒机允许 TCP 转发，目标节点可用 SSH 密钥或 ssh-agent 登录，且其主机指纹已验证并记录在本机 | `research@compute-a` 或本机 SSH 别名 |
| 设备菜单 | 兼容英文 `Group list → Device list → Account list` 三层菜单，包括左右翻页、数字选项、常见的 `user@host:~$` / `#` 提示符 | 菜单中的设备名，如 `compute-a` |

菜单模式适配上述界面。使用网页门户、不同语言菜单或其他命令提示符的系统需要对应适配。节点字段支持主机名、IPv4 和 SSH 别名。IPv6 或自定义端口可在标准跳板模式下通过 SSH 别名使用。

## 登录状态与数据

NodeRadar 使用 macOS 的 OpenSSH 建立 **ControlMaster** 主连接，并通过一个本机私有 Unix socket 复用已认证的会话。连接保持期间，刷新可复用堡垒机认证。点「断开 SSH」或退出 App 会结束连接。断网或堡垒机强制会话过期后，重新刷新可再次登录。标准跳板模式下，每个目标节点仍须通过自己的 SSH 认证。

密码、密钥口令和交互式认证回答通过系统 SSH 的 askpass 管道传递。App 在本地 `~/Library/Application Support/NodeRadar/` 保存连接配置和最近的采样快照。首次安装时配置为空，分发包里的演示截图使用模拟数据。切换配置后会清除上一配置的快照。

## 指标含义

- CPU 占用依据 Linux 的 `/proc/stat` 在一秒内的变化估算。
- MUSA 卡利用率和显存来自节点已有的 `mthreads-gmi`。当前解析器支持物理卡概览表中的卡号、型号、GPU 利用率和 MiB 显存字段。采样脚本使用 POSIX shell、awk、sed 和 GNU timeout。
- 利用率为 **0%** 并且已用显存为 **0 MiB** 时，标为“空闲”。缺失读数会显示未知。瞬时读数无法确认集群调度器是否已预留这些卡。
- 节点上没有 `mthreads-gmi` 时，CPU 仍可显示。采样按需执行，节点无需额外安装采集服务。

## 从源码构建

在 macOS 上安装 Xcode Command Line Tools 后，从仓库根目录运行：

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

构建脚本产出 Universal 2 的 `.app` 和可分享的 ZIP。GUI 使用 Cocoa 和 WebKit，采样使用系统自带的 OpenSSH 和 Expect。运行时间随节点数量、堡垒机并发限制和网络延迟而变化。

## License

[MIT](LICENSE)
