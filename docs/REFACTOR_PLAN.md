# Andromeda 重构方案

> 适用代码基线：`main` 分支 `9357037`（release: v2.6.11）  
> 文档状态：待定稿（已完成两轮代码与构建链核验），确认第 7 节的问题后即可开工

本文先盘点现有功能和代码结构，再列出主要问题、目标架构、分阶段改造步骤，以及开工前需要确认的事项。

---

## 1. 项目概况

- 平台：iOS 15.0+，TrollStore 安装，部分能力依赖 RootHelper 提权与 launchd。
- 技术栈：SwiftUI + MapKit + CoreLocation，主 App target `Geranium`（部署目标 iOS 15.0），内置扩展 `Bookmark Location in Geranium`（地图分享扩展，当前部署目标 iOS 16.0，实测未使用 iOS 16 专属 API），提权二进制 `RootHelper`（Objective-C，使用 Theos 构建）。
- 构建与打包：`Geranium/GeraniumRootHelper` 以预编译 `arm64` 资源文件的形式直接提交在仓库中；`ipabuild.sh` 负责无签名编译主 App、`codesign --remove`、执行 `RootHelper` 的 `make`，并仅对主二进制与分享扩展二进制做 `ldid` 签名（未对 `Frameworks/` 签名；脚本里还残留已失效的 `git submodule update` 步骤，`RootHelper` 实际已 vendor 进主仓）。
- 规模：Swift 约 16,300 行，RootHelper 约 2,500 行（`main.m` 1,761 行，`TSUtil.m` 449 行，`uicache.m` 263 行）。
- 数据共享：App 与守护进程通过 App Group `group.live.cclerc.geraniumBookmarks` 的容器目录交换 JSON 文件和信号文件；分享扩展 `Bookmark Location in Geranium` 独立编译（源文件只有 `ActionViewController.swift` 和 `CoordTransform.swift`），直接读写 App Group UserDefaults 的 `bookmarks` 键。
- 国际化：主 App target 开启了 `SWIFT_EMIT_LOC_STRINGS = YES`，编译时自动从主 App 源码提取 `String(localized:)` 到 `Localizable.xcstrings`。
- 测试：工程里有 `GeraniumTests` / `GeraniumUITests` target，但仓库中没有任何测试源码。`GeraniumTests` 的部署目标是 iOS 17.0，并配置了 `TEST_HOST = Geranium.app`，以主 App 为宿主启动测试会执行 `GeraniumApp` 的启动逻辑（沙盒弹窗、`RootHelper.loadMCM()`、`ScheduledLocationManager.shared` 读盘）。

### 1.1 功能地图

| 模块 | 入口 | 主要能力 | 核心文件 |
|---|---|---|---|
| 首页 / 设置 / 引导 | Tab 1 | 功能入口、语言切换、首次运行引导、更新屏蔽、日志开关 | `HomeView.swift`、`SettingsView.swift`、`WelcomeView.swift`、`GeraniumApp.swift` |
| LocSim 定位模拟 | Tab 3 | 点选 / 搜索 / 收藏夹选点模拟；虚拟摇杆；定时自动停止；真实 GPS 定位 | `LocSimView.swift`、`LocSimManager.swift`、`JoystickView.swift`、`FloatingQuickMenu.swift`、`CustomMapView.swift` |
| LocSim 路线模拟 | 地图内「路线」 | Apple 地图算路、多备选路线、速度倍率、GPX 导入、收藏路线回放、起终点标记、地图快捷启停/暂停 | `RouteSimView.swift`、`RouteSimulator.swift`、`GPXParser.swift`、`SavedRoute.swift` |
| LocSim 收藏夹 | 地图内快捷菜单 | 地点收藏（增删改、排序）、路线收藏（编辑、重算、排序）、跨入口选点 | `FavoritesView.swift`、`BookMark/BookMarkHelper.swift`、`BookMark/BookMarkSlider.swift` |
| LocSim 应用配置 | 快捷菜单 | 按应用保存预设位置 | `AppProfilesView.swift` |
| LocSim 坐标系纠偏 | 全局 | WGS-84 / GCJ-02 / BD-09 互转，中国大陆自动纠偏、海外零偏移 | `CoordTransform.swift` |
| 定时定位 / 定时轨迹 | 地图内「定时」 | 一次 / 每天 / 每周任务；定时设点、定时轨迹、定时停止；冲突检测与顺延；批量导入；运行时暂停/继续/调速；由守护进程在 App 退出后执行 | `ScheduledLocation.swift`、`ScheduledLocationsView.swift`、`ScheduledBatchImport.swift`、`ScheduledBatchImportView.swift`、`RootHelper/main.m` |
| 系统清理 | Tab 4 | 清理 Safari / 通用 / OTA / 残留 / 自定义路径缓存；存储空间分析；体积阈值与安全模式 | `Cleaner/CleanerView.swift`、`Cleaner/FileCleaner.swift`、`Cleaner/Paths.swift`、`Cleaner/StorageAnalyzerView.swift` |
| 守护进程管理 | Tab 2 | 启用 / 禁用系统 LaunchDaemon plist | `DaemonMan/DaemonView.swift`、`DaemonMan/DaemonDisabler.swift` |
| 设备监管 | Tab 5 | 写入监管配置 plist 并注销 | `The Supviser/SuperviseView.swift` |
| ByeTime | 首页入口 | 关闭屏幕使用时间相关守护进程与配置 | `ByeTime/ByeTimeView.swift`、`ByeTime/ByeTimeHelper.swift` |
| 提权助手 | 内部 | 提权文件操作、LocationSimulation 注入、守护进程安装与调度循环、路线回放 | `RootHelper/main.m`、`RootHelper/TSUtil.m`、`Geranium/Libs/RootHelperMan.swift` |

