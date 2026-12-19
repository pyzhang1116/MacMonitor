# MacMonitor 3.8（Mac 状态监控）

菜单栏常驻的 Mac 硬件监控小工具，Swift 原生实现，只用 Command Line Tools 编译，无需 Xcode。

2.3 在 2.2 基础上把**显示器（雷鸟 27U7A）功耗**计入，功耗区显示“主机 + 显示器”合计。
2.4 把能效标识的**能源效率 2.7 cd/W** 接入：界面与菜单直接标出该值，并用它反推/校验显示器功率（见下）。
2.5 详细信息里的功耗卡**拆到组件级**：CPU、GPU、内存、硬盘、其他、整机，查得到的用实测、查不到的给估算。
2.6 12 分钟曲线补上**坐标系**：左轴 CPU 使用率 0–100%、右轴温度 20–53°C、横轴 -12 分到“现在”，并加 4×4 网格。
2.7 新增**优化卡**：释放内存（purge）、结束高 CPU 进程（SIGTERM）、磁盘缓存/日志清理（走系统废纸篓）。
2.8 顶部加**设备名抬头**；硬盘加 **NVMe SMART 健康**（寿命、写入量、通电时长）；存储卡加**顺序读写测速**。
2.9 修好 SMART 读取路径（普通用户即可，不再需要 root 守护）。
3.0 存储卡下新增「硬盘 SMART · 全字段」：Identify Controller/Namespace + SMART 日志全量字段。
3.8 蓝牙卡显示「已 x 未变」——电量百分比是设备上报值、刷新很粗，能不能动不取决于采样频率；每次实际变化追加到 `~/Library/Application Support/MacMonitor/battery.jsonl`（`{"ts":…,"id":…,"percent":…}`），「上次变化时间」存 UserDefaults（`battery.last.<id>` / `battery.lastAt.<id>`），重启后仍可对比。
3.7 蓝牙卡文案与判据修正。插拔实测：插线 `Transport = USB`、`BatteryStatusFlags = 65`、`ConnectionNotificationType = USBConnectedKB`；拔线 `Transport = Bluetooth`、`flags = 0`、`KBConnected`。因此判据改为「USB 或 flags≠0 → 充电中」，无线且电量不变时显示「🔋 电池供电 · 未充电」（不再写“放电中”，容易误读成耗电很快），电量下降才显示 ↓n%。flags 原值常显，方便继续校准。
3.6 蓝牙卡新增**充电判断**：USB 有线（`Transport = USB`）直接标「USB 有线 · 充电中」，100% 标「已充满」；无线时按 15 分钟电量变化标「充电中 ↑n%」/「放电中 ↓n%」，并附驱动位 `flags=65` 便于校准。macOS 没有公开的“键盘充电中”字段（对比 iPhone 的 `IsCharging`，键盘节点里不存在），所以只能这样推断。
3.5 点菜单栏图标弹出的就是**详细窗口那一整份内容**（设备抬头 / CPU / 内存 / 温度 / 功耗 / 优化 / 进程 / 存储 / SMART 全字段 / 蓝牙 / 12 分钟曲线 / 设置 / 底部按钮），470 pt 宽、780 pt 高、可滚动；设置卡（采样 / 开机启动 / 显示器）在窗口与面板里都有。
3.4 面板抬头改为 **“Mac 状态监控 v版本号”**，第二行才是设备名 · 机型 · 芯片 · 内存 · 系统，右侧常显内置 SSD 寿命与累计写入；设置区「开机自启」文案改为「开机启动」。点一下菜单栏图标就是这个面板，设置项（采样 / 开机启动 / 显示器）都在面板内可见。
3.3 原右键菜单的内容（进程 Top3、采样间隔、显示器功耗、开机自启、详细窗口/复制/退出）**全部并入同一块面板**，左右键都弹这块面板，不再有独立菜单。
3.2 菜单栏图标**左键直接弹出详情面板**（CPU/内存/温度/功耗/存储/曲线一屏看完），右键仍是原来的设置菜单；存储卡新增**系统盘占用构成**彩色分类条。
3.1 详细信息里的**每张卡片都可最小化**：点标题栏收起/展开，状态记在 UserDefaults；抬头右侧另有「全部收起 / 全部展开」。

2.2 在 2.1 基础上新增**整机功耗与当天耗电量（估算）**。

2.1 在 2.0（CPU / 内存 / CPU 温度 / 内外置硬盘温度 / 磁盘占用）基础上新增四项：

1. **开机自动启动**（LaunchAgent，可在菜单里勾选）
2. **内存细分**：应用、联动（Wired）、压缩、缓存、空闲
3. **阈值配色**：绿 / 橙 / 红三档，菜单栏与菜单同步
4. **进程占用 Top 6**：CPU 榜 + 内存榜

2.2：
5. **主机功耗 ≈ x.x W**（菜单 + 详情卡片）
6. **当天累计耗电 ≈ xxx Wh**（按采样间隔积分）

2.3：
7. **显示器功耗（雷鸟 27U7A）**：默认 32 W，菜单可切换 20/25/32/45/60 W 或不计入
8. **合计功耗 = 主机 + 显示器**，今日耗电同步包含显示器

## 一、平时怎么用

```bash
open /Users/pyzhang/Doubao/chats/2026-12-17/new-chat/MacMonitor/MacMonitor.app
```

菜单栏显示 `CPU%  温度°`，颜色跟着负载走；点开菜单：

- 彩色读数行：CPU、内存、系统盘、每块物理硬盘（型号 + 温度）
- 内存细分两行：应用 / 联动 / 压缩、缓存 / 空闲
- 磁盘读写、网络上下行、GPU 与功耗（需安装采样守护）
- 合计功耗 + 主机/显示器拆分 + 今日耗电
- 蓝牙外设电量（键盘、鼠标、触控板）
- **占用最高的进程**（二级菜单：CPU Top 6 + 内存 Top 6）
- 详细信息窗口（卡片 + 12 分钟曲线）
- 曲线带双 Y 轴（左 0–100% / 右 20–53°C）、X 轴时间刻度（-12 分 … 现在）与网格
- 采样间隔 2 / 3 / 5 / 10 秒
- 显示器功耗（计入开关 + 雷鸟 27U7A 功率预设）
- **开机自动启动**（带勾选状态）
- 复制当前快照 / 退出

键盘电量 ≤20% 时，菜单栏文本末尾追加 `⌨xx%`。

## 一·五、卡片最小化（3.1）

点任意卡片的标题栏即可收起，再点展开；右侧 `⌄` 会转成 `›` 作为折叠标志，鼠标悬停有「收起 / 展开」提示。

