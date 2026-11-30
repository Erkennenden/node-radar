# NodeRadar

NodeRadar helps you find idle GPUs and NPUs on shared Linux servers. Connect over SSH from a Mac, filter workers by vendor and card count, and check the free card IDs, CPU usage and available memory. It supports NVIDIA, Moore Threads MUSA and Huawei Ascend. Workers need no monitoring agent.

[Download the macOS app (ZIP)](https://github.com/Erkennenden/node-radar/releases/latest/download/NodeRadar-macOS-universal.zip) · [Release notes](https://github.com/Erkennenden/node-radar/releases/latest) · [简体中文](README.md)

![Filtering for a worker with four idle NVIDIA cards and viewing its card IDs](docs/find-idle-cards.gif)

## Install

Unzip the download, move NodeRadar to Applications and double-click it. It runs on Intel and Apple silicon Macs with macOS 13 or later. The interface is in Chinese. Choose **先看演示** for an offline demo.

The current download has not been notarized by Apple. If macOS says it cannot verify NodeRadar and you trust the copy you downloaded from this repository, click **Done**, then find NodeRadar in **System Settings → Privacy & Security** and choose **Open Anyway**. [Apple’s instructions](https://support.apple.com/en-us/102445)

## Connect your workers

1. Click **连接我的节点** (connect my nodes) and paste your usual SSH command, for example `ssh -p 2222 alice@example.org`. A `user@host` destination or SSH alias also works.
2. Click **保存并连接** (save and connect). Verify the host key if prompted, then enter your password if requested. Select **在这台 Mac 的钥匙串中记住登录密码** to save it in this Mac’s Keychain after a successful login. Verification codes stay interactive. If you enter a password and a one-time code in the same field, leave the checkbox off.
3. On a Linux shell, NodeRadar displays that host. On a bastion with the English `Group list → Device list → Account list` menus, it reads the workers your account can access. Use **观测范围与节点** (scope and nodes) to limit the project group or specify an account.

**Do you usually run SSH a second time to reach a worker?** A shell-based jump host initially shows its own readings. Under **观测范围与节点**, choose **指定下游节点（再跳一层 SSH）**. If your second command is `ssh alice@gpu-01`, enter `alice@gpu-01`, one destination per line. To import a UTF-8 inventory, choose **全观测 · 全部节点**. The jump host must allow TCP forwarding, and your Mac needs a verified host key and key-based access to each worker.

## Find idle cards

For a four-GPU CUDA job, select **NVIDIA → 至少 4 张**, open a candidate worker and click **复制空闲卡号** to copy the IDs. The count applies to one vendor on one worker. NodeRadar favors workers with more idle cards, then lower CPU usage.

- A card counts as idle when both compute utilization and used device memory are zero. Ascend cards also require all reported chips to be healthy. Missing readings are excluded. **整机全空** requires complete readings and every card to be idle. Check your scheduler for reservations before starting a job.
- Click **☆** to pin a worker, the pencil to add a note, or the circular arrow to refresh just that worker. **刷新采样** refreshes all workers.
- Open a worker to see per-card metrics under **加速卡**, or per-core CPU usage, load, memory and the five processes using the most resident memory under **系统与进程**.

Settings and the latest snapshot are stored in `~/Library/Application Support/NodeRadar/`. Stars and notes are local to each connection. To remove a saved password, choose **连接设置 → 忘记此连接的密码**.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| SSH times out or rejects your login | Try the same SSH command in Terminal. For a timeout, check the VPN, network, host and port. For a rejected login, check the account, password or key. Confirm unexpected host key changes with your administrator. |
| A bastion menu times out | Check that **自动识别** (automatic) is selected in the scope settings. If the message names the device or account menu, verify that you can select the same device and sign in from Terminal. |
| CPU readings appear but NVIDIA cards are missing or incomplete | Open the worker for the diagnostic. Sign in to that worker with the same account and run `nvidia-smi -L`. Check the driver and read permissions, then retry with the row’s refresh arrow. |

Moore Threads support has been checked against cluster samples. NVIDIA and Ascend have been tested with driver-output fixtures. Include the app version, error message and card model when reporting a problem. Remove account names and internal addresses. [Report a compatibility issue](https://github.com/Erkennenden/node-radar/issues/new)

## Build from source

On a Mac with Xcode Command Line Tools installed, run these commands in the repository root.

```sh
./scripts/test.sh
./scripts/build.sh
open build/NodeRadar.app
```

[MIT license](LICENSE)

Thank you to 陈嘉仪 for testing NodeRadar.