### 1.2 代码体量分布

| 文件 | 行数 | 承担职责 |
|---|---:|---|
| `LocSim/ScheduledLocationsView.swift` | 2,057 | 定时任务列表、运行中横幅、冲突弹窗、任务编辑页（含地点搜索、路线规划、保存校验） |
| `LocSim/ScheduledLocation.swift` | 1,945 | 数据模型、日期推算、冲突检测、守护进程传输格式、`ScheduledLocationManager`（持久化、同步、安装、遥控、诊断、补执行、心跳） |
| `LocSim/FavoritesView.swift` | 1,546 | 地点收藏列表与添加/编辑、路线收藏列表与编辑 |
| `LocSim/RouteSimView.swift` | 1,236 | 路线规划面板、GPX 导入、路线选择、状态卡、收藏弹窗 |
| `LocSim/LocSimView.swift` | 1,082 | 主地图、搜索浮层、摇杆、快捷菜单、路线控件、定时轨迹叠加、定时补执行 |
| `LocSim/ScheduledBatchImport.swift` | 1,077 | 批量导入解析、校验、冲突检测、路线计算 |
| `LocSim/ScheduledBatchImportView.swift` | 532 | 批量导入界面 |
| `LocSim/RouteSimulator.swift` | 494 | 算路、路线插值、定时推进、后台保活 |
| `Cleaner/CleanerView.swift` | 460 | 清理界面与结果状态 |
| `LocSim/AppProfilesView.swift` | 398 | 应用配置数据与界面 |
| `LocSim/CoordTransform.swift` | 387 | 坐标系转换与边界判断 |
| `RootHelper/main.m` | 1,761 | CLI 分发、提权文件操作、调度器循环、路线回放、守护进程安装/卸载、RootHide 适配 |

---

## 2. 主要问题

按影响程度排序，每条都能在现有代码里对应到具体位置。

### 2.1 巨型文件，单个类型承担多项职责

- `ScheduledLocationManager` 一个类同时负责：任务增删改、JSON 持久化、路线点文件读写、与守护进程同步和安装、心跳轮询、运行中路线遥控（暂停/调速/停止）、诊断导出、补执行、一次性任务清理。
- `ScheduledLocationEditor` 一个 View 里有 51 个 `@State`，把起点和终点的搜索、手动输入、坐标系选择、路线计算、冲突校验、保存弹窗全部平铺。
- `LocSimView` 同时是主地图容器、地址搜索页、摇杆宿主、倒计时定时器、快捷菜单分发器、定时轨迹叠加层和路线控制条。
- `RootHelper/main.m` 把命令行接口、文件操作、launchd 装卸、调度计算、路线插值和后台循环放在一个文件里，没有按命令或职责分文件。
- `RouteSimulator` 把算路、路线数据模型、插值算法、定时器、`CLLocationManager` 后台保活合在一起。

影响：改动风险集中，任何小需求都要碰大文件；Review 和合并冲突成本高；这些类无法单独实例化测试。

### 2.2 同一套逻辑存在多份实现

- **地点选择交互**：搜索地点、手动输入经纬度、粘贴坐标、选择坐标系这套状态机，在 `FavoritesView`、`RouteSimView`、`ScheduledLocationEditor`、`AppProfilesView` 各写了一遍。`ScheduledLocationEditor` 内部起终点又各自复制一份（`routeStartQuery` / `routeEndQuery`、`startManualLat` / `endManualLat` 等）。
- **调度日期推算**：Swift 侧在 `ScheduledLocation.mostRecentCandidate`，Objective-C 侧在 `RootHelper/main.m` 的 `SCHCandidateDate` 中各实现了一套最近触发时间推算，两侧必须靠人工保持一致。（冲突检测与跨午夜循环重叠判断只在 Swift 侧的 `ScheduleConflictDetector` 中实现；守护进程只靠全局单槽位 `gActiveRoute` 做运行时互斥。）
- **路线速度与插值**：App 侧 `RouteSimulator.interpolateRoute` 与守护进程侧 `SCHStepActiveRoute` 各有一套 1 Hz 插值逻辑。
- **iOS 16 / 15 导航容器判断**：`NavigationStack` / `NavigationView` 的分支在多个 View 中重复出现。
- **存储路径拼接**：App Group 容器查找与降级路径在 `SavedRouteManager`、`ScheduledLocationManager`、`LocSimView` 等多处重复。

### 2.3 状态与数据层分散