- 抬头右侧两个小按钮：左「全部收起」（一次性收起所有卡），右「全部展开」。
- 折叠状态按卡片标题持久化到 `~/Library/Preferences/local.macmonitor.app.plist`，键为 `card.expanded.<卡片标题>`；下次打开窗口保持上次的样子。
- 想恢复默认（全部展开）：

```bash
killall MacMonitor; defaults delete local.macmonitor.app; killall cfprefsd; open MacMonitor.app
```

> 注意：`defaults write/delete` 与 App 的 `cfprefsd` 缓存会互相覆盖，改完偏好要 `killall cfprefsd` 并重启 App 才可靠生效（本机实测过这个坑）。

## 一·六、菜单栏弹窗 + 系统盘文件构成（3.2）

### 点图标 = 详细内容面板（3.5 起整份详细内容）

面板宽 470 pt、高 780 pt（内容约 3120 pt，用滚轮往下看），顺序与详细窗口完全一致：

1. 抬头：设备名 + Mac18,5 / Apple M6 / 16 GB / macOS，右上「全部收起 · 全部展开」+ 内置盘寿命与累计写入
2. CPU：大号百分比 + 12 核格子 + 温度 / GPU 占用
3. 内存：用量 + 分段彩条（应用 / 联动 / 压缩 / 缓存 / 空闲）+ 图例
4. 温度：CPU / GPU / 内置盘 / 外置盘 / 主板
5. 功耗：合计 ≈ W（主机 + 显示器）、今日 Wh、CPU / GPU / ANE / 内存 / 硬盘 / 其他分项 + 口径说明
6. 优化：释放内存 / 结束高占用进程 / 磁盘缓存清理
7. 占用最高的进程 Top 6（CPU 6 行 + 内存 6 行拉满，点进程可在活动监视器里查看）
8. 存储：占用 + 可用 + 系统盘分类彩条 + 图例、读写测速
9. 硬盘 SMART · 全字段（每盘一块）
10. 蓝牙键盘电量
11. 最近 12 分钟 CPU 使用率 + 温度双轴曲线
12. 设置：采样间隔 2/3/5/10 秒、开机启动、显示器计入与 20/25/32/45/60 W、机型与能效 2.7 cd/W
13. 底部：详细窗口 / 复制快照 / 重新统计 / 退出

面板实现：`borderless NSWindow`（level `.popUpMenu`）+ `NSVisualEffectView(.popover)` + `NSScrollView`（documentView 是翻转的 `FlippedView`，里面放 `NSHostingView(DetailView(compact: true))`）。
- 无边框窗口必须子类化并 `canBecomeKey = true`，否则里面的开关、分段控件点不动。
- 不要用 `NSPopover` 装 SwiftUI `ScrollView`：popover 弹起时窗口会从 0 长到目标尺寸，`NSClipView` 常把内容定位到中间/底部（同一份代码每次弹的位置都不一样，实测截到过顶部、中部、底部三种）。改成固定尺寸的窗口 + 翻转 documentView 后稳定从顶部开始。
- 失焦自动收起；「点图标收起」靠 0.35 s 的 `lastPanelClose` 保护，避免失焦收起后同一次点击又把它打开。

- 面板是 `NSPopover` + `NSHostingController`，宽度固定 380 pt，内容随采样自动刷新（2–10 秒一次），改设置立即生效并持久化（采样间隔与显示器设定走 UserDefaults，自启走 LaunchAgent）。
- 原来的 `NSMenu` 构建代码还留在 `AppDelegate` 里（含 `--show-process` 调试用），但状态栏已不再挂菜单。

> 为什么不用 NSMenu 直接塞 SwiftUI 视图：`NSMenu` 会按菜单项文字宽度决定菜单宽度，自定义视图项会被裁到那个宽度，`minimumWidth` 对自定义视图项不生效。试过在菜单里塞视图（右侧被裁掉 40–100 pt），最后改成 popover，尺寸完全可控。

### 系统盘占用构成（彩色分类）

存储卡里，系统盘下面多了一条彩色堆叠条 + 图例，颜色与分类（括号内是扫描路径）：

| 分类 | 颜色 | 扫描路径 |
|---|---|---|
| 应用 | 蓝 | `/Applications` |
| 系统 | 灰 | `/System/Library`、`/System/Applications`、`/System/DriverKit`、`/System/iOSSupport`、`/System/Cryptexes` 等 |
| 系统数据 | 紫 | `/Library`、`/usr`、`/private/var`、`/opt` |
| 应用数据 | 橙 | `~/Library` 下各目录（跳过 `Containers`、`Group Containers`） |
| 用户文件 | 绿 | `~/Documents`、`Desktop`、`Downloads`、`Movies`、`Music`、`Pictures`、`Public` |
| 其他 | 青 | 整盘已用 − 以上合计（含快照、系统保留、未归类目录） |

- 口径：`/usr/bin/du -sxk`（`-x` 不跨卷），五个分组**并行**跑，本机实测约 20–21 秒（大头是 `/System/Library` 约 17 秒）。结果缓存到 `~/Library/Application Support/MacMonitor/storage.json`，30 分钟内不重复扫；卡里和面板里都有「重新统计」按钮。
- 条的分母是**整盘容量**，图例百分比是**占已用**（所以六个百分比加起来 ≈ 100%）。
- 跳过 `~/Library/Containers`：扫它会让 macOS 弹「想访问其他 App 管理的文件」的隐私框，那一块计入「其他」。
- 本机 2026-12-17 实测（整盘 2.0 TB，已用 237.2 GB）：

```text
应用     94.8 GB   39.9%
系统     16.8 GB    7.1%
系统数据  9.9 GB    4.2%
应用数据 21.0 GB    8.8%
用户文件 23.9 GB   10.1%
其他     71.0 GB   29.9%
```

- 命令行核对：`./MacMonitor.app/Contents/MacOS/MacMonitor --storage`（打印六行分类 + 整盘已用/可用 + 耗时）。

## 二、指标与数据来源

