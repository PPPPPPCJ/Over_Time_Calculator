# Over_Time_Calculator（安心记加班 · macOS 原生菜单栏与桌面小组件）

一款用 **Swift + SwiftUI** 打造的 macOS 原生加班日历与薪资计算工具——保留“安心记加班”最顺手的日历 3 秒录入、自动算薪与自定义考勤周期，同时提供**零广告、秒开、纯本地存储**以及**可调透明度的原生液态玻璃桌面小组件**。

## 核心亮点

- **桌面毛玻璃小组件（可调透明度）**：
  - 贴在 Mac 桌面壁纸层（不遮挡普通应用窗口，跨虚拟桌面常驻），也支持一键切为置顶悬浮；
  - 支持 **0%–100% 实时滑块调节背景透明度**（默认 32% 清透液态玻璃），右键小组件可一键切换 5 档预设、切换小/中卡片尺寸或锁定位置；
  - 桌面一眼查看本月加班时长、36 小时健康进度、预估加班费/到手工资或剩余调休天数，并可直接点击 **`今日 +1h` / `今日 +2h` / `开始计时` / `打开日历`**。
- **常驻顶部菜单栏 + 后台常驻防误关**：
  - 点击主窗口红叉或按 `⌘W` 后自动退到后台（不占程序坞），桌面小组件与顶部菜单栏继续保留；
  - 若习惯性按 `⌘Q` 退出，会先友好提示「仅关闭窗口（保留小组件）」或「完全退出」，防止误关桌面小组件；
  - 支持在设置中一键开启**开机静默自启**（登录 Mac 自动在桌面显示小组件与菜单栏图标，不弹窗打扰）。
- **日历主界面 + 3 秒快捷录入 + 键盘秒录**：
  - 每格直观显示当天工时、预估金额、班次角标以及 **2025–2027 国务院法定节假日与调休补班标记**（自动匹配 3x 法定节假日与 1.5x 周末补班）；
  - 支持开启**连录下一天**模式，Mac 端支持键盘方向键 `←→↑↓` 切日期、数字键 `1–9` 秒记整点、`+/-` 微调半小时；
  - 计时超过 3 小时 / 8 小时自动发送防忘关本地系统通知。
- **统计对账与历史薪资保护**：
  - 内置 **「统计」页**：一眼查看年度加班总览、近 6 个考勤周期柱状趋势与当月逐笔明细流水；
  - **涨薪不篡改历史账单**：调整底薪或倍率时，自动为已有记录的历史考勤周期锁定原费率快照；CSV 导出自带考勤起止日期与底部汇总行。
- **全模式自由设置**：
  - **标准工时**：设月底薪自动换算时薪（`底薪 ÷ 21.75 ÷ 每日工时`）或手动填时薪 + 自定义 1.5x/2x/3x 倍率 + 补贴扣款，自动汇总预计到手工资；
  - **小时工 / 临时工**：按小时单价 × 工时直接统计收入（可选是否叠加倍率）；
  - **纯记调休**：隐藏金额，自动跨月累计**剩余可调休余额**，记录请调休自动扣减；
  - **自定义考勤周期**：支持自然月（1 日起）或每月 `2–28` 日任意起算日（如 26 日～次月 25 日）。
- **批量记多天 & 数据自主**：支持一键全选工作日/周末批量写入；纯本地原子存储（`~/Library/Application Support/OvertimeBar/store.json`，含损坏自动抢救备份），支持导出 Excel/Numbers 无乱码的 UTF-8 BOM CSV（防公式注入）与 JSON 全量备份恢复。
- **Mac ⇄ iPhone 原生双向云同步**：
  - 支持通过用户自己的 **GitHub Private 私有数据仓库** 实现零费用自动双向同步（按天级时间戳 LWW 合并 + 删除墓碑防复活，强制拦截公开仓库防隐私泄露）；
  - Mac 设置页一键生成配对二维码，原生 iPhone 版（`iOS/OvertimeiOS.xcodeproj`，兼容免费 Apple ID 真机安装）打开相机扫码 3 秒完成配对；
  - iPhone 版内置 `AppIntents` **系统快捷指令**（`今日 +1h`、`今日 +2h`、`切换加班计时`），可直接绑定 iPhone 侧边操作按钮（Action Button）或 Siri；
  - 附带 **Scriptable iPhone 桌面小组件脚本**（`iOS/ScriptableWidget/OvertimeWidget.js`），无需 \$99 开发者账号即可在 iPhone 主屏幕查看本月加班时长与加班费。

## 环境要求与构建运行

### macOS 版（需要 macOS 14.0+ 与 Swift 6.0+）

```bash
# 运行 56 项核心单元测试（含节假日调休识别、历史薪资快照锁、跨端 LWW 合并与删除墓碑测试）
swift run OvertimeCoreTestsRunner

# 一键执行测试门禁 + Release 编译 + 打包并安装到 /Applications/安心记加班.app（可选 --enable-login 开启开机静默自启）
./scripts/package_app.sh --install --enable-login

# 启动原生应用（之后也可直接通过 聚焦搜索「安心记」、启动台或「应用程序」打开）
open "/Applications/安心记加班.app"
```

### iPhone 原生版（需要 Xcode + 普通免费 Apple ID）

1. 用 Xcode 打开 `iOS/OvertimeiOS.xcodeproj`；
2. 选中 `OvertimeiOS` Target → **Signing & Capabilities** → `Team` 选择你的免费 Apple ID；
3. 数据线连接 iPhone，顶部设备选你的 iPhone，点击 **▶ Run** 即可安装到真机；
4. 在 Mac 版「设置 → Mac ⇄ iPhone 云同步」配置私有仓库与 Token，点击 **「iPhone 扫码配对」**，在 iPhone 版「设置 → 扫 Mac 二维码一键配对」一扫即通。

> 安装到 `/Applications/安心记加班.app` 后，可通过 **聚焦搜索（⌘+空格搜「安心记」）**、**启动台（Launchpad）**、**顶部菜单栏图标** 或 **桌面小组件上的「打开日历」** 随时打开。

## 项目结构

```text
├── Package.swift
├── Sources/
│   ├── OvertimeCore/          # 纯 Swift 跨平台领域层（macOS + iOS 共用）：算薪引擎、LWW 合并、GitHub 私有云同步
│   └── OvertimeBar/           # macOS SwiftUI 应用：菜单栏、日历主界面、批量记工、扫码配对与桌面毛玻璃小组件
├── iOS/
│   ├── OvertimeiOS.xcodeproj/ # 原生 iPhone Xcode 工程（自动链接本地 OvertimeCore，兼容免费 Apple ID）
│   ├── OvertimeiOS/           # iPhone SwiftUI 视图 + 原生 AVFoundation 二维码配对扫描器
│   └── ScriptableWidget/      # iPhone 桌面小组件脚本（Scriptable）
├── Tests/
│   └── OvertimeCoreTestsRunner/ # 41 项自动化单元测试
└── scripts/
    └── package_app.sh         # Release 编译、图标生成、.app 打包签名与 /Applications 安装脚本
```