- **设置对象多实例**：`AppSettings()` 在 8 个文件里共被直接实例化 12 次（包括 `GeraniumApp`、`ContentView`、`LocSimView`、`CleanerView`、`SettingsView`、`LogHelper`、`FileCleaner`）。`@AppStorage` 不会让这些实例互相通知，设置变更后其他页面可能拿到旧值。`LogHelper.swift` 在自由函数里写了一个局部 `@StateObject var appSettings = AppSettings()`，属于误用；`GeraniumApp.swift` 的全局变量 `langaugee` 没有任何引用，可以直接删除。注意 `FileCleaner.swift` 和 `LogHelper.swift` 的读取点可能位于后台队列，不在 UI 层。
- **四套持久化方式并存**：
  1. `@AppStorage` / `UserDefaults.standard`：开关、清理路径、应用配置（`andromeda_app_profiles`）。
  2. App Group `UserDefaults`：收藏地点以 `[[String: Any]]` 无类型字典存放，由一串全局函数 `BookMarkSave` / `BookMarkRetrieve` / `BookMarkUpdate` / `BookMarkMove` 读写；修正模式 `chinaCorrectionMode` 也放在这里。分享扩展的 `ActionViewController.swift` 里另有一份 `BookMarkSave` / `BookMarkRetrieve`，按同样的字典格式读写 `bookmarks` 键；扩展读取失败时返回空数组，下一次保存就会用空列表覆盖。
  3. App Group 容器 JSON 文件：`saved_routes.json`、`scheduled_locations.json`、`scheduled_routes/` 路线点文件。
  4. 与守护进程交换的文件：`schedules.json`、`schedule-state.json`、`route-control.json`、`stop-route-signal`、`daemon-heartbeat.json`、`daemon.log`。
- 收藏地点用无类型字典，字段名拼写错误只会在运行时暴露；`BookMarkSlider` 里还有一份直接写共享 UserDefaults 的逻辑，与 Helper 函数并存。
- 持久化逻辑散落在 Manager、View（`FavoritesView` 的 `syncBookmarks`）和全局函数中，没有统一的存储抽象，也不带 schema 版本，后续字段变更只能靠 Codable 的可选字段兜底。

### 2.4 App 与守护进程之间的协议耦合

- App 调用提权助手走的是字符串参数表（`spawnRoot(rootHelperPath, ["installdaemon", ...])`），没有统一的命令常量、参数编码或结果解析；`RootHelper` 返回整数退出码，调用方大多不检查。
- 守护进程协议已经是 v4：`main.m` 的 `kAndromedaSchedulerProtocolVersion = 4` 会写入 `daemon-heartbeat.json` 的 `protocolVersion`，App 侧有版本校验和安装指纹比对。但 `schedules.json` 载荷本身没有版本字段，`DaemonSchedulePayload` 与 `main.m` 里手写的字典键必须一一对应，改字段要同时改两端且没有编译期约束。
- 运行中调速、暂停通过轮询 `route-control.json` 里的 `until` 时间窗口和信号文件传递，状态确认依赖乐观更新（`applyOptimisticRouteSettings`）加回读，边界情况难推理。
- App 侧与守护进程侧对同一份数据（任务时间、路线点、速度）各自计算，一旦一侧改动就会静默不一致。

### 2.5 可测试性差

- 仓库里没有任何测试文件。坐标转换、GPX 解析、调度日期推算、冲突检测、路线插值、批量导入解析这些纯逻辑最适合做单元测试，但目前它们与单例、`@AppStorage`、真实文件路径、`MKMapItem` 网络请求混在一起。
- `ScheduledLocationManager`、`SavedRouteManager` 等单例在 `init` 里直接读磁盘并调用 `spawnRoot`，测试时无法替换依赖。
- 定时与路线相关功能需要真机验证，但纯逻辑部分可以在宿主机用 `swift test` 覆盖。

### 2.6 横切面不一致

- 错误处理大多用 `try?` 吞掉，读写失败没有反馈（例如 `save()` 编码失败静默返回）；存储失败只在部分界面提示。
- 字符串本地化不完整：既有 `String(localized:)` 和 `Localizable.xcstrings`，也有直接写死的英文界面文案（例如 `AppProfilesView`、`SuperviseView`、`CleanerView` 的部分文本）。
- 危险操作确认（清理、禁用守护进程、监管、修改时间限制）各自实现，提示格式和取消路径不统一。
- `ScheduledLocationManager` 在私有串行队列做同步，再切回主线程更新 `@Published`，这部分目前做对了，但类似模式在其他 Manager 里没有统一约束（例如 `RouteSimulator` 的定时器回调、`BookMarkHelper` 的全局函数），重构时需要定一条明确规则。

---

## 3. 重构目标

1. 功能和界面行为保持不变，包括现有数据文件格式和已有用户数据的平滑读取。
2. 核心领域逻辑（坐标系、调度推算、冲突检测、路线插值、批量导入解析）脱离 SwiftUI 和单例，收进独立的本地 Swift Package，可以直接用 `swift test` 单元测试。
3. 大文件拆到单一职责，每个类型的改动原因只有一个。
4. 数据存储和设置访问收口到统一抽象；与分享扩展、守护进程共用的数据格式保持冻结或由共享模块统一维护。
5. 分阶段、小步提交，每一阶段都能单独构建、回归、合入，不做一次性大重写。

