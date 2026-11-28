# 在 GitHub 分发经过 Apple 公证的 NodeRadar

对下载者来说，通常是下载 ZIP、解压、双击 NodeRadar，再确认 macOS 的首次打开提示。发布者需使用 **Developer ID Application** 身份签名，将应用提交 Apple 公证，并把获批票据附到最终分发的 App。组织管理的 Mac 可能有额外限制。[Apple 下载应用说明](https://support.apple.com/102445) · [Developer ID](https://developer.apple.com/developer-id/)

## 一次性准备

1. 使用有 Apple Developer Program 会员资格的个人或团队。已经加入团队时，可以在团队的发布 Mac 上操作。账户持有人可在开发者账户的 Certificates, Identifiers & Profiles 中创建 Developer ID Application 证书。使用证书的 Mac 还必须有匹配私钥。[创建 Developer ID 证书](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) · [会员资格](https://developer.apple.com/programs/whats-included/)
2. 在签名用的 Mac 上运行 `security find-identity -v -p codesigning`，找到完整的 `Developer ID Application: 名称 (TEAMID)`。
3. 在本机终端运行下面的命令，按提示将公证凭据保存到钥匙串。可以使用 Apple 账户、Team ID 和 App 专用密码，或适用的 App Store Connect API 密钥。私钥和专用密码留在发布者本机。[Apple 公证流程](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

```sh
xcrun notarytool store-credentials "NodeRadar-notary"
```

## 构建并公证一个版本

将下面的示例身份替换为钥匙串显示的完整名称，在仓库根目录运行：

```sh
export DEVELOPER_ID_APPLICATION='Developer ID Application: Example Company (TEAMID)'
./scripts/notarize.sh
```

脚本运行测试并重新构建 Universal 2 应用，启用 hardened runtime 和安全时间戳进行签名，然后提交 ZIP。Apple 返回 `Accepted` 后，脚本将票据附到 App，重新打包，并从最终 ZIP 解压检查签名、票据及 Gatekeeper 评估。使用其他钥匙串配置名时，可设置 `NOTARY_PROFILE`。

只有最后打印 **Verified release archive** 才表示整条流程通过。将这一行指定的 ZIP 上传到 GitHub Release，并把该版本的公证状态写入发布说明。普通 `build/NodeRadar-macOS-universal.zip` 是本地开发包。Apple 拒绝提交时，根据提交目录中的记录和 notarytool 的诊断修复后再提交。新版本需要对新的构建产物重新公证。

[Apple 官方公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
