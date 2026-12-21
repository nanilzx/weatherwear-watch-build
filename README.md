# 带件衣

带件衣是一个 SwiftUI 穿衣提醒工具。iPhone 可以独立提供穿衣建议、本地通知、桌面和锁屏小组件。配对 Apple Watch 后，也能由手表自行定位、联网获取天气和安排本地提醒。

## 在 iPhone 开启通知

1. 选择预报地点，打开「设置 → 提醒设备」。首次使用默认选 iPhone。升级时如果已有设置、地点或预报缓存，默认保留手表提醒。
2. 选择 iPhone 后点「开启 iPhone 通知」，按系统提示允许，再点「发送 iPhone 测试提醒」。测试提醒约 5 秒后触发。如果之前拒绝授权，可通过同一位置打开系统设置。
3. 选择 Apple Watch 时，手机会撤下本机待发的天气提醒。选择 iPhone 时，手表收到设置后才会撤下手表的待发提醒。切换时会根据已同步的排程跳过旧设备已到点的提醒。请打开两端 App 查看状态，离线或排程尚未同步时仍可能重复提醒。两端独立提醒会分别排程，同一事件可能提醒两次。
4. iPhone 通知可能按系统镜像设置显示在手表上。系统专注模式、通知摘要等也会影响实际显示。首页展示预计提醒计划，设置中显示 iPhone 已安排的数量。
5. 「明日穿衣预告」默认关闭。开启后默认当地时间 21:30 发送，可以改时间或选「仅明显变化」。明早 08:00 体感与今天同一时间相差至少 5°C、明天白天有雨雪或需要加衣时视为明显变化。若缺少明早 08:00 的有效预报，则跳过。若缺少今天同时段的预报，则不比较温差。

## 添加 iPhone 小组件

在 iPhone 上选好地点并获取一次天气。长按主屏幕，选择添加小组件并搜索「带件衣」。小号显示穿衣建议、体感和一条提示，中号最多显示两条提示，大号还包含接下来最多四个小时的预报。长按锁屏并进入自定义，可添加矩形、圆形或单行组件。

组件中的时间表示预计发生变化的时间。例如 16:00 降雨、提前 30 分钟提醒时，通知计划显示 15:30，组件显示 16:00。即使关闭通知或选择手表提醒，iPhone 小组件仍按手机预报和冷暖偏好更新。点击组件打开首页，未选地点时进入地点选择，预报过期时请求刷新。WidgetKit 决定实际刷新时间。

## 提醒规则

- 默认每天当地时间 07:30，提醒早上怎么穿、晚些时候要不要带外套和雨具。
- 按预报地点当地时间，默认提前 30 分钟提醒 08:00 至 22:00 的变化，可选提前 15、30 或 60 分钟。可分别开关雨雪、降温起风、回暖和防晒提醒。同一小时的变化合并发送，与晨报同时触发时一起告知。若刷新预报或同步到手表时已经错过提醒时间，但离变化还有超过 5 秒，会尽快补排。晨报和已经开始的变化不补发。
- 天气变化提醒独立于晨报开关和时间。两场雨之间有至少两个无雨小时，就分别提醒。普通雨转雷雨、转雪也单独判断。预报更新将同一场雨推迟一两个小时，同一设备不会再次提醒带伞。
- 保暖提醒直接比较逐小时预报的体感温度。默认体感降到 21°C 或以下，且一小时降至少 3°C、三小时降至少 4°C，或比当天 08:00 至 16:00 已有的最高体感低至少 6°C，就考虑提醒。怕冷时上限调至 23°C，三个降幅门槛各降低 1°C。怕热时上限调至 19°C，降幅门槛各提高 1°C。
- 风速连续两小时达到 15 km/h，且比三小时前增加至少 10 km/h、体感下降至少 2°C 并达到上述体感上限时，也会提醒。体感低于 15°C 时，风速只需增加 8 km/h，体感不变也可以提醒。使用持续风速，忽略孤立阵风。风和湿度不再重复折算进体感。
- 同一轮转凉通常只提醒一次。每个地点每天最多两次保暖提醒，至少间隔四小时，除非体感比首次提醒对应的预报再低 5°C。日落估算只影响措辞。升温和防晒仍按地点每天各提醒一次。
- iPhone 首页列出天气变化的计划提醒时间、动作和预计变化时间。打开 Apple Watch 的「带件衣」确认已排数量，有多条时点「查看全部」。手机提交计划不等于手表已收到或系统已送达。
- 在 iPhone 设置预报地点、冷暖偏好、晨报时间和各类提醒开关。前台刷新及系统安排的后台刷新会更新尚未触发的计划。
- Apple Watch 的智能叠放用彩色卡片显示当前穿法、天气和下一条已排提醒。表盘的矩形位置使用随表盘配色的单色版。
- 展开手表通知可查看穿衣卡片。晨报显示出门时怎么穿、要带什么和天气变化时间。日内保暖提醒显示预计变化时间、体感温度和简短的关心话。