不在本次范围内：重做视觉设计、新增功能、改变系统提权方式或 TrollStore 依赖。

---

## 4. 目标架构

### 4.1 分层

核心领域代码做成独立本地 Swift Package `AndromedaCore`（`Packages/AndromedaCore`），主 App 和分享扩展都依赖它。包内构建与依赖约束：

- **显式静态链接**：`Package.swift` 中必须写明 `type: .static`（`.library(name: "AndromedaCore", type: .static, targets: ["AndromedaCore"])`）及 `platforms: [.iOS(.v15), .macOS(.v12)]`。避免 Xcode 在主 App 和分享扩展同时依赖同一 SPM 库时自动转为动态框架嵌入 `Geranium.app/Frameworks/`，进而被 `ipabuild.sh` 漏签导致真机 dyld 启动崩溃。
- **零 UI / 本地化 / 磁盘副作用**：包内只允许依赖 `Foundation` 和 `CoreLocation`，不引入 `MapKit`、`UIKit`、`SwiftUI`、`AlertKit` 和提权调用；**不得包含 `String(localized:)` 或 `UserDefaults` 读写**。所有 UI 文案（如枚举 `.localizedTitle`、批量导入错误展示文案）和 `MapKit` 适配（如 `TravelMode.transportType`）留在主 App 侧的 `extension` 中，确保 `SWIFT_EMIT_LOC_STRINGS` 正常提取全部词条到 `Localizable.xcstrings`，且宿主机 `swift test` 不受系统语言和本机 `UserDefaults` 污染。

```
Packages/AndromedaCore/   本地 Swift Package（type: .static），主 App 与分享扩展共用，自带 XCTest
  Coordinate/             CoordinateSystem, ChinaCorrectionMode（纯枚举）, CoordTransform, ChinaBoundary
  Route/                  RoutePoint, RouteInterpolator, TravelMode（纯枚举与速度）, SpeedModel, GPXParser, DouglasPeucker
  Schedule/               ScheduledTask, RepeatRule, NextFireCalculator, ConflictDetector, BatchImportParser（返回强类型错误枚举）
  Favorites/              FavoritePlace, SavedRoute 模型

Geranium/                 主 App target
  Features/               界面与交互，依赖 AndromedaCore 和 Services（含枚举本地化与 MapKit 扩展）
    LocSim/               Map, RoutePlan, Favorites, AppProfiles, Schedule, BatchImport
    Cleaner/  DaemonManager/  Supervise/  ByeTime/  Settings/  Home/  Welcome/
  Services/               状态、持久化、系统能力封装
    Storage/              JSONFileStore, KeyValueStore, AppGroupPaths, 迁移
    Daemon/               DaemonProtocol (DTO 编解码), DaemonClient (提权调用), DaemonInstaller, DaemonSyncService
    Location/             SimulationService (单点/停止), RoutePlaybackService, BackgroundKeeper
    Settings/             SettingsStore (UI 唯一实例) + SettingsSnapshot (线程安全读取)

RootHelper/               Objective-C 提权二进制，Theos 构建，按职责拆文件
  main.m                  参数解析与命令分发
  RHFileCommands.m        文件读写、权限、图标缓存
  RHDaemonInstaller.m     安装/卸载 plist 与 label
  RHScheduler.m           调度循环、补执行、心跳
  RHRoutePlayer.m         离线路线回放、暂停/调速、状态落盘
  RHSystem.m              LocationSimulation 注入、RootHide 路径解析
  RHSchedulerMath.m       纯 Foundation：最近触发时间推算（SCHCandidateDate）
  RHRouteMath.m           纯 Foundation：折线距离、线性插值与速度换算（使用自定义 RHCoordinate 结构，不依赖 CoreLocation）
RootHelperTests/          独立目录，不进 RootHelper 的 Theos wildcard，见 4.4
TestVectors/              Swift 与 Objective-C 共用的 JSON 一致性测试向量
```

注意 `RootHelper/Makefile` 使用 `GeraniumRootHelper_FILES = $(wildcard *.m)`，放进 `RootHelper/` 的任何 `.m` 都会编进提权二进制；测试文件必须放在 `RootHelperTests/`，纯算法文件不得 `#import` 私有框架、`TSUtil.h`、`CoreServices.h` 或 `<CoreLocation/CoreLocation.h>`（坐标改用轻量 C 结构 `RHCoordinate { double latitude; double longitude; }`，由 `RHRoutePlayer.m` 做一层转换）。

### 4.2 关键抽象

