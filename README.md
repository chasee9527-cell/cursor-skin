# CursorSkin · 跨平台 15 态鼠标指针引擎

**把任意原创角色，变成 macOS + Windows 都能用的鼠标指针皮肤。**

CursorSkin 是一套开源的多皮肤指针引擎，也是一套 **DeepSeek 驱动的 AI 皮肤创作工具链**：内置 2 套完整示例皮肤，提供空白模板、自动校验、双端打包、统一 macOS 皮肤中心与本地交互预览。你不需要购买成品指针包，只需要一个角色设定，就能从零做出自己的 15 态皮肤。

[![License: MIT](https://img.shields.io/badge/License-MIT-2B2B2B.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows-4F8EF7.svg)](#平台支持)
[![States](https://img.shields.io/badge/Cursor%20States-15-E87C6A.svg)](#内置示例皮肤)

---

## 为什么是 CursorSkin

- **15 态完整覆盖**：正常选择、文字输入、链接选择、忙碌等待、禁止、四向/斜向拉伸、移动、精准选择、手写、帮助、后台运行、候选，一次做全。
- **macOS + Windows 双端一等公民**：macOS 原生 App 实时换肤；Windows 多分辨率 `.cur/.ani` + UTF-16LE `Install.inf`，兼容 Windows 10/11 与 Windows 7 手动替换。
- **AI 友好**：`skins/_template/` 空白脚手架 + 五阶段手册 + 可复用 Agent Skill，DeepSeek 可以直接按流程产出可校验、可构建的皮肤。
- **两条创作路线**：纯矢量 SVG（超轻量）或 Q 版插画贴纸（商业质感），按角色风格自由选择。
- **自动校验**：15 个标准槽位、SVG 存在性与 `viewBox`、动效帧、热区范围、`macIds` 重复映射，一条命令全部检查。
- **统一 macOS 皮肤中心**：多皮肤切换、导入本地皮肤文件夹、`28pt–64pt` 实时无损缩放、一键启用、登录自动保持、一键还原默认皮肤。
- **零第三方依赖**：构建脚本只用 Python 标准库；macOS 渲染使用系统 CoreSVG。

---

## 内置示例皮肤

| 皮肤 | 风格 | 动效 | 适合参考 |
|---|---|---|---|
| **`fang-black-cat`**（尖牙黑猫） | 纯矢量手绘风格，强轮廓、暖米色贴纸边 | 2 组 4 帧动效 | 路线 A：DeepSeek 直接写 SVG |
| **`xiao-zhui`**（小追） | Q 版贴纸插画风格，细线稿、柔光、商业插画质感 | 4 组 4 帧动效 | 路线 B：白底插画 + 抠图打包 |

两套皮肤都包含完整的 15 态 SVG、热区、Windows 槽位与 macOS `macIds`，可以作为你创作时的对照范本：

```text
skins/fang-black-cat/skin.json
skins/xiao-zhui/skin.json
```

> 示例角色仅用于展示工程能力；制作与分发自己的皮肤时，请只使用自己绘制、自己拍摄或有明确授权的素材。

---

## 平台支持

| 平台 | 使用方式 | 产物 |
|---|---|---|
| macOS | 打开 `CursorSkin.app`，选择皮肤 → 调大小 → 启用 | `dist/macos/CursorSkin.app`、`dist/macos/CursorSkin-macOS.zip` |
| Windows 10 / 11 | 解压指针包 → 右键 `Install.inf` →「安装」→ 在鼠标设置里选择方案 | `dist/windows/<皮肤名>-Windows指针包/` + `.zip` |
| Windows 7 | 按 `安装与Win7手动替换教程.txt` 在控制面板逐个替换 | 同一 Windows 指针包 |
| 构建机 | macOS（CoreSVG 渲染 + `.app` 打包需要） | 全部产物 |

> Windows 用户使用成品指针包**不需要 macOS**；只有“制作/构建皮肤”才需要 macOS 构建机。

---

## 快速开始

### macOS · 使用 `CursorSkin.app`

1. 获取构建产物（自行构建或从 Release 下载），双击打开 `dist/macos/CursorSkin.app`，应用显示名为 **`CursorSkin 指针皮肤中心`**。
2. 在左侧列表选择内置皮肤 `fang-black-cat` / `xiao-zhui`，或点击 **「+ 导入皮肤文件夹…」** 选择任意包含 `skin.json` + `svg/` 的本地皮肤目录。
3. 拖动尺寸滑块（`28pt–64pt`）或点选 `32 / 40 / 48 / 56` 预设，实时预览无损缩放。
4. 点击 **「启用皮肤」** 即刻全系统生效；勾选 **「开机自动保持此皮肤」** 写入用户级 LaunchAgent，登录后自动应用。
5. 想换回系统原生指针时，点击 **「还原默认皮肤」**，即可一键恢复为 macOS 默认指针并清除登录自启项。

> **小提示**：请保持「系统设置 → 辅助功能 → 显示 → 指针」的大小与颜色为系统默认，否则系统辅助指针设置可能覆盖自定义皮肤。
>
> 首次打开若被 Gatekeeper 拦截，右键点击 `CursorSkin.app` →「打开」。

### Windows 10 / 11 · 右键安装

1. 解压 `dist/windows/<皮肤名>-Windows指针包.zip` 到本地文件夹（不要在压缩包预览里直接右键）。
2. 右键 `Install.inf` →「安装」；Windows 11 需先点「显示更多选项」→「安装」。
3. 按 `Win + R`，输入 `main.cpl` 回车 →「指针」选项卡 → 在「方案」中选择皮肤名 →「应用」→「确定」。
4. 调节大小：打开「设置 → 辅助功能 → 鼠标指针和触控」，拖动大小滑块。每个指针内置 `32/48/64/96px` 多档位图，放大后依然清晰。

### Windows 7 · 手动替换

1. 将指针包内 15 个 `.cur/.ani` 复制到 `C:\Windows\Cursors\<皮肤名>\`。
2. 打开「控制面板 → 鼠标 → 指针」。
3. 逐个双击状态，点击「浏览」选择对应文件。
4. 点击「另存为」保存方案 →「应用」。

详细步骤见包内 `安装与Win7手动替换教程.txt`。

---

## 5 步用 DeepSeek 制作你的专属 15 态指针皮肤

- 完整手册：[`docs/MAKE_SKIN_WITH_DEEPSEEK.md`](docs/MAKE_SKIN_WITH_DEEPSEEK.md)
- 空白脚手架：[`skins/_template/`](skins/_template/)
- 可复用 Agent Skill：[`.agents/skills/cursor-skin-maker/SKILL.md`](.agents/skills/cursor-skin-maker/SKILL.md)

| 步骤 | 你要做的 | 关键产出 / 闸门 |
|---|---|---|
| **1. 角色 DNA + 15 态提案** | 把角色设定和第一轮 Kickoff Prompt 发给 DeepSeek；选择路线 A 纯矢量或路线 B 插画贴纸 | 3–4 个视觉锚点、3–4 色色板、15 态动作/道具/遮挡/热区表；**必须等用户确认后才开画** |
| **2. 核心 3 态校准** | 先做 `01_arrow`、`02_ibeam`、`06_size_we` | 512px 看结构，40/48px 看桌面可读性；浅色/深色底都通过 |
| **3. 分批完成 12 态 + 动效** | Batch A / B / C 逐批绘制，再补 `04_wait`、`14_app_starting` 的 4 帧零漂移动效 | 每批渲染自检；动效循环无跳帧 |
| **4. `skin.json` + 热区 + 校验** | 从 `skins/_template/skin.json` 复制配置，校准 15 个热区 | `python3 tools/validate_skin.py <skin-id>` 必须 **0 errors** |
| **5. 一键构建 + 视觉 QA** | 运行 `build_all.py`，检查验收图、App、Windows 包 | `dist/verification/<skin-id>_sheet15.png` 通过；双端实机可用 |

### 第一轮发给 DeepSeek 的最短提示

```text
请先阅读 README.md、docs/MAKE_SKIN_WITH_DEEPSEEK.md、skins/_template/skin.json，
并参考 skins/fang-black-cat/（纯矢量）与 skins/xiao-zhui/（插画贴纸）。

我的角色设定：【角色名 + 3 个外形特征 + 性格 + 主色偏好】。
制作路线：【A 纯矢量 / B 插画贴纸】。

现在只执行 Phase 1：输出 3–4 个视觉锚点、3–4 色色板、15 态动作创意表、风险清单。
不要画任何 SVG。输出后停下来等我确认。
```

完整版 Kickoff Prompt、批次 Prompt、校验报错自修复 Prompt 都在手册第 4 节。

---

## 构建与校验

### 环境要求

- macOS（建议 14 及以上）；
- Xcode Command Line Tools（`clang`）；
- Python 3.9+，零第三方依赖；
- Windows 成品使用者无需构建环境。

构建脚本会在 `tools/svg2png` 缺失时自动编译。也可以手动编译：

```bash
clang -O2 -fobjc-arc -framework Cocoa tools/svg2png.m -o tools/svg2png
```

### 命令速查

| 目的 | 命令 |
|---|---|
| 校验单个皮肤 | `python3 tools/validate_skin.py <skin-id>` |
| 校验全部皮肤（自动跳过 `_template`） | `python3 tools/validate_skin.py --all` |
| 校验任意目录 | `python3 tools/validate_skin.py --path <dir>` |
| 一键构建全部皮肤 | `python3 tools/build_all.py --all` |
| 一键构建单个皮肤 | `python3 tools/build_all.py <skin-id>` |
| 只生成 15 态验收图 | `python3 tools/verify_sheet.py <skin-id>`（或 `--all`） |
| 只打包 Windows 指针包 | `python3 tools/build_pack.py <skin-id>`（或 `--all`） |
| 只构建统一 macOS App | `python3 tools/build_mac_app.py` |
| 启动本地预览 | `python3 -m http.server 8765` |

本地预览地址：

```text
http://127.0.0.1:8765/preview/?skin=<skin-id>
http://127.0.0.1:8765/showcase/?skin=<skin-id>
```

### 构建产物

```text
dist/
├── macos/
│   ├── CursorSkin.app                 # 统一皮肤中心（内置全部非 _ 皮肤）
│   └── CursorSkin-macOS.zip
├── windows/
│   ├── <皮肤名>-Windows指针包/         # 15 个 .cur/.ani + Install.inf + Win7 教程
│   └── <皮肤名>-Windows指针包.zip
└── verification/
    └── <skin-id>_sheet15.png          # 5×3 十五态验收总图
```

### 一键构建做了什么

```text
python3 tools/build_all.py <skin-id>
  → validate_skin.py     校验 JSON / 槽位 / SVG / 热区 / 动效
  → verify_sheet.py      生成 15 态 5×3 验收图
  → build_pack.py        生成 Windows .cur/.ani + UTF-16LE Install.inf + ZIP
  → build_mac_app.py     重建统一 dist/macos/CursorSkin.app + ZIP
```

---

## 仓库结构

```text
.
├── README.md
├── LICENSE
├── docs/
│   └── MAKE_SKIN_WITH_DEEPSEEK.md          # DeepSeek 五阶段创作手册
├── .agents/
│   └── skills/
│       └── cursor-skin-maker/
│           └── SKILL.md                    # 可复用 Agent 技能
├── skins/
│   ├── _template/                          # 空白脚手架（_ 开头，自动跳过）
│   │   ├── skin.json
│   │   ├── README.md
│   │   └── svg/.gitkeep
│   ├── fang-black-cat/                     # 示例一：纯矢量
│   │   ├── skin.json
│   │   └── svg/
│   └── xiao-zhui/                          # 示例二：插画贴纸
│       ├── skin.json
│       └── svg/
├── tools/
│   ├── validate_skin.py                    # 皮肤合规校验器
│   ├── build_all.py                        # 一键构建
│   ├── verify_sheet.py                     # 15 态验收图
│   ├── build_pack.py                       # Windows 指针包
│   ├── build_mac_app.py                    # 统一 macOS App
│   ├── build_chibi_svg.py                  # 插画贴纸 → SVG
│   ├── svg2png.m                           # CoreSVG 进程内渲染器源码
│   └── cutout_sticker.m                    # 白底抠图 + 贴纸光环源码
├── mac-app/
│   └── main.m                              # 原生 AppKit 皮肤中心
├── preview/
│   └── index.html                          # 交互式热区/手感验收台
├── showcase/
│   └── index.html                          # 8 图 3:4 展示页
└── dist/                                   # 构建产物（Git 忽略）
```

### 一套皮肤的最小结构

```text
skins/<skin-id>/
├── skin.json              # 元数据、色板、15 态热区、双端槽位映射
└── svg/
    ├── 01_arrow.svg ... 15_up_arrow.svg
    └── <动效>_f1.svg ... _f4.svg
```

命名、字段、槽位与热区的完整约定见 [`skins/_template/README.md`](skins/_template/README.md)。

---

## 设计原则

1. **可用性优先**：指针首先是生产力工具。`02_ibeam` 必须给文字让路，`11_crosshair` 中心必须透空，`08_size_all` 四个箭头尖端必须全部可见。
2. **15 态是一套角色**：五官比例、线宽、贴纸边、配色在 15 个状态中保持一致。
3. **小尺寸优先**：所有关键结构在 `32–40px` 下仍能辨认，不能依赖 1px 细节。
4. **浅深双底**：外描边 + 贴纸缓冲边保证浅色和深色桌面都清晰。
5. **动效克制**：4 帧轻微循环、零漂移，不干扰日常操作。
6. **双端一致**：每个状态同时有 Windows 槽位与 macOS `macIds`，不做单端特供。

---

## 常见问题

### 创建皮肤一定要用 macOS 吗？

构建需要 macOS：SVG 渲染依赖系统 CoreSVG，`.app` 打包依赖 macOS bundle 与 `codesign`。Windows 用户使用成品指针包不需要 macOS。

### 为什么 `skins/_template/` 校验时会报缺少 SVG？

模板故意不带成品 SVG，并以 `_` 开头，`validate_skin.py --all`、`build_all.py` 和 `CursorSkin.app` 都会自动跳过它。复制成 `skins/<skin-id>/` 并补齐 SVG 后再校验即可。

### macOS 启用后部分 App 还是系统黑箭头？

确认 37 个 `macIds` 完整，并保持「系统设置 → 辅助功能 → 显示 → 指针」为默认大小/颜色。某些 App 会缓存光标，切换后重启该 App。

### Windows 安装后方案名乱码？

`Install.inf` 必须是 UTF-16LE 带 BOM + CRLF。构建脚本已自动处理，手动编辑时不要另存为 UTF-8。

### 如何把自己的皮肤加入 App？

两种方式：运行 `python3 tools/build_all.py <skin-id>` 重新构建 App，把皮肤打进内置列表；或在 App 中点击「+ 导入皮肤文件夹…」直接导入本地目录。

更多排查见 [`docs/MAKE_SKIN_WITH_DEEPSEEK.md` 第 9 节](docs/MAKE_SKIN_WITH_DEEPSEEK.md#9-常见问题排查)。

---

## 贡献

欢迎提交新皮肤、改进工具链或补充文档：

1. 从 `skins/_template/` 复制你的皮肤目录；
2. 按五阶段流程完成设计与校验；
3. 确保 `python3 tools/validate_skin.py --all` 为 0 errors；
4. 提交 PR，附上验收图与双端测试说明。

请勿提交私有路径、个人信息、未授权角色素材或聊天记录。

---

## License

本项目代码以 **MIT License** 开源，详见 [LICENSE](LICENSE)。

内置示例皮肤中的角色形象仅用于展示工程能力；你自己创作的皮肤素材，请自行确认授权与分发许可。
