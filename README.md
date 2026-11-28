# NodeRadar · 节点雷达

**想在同一台服务器上找 4 张空闲的摩尔线程卡？** 在 Mac 上打开 NodeRadar，连接堡垒机，选「至少 4 张」，就能看到符合条件的 Linux 节点、具体卡号和 CPU 占用。它适合需要从多台 MUSA 服务器里挑机器跑训练或推理的人。

[下载 Mac 版](https://github.com/Erkennenden/node-radar/releases/latest) · [首次连接](#首次连接) · [维护者公证指南](docs/notarization.md)

![离线演示中筛选单台至少四张空闲卡的节点，可见候选节点名称、空闲卡号和 CPU 占用](docs/preview.png)

## 先试一下

1. 下载 **NodeRadar-macOS-universal.zip**，解压并将 NodeRadar 拖入「应用程序」。支持 macOS 13 及以上的 Apple 芯片和 Intel Mac。当前 v0.2.1 下载包使用 ad hoc 签名，尚未经过 Apple 公证，macOS 可能阻止首次打开。[Apple 下载应用说明](https://support.apple.com/102445)
2. 第一次打开可以点 **「先看演示」**。演示使用模拟数据，可直接体验选机器，无需账号或网络。
3. 选 **「至少 4 张」** 看哪些机器能容纳同一个四卡任务。点候选节点查看逐卡利用率和显存，也可以复制节点名或空闲卡号。

## 首次连接

点 **「连接我的节点」**。新连接默认使用 **「全观测 · 全部节点」**。菜单型堡垒机填好账号与地址就可以开始，App 会逐页读取当前账号可见的项目组和设备，每次刷新都会更新节点范围。

| 你平时怎么登录 | 全观测的数据来源 |
|---|---|
| 登录后从设备菜单选机器 | 当前账号的授权菜单。可选填项目组以限定范围。节点只有一个 SSH 登录账号时自动使用它，有多个账号时可在「项目组与登录账号」中指定。适配英文 `Group list → Device list → Account list` 三级菜单、左右翻页和常见 Bash 提示符。 |
| 用 SSH 命令或主机别名跳转 | 选择这个跳板的 UTF-8 节点清单文件，每行一个 SSH 别名或 `user@host`，支持空行和 `#` 注释。标准 SSH 跳板本身不提供资产目录，App 每次刷新会重读清单。堡垒机须允许 TCP 转发，节点须支持密钥或 ssh-agent 登录，节点主机指纹需已在本机核验并登记。 |

只看几台机器时，切换到 **「只看指定节点」**，节点输入框才会出现。旧版已经保存的手动节点列表仍按原范围刷新，可以在连接设置里切换到全观测。

点 **「保存并连接」**，按 SSH 提示核对主机指纹并登录。之后点 **「刷新采样」** 即可。同一轮最多并行查看四台，每台采完就显示。设置非默认端口、密钥路径或 IPv6 地址时，可以使用自己 `~/.ssh/config` 中的别名（标准跳板模式）。

## 怎么读结果

- **候选节点**优先选出符合筛选条件、空闲卡最多的机器，卡数相同时优先 CPU 占用较低的机器。「至少 4 张」指同一台机器上的 4 张卡。
- **绿色卡号**表示采样时 GPU 利用率为 0% 且已用显存为 0 MiB。显示未知的指标不计为空闲。集群调度器可能已预留这些卡，选中机器后仍需按团队流程申请资源。
- **节点读数**来自 Linux 的 `/proc/stat` 和节点已有的 `mthreads-gmi`，不需要安装 htop 或常驻采集服务。没有 MUSA 读数时仍可查看 CPU。远端命令使用 POSIX shell、awk、sed 和 GNU timeout。
- **上次采样**标明这是保存在本机的历史结果。刷新后会显示本轮返回的节点和采样时间。

## 会话与隐私

App 使用 OpenSSH 的 ControlMaster 复用已认证的堡垒机连接。退出 App、手动断开或服务端使会话过期后，再次刷新可重新登录。SSH 密码、密钥口令和认证回答通过 askpass 交给 OpenSSH。连接配置和最近一次可用快照保存在 `~/Library/Application Support/NodeRadar/`，更换配置会清除前一个配置的快照。

## 从源码构建

在装有 Xcode Command Line Tools 的 Mac 上，在仓库根目录执行：

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

构建产物同时支持 arm64 和 x86_64。GUI 使用 Cocoa 和 WebKit，采样使用系统 OpenSSH 和 Expect。[MIT 许可证](LICENSE)