- **CoordinateService**：统一入口 `toWgs84(_:from:)`、`fromWgs84(_:to:)`、`displayCoordinate(for:)`。现有 `CoordTransform` 移入 `AndromedaCore` 后剥离 `ChinaCorrectionMode.current` 对 `UserDefaults` 的隐式依赖，转换函数显式接收 `mode` 参数（或默认纯 `.auto`）；`ChinaCorrectionMode` 的持久化读取留在 App / Extension 侧。
- **ScheduleEngine**：纯函数集合，输入任务列表和当前时间，输出下次触发时间、最近触发时间、活跃区间和冲突结果。其中冲突检测只在 Swift 侧执行；最近触发时间推算在 Swift 与守护进程双端并存，由共享 JSON 测试向量保证一致（见 4.4）。
- **PlacePicker 组件**：把「搜索 / 当前 / 手动 / 收藏夹 / 粘贴坐标 + 坐标系」收成一个可复用 View 与一个 `PlaceInputModel`，替换 4 处重复实现（含编辑页起终点）。
- **Settings 两层**：
  - UI 层用 `@MainActor final class SettingsStore: ObservableObject`，持有唯一实例并通过 `EnvironmentObject` 注入，移除所有 UI 中的 `AppSettings()` 直接实例化。
  - 后台服务（`FileCleaner`、`LogHelper` 等可能在后台队列的调用方）读取线程安全的 `SettingsSnapshot` 或直接读 `UserDefaults` 封装，不依赖 `@MainActor` 对象。
- **FavoriteStore**：内存层用 `FavoritePlace` 强类型模型；**磁盘格式永久保持 App Group UserDefaults 的 `bookmarks` 键和 `[[String: Any]]` 数组**，因为分享扩展独立编译并直接按该格式读写。这样主 App 换成强类型模型后，扩展仍能正常读取。若将来要换格式，必须先把读写抽到 `AndromedaCore` 并让扩展一起切换同一版本，再加一次性迁移。
- **SavedRouteStore / ScheduledTaskStore**：基于统一的 `JSONFileStore`，路径可注入；磁盘字段名与现有文件保持一致。
- **DaemonClient / DaemonProtocol**：命令名和参数定义为枚举；`DaemonSchedulePayload` 等 DTO 抽成独立文件；调用结果返回结构化错误而不是裸退出码；所有调用点检查返回结果。
- **SimulationService**：把 `LocSimManager` 的系统定位注入与 App 内状态分开；App 内状态保留一个 `@MainActor` 的 `SimulationState`，所有 `@Published` 更新固定在主线程。后台服务与同步队列保留现有串行队列模型，不强制一次迁到 Swift Concurrency。

### 4.3 数据与协议约定

- 所有持久化文件保留现有路径和字段名，新增字段一律可选或带默认值；本次重构不改变任何磁盘格式。
- `bookmarks` 键的 `[[String: Any]]` 格式冻结，与分享扩展共享；格式说明写进代码注释，避免后续有人直接把 `FavoritePlace` 的 Codable JSON 写进同一个键，导致扩展读失败后用空列表覆盖全部收藏。
- 守护进程协议保持 v4 不变：`schedules.json` 顶层数组、`schedule-state.json`、`route-control.json`、`daemon-heartbeat.json` 的格式都冻结。心跳里的 `protocolVersion` 已能识别旧版守护进程，不需要为重构升版本号。确有字段变更需求时再单独设计 v5 与双格式兼容。

### 4.4 守护进程一致性测试

在 `TestVectors/` 中准备两组双端共享的 JSON 用例，覆盖 Swift 与 Objective-C 实际共用的两块算法：

1. **最近触发时间推算**：输入任务规则（一次 / 每天 / 每周）、当前时间、时区，比对 `ScheduledLocation.mostRecentCandidate` 与 `SCHCandidateDate` 的输出。
2. **折线距离、线性插值与速度换算**：输入 WGS-84 折线、出行模式、速度倍率与目标距离，比对 `RouteInterpolator` / `TravelMode.speed` 与 `SCHHaversineMeters` / `coordinateAtDistance:` / `SCHBaseSpeedForTravelMode` 的输出。

（冲突检测与顺延逻辑只在 Swift 侧实现，直接由 `AndromedaCore` 的 XCTest 覆盖，不需要双端向量。）

Swift 侧由 `AndromedaCore` 的 XCTest 直接读取 `TestVectors/` 跑通。Objective-C 侧在 Phase 4 拆出只依赖 `Foundation` 的 `RootHelper/RHSchedulerMath.m`、`RootHelper/RHRouteMath.m`（使用自定义 `RHCoordinate`，不引入 `CoreLocation`）后，在 `RootHelperTests/` 放测试入口 `main.m`，在 macOS 上用 `clang -fobjc-arc -framework Foundation` 编译成宿主机 CLI，读取同一份 `TestVectors/` 比对输出。该测试与 Theos 构建、私有框架、模拟器 SDK 均无关，可直接放进 CI。

路线插值对齐的是「按累计距离在折线上定位」的数学公式和测试向量，不要求两侧数据结构一致：App 侧 `RouteSimulator` 仍然预生成点数组，守护进程 `SCHStepActiveRoute` 仍然按流逝时间动态推进以支持运行时调速。

---

## 5. 分阶段路线

每个阶段独立成一组 PR，完成后可停可继续。顺序按「先立护栏，再拆逻辑，最后拆界面」。

### Phase 0：基线护栏

目标：在动大范围代码前先有兜底。

