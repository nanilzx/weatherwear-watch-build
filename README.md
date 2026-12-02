# 添衣

添衣是一个 SwiftUI 穿衣提醒工具。iPhone 读取所选城市的逐小时预报并生成计划，配对的 Apple Watch 在本机发出提醒。

- 默认每天当地时间 07:30，手表提醒早上怎么穿、晚些时候要不要带外套和雨具。
- 当持续的大风或降温需要加衣，或预报出现需要带雨具、防水鞋或加强防晒的时段，手表默认提前 30 分钟提醒。同一小时的变化合并发送。
- 在 iPhone 设置城市、冷暖偏好、晨报时间和两类提醒开关。前台刷新及系统安排的后台刷新会更新尚未触发的计划。
- Apple Watch 智能叠放和支持矩形槽位的表盘可添加「添衣」。它同时显示当前穿衣建议和下一条已安排提醒的时间及动作。

## 在 Mac 上打开和安装

1. 使用 Xcode 15 或更新版本，具体版本需支持设备系统。工程要求 iOS 17 和 watchOS 10 或更高版本。
2. 双击 `WeatherWear.xcodeproj`。在 `WeatherWear`、`WeatherWearWatch` 和 `WeatherWearWidget` 三个目标的 `Signing & Capabilities` 中选择同一个开发团队。若 Bundle Identifier 已占用，修改 `Config/Identity.xcconfig` 中的 `WEATHER_WEAR_APP_ID`，三个目标的标识和 App Group 标识会一起调整。
3. 配对 iPhone 和 Apple Watch，并按设备提示开启开发者模式。在 Xcode 选择 `WeatherWear` 方案和实际 iPhone 后运行。如手表上还未出现「添衣」，在 Xcode 选择 `WeatherWearWatch` 方案和配对的手表，再运行一次。 [Apple 跑真机说明](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)
4. 在 iPhone 选择城市。打开手表上的「添衣」，点击「开启手表通知」并允许。在手表上点「发送测试提醒」，约 5 秒后检查通知。通知的显示方式受手表通知设置和专注模式影响。
5. 将晨报改为预报城市当地时间的 2 到 3 分钟后。在手表上确认提示「已排」及下一条提醒的时间。收到通知后，可将晨报改回日常时间。

## 添加 Apple Watch 小组件

在 `WeatherWearWatch` 和 `WeatherWearWidget` 的 `Signing & Capabilities` 中启用同一 App Group。组标识为 `group.` 加上 `WEATHER_WEAR_APP_ID`。如果 Xcode 提示组未注册，在所选团队下注册该组，然后在两个目标中都勾选。组件与手表 App 通过这组权限共享数据。 [Apple App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)

1. 从表盘向上转动数码表冠打开智能叠放。长按智能叠放，点击添加按钮并选择「添衣」。
2. 若表盘提供矩形复杂功能槽位，也可长按表盘，进入编辑，在该槽位选择「添衣」。 [Apple 矩形小组件](https://developer.apple.com/documentation/widgetkit/widgetfamily/accessoryrectangular)
3. 首次安装或升级后，先打开两端 App，让手表收到预报并写入共享计划。组件会显示等待同步、暂无待发提醒或预报已过期等实际状态。WidgetKit 决定最近一次刷新何时显示。

## 预报更新

计划在一次有效预报内滚动安排，最长覆盖预报获取后 36 小时。打开 iPhone App 会检查是否需要更新，也可下拉立即刷新。Apple 决定后台刷新时机。预报未及时更新时，已经安排的提醒按原计划触发。同步也取决于配对设备何时收到数据。 [Apple 后台刷新](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) · [Apple Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

核心规则可以在装有 Swift 5.9 或更高版本的 Mac 上从工程目录运行 `swift test`，覆盖风速触发、午后降温、雨雪与紫外线、合并提醒、城市时区、旧预报、重复计划和预报缺失值。

## GitHub Actions

`Apple builds and widget preview` 工作流可手动运行。它运行 Swift 测试、构建 iOS 与 watchOS 模拟器目标、检查手表组件的嵌入路径，并用同一套 SwiftUI 组件在 macOS 上导出示例 PNG。

## 数据来源

天气数据由 Open-Meteo 提供，使用 CC BY 4.0，按供应方条款使用非商业服务。添衣根据原预报推导穿衣建议。 [Open-Meteo](https://open-meteo.com/) · [服务及许可条款](https://open-meteo.com/en/terms)

穿衣温度分档及同步方式参考 Cumulus，随工程保留其 MIT 许可。 [Cumulus 源码](https://github.com/zabrodsk/cumulus) · [MIT 许可证](https://github.com/zabrodsk/cumulus/blob/main/LICENSE)
