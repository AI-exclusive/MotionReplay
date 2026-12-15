# 没有 Mac 时：构建、安装到 iPhone 与使用 Reloc

> 前提说明：iOS App 的编译必须有 macOS + Xcode 环境（本机 Windows 无法编译）。没有 Mac 时可用云 macOS（ GitHub Actions 的 macOS runner 或云 Mac）产出**未签名 IPA**，再用自签工具在 iPhone 上签名安装。以下步骤涉及第三方工具，只做流程说明，不提供证书/账号；请遵守 Apple 条款与当地法律。

## 一、先让 MotionReplay 跑在 iPhone 上

### 方案 1：GitHub Actions 构建未签名 IPA（无需本机 Mac）

工程自带工作流 [.github/workflows/build-ios-unsigned.yml](../.github/workflows/build-ios-unsigned.yml)。

1. 在 GitHub 新建仓库，把 `MotionReplay/` **目录里的内容**作为仓库根目录推送（确保 `.github/workflows/build-ios-unsigned.yml`、`MotionReplay.xcodeproj` 在仓库根目录，而不是多套一层 `MotionReplay/`）。
2. 打开仓库 **Actions** → **Build unsigned iOS IPA** → Run workflow。
3. 工作流会在 `macos-latest` 上执行：

   ```bash
   xcodebuild -project MotionReplay.xcodeproj \
     -scheme MotionReplay \
     -configuration Release \
     -sdk iphoneos \
     -derivedDataPath build \
     CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
   ```

   然后把 `MotionReplay.app` 打包成 `Payload/` + zip 得到 `MotionReplay-unsigned.ipa`，作为 artifact 上传。
4. 下载 artifact 里的 `MotionReplay-unsigned.ipa` 到电脑或手机（用 Chrome/电脑浏览器下载，避免 iOS Safari 截断）。

注意：
- 工作流 runner 上的 Xcode 版本决定最低支持；本工程使用 Xcode 16+ 的同步文件夹工程格式，需要 runner 上有 Xcode 16 或更新版本（GitHub `macos-latest` 在 2026 年通常满足）。首次运行前可在工作流日志里确认 `xcodebuild -version`。
- 未签名 IPA 不能直接安装到普通 iPhone，需要下一步自签。
- 若工作流因签名/格式报错，最稳妥是找一台 Mac 打开 Xcode 27 编译真机版本。

### 方案 2：借用或租用 Mac / 云 Mac 用 Xcode 编译

1. 打开 `MotionReplay.xcodeproj`。
2. Signing & Capabilities → 选择 Team（自己的 Apple ID 免费团队即可），把 Bundle ID `com.example.MotionReplay` 改成唯一值。
3. 连接 iPhone → 运行；首次会提示信任开发者与开启开发者模式。
4. 若想只产出 IPA：`Product → Archive`，或用命令行 `xcodebuild ... CODE_SIGNING_ALLOWED=NO` 产出未签名 IPA（同工作流）。

## 二、把未签名 IPA（MotionReplay 或 Reloc）自签安装到 iPhone

### 推荐：AltStore / SideStore（使用自己的 Apple ID）

大致流程（具体 UI 以工具当前版本为准）：

1. 在 Windows 上安装 AltServer（需要 Apple 官方版 iTunes 和 iCloud，不要用 Microsoft Store 版）或按 SideStore 官方文档生成配对文件；iPhone 与电脑在同一 Wi‑Fi 或 USB 连接。
2. iPhone 安装 AltStore（AltServer 通过自己的 Apple ID 安装）。SideStore 则按官方步骤配合 LocalDevVPN 在机刷新。
3. 把 `MotionReplay-unsigned.ipa`（或 Reloc 的未签名 IPA）通过 AltStore / SideStore 的 “My Apps → +” 安装。
4. 首次启动前：设置 → 通用 → VPN 与设备管理 → 信任你的开发者证书。
5. 设置 → 隐私与安全性 → 开发者模式 → 打开 → 重启并在弹窗中启用（如开关未出现，按签名工具的提示先完成配对/首次安装后重试）。
6. 免费 Apple ID 签名通常 7 天过期，需要 AltStore/SideStore 定期刷新；过期后 App 打不开，重新刷新签名即可，数据保存在 App 沙盒里不会因过期丢失。

### 其他自签工具

- **Feather / ESign / LiveContainer** 等也能签名安装未签名 IPA，但部分依赖企业证书或第三方签名服务，存在掉签、隐私与合规风险；请自行判断。
- **TrollStore** 只支持特定 iOS 版本，不一定适用于你的 iOS 27.2.1 设备；不要把它当作通用方案。
- 如果你有付费 Apple Developer 账号，也可用 TestFlight（需上传到 App Store Connect）；但个人调试最直接仍是 Xcode 或 AltStore/SideStore。

> 风险提示：不要把 Apple ID 密码交给来源不明的在线签名网站；企业证书签名可能随时失效，也不得用于分发违规应用。上述第三方工具与 Reloc 均不是本工程的一部分。

## 三、安装 Reloc 并在 iPhone 上做系统级定位