- 新建本地 Swift Package `Packages/AndromedaCore`（显式 `type: .static`、`platforms: [.iOS(.v15), .macOS(.v12)]`）和 XCTest target，用 `swift test` 在 macOS 宿主机直接跑；不要复用现有 `GeraniumTests`（它部署目标是 iOS 17.0 且 `TEST_HOST` 指向主 App，启动宿主会触发沙盒弹窗和守护进程读盘）。现有 `GeraniumTests` / `GeraniumUITests` target 可以保留不动或后续删掉。
- 先把 `CoordTransform.swift`（剥离 `ChinaCorrectionMode.current` 的 `UserDefaults` 读写和枚举 `String(localized:)` 展示文案到 App / Extension 侧）与 `GPXParser.swift` 移进 `AndromedaCore`，让主 App 与分享扩展改为依赖这个包；补特性测试：大陆 / 港澳台 / 海外边界与三系互转、GPX 解析（多段轨迹、坏数据）。
- 在 `ipabuild.sh` 中补一条防回归检查（若存在 `Frameworks/` 目录则一并 `ldid -S` 签名，或构建后断言无未签名动态框架），避免后续接入本地包后在真机出现签名崩溃。
- 调度推算、冲突检测、批量导入解析的纯逻辑在 Phase 2 移入包内时同步补测试和 `TestVectors/` 黄金用例；不为了测试提前搬动耦合 `Combine` 的 `ScheduledLocation.swift`，也不在 Phase 4 拆分 `main.m` 之前强行编译 `RootHelperTests/`。
- 整理一份手动真机回归清单，覆盖：单点模拟启停、摇杆、路线算路与暂停/继续/调速、GPX 导入、收藏增删改排序、定时定位/定时轨迹执行与补执行、暂停/继续/调速、守护进程安装升级、冲突顺延、坐标纠偏开关、清理、禁用守护进程、监管、ByeTime。
- 清理确认无用的遗留代码并单独提交：删除无引用的 `langaugee`；修正 `LogHelper.swift` 自由函数里误用的 `@StateObject`。
- 可选：把分享扩展的部署目标从 16.0 对齐到主 App 的 15.0（已核验 `ActionViewController.swift` 未使用任何 iOS 16 专属 API）。

### Phase 1：设置与存储收口

目标：消除多实例设置和分散的存储读写。

- `AppSettings` 拆成 UI 层 `@MainActor SettingsStore`（通过 `EnvironmentObject` 注入，去掉所有 UI 中的 `AppSettings()` 临时实例）和后台可读的 `SettingsSnapshot` / `UserDefaults` 封装；`FileCleaner`、`LogHelper` 改读快照，不接触 `@MainActor` 对象。
- 抽出 `AppGroupPaths` 统一容器目录与降级路径。
- 新增 `FavoritePlace` 强类型模型与 `FavoriteStore`，**磁盘上仍写 App Group UserDefaults 的 `bookmarks` 键和 `[[String: Any]]` 格式**，与分享扩展保持一致；替换 `BookMarkSave/Retrieve/Update/Move`、`BookMarkSlider` 和 `FavoritesView` 里的直接写盘。用测试覆盖「写入后仍能被扩展的 `BookMarkRetrieve` 读出」。
- `SavedRouteManager`、`ScheduledLocationManager` 的持久化部分抽到 `JSONFileStore` / `ScheduledTaskStore`，Manager 只保留业务编排；文件路径和字段名不变。
- 统一错误记录方式，至少落日志，不再全部 `try?`。

### Phase 2：LocSim 领域逻辑抽离

目标：最复杂、最容易出错的算法拿到视图和单例之外。

- 拆出 `ScheduleEngine`（最近触发时间、下次触发时间、活跃区间、跨午夜与循环重叠冲突检测）移入 `AndromedaCore`，`ScheduledLocation` 只留纯数据（本地化标题保留在主 App 侧 `extension`）；给冲突检测和日期推算补 XCTest，并在 `TestVectors/` 固化最近触发时间的共享 JSON 向量。
- 抽出 `RouteInterpolator`、`TravelMode`（纯枚举与速度表，`transportType` 留在主 App 侧 `extension`）、`SpeedModel` 移入 `AndromedaCore`。App 侧 `RouteSimulator` 预生成点数组、守护进程 `SCHStepActiveRoute` 按流逝时间动态推进，两种结构可以保留，但都改用同一套「按累计距离在折线上定位」的数学公式，并在 `TestVectors/` 固化折线插值与速度换算的共享 JSON 向量。
- `ScheduledBatchImporter` 的文本解析、校验、冲突检测移入 `AndromedaCore` 并补测试，解析错误改为返回强类型错误枚举，本地化错误提示映射留在主 App 侧（保证 `Localizable.xcstrings` 自动提取且测试与宿主机语言无关）；依赖 `MKDirections` 的 `ScheduledBatchRouteCalculator` 留在 App 侧，通过协议注入以便测试替换。
- 抽出 `PlaceInputModel`：搜索（MapKit）、手动坐标解析、粘贴解析、坐标系转换、收藏夹选择。
- 统一 `SimulationState` / `RoutePlaybackService`：定时器、`CLLocationManager` 后台保活、系统注入调用分离，状态更新统一主线程；后台服务保留串行队列，不强制迁到 Swift Concurrency。

### Phase 3：LocSim 视图拆分

目标：消灭 2,000 行级 View，复用重复交互。

