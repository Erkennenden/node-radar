# NodeRadar

[简体中文](README.md)

**Which server has four idle GPUs of the same vendor?** NodeRadar is a macOS app for people sharing a lab or engineering cluster. Connect directly to a Linux server or use an SSH bastion to find free card IDs across multiple workers. Filter by NVIDIA GPU, Moore Threads MUSA GPU or Huawei Ascend NPU. The app reads the drivers' existing tools over SSH. Workers need no monitoring agent.

[Download the latest macOS app (ZIP)](https://github.com/Erkennenden/node-radar/releases/latest/download/NodeRadar-macOS-universal.zip) · [v0.9.1 release notes](https://github.com/Erkennenden/node-radar/releases/tag/v0.9.1) · [Connect your workers](#connect-your-workers) · [Troubleshooting](#troubleshooting)

![Offline demo showing all nodes, filtering for four free NVIDIA cards on one worker, and opening its card list](docs/find-idle-cards.gif)

## Try it without a cluster

1. Download and unzip **NodeRadar-macOS-universal.zip**, move NodeRadar to Applications and double-click it. The same download runs on Intel and Apple silicon Macs with macOS 13 or later.

   **If macOS says Apple cannot verify NodeRadar on first launch**, this release is ad hoc signed and has not been notarized. If you trust the copy you downloaded from this repository, click **Done**, go to **System Settings → Privacy & Security**, find NodeRadar, choose **Open Anyway** and confirm. You can then open this copy by double-clicking it. [Apple’s instructions](https://support.apple.com/en-us/102445)

2. Open the app and choose **先看演示** (offline demo). The interface is in Chinese. The demo uses simulated data and requires no SSH credentials.
3. Choose **NVIDIA** from the vendor menu, then **至少 4 张** (at least four cards). Open a matching node to see utilization and memory per card. **复制空闲卡号** copies the idle IDs for that vendor on that node.

4. Click **☆** next to a worker to star it and pin it above unstarred workers. The selected sort order applies within each group. Open **已标记** (starred) to track your workers even when they are busy or missing from a sample. Refresh to update their readings. Click the filled star to unpin. Stars are saved on this Mac for each connection.

5. Click the pencil beside a star to add a local note. Save an empty note to remove it. The circular arrow on a row resamples just that worker’s CPU, accelerators and system metrics. Other workers keep their readings and timestamps. Use the toolbar refresh to sample the full inventory.

## Connect your workers

1. Open **连接我的节点** (connect my nodes) or **连接设置** (connection settings). Paste the SSH command you normally use, for example `ssh -p 2222 alice@example.org`, into the single address field. Use your own port, username and address. A `user@host` destination or SSH alias also works.
2. Click **保存并连接** (save and connect). If the server requests a password, enter it in the **SSH 身份验证** prompt. Select **在这台 Mac 的钥匙串中记住登录密码** to save the login password in this Mac’s Keychain after successful authentication. Future connections to the same account, host and port can reuse it. On your first connection you may also be asked to verify the host key.
3. On a Linux shell, NodeRadar shows CPU usage and all visible cards on that host. When it recognizes a supported English device menu (`Group list → Device list → Account list`), it reads every page of workers visible to your account. Click **刷新采样** to update the readings.

**Do you normally enter a second SSH command to reach a worker?** A shell-based jump host initially shows its own readings. Expand **观测范围与节点** (scope and nodes) and choose **指定下游节点（再跳一层 SSH）**. If your second command is `ssh alice@gpu-01`, enter `alice@gpu-01`, one destination per line. For a UTF-8 inventory file, choose **全观测 · 全部节点**. The jump host must allow TCP forwarding. Your Mac needs a verified host key and key-based SSH access to each worker.

Use the same scope settings to limit a device menu to a project group, specify devices or select an account. Saved connections keep their existing scope after an upgrade. Choose **自动识别** (automatic) there to redetect an existing connection.

Under **连接设置**, choose **忘记此连接的密码** to remove the saved password. Verification codes, private-key passphrases and custom challenges remain interactive. If your team requires the password and a one-time code in the same field, leave the checkbox off.

## Reading the results

NodeRadar reads the available `nvidia-smi`, `mthreads-gmi` and `npu-smi info` outputs. A card qualifies as idle when both compute utilization and used device memory are zero. Missing readings are excluded. An Ascend board also requires all reported chips to be healthy. The card count applies to one vendor on one worker. Check your scheduler for reservations before starting a job.

## Troubleshooting

**Still seeing the old “堡垒机菜单响应超时” banner after updating?** v0.7.0 uses this generic message. Quit NodeRadar with ⌘Q, unzip the latest download and replace the copy in Applications. Select that app in Finder and press ⌘I (Get Info) to check that the version is **0.9.1**. Open that copy and click **刷新采样**. If it times out again, note the stage in the new message.

| What you see | What to check |
|---|---|
| A connection timeout or an SSH login error | Try signing in to the same SSH destination from Terminal on your Mac. Check the VPN, network, address and port for a timeout. For an authentication error, check the account and key. For a host key warning, confirm the fingerprint with your administrator. |
| A timeout waiting for a menu or shell | GPU sampling has yet to start. The message names the stage. For `Group list`, try **自动识别** in the scope settings. For `Device list` or `Account list`, check whether you can select the same device and account manually. After account selection, check for another login confirmation or a custom shell prompt. |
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

Thank you to 陈嘉仪 for testing NodeRadar.