Reloc 是第三方开源项目（AGPL-3.0-only；源码与 Release 见其 GitHub 仓库，本工程不附带）。它的做法与本工程的区别：

- 本工程 App：只做 A/B（录制、App 内回放、分析）以及导出 GPX/回放包；不碰系统定位。
- Reloc：在 iPhone 本机用 `CoreAccessories` 虚拟外设 + iAP2 + MFi-v3 鉴权 + NMEA，让 iOS 把坐标当作外接 GPS；无需 Mac 运行。

### 步骤

1. 在电脑上从 Reloc GitHub **Releases** 下载未签名 IPA（不要用源码 zip；README 提到 Releases 的未签名 IPA 无需用户自备 MFi 凭据，但该说法未在本机验证）。不要用 iPhone Safari 下载，避免下载截断。
2. 按上一节用 AltStore/SideStore（或 Mac Xcode）签名安装 Reloc；信任开发者、开启开发者模式。
3. iPhone 设置 → 隐私与安全性 → 定位服务 → Reloc → 权限设为「始终」，打开「精确位置」。
4. 在我们的 MotionReplay App 中录制/打开会话 → 导出 → 生成文件 → 点 `reloc-route.gpx` 的分享 → 选择 Reloc（或先存到「文件」，在 Reloc 内通过文件选择器导入）。
5. 在 Reloc 中打开导入的路线，选择速度/配速，点击开始模拟；如提示等待锁定起点或系统位置未切换，按 Reloc 提示执行「一键刷新定位服务」（关闭定位服务约 7 秒后重新开启；远距离可能需 15–30 秒）。
6. 切换到 Apple 地图 / 高德 / 百度地图查看模拟位置是否移动；Reloc 需保持后台运行（建议定位权限「始终」，避免低电量模式与高内存占用应用）。
7. 结束时回到 Reloc 点击「停止并恢复」，必要时按提示刷新定位服务或重启手机。

### 重要限制

- Reloc 的 GPX 导入只取轨迹点坐标，**不读取 GPX 的 `<time>`**；回放速度使用 Reloc 里的配速设置，无法还原原会话的逐秒变速，因此“按原始时间轴回放”只在我们的 B 层（App 内）和（有 Mac 时的）`devicectl` 逐点脚本中严格成立。
- Reloc 只模拟定位，不模拟 Core Motion；第三方导航 App 是否接受外设定位需实测。
- 远距离（相对真实位置 >15 km）可能受系统 Wi‑Fi/基站校验回弹影响，Reloc README 建议使用其防回弹代理规则，或在室内远离窗边 + 飞行模式 + 设置内彻底关闭 Wi‑Fi；请以 Reloc README 为准。
- Reloc 源码从零编译需要 **MFi-v3 凭据**：`Reloc/Resources/MFi/certificate.p7b` 和 `identity.pk8`（源码包默认没有）。不要从他人的 IPA 中提取/复用凭据；没有凭据时请使用其官方 Release 的未签名 IPA 自签。
- Reloc 采用 AGPL-3.0-only；本工程没有复制其代码，只做 GPX 互操作，以避免许可证与审核风险。
- Reloc 与本工程均非为打卡、规避风控等用途提供支持；请只在合法合规的测试场景使用。

## 四、首次在 iPhone 上打开 MotionReplay 的检查顺序

1. 安装并信任证书 → 开启开发者模式 → 打开 App。
2. 允许定位（先「使用 App 期间」即可）→ 允许运动与健身（首次采集计步/运动数据时）。
3. 在「录制」页开始录制 1–2 分钟，检查定位点、Device Motion、加速度计、陀螺仪、计步计数是否增长。
4. 停止并保存 → 「会话」→ 回放/图表/分析/导出。
5. 导出 `route.gpx` / `reloc-route.gpx` / `devicectl_route.json` 等文件。
6. 需要整机定位时，按上面「三、安装 Reloc」操作；结束后别忘了停止并恢复真实定位。

## 五、常见问题

| 现象 | 原因与处理 |
| --- | --- |
| GitHub Actions 构建失败，提示不识别同步文件夹工程 | runner 的 Xcode 过旧；使用带 Xcode 16+ 的 runner 或选带新 Xcode 的云 Mac |
| 安装 IPA 提示未签名/无法验证 | 没有自签；用 AltStore/SideStore/Xcode 重新签名安装 |
| App 打不开，提示不受信任的开发者 | 设置 → 通用 → VPN 与设备管理 → 信任对应证书 |
| 找不到开发者模式开关 | 需先与签名工具/Mac 配对并在 iOS 16+ 上触发；按工具提示操作后重启，或连接 Mac 打开 Xcode |
| 7 天后 App 打不开 | 免费 Apple ID 签名过期；用 AltStore/SideStore 刷新签名，沙盒数据仍在 |
| Reloc 导入后不移动/不生效 | 确认开发者模式、定位权限「始终」+ 精确位置；按 Reloc 提示刷新定位服务；远距离参照 Reloc README 处理防回弹 |
| Reloc 轨迹速度与原记录不一致 | Reloc 不读取 GPX `<time>`，按自身配速回放；严格按原时间轴需用 B 层或 Mac 端 devicectl 脚本 |