- `ScheduledLocationsView` 拆成：列表页、任务行、运行中横幅、冲突处理弹窗、`ScheduledLocationEditor`；编辑页再拆出 `ScheduledRouteSection`、`ScheduledTimeSection`、`PlacePicker` 等子视图，状态收进 `ScheduledLocationEditorModel`。
- `FavoritesView` 拆成：地点列表、路线列表、地点编辑表单、路线编辑表单、添加地点表单（复用 `PlacePicker`）；删除 `EditableBookmark` 这类与模型重复的中间结构。
- `RouteSimView` 拆成：起终点输入区、出行方式与速度区、路线选项卡片、GPX 导入流程、收藏保存弹窗；`SavedRoutesPickerSheet` 与路线列表共享同一个列表组件。
- `LocSimView` 拆成：地图画布（`CustomMapView` 封装）、顶部搜索浮层、底部路线控制条、快捷菜单处理、定时轨迹叠加逻辑（移入独立的 `ScheduledRouteOverlayModel`）。
- 把 `NavigationStack` / `NavigationView` 兼容分支收成一个容器组件，保留 iOS 15 支持（全仓只有 6 处 `#available(iOS 16.0, *)`，不值得为删兼容代码放弃 iOS 15 用户）。

### Phase 4：守护进程与协议整理

目标：降低 App 与 RootHelper 之间的隐式耦合。

- 前置检查：确认本机 Theos 构建链能够正常编译 `RootHelper` 产出可签名的 `arm64` 二进制，明确重编后同步更新仓库内 `Geranium/GeraniumRootHelper` 的流程，并清理 `ipabuild.sh` 中已失效的 `git submodule update` 步骤。
- `RootHelper/main.m` 按 4.1 拆文件，命令分发用表驱动，每个命令一个函数，公共退出码常量化；纯算法拆到只依赖 `Foundation` 的 `RHSchedulerMath.m`（最近触发时间）和 `RHRouteMath.m`（折线距离、线性插值与速度换算，使用自定义 `RHCoordinate`），保证可脱离私有框架与 `CoreLocation` 在 macOS 宿主机单独编译。
- 建立 `RootHelperTests/` 目录与宿主机编译脚本（`clang -fobjc-arc -framework Foundation`），读取 Phase 2 固化的 `TestVectors/` 校验 Swift 与 Objective-C 两侧输出一致。
- `RootHelperMan` 改为 `DaemonClient`，命令与参数用类型化封装，调用方检查并处理返回错误。
- App 侧 DTO（`DaemonSchedulePayload`、`ActiveDaemonRoute`、`DaemonStatus`、`route-control` 载荷）收进 `DaemonProtocol`，与 `RootHelper` 的读写字段一一对应并写文档注释。
- **不升级协议版本**：v4 的磁盘格式和心跳字段保持冻结，只整理代码结构；`main.m` 中 `daemonperm` 把权限写成十进制 `644`（实际为八进制 `01204`，应为八进制 `0644`）的现存 bug 在本阶段随 `GeraniumRootHelper` 重编一并单独 PR 修复。

### Phase 5：其他工具模块清理

目标：让非 LocSim 模块达到同样的基本标准。

- `SuperviseView`：把 plist 内容生成和写入提取为 service，修复拼写错误文案（如 `custon`、`Superviser`），统一确认与错误弹窗。
- `Cleaner`：`cleanProcess` 拆成可测试的路径收集与删除服务；`CustomPaths`、`Paths`、`StorageAnalyzerView` 之间的重复路径读取收口；`AppSettings().getSizes` 等改为注入。
- `DaemonMan`：plist 读取/修改/还原（`daemonManagement`）抽成 service，返回结果，不再只靠 `print`。
- `ByeTime`：确认保留的 plist 操作路径，补错误处理；与 `Supervise` 共用 plist 读写工具。
- 补齐遗漏的本地化文案，统一使用 `String(localized:)`。

---

## 6. 风险与验证

