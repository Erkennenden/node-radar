# NodeRadar

[简体中文](README.md)

**Which server has four idle GPUs of the same vendor?** NodeRadar is a macOS app for people sharing a lab or engineering cluster. Connect through your SSH bastion to see free card IDs across Linux workers. Filter by NVIDIA GPU, Moore Threads MUSA GPU or Huawei Ascend NPU. The app reads the drivers' existing tools over SSH. Workers need no monitoring agent.

[Download the latest macOS app (ZIP)](https://github.com/Erkennenden/node-radar/releases/latest/download/NodeRadar-macOS-universal.zip) · [v0.7.1 release notes](https://github.com/Erkennenden/node-radar/releases/tag/v0.7.1) · [Connect your workers](#connect-your-workers) · [Troubleshooting](#troubleshooting)

![Offline demo showing all nodes, filtering for four free NVIDIA cards on one worker, and opening its card list](docs/find-idle-cards.gif)

## Try it without a cluster

1. Download and unzip **NodeRadar-macOS-universal.zip**, move NodeRadar to Applications and double-click it. The same download runs on Intel and Apple silicon Macs with macOS 13 or later.

   **If macOS says Apple cannot verify NodeRadar on first launch**, this release is ad hoc signed and has not been notarized. If you trust the copy you downloaded from this repository, click **Done**, go to **System Settings → Privacy & Security**, find NodeRadar, choose **Open Anyway** and confirm. You can then open this copy by double-clicking it. [Apple’s instructions](https://support.apple.com/en-us/102445)

2. Open the app and choose **先看演示** (offline demo). The interface is in Chinese. The demo uses simulated data and requires no SSH credentials.
3. Choose **NVIDIA** from the vendor menu, then **至少 4 张** (at least four cards). Open a matching node to see utilization and memory per card. **复制空闲卡号** copies the idle IDs for that vendor on that node.

4. Click **☆** next to a worker to star it and pin it above unstarred workers. The selected sort order applies within each group. Open **已标记** (starred) to track your workers even when they are busy or missing from a sample. Refresh to update their readings. Click the filled star to unpin. Stars are saved on this Mac for each connection.

5. Click the pencil beside a star to add a local note. Save an empty note to remove it. The circular arrow on a row resamples just that worker’s CPU, accelerators and system metrics. Other workers keep their readings and timestamps. Use the toolbar refresh to sample the full inventory.

## Connect your workers

Choose **连接我的节点** (connect my nodes) and enter your SSH bastion address or alias. Pick the connection mode that matches what you see after signing in.

| After signing in to the bastion | What to choose |
|---|---|
| You see the English `Group list → Device list → Account list` menus | Select **登录后从设备菜单选机器** (device menu). The default **全观测 · 全部节点** (all nodes) reads the devices your account can access. If a device offers several SSH accounts, specify one in the connection settings. |
| You get a shell and normally enter another SSH command to reach a worker | Select **通过 SSH 命令或别名跳转** (SSH jump host). If the second command is `ssh alice@gpu-01`, enter `alice@gpu-01` under **只看指定节点** (specific workers). For all nodes, select a UTF-8 inventory with one SSH alias or `user@host` per line. |

The jump host must allow TCP forwarding. Your Mac must have a trusted host key and key-based SSH access to each worker, either with a key file or through an SSH agent. v0.7.1 requires a bastion even when you have only one GPU server. Choose **保存并连接** to save and connect, then **刷新采样** to refresh.

## Reading the results

NodeRadar reads the available `nvidia-smi`, `mthreads-gmi` and `npu-smi info` outputs. A card qualifies as idle when both compute utilization and used device memory are zero. Missing readings are excluded. An Ascend board also requires all reported chips to be healthy. The card count applies to one vendor on one worker. Check your scheduler for reservations before starting a job.

## Troubleshooting

**Still seeing the old “堡垒机菜单响应超时” banner after updating?** v0.7.0 uses this generic message. Quit NodeRadar with ⌘Q, unzip the latest download and replace the copy in Applications. Select that app in Finder and press ⌘I (Get Info) to check that the version is **0.7.1**. Open that copy and click **刷新采样**. If it times out again, note the stage in the new message.

| What you see | What to check |
|---|---|
| A connection timeout or an SSH login error | Try signing in to the same bastion from Terminal on your Mac. Check the VPN, network, address and port for a timeout. For an authentication error, check the account and key. For a host key warning, confirm the fingerprint with your administrator. |
| A timeout waiting for a menu or shell | GPU sampling has yet to start. v0.7.1 names the stage. For `Group list`, check the connection mode above. For `Device list` or `Account list`, check whether you can select the same device and account manually. After account selection, check for another login confirmation or a custom shell prompt. |
| CPU readings appear but NVIDIA cards are missing | Open the worker details to see the reason. Sign in to **that worker** with the same account and run `nvidia-smi -L`. NodeRadar distinguishes insufficient permissions, an unloaded driver, a missing NVML library and a query timeout. It checks the SSH session’s PATH, `/usr/local/nvidia/bin` and `/usr/lib/wsl/lib` for the tool. Use the row’s refresh arrow to retry. |
| **部分读数缺失** (partial NVIDIA results) | Open the worker to see which cards returned data and why the sample was incomplete. The **整机全空** (entire worker idle) filter excludes that worker. |

The Moore Threads path has been checked against real cluster samples. NVIDIA and Ascend have been checked with driver-output fixtures. When reporting an issue, include the app version, the message you saw, and the card model and driver version if known. Please remove internal addresses, account names and process details. [Report device compatibility](https://github.com/Erkennenden/node-radar/issues/new)

## Build from source

On a Mac with Xcode Command Line Tools installed, run the following in the repository root.

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

[MIT license](LICENSE)