## 穿衣建议

当前穿衣建议优先采用实况体感温度，未来穿衣建议使用逐小时预报。怕冷按低 4°C、怕热按高 3°C 推荐，显示的体感温度保持预报原值。降温通知沿用上面的独立门槛。下表每档从下限开始生效。

| 温度 | 低于 0°C | 0°C 起 | 5°C 起 | 8°C 起 | 12°C 起 | 15°C 起 | 18°C 起 | 22°C 起 | 26°C 起 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 建议 | 厚羽绒服 | 羽绒服 | 轻薄羽绒服 | 厚外套 | 薄外套 | 卫衣 | 长袖 | 短袖或薄长袖 | 短袖 |

晨报覆盖的时段内体感温差达到 8°C 时建议分层穿。若稍早只需加外套，晚些时候连续两小时需要羽绒服，晨报优先提醒带羽绒服。低温遇雨提示外层防风防水，羽绒服档提醒戴围巾，厚羽绒服档再加帽子和手套。

## 在 Mac 上打开和安装

1. 使用 Xcode 15 或更新版本，具体版本需支持设备系统。工程要求 iOS 17 和 watchOS 10 或更高版本。
2. 双击 `WeatherWear.xcodeproj`。在 `WeatherWear`、`WeatherWearPhoneWidget`、`WeatherWearWatch` 和 `WeatherWearWidget` 四个目标的 `Signing & Capabilities` 中选择同一个开发团队，并启用相同的 App Group。若 Bundle Identifier 已占用，修改 `Config/Identity.xcconfig` 中的 `WEATHER_WEAR_APP_ID`，四个目标的标识和 App Group 标识会一起调整。
3. 配对 iPhone 和 Apple Watch，并按设备提示开启开发者模式。在 Xcode 选择 `WeatherWear` 方案和实际 iPhone 后运行。如手表上还未出现「带件衣」，在 Xcode 选择 `WeatherWearWatch` 方案和配对的手表，再运行一次。 [Apple 跑真机说明](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)
4. 在 iPhone 点击顶部地点，选「使用当前位置」并允许 App 使用期间定位，或手动搜索城市或区。若要验证手表独立提醒，先在 iPhone 的「提醒设备」选择 Apple Watch。打开手表上的「带件衣」，点击「开启手表通知」并允许。在手表上点「发送测试提醒」，约 5 秒后展开通知。卡片标有「测试示例」，显示「带件外套哦」（14:00 风会大起来）和「伞也带上」（16:00 前后可能下雨）。小屏可以上滑或转动数码表冠读完长通知。通知的显示方式受手表通知设置和专注模式影响。
5. 将晨报改为预报地点当地时间的 2 到 3 分钟后。在手表上确认「还有」后面的提醒数量和「下次提醒你」的时间。收到通知后，可将晨报改回日常时间。

## 配置和风天气

