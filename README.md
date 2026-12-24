<div align="center">

<img src="Geranium/Assets.xcassets/AppIcon.appiconset/geranium.png" width="150" style="border-radius: 32px;" />

# Andromeda
### 功能强大的 iOS TrollStore 定位模拟与系统工具箱

<p><b>简体中文</b> | <a href="README_EN.md">English</a></p>

[![iOS](https://img.shields.io/badge/iOS-15.0%2B-indigo.svg?style=for-the-badge&logo=apple)](https://github.com/iBobbySun/Andromeda)
[![TrollStore](https://img.shields.io/badge/Requires-TrollStore-purple.svg?style=for-the-badge)](https://github.com/opa334/TrollStore)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=for-the-badge)](LICENSE.md)
[![Version](https://img.shields.io/badge/Version-2.7.2-green.svg?style=for-the-badge)](https://github.com/iBobbySun/Andromeda/releases)

**Andromeda** 是一款面向巨魔（TrollStore）设备的现代 iOS 实用工具，集成了高精度定位模拟、路线导航回放、系统垃圾清理与后台守护进程管理等功能。

</div>

---

## 🆕 v2.7.2 更新内容

完整更新日志请查看 [CHANGELOG.md](CHANGELOG.md)。

- **➕ 定时定位增加任务入口**：修复 iOS 15 真机上右上角工具栏只显示批量导入图标、`+` 不显示的问题；定时任务列表顶部新增带文字的「增加定时任务」按钮，右上角工具栏改用 `.navigationBarTrailing` 并补充无障碍标签，同时新增本地化文案与使用手册说明。

<details>
<summary>查看 v2.7.1 / v2.7.0 / v2.6.11 / v2.6.10 / v2.6.9 / v2.6.8 / v2.6.7 / v2.6.6 / v2.6.5 / v2.6.4 / v2.6.3 / v2.6.2 / v2.6.0 主要特性（定时定位入口修复 / 架构重构 / 静态核心库 / 147 项测试 / 定时轨迹地图 / 实时调速 / 批量导入 / 定时定位 / 路线控制 / 排序 / 起终点标记 / 快捷启停 / 坐标系纠偏）</summary>

- **v2.7.1**：
  - **📍 定时任务与路线修复**：修复定时任务手动坐标重复纠偏、逗号小数输入与搜索竞态；修复修改起终点或出行方式后仍可启动旧路线的问题，并用显式版本跟踪替换异步选中抑制逻辑。
  - **🎮 模拟冲突与状态同步**：地图点选、摇杆、收藏夹、书签或 App 配置启动模拟前自动停止冲突的路线回放与 daemon 定位；修复过期一次性任务可重新启用、补执行停止状态与 App Profiles Stop All。
  - **🛠️ 工具与清理加固**：ByeTime 恢复失败明确提示；DaemonMan 缓存标签并修复 Cancel/Reset；Cleaner 增强敏感路径与符号链接校验；RootHelper 卸载覆盖 RootHide `.jbroot-*` 路径；分享扩展保存流程更可靠。
  - **🌐 其他**：按 helper 指纹重装更新的守护进程、收藏异常条目容错、修复语言选择初始化、补充本地化文案与存储估算标识。

- **v2.7.0**：
  - **🧱 静态核心库 `AndromedaCore` 与 147 项自动化测试**：将坐标转换、GPX 解析、调度与冲突引擎、轨迹插值/简化、批量导入解析、收藏模型、Cleaner 路径规划与 Plist 编解码抽离至零 UI 依赖的静态 Swift Package（88 项 Swift 单测），配套 `TestVectors/` 与 `RootHelperTests/`（59 项 ObjC 主机测试）。
  - **🧩 App / UI / RootHelper 全面模块化与零警告构建**：拆分设置、存储、定位播放、Daemon v4 客户端与 Plist 服务层；拆分 `ScheduledLocationsView`、`FavoritesView`、`RouteSimView`、`LocSimView` 并统一 `AppNavigationContainer`；按职责拆分 `RootHelper/main.m`，对齐 Share Extension 至 iOS 15.0，保持协议 v4 与磁盘格式 100% 兼容。
  - **🛡️ 权限与安全加固及交互修复**：修复 `GeraniumRootHelper` `daemonperm` 权限位错误及文件退出码/空指针问题；加固 `PlistService` 备份暂存、ByeTime/DaemonMan 错误弹窗与 Cleaner 高危路径校验；修复收藏索引错位、GCJ-02 二次偏移、已保存路线起终点回填与 iOS 15 导航栈布局等问题。

- **v2.6.11**：
  - **🗺️ 定时轨迹实时地图显示（协议 v4）**：定时轨迹进行中时，主地图实时绘制路线、起终点标记与 1 Hz 平滑移动蓝点；守护进程升级至协议 v4，完整支持定时轨迹 **暂停 / 继续**（无跳点续播）。
  - **🎛️ 复用地图「路线」控件**：定时轨迹运行时左下角直接复用 `暂停/继续`、`停止路线`、`进度%` 胶囊条；停止后自动回到真实 GPS 并保留轨迹线切换为 `启动路线` + `清除路线`；定时列表支持「在地图显示 / 在地图查看」，路线页同步展示后台定时轨迹状态。
  - **📍 修复右下角定位报错 & 精简守护进程状态**：右下角定位按钮智能定位当前生效位置（轨迹点 / 模拟蓝点 / 真 GPS），彻底消除 `Error` 弹窗；移除有副作用的「立即测试守护进程」按钮，改为只读实时心跳信息（PID / 协议版本 / 心跳时间）。

- **v2.6.10**：
  - **⚡ 运行中定时轨迹实时调速（协议 v3）**：顶部「正在执行的定时轨迹」卡片新增 0.1x–10.0x 速度滑块，从当前位置无缝变速不跳点、实时更新 ETA 并同步保存至任务；调慢后若预计与下一任务重叠将给出温和提醒。
  - **🔒 运行中任务保护与地图状态同步**：禁止直接关闭/删除/覆盖正在执行的定时任务，须先手动停止并可靠恢复真实 GPS；主地图快捷菜单实时同步后台守护进程定位状态（含到达终点保持定位）。
  - **📋 批量导入模板优化与修复**：点击「填入模板」会在注释中列出当前全部收藏夹地点；修复编辑定时任务右上角误显示「收藏」及运行中一次性任务保存报 `Error` 的问题；一次性任务不再显示「下次」且完成后自动关闭滑块。

- **v2.6.9**：
  - **📋 批量导入定时定位列表**：定时定位页右上角新增批量导入入口，提供 `|` 分隔纯文本模板（支持 **定位 / 轨迹 / 停止**），可直接填写收藏夹地点名称或经纬度（可选默认坐标系并支持 `wgs84:` / `gcj02:` / `bd09:` 前缀）。
  - **✅ 严格校验与冲突检测**：逐行检查语法、地点、日期与轨迹参数，自动顺序规划轨迹路线并检测批内及与现有任务的时间重叠，存在错误或冲突时阻止导入直至全部修复。
  - **🔁 追加 / 替换与导出**：支持追加（默认）或替换现有列表（切换模式即时重算冲突），内置填入模板、粘贴、导出当前任务、复制、清空及收藏夹名称快捷复制列表。

- **v2.6.8**：
  - **🛣️ 定时轨迹（Scheduled Route）**：编辑定时任务新增「定时轨迹」类型，支持起点/终点（地名搜索、粘贴/手动经纬度与坐标系、收藏夹、一键互换）、步行/骑行/驾车出行方式、**0.1x – 10.0x 倍率滑块**、备选路线、实时耗时与到达时间预览，以及「到达终点后停止模拟」开关。
  - **⚠️ 多任务时间冲突检测与互斥**：覆盖一次/每天/每周及跨午夜重叠检测；编辑页实时告警，保存与启用开关时弹窗提供 **顺延至可用时间 / 停用冲突任务 / 返回修改**，并在任务列表展示运行进度、停止按钮与冲突徽章。
  - **🛡️ 守护进程协议 v2**：`GeraniumRootHelper` 支持 1Hz 离线折线插值回放、单槽位全局互斥、重启续播及未过期进度补执行，旧版守护进程将在安装新版 App 后自动升级。

- **v2.6.7**：
  - **🧹 仓库维护**：RootHelper 源码已内联进主仓库（不再使用 git submodule），克隆或下载 ZIP 即可获得完整源码；功能与 v2.6.6 一致。

- **v2.6.6**：
  - **⏰ 定时定位（LaunchDaemon）**：新增「定时定位」快捷入口，可按指定时间自动切换定位或停止模拟，支持一次 / 每天 / 每周与多选星期；任务由系统 launchd 常驻守护进程执行，**划掉 App 后仍然生效**，修改任务后 5 秒内热更新，无需重装。
  - **🛡️ RootHide / 越狱环境适配**：自动解析 RootHide 隐藏的真实 jbroot（`.jbroot-*`）并调用其 launchctl 安装守护进程；App 与 daemon 通过 App Group 共享任务与状态，已在 iOS 15.4 Dopamine (RootHide) + TrollStore 上验证。
  - **🔍 诊断与测试**：定时定位页内置守护进程状态、心跳检测、最近执行结果、日志查看/复制与「立即测试守护进程」，并在 App 打开时补执行 12 小时内错过的任务。

- **v2.6.5**：
  - **🔀 统一「模拟导航 → 已收藏路线」与「收藏夹 → 路线」管理能力**：模拟导航右上角「收藏」弹窗现已与收藏夹路线页共用列表与编辑页，完整支持 **「排序 / 完成」拖拽排序**、**左滑编辑（含重算轨迹）/ 删除**、**长按菜单** 以及统一的出行方式卡片展示，并保留点击直接载入导航面板的习惯（兼容 iOS 15+）。

- **v2.6.4**：
  - **🛣️ 地图直接控制路线启停**：地图左下角新增 **「启动路线 / 暂停继续 / 停止路线」** 与实时进度胶囊；点击停止路线后会保留路线与起终点标记，可随时再次一键启动，仅「清除路线」才会清空轨迹。
  - **↕️ 收藏夹（地点 / 路线）手动排序**：收藏夹右上角新增 **「排序 / 完成」** 按钮，支持拖动把手调整地点或路线顺序并自动保存（兼容 iOS 15+）。
  - **🚩 路线预览与导航起终点标记**：当前选中的规划路线、GPX 或收藏路线会在地图上自动标出 **绿色起点旗帜** 与 **红色终点旗帜**，随切换备选路线或清除路线同步更新。

- **v2.6.3**：
  - **⏯️ 地图快捷菜单「停止 / 启动」动态切换**：模拟定位运行中显示红色 **「停止」**，点击停止后自动切换为绿色 **「启动」** 并记忆上次目标位置，支持一键恢复单点模拟（与点地图、搜索、收藏夹、摇杆、路线导航等所有入口实时同步状态）。

- **v2.6.2**：
  - **⭐ 模拟导航起终点支持从收藏夹选点**：点击「路线 → Andromeda 模拟导航」后，起点与终点均支持直接点击 **★ 收藏夹** 搜索并选取已收藏地点（路线编辑页重新算路同步支持，并优化 iOS 15/16 弹窗兼容性）。
  - **🧹 未开始模拟时一键「清除路线」**：地图上已有规划路线但未开始模拟时，地图左下角与导航面板内均提供「清除路线」按钮，随时清空规划轨迹而不影响单点模拟。
  - **🎯 地图一键回到真实 GPS 位置**：地图右下角新增当前位置按钮，点击即可把地图居中到真实 GPS 坐标（仅移动视野，不开启或中断定位模拟）。

- **v2.6.0**：
  - **🌐 中国大陆坐标系纠偏与海外零偏移兼容**：统一内部状态、收藏夹、App 配置文件、导航轨迹与底层定位输出为标准 **WGS-84**，彻底修复收藏/配置二次纠偏偏移 300–600m 的问题；使用中国大陆+海南岛精确边界并显式排除港澳台及日韩、东南亚、欧美等海外区域（出国零偏移）；支持 WGS-84 / GCJ-02 / BD-09 互转、快捷粘贴坐标、地图分享扩展同步纠偏，并在设置页提供「自动 / 关闭 / 始终开启」切换。
  - **🛣️ 路线收藏夹与精细速度控制**：支持将苹果地图规划路线与 GPX 轨迹保存至收藏夹离线一键回放；修复 GPX 仅取首尾点的问题，导入支持选择源坐标系并按完整轨迹回放；模拟导航速度步进由 `0.5x` 精细化为 `0.1x`（驾车模式 5–500 km/h，**每格精确 5 km/h**）。
  - **⭐ 收藏夹体验全面升级**：添加地点支持 **搜索地点**（自动转 WGS-84）、当前模拟位置与手动输入；地点列表与路线列表均支持 **左滑编辑 / 删除**（可修改坐标、坐标系、出行方式、默认速度，并在路线编辑页重新搜索起终点重新算路覆盖原轨迹）。
  - **🇨🇳 完整简体中文界面**：补充 215+ 条 `zh-Hans` 简体中文本地化文案，并修复设置页语言切换重置问题（支持「跟随系统」）。

</details>

---

## ✨ 核心功能

### 🌍 LocSim Pro — 高级定位模拟
- **🗺️ 国内外精确坐标适配** — 中国大陆自动执行 GCJ-02 纠偏，中国港澳台及海外地区零偏移直接使用国际标准 WGS-84
- **🕹️ 实时虚拟摇杆** — 支持步行、跑步、骑行、驾车 4 档速度实时移动定位
- **🛣️ 模拟路线导航** — 按苹果地图规划路线自动模拟移动，支持 `0.1x` 精细倍率调速（驾车每格 5 km/h）
- **📂 GPX 轨迹导入** — 导入 `.gpx` 文件并选择坐标系（WGS-84 / GCJ-02 / BD-09），完整还原轨迹回放
- **⭐ 收藏夹 v2（地点 & 路线）** — 支持搜索地点、手动/粘贴坐标添加收藏，左滑编辑地点信息、导航参数或重新算路
- **📱 App 独立定位配置** — 按应用预设不同虚拟位置（支持坐标纠偏转换）
- **🎛️ 快捷侧边菜单** — 地图界面一键呼出常用工具
- **⏱️ 定时自动停止** — 支持 15 分钟至 2 小时自动停止定位模拟
- **⏰ 定时定位** — 指定时间自动切换或停止模拟，支持一次 / 每天 / 每周，App 划掉后仍由 launchd 执行

### 🧹 系统清理与存储分析
- **📊 存储空间看板** — 可视化环形图表展示各类存储占用
- **🧹 系统垃圾清理** — 实时清理系统缓存、临时文件与残留垃圾
- **⚙️ 安全过滤配置** — 支持最小文件体积阈值与安全模式保护

### 🚩 实用工具
- **守护进程管理（Daemons Manager）** — 安全启用或禁用系统后台守护进程
- **设备监管（Supervise）** — 启用或管理设备监管状态
- **ByeTime** — 解除屏幕使用时间限制（支持 iCloud 场景）

---

## 📖 使用手册

完整的功能说明、操作步骤、坐标系说明与故障排查请见 [docs/USER_GUIDE.md](docs/USER_GUIDE.md)。

---

## 🎥 演示视频

<div align="center">
  <p>点击下方封面查看 Andromeda 路线模拟实际效果：</p>

  [![观看演示视频](Media/locsim_main.png)](https://github.com/iBobbySun/Andromeda/raw/main/Media/route_simulation.mov)

  *(点击后将在新标签页打开视频)*
</div>

---

## 📱 界面截图

<div align="center">
  <h3>✨ 功能预览</h3>
  <table style="border: none;">
    <tr>
      <td align="center"><b>存储分析</b><br/><img src="Assets/Screenshots/storage_analyzer.png" width="220" /></td>
      <td align="center"><b>清理结果</b><br/><img src="Assets/Screenshots/cleaner_success.png" width="220" /></td>
      <td align="center"><b>定位模拟</b><br/><img src="Assets/Screenshots/locsim_pro.png" width="220" /></td>
    </tr>
  </table>

  <h3>📱 核心界面</h3>
  <table style="border: none;">
    <tr>
      <td align="center"><b>地点搜索</b><br/><img src="Media/locsim_search.png" width="180" /></td>
      <td align="center"><b>路线选择</b><br/><img src="Media/cleaner_view.png" width="180" /></td>
      <td align="center"><b>路线详情</b><br/><img src="Media/settings_view.png" width="180" /></td>
      <td align="center"><b>地图主界面</b><br/><img src="Media/locsim_main.png" width="180" /></td>
    </tr>
  </table>
</div>

---

## 🚀 安装指南

### 运行环境要求
- **iOS 15.0 - 17.0**（支持 TrollStore 的系统版本）
- 设备已安装 [TrollStore](https://github.com/opa334/TrollStore)

### 安装步骤

1. 前往 [**Releases**](https://github.com/iBobbySun/Andromeda/releases) 页面下载最新的 `Andromeda_v2.7.2.tipa`。
2. 在 iPhone 上打开 **TrollStore**。
3. 点击右上角 **+** 号并选择下载好的 `.tipa` 文件。
4. 点击 **Install** 完成安装。
5. 从桌面启动 **Andromeda** 即可使用。🌌

---

## 🛠 从源码编译

```bash
# 克隆仓库
git clone https://github.com/iBobbySun/Andromeda.git
cd Andromeda

# 使用 Xcode 打开工程
open Geranium.xcodeproj

# 编译设备安装包（需要 macOS + Xcode 15+）
# 选择 Scheme 为 "Geranium"，使用 Release 配置，目标选择 Any iOS Device
```

---

## 📜 致谢

本项目基于以下优秀开源项目二次开发与致谢：

| 项目 | 作者 | 贡献说明 |
|------|------|---------|
| [Andromeda](https://github.com/Son3ra1n/Andromeda) | [son3ra1n](https://github.com/Son3ra1n) | 上游 Andromeda 分支及 LocSim Pro 核心特性 |
| [Geranium](https://github.com/c22dev/Geranium) | [c22dev](https://github.com/c22dev) | 原版 Geranium 项目与核心架构 |
| [Geranium](https://github.com/BomberFish/Geranium) | [BomberFish](https://github.com/BomberFish) | 守护进程列表实现 |

---

## 📄 开源协议

本项目采用 **GNU General Public License v3.0** 协议开源 — 详情请参阅 [LICENSE.md](LICENSE.md)。

---

<div align="center">

*"Reach for the stars."*

⭐ **如果这个项目对你有帮助，欢迎点亮 Star！**

</div>