| 指标 | 采集方式 | 是否需要管理员 | 状态 |
|---|---|---|---|
| CPU 使用率（总 + 每核） | `host_processor_info`（mach API）差分 | 否 | 实测正常 |
| CPU 温度 | IOHID 传感器 `PMU tdie*` 取最大值 | 否 | 实测正常 |
| GPU 温度 | IOHID 传感器 `PMU2 tdie*` | 否 | 实测正常 |
| 主板温度 | IOHID 传感器 `tdev*` | 否 | 实测正常 |
| 内存细分（应用/联动/压缩/缓存/空闲） | `host_statistics64` → `vm_statistics64` | 否 | 实测正常 |
| 内置 SSD 温度 | NVMe SMART（bundle 内 `macmonitor-smart`） | 否 | 实测正常 |
| 内置 SSD 温度回退 | IOHID 传感器 `NAND CHx temp` | 否 | 与 SMART 一致 |
| 外置硬盘温度 | NVMe/SATA SMART（`macmonitor-smart`） | 否 | 实测正常 |
| 磁盘读写吞吐 | IOKit `IOBlockStorageDriver` → `Statistics` 差分 | 否 | 实测正常 |
| 磁盘占用率 | `getmntinfo`，按设备去重，排除系统辅助卷 | 否 | 实测正常 |
| 网络上下行 | `getifaddrs` 读 `if_data` 累计字节差分 | 否 | 实测正常 |
| 进程 CPU / 内存 | `proc_listpids` + `proc_pid_rusage(RUSAGE_INFO_CURRENT)` | 否 | 实测正常 |
| 蓝牙外设电量 | `ioreg` 属性 `BatteryPercent` | 否 | 实测正常（键盘 89%） |
| 蓝牙设备名 | `IOBluetoothDevice.pairedDevices()`，失败时回退“蓝牙键盘” | 否 | 实测正常 |
| GPU 使用率 / CPU·GPU·ANE 组件功耗 | 解析 root `powermetrics` 守候日志 `/tmp/macmonitor_power.log` | 需要（一次性安装） | 可选功能 |
| 主机功耗（估算） | 组件功耗 × 1.25 + 4.5 W 固定开销 | 同上 | 估算值，±20% |
| 显示器功耗（估算） | 型号标称 + 预设档位；睡眠时按 0.5 W | 否 | 估算值，未实测 |
| 当天耗电量（估算） | 对相邻采样的（主机 + 显示器）功率做时间积分 | 同上 | 估算值 |

## 三、内存细分口径

`vm_statistics64` 的页数 × 页大小，五项合计≈物理内存：

| 显示名 | 字段 | 说明 |
|---|---|---|
| 应用 | `active + inactive − external` | App 真正占用的内存（扣掉文件缓存） |
| 联动 | `wire_count` | 内核/驱动锁定，不可换出（Wired） |
| 压缩 | `compressor_page_count` | 压缩器里的内存（压缩后体积） |
| 缓存 | `external_page_count` | 文件缓存，可随时回收 |
| 空闲 | `free_count + speculative_count` | 真正空闲 + 预读页 |

“已用”= 应用 + 联动 + 压缩，与菜单里 `已用 / 总量` 一致。实测 16 GB 机器：应用 3.3 + 联动 3.5 + 压缩 4.2 + 缓存 2.8 + 空闲 1.6 ≈ 15.4 GB（差额是页表/保留页）。

## 四、进程占用

- 内存取 `ri_phys_footprint`，与“活动监视器”的“内存”列同源。
- CPU 取 `ri_user_time + ri_system_time` 的差分。注意这两个字段是 **mach 绝对时间 tick**，不是纳秒，
  代码用 `mach_timebase_info` 换算（本机 41.667 ns/tick）。
- 第一次采样只建立基线，因此第一帧的 CPU 榜为空（界面显示“第二次采样后显示”）。
- 低于 0.1% 的进程被过滤，避免菜单里出现一串 `0%`。
- CPU 百分比可超过 100%（多核并行，与活动监视器一致）。

## 五、开机自动启动

用 LaunchAgent 实现，不依赖 `SMAppService` 的签名要求：

- plist：`~/Library/LaunchAgents/local.macmonitor.app.plist`
- `RunAtLoad = true`、`KeepAlive = false`、`LimitLoadToSessionType = Aqua`
- 菜单里“开机自动启动”勾选即写入并 `launchctl enable`；取消勾选会 `launchctl bootout` 并删除 plist
- 写入前会先 `bootout` 同名旧任务，避免老版本残留（旧版注册的是 `open -a …/Downloads/MacMonitor.app`）

命令行同样可用：

```bash
B=MacMonitor.app/Contents/MacOS/MacMonitor
$B --install-login     # 开启
$B --uninstall-login   # 关闭
```

已在本机验证：`launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.macmonitor.app.plist` 后只拉起一个实例。

## 六、功耗与耗电量（估算）

分两段估算：**主机**和**显示器**。

### 主机

Apple Silicon **不暴露主机功率**：`powermetrics` 只有 `CPU Power` / `GPU Power` / `ANE Power`
三个组件值，Mac mini 又没有电池（电池机型可从 `AppleSmartBattery` 读到放电电流），
所以主机值只能估算：

2.5 起主机功耗拆成 5 项，前三项实测、后两项估算：

| 项目 | 来源 | 口径 | 可信度 |
|---|---|---|---|
| CPU 功耗 | `powermetrics` 日志 `CPU Power` | 实测（含 P/E 核，不含 ANE） | 高 |
| GPU 功耗 | `GPU Power` | 实测 | 高 |
| ANE 功耗 | `ANE Power` | 实测，空载基本 0 | 高 |
| 内存功耗 | 估算 | `0.35 + 0.9 × 已用占比` → 0.35–1.25 W | 中低，±50% |
| 硬盘功耗 | 估算 | `0.25 + 0.9 mW × MB/s`，封顶 4 W | 中低，±50% |
| 其他（主板/风扇/网口/USB/VRM） | 常量 | 2.9 W | 中 |

```
整机功耗 ≈ (CPU + GPU + ANE + 内存 + 硬盘) × 1.25 + 2.9 W
```

- `2.9 W` 固定开销：主板、风扇、网口、USB 供电等（内存和 SSD 已单列，所以从原来的 4.5 W 里扣掉）
- `× 1.25`：供电链路（VRM + 电源适配器）损耗
- 校准点：本机空载 CPU 0.6–0.8 W、GPU 0.2 W、内存 1.0 W、硬盘 0.3 W → 整机 5.4–5.7 W，
  落在 M 系列 Mac mini 实测空载 4–7 W 区间；满负载 40 W 组件 → 约 53 W，与同类 mini 50–65 W 峰值接近
- 为什么内存/硬盘只能估：Apple Silicon 统一内存走 SoC 内部接口，IOReport 不暴露 DRAM 功率；
  NVMe 的 SMART 也不给功率，只有 `powermetrics` 的 CPU/GPU/ANE 三项是真实的
- 误差：整机 ±20% 左右，组件里内存/硬盘 ±50%，只适合看趋势和量级，不能当电表用

### 显示器（雷鸟 27U7A）

macOS 完全读不到外接显示器功率：DDC/CI 只传亮度、对比度、输入源，HDMI/DP 链路也没有功耗回读通道，
所以按型号规格给固定估算值，可在菜单「显示器功耗」里改档：