| 风险 | 说明 | 缓解 |
|---|---|---|
| 分享扩展覆盖丢收藏（高） | 扩展独立编译，直接按 `[[String: Any]]` 读写 `bookmarks`；主 App 若换成 Codable JSON 或包装字典，扩展会读成空数组并在下次保存时清空全部收藏 | `bookmarks` 磁盘格式冻结；`FavoriteStore` 只做强类型内存封装；加「扩展格式可读」回归测试；没有共享存储实现前不改格式 |
| SPM 动态链接漏签导致真机崩溃（高） | 主 App 与分享扩展同时依赖未指定类型的本地包时，Xcode 可能嵌入 `Frameworks/AndromedaCore.framework`，而 `ipabuild.sh` 移除了原签名且未签 `Frameworks/` | `Package.swift` 显式写 `type: .static`；`ipabuild.sh` 增加 `Frameworks/` 检查或补签 |
| 跨包迁移导致本地化词条过期或测试挂掉（中） | `SWIFT_EMIT_LOC_STRINGS` 只扫描主 App target；包内含 `String(localized:)` 会导致 `Localizable.xcstrings` 词条标为 stale，且影响宿主机测试 | `AndromedaCore` 严禁包含 `String(localized:)` 和 `UserDefaults`；文案映射与设置持久化留在主 App / 扩展侧 |
| 定时任务与守护进程行为回归 | 调度推算、补执行、暂停/继续/调速涉及前后台时序 | Phase 2 固化 `TestVectors/`，Phase 4 跑通 `RootHelperTests`；真机回归清单覆盖跨午夜、一次性、每周、运行中调速、杀 App 后执行 |
| 用户数据丢失或读不出 | 路线、定时任务、应用配置已有多份存量数据 | 路径和字段名不变，新增字段可选带默认值；补读取测试；不删除旧键 |
| 坐标系纠偏回归 | 大陆/海外判断与 WGS-84 内部统一是历史修复重点 | 用真实坐标样本固化单元测试，覆盖港澳台、海南、日韩、欧美；测试显式传 `mode`，不读真实 `UserDefaults` |
| 提权助手不兼容旧 App 或打包用了旧二进制 | 拆分 `main.m` 后旧版 App 调用新版二进制，或修改 `RootHelper/` 后未同步重编 `Geranium/GeraniumRootHelper` | 命令名、参数格式和 v4 协议保持兼容；Phase 4 开工前先验通 Theos 构建与二进制同步流程 |
| Theos 构建误编测试文件 | `RootHelper/Makefile` 用 `wildcard *.m` 收集源码，私有框架和 `CoreLocation` 依赖也不适合宿主机极简编译 | 测试放 `RootHelperTests/`；纯算法文件只依赖 `Foundation` 且使用自定义 `RHCoordinate` 结构 |
| 测试宿主副作用 | 现有 `GeraniumTests` 部署目标 17.0 且 `TEST_HOST` 指向主 App，会触发启动副作用 | 纯逻辑测试放本地 Swift Package，用 `swift test` 跑，不依赖 `TEST_HOST` |
| 大范围移动文件导致合并冲突 | 当前迭代快，近期提交集中在 LocSim | 每阶段小 PR，先抽新文件、后改调用方，避免同时改多个大文件 |
| 缺少真机验证条件 | 部分能力（TrollStore、launchd、RootHide）无法在模拟器验证 | 纯逻辑走宿主机测试；涉及系统能力的改动按阶段集中做一次真机验证 |

---

## 7. 需要确认的问题

括号内是按代码核验后给出的建议结论，仍需你本人确认。

1. **范围**：这次重构是做整个 App，还是优先 LocSim 与公共底座？（建议：先做 Phase 0–4，即 LocSim + RootHelper + 公共底座；Phase 5 的其他工具按需）
2. **系统版本**：是否继续支持 iOS 15？（建议：保留 iOS 15.0，全仓只有 6 处 `#available(iOS 16.0, *)`；分享扩展已确认无 iOS 16 专属 API，可直接对齐到 15.0）
3. **数据兼容**：是否要求老版本升级后现有收藏、路线、定时任务、应用配置全部无损保留？（建议：严格无损；`bookmarks` 的 `[[String: Any]]` 磁盘格式冻结以兼容分享扩展）
4. **守护进程协议**：是否允许调整 App ↔ RootHelper 的协议？（建议：v4 磁盘格式冻结，不升 v5；只拆分 `main.m`、做类型化调用封装和一致性测试）
5. **交付节奏**：是否接受按第 5 节的 6 个阶段拆成多个小 PR 逐步合入？（建议：接受，每批可独立构建和回归）
6. **并发模型**：是否全面引入 Swift Concurrency？（建议：UI 状态层用 `@MainActor`，后台服务和同步队列保持现有串行队列模型，逐步过渡）
7. **测试**：是否接受新建本地静态库 Swift Package `AndromedaCore`（不含 UI 文案与 `UserDefaults`）承载纯逻辑和单元测试，不走现有 `TEST_HOST`？（建议：接受，`swift test` 在宿主机秒级运行；Phase 4 拆出 `RootHelper` 纯算法文件后再配套建 `RootHelperTests/` 宿主机 CLI 跑共享 `TestVectors/`）
8. **行为保持与顺手修 bug**：是否同意保持现有交互，只修明确 bug？（建议：Phase 0 清理无引用的 `langaugee` 与 `LogHelper` 误用的 `@StateObject`，Phase 4 随 `RootHelper` 重编修复 `daemonperm` 十进制 `644` bug，其余按需修明显拼写错误，交互逻辑不动）

---

## 8. 建议的首批改动（确认后即可开始）

如果只想先看一轮小改动验证方向，建议第一批 PR 只做：

1. Phase 0 的 `AndromedaCore` 本地静态包 + `CoordTransform`（剥离 `UserDefaults` 与本地化文案）/ `GPXParser` 迁移与测试，补齐 `ipabuild.sh` 动态框架签名检查。
2. `SettingsStore`（UI 层 `@MainActor`）+ 后台 `SettingsSnapshot`，替换 UI 里的 `AppSettings()`。
3. `FavoritePlace` 模型 + `FavoriteStore`，磁盘格式保持 `bookmarks` 字典数组不变。
4. 抽取 `PlaceInputModel`，先在 `ScheduledLocationEditor` 的起终点上试用，确认复用手感后再替换其他三处。

这几步不改界面布局、存储路径和磁盘格式，回归范围可控，完成后能直接判断后续 Phase 2、3 的拆法是否合适。
