# NodeRadar

[简体中文](README.md)

**Which server has four idle GPUs of the same vendor?** NodeRadar is a macOS app for people sharing a lab or engineering cluster. Connect through your SSH bastion to see free card IDs across Linux workers. Filter by NVIDIA GPU, Moore Threads MUSA GPU or Huawei Ascend NPU. The app reads the drivers' existing tools over SSH. Workers need no monitoring agent.

[Download for macOS](https://github.com/Erkennenden/node-radar/releases/latest) · [Report device compatibility](https://github.com/Erkennenden/node-radar/issues/new)

![Offline demo showing all nodes, filtering for four free NVIDIA cards on one worker, and opening its card list](docs/find-idle-cards.gif)

## Try it without a cluster

1. Download **NodeRadar-macOS-universal.zip** from this repository’s Releases, unzip it, move NodeRadar to Applications and double-click it. It supports Intel and Apple silicon on macOS 13 or later.

   **If macOS says Apple cannot verify NodeRadar on first launch**, this release is ad hoc signed and has not been notarized. If you trust the copy you downloaded from this repository, click **Done**, go to **System Settings → Privacy & Security**, find NodeRadar, choose **Open Anyway** and confirm. You can then open this copy by double-clicking it. [Apple’s instructions](https://support.apple.com/en-us/102445)

2. Open the app and choose **先看演示** (offline demo). The interface is in Chinese. The demo uses simulated data and requires no SSH credentials.
3. Choose **NVIDIA** from the vendor menu, then **至少 4 张** (at least four cards). Open a matching node to see utilization and memory per card. **复制空闲卡号** copies the idle IDs for that vendor on that node.

4. Click **☆** next to a worker to star it and pin it above unstarred workers. The selected sort order applies within each group. Open **已标记** (starred) to track your workers even when they are busy or missing from a sample. Refresh to update their readings. Click the filled star to unpin. Stars are saved on this Mac for each connection.

5. Click the pencil beside a star to add a local note. Save an empty note to remove it. The circular arrow on a row resamples just that worker’s CPU, accelerators and system metrics. Other workers keep their readings and timestamps. Use the toolbar refresh to sample the full inventory.

## Connect your workers

Choose **连接我的节点** (connect my nodes) and enter the SSH bastion address or alias. For a supported group/device/account menu, NodeRadar can enumerate assets visible to your account. For an ordinary SSH jump host, select a UTF-8 inventory with one SSH alias or `user@host` per line. Jump hosts must allow forwarding, and workers must already support trusted key-based SSH access. Choose **刷新采样** to refresh.

If signing in to the bastion opens a shell and you usually run a second `ssh` command to reach a GPU worker, choose **通过 SSH 命令或别名跳转** (SSH jump host). Under **只看指定节点** (specific workers), enter the destination of that second SSH command. Menu mode expects the group, device and account lists. This release requires a bastion for monitoring GPU workers.

NodeRadar reads the available `nvidia-smi`, `mthreads-gmi` and `npu-smi info` outputs. A card qualifies as idle when both compute utilization and used device memory are zero. Missing readings are excluded. An Ascend board also requires all reported chips to be healthy. The card count applies to one vendor on one worker. Check your scheduler for reservations before starting a job.

If a worker returns only some NVIDIA cards, its details show the available cards and the reason for the incomplete sample. The “整机全空” filter excludes that worker. If the app reports that it cannot find `nvidia-smi`, try `nvidia-smi -L` on the **worker** using the same SSH account. NodeRadar checks the SSH session’s PATH, `/usr/local/nvidia/bin` and `/usr/lib/wsl/lib`.

The Moore Threads path has been checked against real cluster samples. NVIDIA and Ascend have been checked with driver-output fixtures. If you try either on hardware, a report with the model, driver version and observed behavior would help improve compatibility. Please remove internal addresses, account names and process details from any example you share.

## Build from source

On a Mac with Xcode Command Line Tools installed, run the following in the repository root.

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

[MIT license](LICENSE)