- 规格：27" 4K 80Hz（双模 FHD 310Hz）、180 分区 Mini LED、峰值 800 nit、HDR600、内置 2×3 W、USB-C 65W PD
- 官方未公布典型功耗，按其外置电源适配器与同规格 Mini LED 机型推算，默认取 **32 W**（桌面 SDR 场景）
- **能效标识校准（2.4 新增）**：机器能效标识上写着能源效率 **2.7 cd/W**。按 GB 21520—2023 公式
  \(E_{ff}=\dfrac{S\times L}{P_{on}}\) 反推：27" 16:9 有效发光面积 S ≈ 0.2011 m²，
  \(P_{on}=\dfrac{0.2011\times 430}{2.7}\approx 32\) W。也就是 32 W 恰好对应“出厂设置、亮度与对比度最大（≈430 cd/m²）、60 Hz、静音、不接外设”的标准测试状态，
  与默认档位吻合；2.7 cd/W 也正是 GB 21520—2023 表 1 里**高性能 LCD 显示器 1 级能效**的门槛值（1 级 2.7 / 2 级 1.9 / 3 级 1.2）。
  该标识值是“最大亮度下的上限”，日常桌面亮度（100–160 cd/m²）实际会更低，所以仍给 20/25/32/45/60 W 档位供手调
- 预设档位：20 / 25 / 32 / 45 / 60 W（`20` 是低亮度省电，`45–60` 对应高亮度或 HDR）
- 屏幕睡眠（`CGDisplayIsAsleep`）时只计 **0.5 W** 待机
- 关掉「计入显示器功耗」后，合计就只算主机

### 合计与当天耗电

```
合计功耗 = 主机功耗 + 显示器功耗
```

当天耗电 `今日 ≈ xxx Wh`：对相邻两次采样的（主机 + 显示器）功率做积分（`Σ P×Δt/3600`），
间隔 >120 秒（睡眠、关机、程序未运行）的片段直接跳过，避免把睡眠时间也算成耗电。
历史 jsonl 里没有 `wallPower` 字段的旧记录，用同一公式从 `power` 补齐，保证全天口径一致。

## 七、优化（内存 / CPU / 磁盘）

详细信息里的「优化」卡提供三个动作，全部**二次确认后才执行**：

### 内存：释放可回收内存

- 执行 `/usr/sbin/purge`，需要管理员授权（`osascript ... with administrator privileges`，弹系统密码/触控 ID 框）
- 只回收 inactive 的**文件缓存**，不会减少 App 已占用的内存，所以“空闲”会涨、App 内存不会掉
- 收益通常几百 MB；频繁用反而会让刚缓存过的文件重新读盘，所以做成手动按钮而不是自动
- 非 root 直接跑会返回 `Unable to purge disk buffers: Operation not permitted`，App 会把真实报错原样显示，不会假装成功

### CPU：结束进程

- 列出当前 CPU 占用最高的 5 个进程（同一套 `proc_pid_rusage` 差分数据）
- 「结束」发送 **SIGTERM**，进程走自己的退出流程；不是 SIGKILL，未保存内容一般不会丢
- PID 1 和本 App 自身被硬性排除

### 磁盘：清理缓存与日志

| 目标 | 路径 | 处理方式 |
|---|---|---|
| 用户缓存 | `~/Library/Caches` | 移到系统废纸篓 |
| 用户日志 | `~/Library/Logs` | 移到系统废纸篓 |
| Xcode 派生数据 | `~/Library/Developer/Xcode/DerivedData` | 移到系统废纸篓 |
| 模拟器缓存 | `~/Library/Developer/CoreSimulator/Caches` | 移到系统废纸篓 |
| 崩溃报告 | `~/Library/Logs/DiagnosticReports` | 移到系统废纸篓 |
| 废纸篓 | `~/.Trash` | **永久删除**（UI 用红色按钮区分） |

安全边界：

- 白名单目录，只处理目录里的**子项**，不删目录本身（App 还要用）
- 一律 `FileManager.trashItem`（进废纸篓，可恢复），只有清空废纸篓用 `removeItem`
- 遍历时跳过符号链接（`skipDescendants`），不会顺着链接删到别处
- 不碰文档、下载、桌面、iCloud、照片库
- 被占用的文件逐个跳过并统计，不中断整批

命令行自检：`./MacMonitor.app/Contents/MacOS/MacMonitor --scan-disk`，输出各类目大小、文件数和总可释放量
（本机实测：用户缓存 1.2 GB / 9219 项，用户日志 146 MB / 505 项，合计 1.3 GB，扫描耗时 0.28 s）。

## 七、颜色阈值

| 项目 | 绿 | 橙 | 红 |
|---|---|---|---|
| CPU 负载 | < 35% | 35–70% | ≥ 70% |
| 合计功耗 | < 60 W | 60–110 W | ≥ 110 W |
| 内存 / 磁盘占用 | < 70% | 70–85% | ≥ 85% |
| 温度（CPU/GPU/硬盘/主板） | < 55°C | 55–75°C | ≥ 75°C |
| 蓝牙电量 | > 35% | 16–35% | ≤ 15% |
| 菜单栏文本 | max(CPU, CPU温度) < 50 | 50–75 | ≥ 75 |

明细行用 `NSMenuItem.attributedTitle` 着色，条目设置 `isEnabled = true` + noop action，
否则 AppKit 会按“禁用项”把颜色压灰。

## 八、设备抬头 / 硬盘健康 / 测速（3.0）

### 设备抬头

详细信息左上角显示 `Host.current().localizedName`（系统设置里的电脑名称）＋一行硬件概要：
`hw.model`（如 Mac18,5）· `machdep.cpu.brand_string`（Apple M6）· `hw.memsize` · macOS 版本，
全部走 `sysctlbyname`，不 fork 子进程。

### 硬盘健康（NVMe SMART）

能读到，关键是把插件建在**块设备节点**上，而不是控制器上，而且**不需要 root**：

```
IOServiceMatching("IOBlockStorageDevice")
  → 取 IOEmbeddedNVMeBlockDevice（内置）/ IONVMeBlockStorageDevice（外置）
  → IOCreatePlugInInterfaceForService(该服务, kIONVMeSMARTUserClientTypeID, …)
  → QueryInterface(kIONVMeSMARTInterfaceID)
  → SMARTReadData()
```

2.8 版三处踩坑（已修，结论可直接复用）：

