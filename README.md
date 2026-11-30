# NodeRadar · 节点雷达

NodeRadar 帮你在共享 Linux 服务器上找空闲 GPU 或 NPU。从 Mac 通过 SSH 连接后，可以按厂商和卡数筛选 worker，查看空闲卡号、CPU 和内存占用。支持 NVIDIA、摩尔线程 MUSA 和华为昇腾，worker 无需安装采集程序。

[下载 macOS App（ZIP）](https://github.com/Erkennenden/node-radar/releases/latest/download/NodeRadar-macOS-universal.zip) · [更新说明](https://github.com/Erkennenden/node-radar/releases/latest) · [English](README.en.md)

![筛出至少有四张空闲 NVIDIA 卡的节点并查看卡号](docs/find-idle-cards.gif)

## 安装

适用于 macOS 13 及以上的 Apple 芯片和 Intel Mac。解压 ZIP，将 NodeRadar 拖入「应用程序」后双击。想先看界面，可以点「先看演示」离线体验。

当前下载版尚未经过 Apple 公证。如果出现「Apple 无法验证 NodeRadar」，确认下载自本仓库且信任该副本后，点「完成」，再到「系统设置 → 隐私与安全性」找到 NodeRadar，点「仍要打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

## 首次连接

1. 点「连接我的节点」，直接粘贴平时的 SSH 命令，例如 `ssh -p 2222 alice@example.org`。也可以填 `用户名@地址` 或 SSH 别名。
2. 点「保存并连接」，按提示核对主机指纹、输入密码。要在下次登录时自动填入密码，勾选「在这台 Mac 的钥匙串中记住登录密码」。验证码仍需手动输入。如果密码和动态码填在同一栏，请勿勾选。
3. 普通 Linux 服务器会显示本机读数。如果堡垒机使用 `Group list → Device list → Account list` 设备菜单，App 会逐页列出账号可见的 worker。可在「连接设置 → 观测范围与节点」限定项目组或指定登录账号。

**平时要再输一次 SSH 才能进入 worker？** 默认看到的是跳板自身。在「观测范围与节点」选「指定下游节点（再跳一层 SSH）」。例如第二步是 `ssh alice@gpu-01`，就填 `alice@gpu-01`，每行一个目标。也可选「全观测 · 全部节点」导入 UTF-8 清单。跳板须允许 TCP 转发，Mac 须已核验各 worker 的主机指纹，并能用密钥或 ssh-agent 登录。

## 找空闲卡

例如要跑四卡 CUDA 任务，选 **NVIDIA → 至少 4 张**，点候选节点，再点「复制空闲卡号」。卡数按单台节点、同一厂商计算。候选节点优先选空闲卡多的，卡数相同时选 CPU 占用低的。

- **空闲判定**要求采样时计算占用和已用设备内存均为零。昇腾按 NPU 编号计卡，所有可见芯片还须健康。读数缺失的卡不计为空闲。「整机全空」要求所有已识别厂商采样成功且每张卡都空闲。提交任务前仍需确认调度器的预留情况。
- 点 **☆** 置顶常用 worker，点铅笔写备注。行内圆箭头只刷新这台机器，右上角「刷新采样」更新全部节点。
- 点节点名查看详情。「加速卡」显示每张卡的型号、占用和硬件信息。「系统与进程」显示各 CPU 核心占用、系统负载、可用内存，以及驻留内存最高的五个进程。

<details>
<summary>硬件详情与采样工具</summary>

| 厂商 | 采样工具 | 可查看的硬件信息 |
| --- | --- | --- |
| NVIDIA | `nvidia-smi` | 温度、功耗、SM 时钟、PCI 总线、驱动版本。卡号为物理 GPU 索引，当前不枚举 MIG 实例。 |
| 摩尔线程 MUSA | `mthreads-gmi` | 温度、PCI 总线、PCIe 链路宽度、驱动版本。 |
| 华为昇腾 | `npu-smi info` | NPU 和芯片编号、健康状态、温度、功耗、AI Core 占用及 HBM 或设备内存。 |

![节点的系统与进程详情](docs/node-detail.png)

![昇腾 NPU 的单芯片读数](docs/hardware.png)

</details>

连接配置和最近的采样快照保存在 `~/Library/Application Support/NodeRadar/`。「上次采样」表示历史读数。星标和备注按连接保存在本机。要移除已记住的密码，点「连接设置 → 忘记此连接的密码」。

## 常见问题

| 遇到的问题 | 怎么检查 |
| --- | --- |
| SSH 超时或登录被拒绝 | 在 Mac 终端试同一条 SSH 命令。超时先查 VPN、网络、地址和端口。认证失败则核对账号、密码或密钥。主机指纹异常时请和管理员核对。 |
| 等待堡垒机菜单超时 | 在「观测范围与节点」确认已选「自动识别」。如果提示停在设备或账号菜单，检查同一账号在终端能否选中该设备并进入节点。 |
| 有 CPU 读数，但 NVIDIA 卡缺失或标为「部分读数缺失」 | 点节点名查看原因，再用同一账号登录该 worker，运行 `nvidia-smi -L`。检查驱动和读取权限后，点行内圆箭头重试。 |

摩尔线程已用集群样本验证，NVIDIA 和昇腾已用模拟驱动输出验证。反馈问题时，请附 App 版本、错误提示和卡型号，并遮去账号和内网地址。[反馈设备兼容性](https://github.com/Erkennenden/node-radar/issues/new)

## 从源码构建

在装有 Xcode Command Line Tools 的 Mac 上，进入仓库目录后运行以下命令。

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

[MIT 许可证](LICENSE)

鸣谢评测人员：陈嘉仪