在 iPhone 的「设置 → 天气来源 → 和风天气」中填写专属 API Host 和 API Key，然后点「保存并更新预报」。专属 Host 可在和风天气控制台的「设置」找到。两项保存在此 iPhone 的钥匙串里。配置前以及移除配置后，预报使用 Open-Meteo。 [和风天气开发配置](https://dev.qweather.com/docs/configuration/) · [查找专属 API Host](https://dev.qweather.com/docs/configuration/api-host/)

想让手表独立查询和风天气，请开启「允许配对手表独立查询和风天气」，靠近 iPhone 并打开两端 App。密钥通过配对连接单独传输，存入手表钥匙串。关闭授权后，手表收到新设置时会移除密钥。重新保存密钥后需重新授权。未开启时，手表只接收手机同步的和风天气。

每次和风刷新会向专属 Host 请求实况和 48 小时预报，中国大陆地点还会请求 5 分钟降水预报。两端独立请求均会消耗和风接口额度。请求只包含预报所需的两位小数坐标，API Key 通过 HTTPS 请求标头发送。和风风速与阵风的 m/s 转为提醒规则所用的 km/h，降水概率转换为百分比，温度使用 °C，累计降水量使用 mm。 [和风小时天气预报](https://dev.qweather.com/docs/api/weather/weather-hourly-forecast/) · [和风单位](https://dev.qweather.com/docs/resource/unit/)

## 用 WatchBridge 签名安装

在 WatchBridge 0.1.8 的伴侣应用安装流程中选取 `WeatherWear-WatchBridge.ipa`，使用自己的 Apple 账户签名并安装。IPA 包含 iPhone 宿主、手表 App 和两端各自的小组件。签名时要为每端的宿主与对应组件保留匹配的 App Group 权限。手机和手表通过 WatchConnectivity 同步，App Group 只在同一设备内共享数据。 [WatchBridge 安装流程](https://github.com/AdminZachary/WatchBridge/blob/v0.1.8/README.zh-CN.md#使用流程)

GitHub Actions 的 `weatherwear-watchbridge-ipa` 产物提供该 IPA。在 Mac 上也可从工程目录用 PowerShell 7 执行 `./Tools/BuildWatchBridgeIPA.ps1 -OutputDirectory ./build`。

## 添加 Apple Watch 小组件

在 `WeatherWearWatch` 和 `WeatherWearWidget` 的 `Signing & Capabilities` 中启用同一 App Group。组标识为 `group.` 加上 `WEATHER_WEAR_APP_ID`。如果 Xcode 提示组未注册，在所选团队下注册该组，然后在两个目标中都勾选。组件与手表 App 通过这组权限共享数据。 [Apple App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)

1. 从表盘向上转动数码表冠打开智能叠放。长按智能叠放，点击添加按钮并选择「带件衣」。
2. 若表盘提供矩形复杂功能槽位，也可长按表盘，进入编辑，在该槽位选择「带件衣」。 [Apple 矩形小组件](https://developer.apple.com/documentation/widgetkit/widgetfamily/accessoryrectangular)
3. 首次安装或升级后，先打开两端 App，让手表收到预报并写入共享计划。组件会显示等待同步、暂时没有小提醒啦或预报已过期等实际状态。WidgetKit 决定最近一次刷新何时显示。

## 预报更新

首页、手表和小组件优先显示天气源最近 30 分钟内的当前天气。Open-Meteo 的当前天气来自模型估算。实况缺失或过期时改用小时预报，若只剩未来时段会标注「13:00 预报」等当地时间。短时降水可用时会提示未来两小时的预计降雨时间，Open-Meteo 的时间分辨率为 15 分钟。短时预报或实况不可用时仍保留小时预报。

两端显示更新时间，预报取得满 1、3、6 小时分别提示可能有变、建议刷新、数据过旧。预计送达时预报达到 6 小时的提醒也会标注。预报最多使用 36 小时，超期停止展示穿衣建议和安排提醒。

手机和手表前台每 5 分钟检查天气，后台每次向系统申请 5 分钟后刷新。两端复用 5 分钟内同地点、同来源的有效预报。下拉手机首页或在手表点「刷新天气」可立即查询。系统决定实际后台唤醒时间，低电量、后台刷新设置和网络状况都会影响更新。 [Apple 后台刷新](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) · [Apple Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

收到新天气时重新计算待发提醒，撤下失效的提醒，保留已提醒的记录。若实况在晨报触发时仍处于 30 分钟有效期内，晨报优先根据实况推荐衣物，同时参考短时降雨和后续小时预报。提醒由选中的设备本地排程，如果系统没有在提醒前唤醒 App，就按最近一次成功更新的计划发送。

## 手表自主定位

1. 在 iPhone 的「设置 → 定位与刷新」点预报地点，选择「使用当前位置」。开启「允许手表自主定位」，再打开手表 App 并允许定位。此选项默认关闭。
2. 如需在系统唤醒手表时尝试定位，在手表 App 下方点「允许后台定位」，再按系统提示授权。仅允许使用期间定位时，后台使用之前确认的地点刷新天气。定位权限与和风天气的查询授权分别管理。
3. 两端按需单次定位，目标精度约 1 公里。自动模式下，从上次预报地点移动约 3 公里才更新查询坐标。定位暂时失败时仍使用最近有效地点。手机显示最近位置、天气更新时间和同步状态。选回手动城市后，手表收到设置就停止自主定位。

位置与天气通过配对连接同步。手表可通过有网络的配对手机联网，也可使用自身的 Wi-Fi 或蜂窝网络。 [Apple 定位授权](https://developer.apple.com/documentation/corelocation/requesting-authorization-to-use-location-services)

## 验证

从工程目录运行 `swift test` 可执行核心测试。用例覆盖和风字段、单位和地点时间，以及首次定位权限决策、拒绝后的手动选区、位置变更后的提醒替换和小组件数据。用例使用离线预报及定位样本。

在 iPhone 上验证时，先从地点列表选「使用当前位置」并分别验证首次允许和首次拒绝。拒绝之后，手动选择「深圳 · 光明区」并确认预报地点切换。在允许定位的情况下，改变设备或模拟器坐标，再打开 App 或下拉刷新，核对预报地点。配对手表收到计划后，打开「带件衣」核对待发时间和穿衣建议，再查看智能叠放卡片。

联调和风时，在 iPhone 上配置 Host 和 Key。收到含归属网址的预报后，在「设置 → 天气来源」中打开「数据归属说明」。确认 iPhone 首页保留更新时间，手机首页、手表首页和展开的天气提醒均不显示来源署名或网址。

## GitHub Actions

`Apple builds and Watch previews` 工作流可手动运行。它运行 Swift 测试、构建 iOS 与 watchOS 模拟器目标、检查小组件和图标资源的嵌入路径，并用工程里的 SwiftUI 视图在 macOS 上导出小组件与展开通知的示例 PNG。`WeatherWear-iPhone-Widgets.png` 展示三种桌面尺寸、下雨和预报过期状态。冷天预览图 `WeatherWear-Watch-Cold-Preview.png` 包含体感 6°C、3°C 和 −2°C 的通知及小组件。通知预览含 128 pt 宽的零项、一项、两项和大字示例。

## 数据来源

配置和风天气时，带件衣用其小时预报推导穿衣建议，并展示和风返回的数据归因。默认的 Open-Meteo 天气数据使用 CC BY 4.0，按供应方条款使用非商业服务。 [和风天气归因](https://dev.qweather.com/docs/terms/attribution/) · [Open-Meteo 服务及许可条款](https://open-meteo.com/en/terms)

穿衣温度分档及同步方式参考 Cumulus，随工程保留其 MIT 许可。 [Cumulus 源码](https://github.com/zabrodsk/cumulus) · [MIT 许可证](https://github.com/zabrodsk/cumulus/blob/main/LICENSE)

天气图标使用 Meteocons，短袖、外套和雨伞图标使用 Tabler Icons。两份 MIT 许可随 `WatchArtwork` 一同打包。 [Meteocons](https://github.com/basmilius/meteocons) · [Tabler Icons](https://github.com/tabler/tabler-icons)