| 错误尝试 | 返回 | 原因 |
|---|---|---|
| 在 `IONVMeController` 上建插件 | `0xe00002c7` Unsupported | 控制器不发布 SMART 插件 |
| `IOServiceOpen` 后再建插件 | `0xe00002be` | 参数要是服务本身，不是连接句柄 |
| 直接 `IOConnectCallScalarMethod(sel 0)` | `0xe00002e2` NotPermitted（root 也一样） | 绕过插件，内核按非授权调用拒绝 |

正确路径 `SMARTReadData` 返回 0，普通用户即可，实测约 30 ms/次，结果缓存 300 s。
旧版那个 `/tmp/macmonitor_smart.txt` 的 root 守护已经不需要，`install-power.sh` 再次运行时会顺手删掉它。

字段与出处：

| 显示 | NVMe SMART 字段 | 换算 |
|---|---|---|
| 寿命剩余 | `PERCENTAGE_USED` | `100 − 已用%`，控制器自报的磨损估算 |
| 备用块 | `AVAILABLE_SPARE` | 百分比，低于阈值说明坏块增多 |
| 通电 | `POWER_ON_HOURS` | 小时 |
| 上电次数 | `POWER_CYCLES` | 次 |
| 写入 / 读取 | `DATA_UNITS_WRITTEN / READ` | ×512,000 字节 |
| 掉电 | `UNSAFE_SHUTDOWNS` | 异常断电次数 |
| 介质错误 | `MEDIA_ERRORS` | 数据完整性错误计数 |

### 全字段一览（3.0）

除上面 7 个核心字段，还从 `GetIdentifyData` 读出控制器与命名空间身份信息，一起摆在「硬盘 SMART · 全字段」卡里：

| 分组 | 字段 | 来源 | 本机实测 |
|---|---|---|---|
| 身份 | 固件版本 | `FW_REVISION` | 3975.40. / 2B2Q**** |
| 身份 | NVMe 版本 | 父节点 `NVMe Revision Supported` | 1.10 / 2.00 |
| 身份 | 接口 / 位置 | `Physical Interconnect (Location)` | Apple Fabric 内置 / PCI-Express 外置 |
| 身份 | 主控厂商 | `PCI_VID:PCI_SSVID` | 106B:106B / 144D:144D |
| 身份 | 命名空间数 | `NUM_OF_NAMESPACES` | 4 / 1 |
| 身份 | 逻辑扇区 | `LBA_FORMATS[FLBAS].LBA_DATA_SIZE` | 4096 B / 512 B |
| 身份 | 单次传输上限 | `MDTS` = 2^mdts × 4 KB | 1 MB / 512 KB |
| 健康 | 温度 / 临界警告 | `TEMPERATURE`(K) / `CRITICAL_WARNING` | 27.9 ℃ / 44.9 ℃，均正常 |
| 健康 | 寿命已用 / 备用块(阈值) | `PERCENTAGE_USED` / `AVAILABLE_SPARE(_THRESHOLD)` | 0% / 100%(99%·10%) |
| 负载 | 累计写/读 | `DATA_UNITS_WRITTEN/READ` ×512,000 B | 559.6 GB / 711.7 GB；3.16 TB / 4.64 TB |
| 负载 | 主机读/写命令数 | `HOST_READ/WRITE_COMMANDS` | 2118 万 / 1413 万；2.62 亿 / 2.16 亿 |
| 负载 | 控制器忙时 + 占比 | `CONTROLLER_BUSY_TIME`（分钟）÷ 通电分钟 | 0 分钟(0%) / 604 分钟(0.82%) |
| 寿命 | 通电 / 上电次数 | `POWER_ON_HOURS` / `POWER_CYCLES` | 9 h·127 次 / 1222 h·346 次 |
| 寿命 | 异常掉电 / 介质错误 | `UNSAFE_SHUTDOWNS` / `MEDIA_ERRORS` | 7·0 / 315·0 |
| 寿命 | 错误日志条目 | `NUM_ERROR_INFO_LOG_ENTRIES` / `ELPE+1` | 0/1 / 0/64 |
| 电气 | 额定功耗 PS0 | `POWER_STATE_DESCRIPTORS[0].MAXIMUM_POWER` ×0.01 W | 未上报 / 6.00 W |
| 容量 | 命名空间容量 / 已用 | `NAMESPACE_SIZE/UTILIZATION` × LBA | 233.8 GB 满 / 1.82 TB 用 236.4 GB |

派生值：忙时占比、日均写入（写入÷通电天数）、平均每次上电 = 通电÷上电次数；通电不足 24 h 时后两项显示 `—`（样本太短，没意义）。
Apple 内置盘的 NUSE 会直接等于 NSZE（报 100%），是固件行为，不是你的盘写满了。

- 内置 Apple SSD 和外置 NVMe 盘（本机 990 EVO Plus 走 PCIe x4）都能读到，按序列号匹配
- 本机实测：内置 AP0256Z 写入 559.6 GB / 通电 9 h / 上电 127 次；外置 990 EVO Plus 写入 3.16 TB / 通电 1222 h / 上电 346 次，两块 `PERCENTAGE_USED` 都是 0，所以显示寿命 100%
- 命令行：`--smart`

### 顺序读写测速

- 写 1 GB 临时文件（`NSTemporaryDirectory()`），`fsync` 后计时；再逐个 4 MB 读回计时
- 两端都打 `fcntl(F_NOCACHE)`，绕过统一缓存，否则读会跑到内存速度
- 测完 `unlink` 删除，不在磁盘留文件
- 本机实测（内置 APPLE SSD AP0256Z）：**写 3299 MB/s · 读 3303 MB/s**，全程 0.7 s
- 命令行：`--speedtest`，可加 `--size=512` 改文件大小

## 八、温度传感器的选择依据

M 系列芯片没有公开的温度 API，macOS 通过 IOHID 事件系统把传感器暴露给 `thermalmonitord`。
本程序用私有符号 `IOHIDEventSystemClientCreateWithType(kIOHIDEventSystemClientTypeMonitor)`
枚举温度服务，按名称前缀归类：

- `PMU tdie*` → CPU 核心二极管
- `PMU2 tdie*` → GPU
- `NAND CH* temp` → 内置闪存颗粒
- `tdev*` → 主板/设备
- `tcal*` → **校准基准，恒定约 52°C，必须排除**，否则曲线会被一条 52°C 直线污染

实测验证（Mac mini M6，12 核）：空载时 `PMU tdie` 约 30–33°C；用 8 个 `yes` 进程占满 CPU 15 秒后升到 44.6°C，同时 `PMU2 tdie` 仅从 25°C 升到 26.9°C —— 说明 `PMU tdie` 确实是 CPU、`PMU2 tdie` 是 GPU。

## 九、命令行自检

