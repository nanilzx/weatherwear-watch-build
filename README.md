# 添衣

添衣是一个 SwiftUI 穿衣提醒工具。iPhone 读取所选城市的逐小时预报并生成计划，配对的 Apple Watch 在本机发出提醒。

- 默认每天当地时间 07:30，手表提醒早上怎么穿、晚些时候要不要带外套和雨具。
- 当持续的大风或降温需要加衣，或预报出现需要带雨具、防水鞋或加强防晒的时段，手表默认提前 30 分钟提醒。同一小时的变化合并发送。
- 在 iPhone 设置城市、冷暖偏好、晨报时间和两类提醒开关。前台刷新及系统安排的后台刷新会更新尚未触发的计划。
- Apple Watch 的智能叠放用彩色卡片显示当前穿法、天气和下一条已排提醒。表盘的矩形位置使用随表盘配色的单色版。
- 展开手表通知可查看穿衣卡片。晨报显示出门时怎么穿、要带什么和天气变化时间。日内加衣提醒显示建议的衣物、变化时间和体感温度。

## 在 Mac 上打开和安装

1. 使用 Xcode 15 或更新版本，具体版本需支持设备系统。工程要求 iOS 17 和 watchOS 10 或更高版本。
2. 双击 `WeatherWear.xcodeproj`。在 `WeatherWear`、`WeatherWearWatch` 和 `WeatherWearWidget` 三个目标的 `Signing & Capabilities` 中选择同一个开发团队。若 Bundle Identifier 已占用，修改 `Config/Identity.xcconfig` 中的 `WEATHER_WEAR_APP_ID`，三个目标的标识和 App Group 标识会一起调整。
3. 配对 iPhone 和 Apple Watch，并按设备提示开启开发者模式。在 Xcode 选择 `WeatherWear` 方案和实际 iPhone 后运行。如手表上还未出现「添衣」，在 Xcode 选择 `WeatherWearWatch` 方案和配对的手表，再运行一次。 [Apple 跑真机说明](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)
4. 在 iPhone 选择城市。打开手表上的「添衣」，点击「开启手表通知」并允许。在手表上点「发送测试提醒」，约 5 秒后检查通知。下一条已排提醒带有卡片时，测试通知会使用该卡片。通知的显示方式受手表通知设置和专注模式影响。
5. 将晨报改为预报城市当地时间的 2 到 3 分钟后。在手表上确认提示「已排」及下一条提醒的时间。收到通知后，可将晨报改回日常时间。

## 用 WatchBridge 签名安装

在 WatchBridge 0.1.8 的伴侣应用安装流程中选取 `WeatherWear-WatchBridge.ipa`，使用自己的 Apple 账户签名并安装。IPA 包含 iPhone 宿主、手表 App 和矩形小组件。要让小组件读取手表的提醒数据，手表 App 和小组件的描述文件都须包含同一个 App Group。 [WatchBridge 安装流程](https://github.com/AdminZachary/WatchBridge/blob/v0.1.8/README.zh-CN.md#使用流程)

GitHub Actions 的 `weatherwear-watchbridge-ipa` 产物提供该 IPA。在 Mac 上也可从工程目录用 PowerShell 7 执行 `./Tools/BuildWatchBridgeIPA.ps1 -OutputDirectory ./build`。

## 添加 Apple Watch 小组件

在 `WeatherWearWatch` 和 `WeatherWearWidget` 的 `Signing & Capabilities` 中启用同一 App Group。组标识为 `group.` 加上 `WEATHER_WEAR_APP_ID`。如果 Xcode 提示组未注册，在所选团队下注册该组，然后在两个目标中都勾选。组件与手表 App 通过这组权限共享数据。 [Apple App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)

1. 从表盘向上转动数码表冠打开智能叠放。长按智能叠放，点击添加按钮并选择「添衣」。
2. 若表盘提供矩形复杂功能槽位，也可长按表盘，进入编辑，在该槽位选择「添衣」。 [Apple 矩形小组件](https://developer.apple.com/documentation/widgetkit/widgetfamily/accessoryrectangular)
3. 首次安装或升级后，先打开两端 App，让手表收到预报并写入共享计划。组件会显示等待同步、暂无待发提醒或预报已过期等实际状态。WidgetKit 决定最近一次刷新何时显示。

## 预报更新

计划在一次有效预报内滚动安排，最长覆盖预报获取后 36 小时。打开 iPhone App 会检查是否需要更新，也可下拉立即刷新。Apple 决定后台刷新时机。预报未及时更新时，已经安排的提醒按原计划触发。同步也取决于配对设备何时收到数据。 [Apple 后台刷新](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) · [Apple Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

核心规则可以在装有 Swift 5.9 或更高版本的 Mac 上从工程目录运行 `swift test`，覆盖风速触发、午后降温、雨雪与紫外线、合并提醒、城市时区、旧预报、重复计划和预报缺失值。

## GitHub Actions

`Apple builds and Watch previews` 工作流可手动运行。它运行 Swift 测试、构建 iOS 与 watchOS 模拟器目标、检查小组件和图标资源的嵌入路径，并用工程里的 SwiftUI 视图在 macOS 上导出小组件与展开通知的示例 PNG。

## 数据来源

天气数据由 Open-Meteo 提供，使用 CC BY 4.0，按供应方条款使用非商业服务。添衣根据原预报推导穿衣建议。 [Open-Meteo](https://open-meteo.com/) · [服务及许可条款](https://open-meteo.com/en/terms)

穿衣温度分档及同步方式参考 Cumulus，随工程保留其 MIT 许可。 [Cumulus 源码](https://github.com/zabrodsk/cumulus) · [MIT 许可证](https://github.com/zabrodsk/cumulus/blob/main/LICENSE)

天气图标使用 Meteocons，短袖、外套和雨伞图标使用 Tabler Icons。两份 MIT 许可随 `WatchArtwork` 一同打包。 [Meteocons](https://github.com/basmilius/meteocons) · [Tabler Icons](https://github.com/tabler/tabler-icons)