```bash
B=MacMonitor.app/Contents/MacOS/MacMonitor
$B --dump        # 打印一次完整采样（CPU/温度/内存细分/磁盘/卷/蓝牙/进程 Top）
$B --sensors     # 打印所有 IOHID 温度传感器原始值，用于排查型号差异
$B --profile     # 逐个 reader 计时，定位采集耗时
$B --preview --snapshot /tmp/ui.png   # 离屏渲染整页界面为 PNG，便于验证 UI
```

采集耗时（本机实测）：单次 collect 约 0.45 秒。早期版本用 `netstat -ib` 取网络计数，
在这台机器上要 **5 秒**，已改为 `getifaddrs`，否则采样间隔会被拖到 8 秒以上。

## 十、构建与打包

```bash
cd MacMonitor
./build-app.sh      # swift build -c release + 组装 .app + ad-hoc 签名
```

产物：`MacMonitor.app`（约 2.9 MB，ad-hoc 签名，仅本机运行）。

## 十一、已知限制

- **GPU 使用率、整机功耗** 依赖一次性安装的 `powermetrics` 守候进程；未安装时这两项显示为 0，菜单里会多出“启用 GPU / 功耗采样（需管理员）”一项。
- **外置硬盘温度** 取决于硬盘盒是否透传 SMART。USB 桥接芯片不透传时显示 `—`，属正常现象。
- 温度传感器命名可能随芯片/系统版本微调，程序按前缀匹配并做了回退；若某项显示 `—`，用 `--sensors` 看实际名称。
- **功耗、耗电量都是估算值**（见第六节），不是电表读数；未安装功耗采样守护时整块不显示。
- **「今日耗电」里显示器的历史时段是按“有采样即视为亮屏”补算的**：如果晚上关掉显示器但 Mac 还在采样，这一段会被高估（约 32 W × 时长）。
- LaunchAgent 指向当前 App 的绝对路径：**移动或改名 .app 后需要重新勾选一次**“开机自动启动”。
- 历史数据写入 `~/Library/Application Support/MacMonitor/history-YYYY-MM-DD.jsonl`，与旧版格式兼容（新版多了 `gpuTemp` 字段，旧记录读入时按 0 处理）。


## 3.9（2026-12-18）显示器音量：DDC/CI 直控

苹果芯片走 DisplayPort/HDMI 时 macOS 拿不到显示器音量（`get volume settings` 返回 `output volume:missing value`），
系统音量滑块对雷鸟 27U7A 无效。3.9 在 App 里直接走 DDC/CI 写 VCP 0x62：

- 新增 `Sources/MacMonitor/DisplayVolume.swift`：定位 `/opt/homebrew/bin/m1ddc`（或 `/usr/local/bin`），
  `read()` 读当前音量、`write()` 写 0–100、`setMuted()` 切静音。
- `MonitorModel`：`displayVolume` 每 15 s 刷新一次；拖动滑块 150 ms 防抖后再写，避免刷屏式起进程。
- UI：详情/面板「设置」卡里多一行「音量」滑块 + 百分比 + `DDC/CI · 显示器喇叭` 说明。

实测（m1ddc 1.3.4）：`get volume` 初值 100；`set volume 40/30/55` 后 `get volume` 均读回同值；
`get mute` 初始 2，写 1 生效、写 2 未生效（个别固件如此）。所以 App 里音量可写、静音只能单向置 1。

依赖：`brew install m1ddc`。没装时该行显示「需 m1ddc」且滑块禁用，其余功能不受影响。


## 4.0（2026-12-18）亮度 + 音量，移到最上面

面板/详情窗口第二块（紧贴设备抬头）现在是「显示器 · 雷鸟 27U7A」卡，两条滑块：

- 亮度：DDC/CI VCP 0x10（`m1ddc ... luminance`），0–100
- 音量：DDC/CI VCP 0x62（`m1ddc ... volume`），0–100
- 拖动 150 ms 防抖写；写完 1.5 s 稳读一次校准；后台每 15 s 同步
- 读 DDC 时连读两次一致才采信（`--read-wait 100`），否则保留上一次值

实测与坑：

- `set luminance 60` 后立刻 `get` 可能是旧值 100，等 2–4 s 才读回 60；`set luminance 0` 后能稳定读回 0。
- 真正的干扰源是 MonitorControl：它后台会把自己存的亮度写回去，导致刚设的 60 被改回 100。
  退出 MonitorControl（`osascript -e 'quit app "MonitorControl"'`）后 `set 60` → `get 60` 连续两次稳定。
  所以同时装两个 DDC 工具会互相抢，只留一个。
- 静音（VCP 0x8D）在这台屏上写 1 生效、写 2 无效，未做进 UI。


## 4.2（2026-12-18）修「点收起/展开后显示异常」

症状：在菜单栏面板里点卡片右上角的 ⌄ / ›，内容错位、卡片背景消失、文字压到别的卡上，或整块画面跳走。

根因（两个叠加）：

1. `NSScrollView.documentView` 的高度只在建窗口时按 `fittingSize` 算一次。收起卡片后 SwiftUI 内容变矮，
   而 documentView 仍是旧高度，HostingView 与文档高度不匹配 → 内容越界绘制（重影、串位）。
2. 收起/展开带 `withAnimation`，动画期间内容高度在变，而文档高度只能等到最终布局才同步，中间帧越界。

修法：

- `DetailView` 在 compact 模式挂 `GeometryReader` 把真实内容高度回调给 AppKit（`onHeight`），
  `AppDelegate` 收到后同步 `hostView.frame.height` 与 `doc.frame.height`，并保持滚动位置（夹到新的最大 offset）。
- 面板模式下卡片切换改为**无动画**（`EnvironmentValues.mmCompact`）；详细窗口仍保留 0.16 s 动画。
- `NSScrollView` 与其 `contentView` 开 `wantsLayer + masksToBounds`，防止内容越过面板边界绘制。

实测（v4.2，点标题行而不是只点箭头也能切）：CPU 卡收起后只剩一行标题，下方卡片整体上移，无重影；
再点一次展开，内容原样回来；音量/亮度滑块同时保持可用（点音量滑条 100 → 50，`m1ddc get volume` 读回 50）。


## 备份与迭代（git + 一键快照）

这个项目现在是 git 仓库，版本基线 `v4.2`（提交 `6691b22`，40 个跟踪文件）。仓库只放源码和文档，
`.build/`、`MacMonitor.app/`、`*.zip` 都在 `.gitignore` 里，不污染历史。

日常循环：

```bash
cd ~/Doubao/chats/2026-12-17/new-chat/MacMonitor
# 1. 改代码（Sources/...），改版本号
sed -i '' 's/<string>4.2<\/string>/<string>4.3<\/string>/' build-app.sh
# 2. 构建 + 重启
./build-app.sh && for p in $(pgrep -f "MacMonitor.app/Contents/MacOS/MacMonitor"); do kill -9 $p; done; open -a "$PWD/MacMonitor.app"
# 3. 备份（自动 git commit + tag + 打 zip 到 backups/，只留最近 10 个）
./backup.sh
```

回滚：

```bash
git log --oneline            # 看历史
git checkout v4.2 -- Sources # 只把源码退到 v4.2
git checkout v4.2            # 整体切到 v4.2（detached HEAD，改完记得开分支）
git checkout -b fix-040 main # 想继续改就开分支
```

`backups/MacMonitor-4.2-20261218-2023.zip` 里是：`Sources/` `Tools/` `Resources/` `Package.swift`
`build-app.sh` `README.md` `MacMonitor.app` `meta/prefs.plist`（全部 UserDefaults 开关与折叠状态）
`meta/data/`（battery.jsonl、storage.json）。`history-*.jsonl` 每天几十 MB，故意不塞进备份。

**仓库之外还要一起备份的东西**（换机或重装才有用）：

| 路径 | 作用 |
|---|---|
| `~/Library/Preferences/local.macmonitor.app.plist` | 采样间隔、显示器功耗档位、各卡折叠状态 |
| `~/Library/LaunchAgents/local.macmonitor.app.plist` | 开机启动 |
| `/Library/LaunchDaemons/local.macmonitor.powermetrics.plist` | CPU/GPU 功耗采样（root 守护） |
| `/Library/LaunchDaemons/local.macmonitor.smart.plist` | SMART 读取（root 守护） |
| `~/Library/Application Support/MacMonitor/` | 历史曲线、电量日志、存储统计缓存 |

前三项是系统级配置，换机后重跑一次 App 的「开机启动」开关和功耗/ SMART 授权就会重建，不必手工搬。
建议再加一层离机备份：Time Machine 勾上这个目录 + `backups/` 定期拖进网盘/移动硬盘。

## 4.3（2026-12-18）F10 / F11 / F12 调显示器音量

巨硬的音量键对这台屏本来是空转（`output volume: missing value`）。4.3 用 CGEventTap 截 F10/F11/F12
（NX_KEYTYPE_MUTE / SOUND_DOWN / SOUND_UP），改成写 DDC 音量：

- 音量 ±6%，静音键在「0 ↔ 上次音量」之间切
- 事件被吞掉，所以不会再弹系统那个无效的音量 HUD
- 开关在「显示器」卡里，状态实时显示「已接管」或「去授权辅助功能」
- **需要「辅助功能」权限**（全局键盘拦截绕不过 TCC）：系统设置 → 隐私与安全性 → 辅助功能 → 打开 MacMonitor
- 授权后不用重启 App：每 3 秒自检一次，接上了就自动生效
- 排查日志：`~/Library/Application Support/MacMonitor/mediakeys.log`（`tap 启动 trusted=true` 才算成功）

未授权时日志会写 `tapCreate 失败 trusted=false`，这是 TCC 拦截，不是代码 bug。

## 4.4（2026-12-18）F10/F11/F12 稳定性修复

4.3 实测「按第一下有效，之后全哑」。定位到两个坑，4.4 都修了：

| 问题 | 原因 | 4.4 改法 |
|---|---|---|
| 日志写在 tap 回调里 | 回调做同步文件 I/O，一旦超时就 `tapDisabledByTimeout`，macOS 静默关掉 tap | 回调只把行塞内存队列，主线程定时落盘 |
| tap 被关掉后没人管 | 仅在收到 disable 事件时重开，事件丢了就永久哑 | 执行循环每 3 s `ensureEnabled()`，用 `CGEvent.tapIsEnabled` 判断，被关过会写一条 `tap 曾被关掉，已重新启用` |

另外：

- 只吞「按下」（flags `0x0A00`），抬起事件原样放行，避免坏掉系统状态机
- 非音量类的 `sysdef` 事件也会写日志（`其它 sysdef code=…`），方便判断键到底有没有被 tap 看到
- tap 从 `.cghidEventTap` 换成 `.cgSessionEventTap`（同样是 head insert，媒体键走 session 层更稳）

**怎么判断是否生效**：按一下 F12，看 `~/Library/Application Support/MacMonitor/mediakeys.log`：

- 有 `按键 code=0 down=true flags=0xa00` + `→ 交给 DDC code=0` → tap 收得到，音量应该 +6
- 只有 `其它 sysdef code=…` → 收到了但键值不是音量键（键盘功能键设置问题）
- 什么都没有 → tap 没收到真实按键（还是权限或 tap 被别的 App 抢先消费）

**权限归因的坑**：从终端/脚本用 `open -a` 启动时，TCC 把授权算在父进程头上，`AXIsProcessTrusted()` 仍是 false；
只有直接执行 `MacMonitor.app/Contents/MacOS/MacMonitor`、或由 Finder / 开机启动（launchd）拉起才是 true。

## 4.5（2026-12-18）蓝牙遥控器电量（BLE GATT）

**问题**：小米蓝牙语音遥控器（MIOM RC001，`e8-55-40-e1-40-91`）连得上、按键能用，但 App 里看不到电量。

**原因**：`HIDReader` 走的是 `ioreg -k BatteryPercent`，这个键只有走 AppleHS 的键盘/鼠标才有；
这台遥控器在 ioreg 里是个 `IOHIDUserDevice`（`Transport=Bluetooth Low Energy`、`ModelNumber=RC001`），
**完全没有 `BatteryPercent` 字段**，所以再怎么扫也扫不出来。

**4.5 改法**：新增 `BLEBattery.swift`，走 CoreBluetooth GATT：

1. `retrieveConnectedPeripherals(withServices: [0x180F, 0x1812])` 拿到**系统已连着**的外设
   （不用重新配对，也不抢 HID 连接）
2. `discoverServices([0x180F])` → `discoverCharacteristics([0x2A19])` → `readValue`
3. 读到后按 60 s 刷新一次，结果并进「蓝牙设备」卡，标 `🔋 电池供电 · BLE 0x180F`
4. 首次运行会弹「MacMonitor 想使用蓝牙」，**必须允许**；拒绝后 `central state=3`，只会显示不出电量

踩过的两个坑：

| 坑 | 现象 | 解法 |
|---|---|---|
| 没强引用 `CBPeripheral` | `connect()` 后既没 `didConnect` 也没 `didFailToConnect`，日志直接断在那 | 存进 `kept: [CBPeripheral]`，ARC 一放连接就断 |
| `retrieveConnectedPeripherals` 返回的 `state` 是 `.disconnected` | 以为已经连着，只调 `discoverServices`，永远等不到回调 | 按 `state` 分支：连着就 discover，没连先 `connect` |

日志：`~/Library/Application Support/MacMonitor/ble.log`，正常长这样

```
central state=5
已连接外设 1 个：小米蓝牙语音遥控器
小米蓝牙语音遥控器 状态=0（2=已连接）
连上 小米蓝牙语音遥控器
小米蓝牙语音遥控器 服务：180F
小米蓝牙语音遥控器 电量 33%
```

**限制**：遥控器不上报充电状态，所以只能显示电量；设备断开时 `percents` 会被清掉，卡片回到只剩键盘。

## 4.6（2026-12-18）蓝牙鼠标 / 耳机也进卡片

两件事：

1. **有 Battery 特征的照样读**：BLE 鼠标、BLE 耳机只要带 `0xFEE0/0x180F` 的 Battery Level，走 4.5 的 GATT 通道就能直接出百分比，不用另写代码。
2. **没有的也列出来**：经典蓝牙（A2DP 耳机、老 BT 鼠标）协议里压根没有标准电量字段，macOS 也不给。4.6 用 `IOBluetoothDevice.pairedDevices()` 把**已配对且当前连着**的音频类（CoD 大类 0x04）/ 外设类（0x05）设备也塞进「蓝牙设备」卡，电量显示 `--`，副标题写清楚：

```
未上报电量 · 经典蓝牙无 Battery 特征
```

这样卡片上能分清「设备不在」「设备在但硬件不报电量」「读到了」三种状态，而不是一片空白。

分类靠名字关键词（鼠标/键盘/耳机/AirPods/遥控），兜底按 CoD 大类给「蓝牙耳机 / 蓝牙外设」，
图标用 `computermouse` / `airpods`。

**已知读不到的**（要靠厂商私有协议，目前没做）：Logitech Unifying/Bolt 的 HID++、小米 2.4G 接收器、
Sony/Bose 的 SPP 私有查询、AirPods 的 Apple 私有广播包。这几类只能在卡片上显示「未上报」。

## 4.7（2026-12-18）蓝牙鼠标列出来 + 同名去重

**现象**：连上 `BT5.3 MOUSE CH1` 后卡片里根本没有这只鼠标。

**原因**：4.6 用 CoD（Class of Device）大类筛设备，但这只 BLE 鼠标上报的 **CoD = 0x0**（BLE HID 常见），
`major == 0x04/0x05` 判断直接把它过滤掉了。同时它和遥控器都被 ioreg / IOBluetooth 各报一次，出现两行遥控器。

**改法**：

- 不再只靠 CoD：如果设备地址出现在 `ioreg` 里 `Transport` 含 `Bluetooth` 的 HID 节点中，或者名字里带
  mouse/鼠标/keyboard/键盘/耳机/headphone/airpods/buds/remote/遥控，也算外设
- `Collector.mergeDevices`：按**名字**合并多来源结果，同一台设备优先保留带电量的那条
- 电量缺失时隐藏 `flags`，副标题改成「设备不提供电量 · 系统蓝牙里也不显示」

**这只鼠标确实读不到电量**，不是 App 的锅：macOS 自己的「系统设置 → 蓝牙」里，`BT5.3 MOUSE CH1`
后面也是空的（遥控器有 32%、键盘有 90%）。说明固件没实现 GATT Battery Service（0x180F），
也没有 HID++/私有电池报文字段，系统层面就没有这个数，任何软件都拿不到。

## 4.8（2026-12-19）F10–F12 又失效的真凶：签名掉了

现象：昨天还好的音量键，今天一按还是系统音量。

排查链（都是实测，不是猜）：

1. `mediakeys.log` 出现 `tapCreate 失败 trusted=false`，但系统设置 → 辅助功能里 MacMonitor 的开关是**蓝的**
2. 用 `open -a`/launchd/Finder 三种方式启动，全是 `trusted=false`；只有从**我这条 shell**（父进程是豆包，豆包有辅助功能）直启才是 `trusted=true`
   → 说明之前那些 “trusted=true” 是**继承了父进程的授权**，App 自己从来没有有效授权
3. `codesign -dvv MacMonitor.app` 发现 **Authority 是空的**：build-app.sh 里的 `codesign --deep` 把主 bundle 签成了 ad-hoc
4. TCC 记录的是 `identifier + certificate leaf`（`local.macmonitor.app` + `MacMonitor Dev`），ad-hoc 签名对不上 → 授权作废

修法：

- `build-app.sh` 去掉 `--deep`，改成 `codesign --force --sign "MacMonitor Dev" "$APP"`，并加 4 次重试
- 签完立即校验 `Authority=`，没有就报错退出（避免再默默产出 ad-hoc 包）
- App 内新增 `axTrusted` 实时状态：没授权时「显示器」卡显示橙色 `未授权 · 系统还在用电脑音量`，并给两个按钮：「去授权」「重开 App」

**仍然需要你做一次**：辅助功能里那条是旧签名留下的死记录，要先删掉再重新添加（见回复里的三步）。

## 4.9（2026-12-19）换 bundle id 绕开失效的 TCC 记录

4.8 把签名修好了（`Authority=MacMonitor Dev` 已确认），但辅助功能里那条 **旧记录仍然不认新代码**：
开关是蓝的，`AXIsProcessTrusted()` 依然 false，`tccutil reset Accessibility local.macmonitor.app` 报
`Failed to reset`，三种启动方式（launchd / Finder / open）全 false。

原因：TCC 那条记录里存的是**当年 ad-hoc 版本的 csreq**，签名换成证书后 requirement 对不上，
macOS 只在 UI 上留了个蓝色开关，实际判定永远 deny；而删记录需要用户手动点，脚本无权限。

改法：**换 bundle id**（`local.macmonitor.app` → `com.pyzhang.macmonitor`），让 macOS 视为一个全新 App，
重新弹授权框、写一条与当前签名匹配的记录。

- `DefaultsMigration`：首次启动把旧域的 19 个键搬过来（采样间隔、折叠状态、显示器档位都在）
- 「去授权」按钮现在会先调 `AXIsProcessTrustedWithOptions(prompt: true)`，弹出「MacMonitor 想要控制此电脑」，
  这种方式写进去的 TCC 记录一定对得上当前签名，比手点“+”稳
- LaunchAgent 的 label 仍是 `local.macmonitor.app`，不影响 TCC（TCC 认 bundle id，不认 label）

**副作用**：蓝牙权限要再给一次（也是新 App 身份），遥控器电量会在授权后恢复。
