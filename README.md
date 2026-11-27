# CursorSkin · 跨平台 15 态鼠标指针引擎

**把任意原创角色，变成 macOS + Windows 都能用的鼠标指针皮肤。**

CursorSkin 是一套开源的多皮肤指针引擎，也是一套 **面向多模态 AI（豆包 / ChatGPT / Gemini / DeepSeek 等）的跨平台造皮工具链**：内置 2 套完整示例皮肤，提供空白模板、自动切图抠白底加贴纸边、自动校验、**Windows + macOS 双平台原生构建**、统一 macOS 皮肤中心与本地交互预览。你不需要购买成品指针包，也不必拥有 Mac，在 **Windows 或 macOS** 上只需要一个角色设定，就能用一个模型从零做出自己的 15 态高颜值皮肤。

[![License: MIT](https://img.shields.io/badge/License-MIT-2B2B2B.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows-4F8EF7.svg)](#平台支持)
[![States](https://img.shields.io/badge/Cursor%20States-15-E87C6A.svg)](#内置示例皮肤)

---

## 为什么是 CursorSkin

- **15 态完整覆盖**：正常选择、文字输入、链接选择、忙碌等待、禁止、四向/斜向拉伸、移动、精准选择、手写、帮助、后台运行、候选，一次做全。
- **Windows + macOS 均可完整制作与使用**：
  - **Windows 10 / 11**：只需 Python 3.9+（自动调用系统预装 Microsoft Edge 渲染与抠图，**无需 Mac、无需 `pip install`**），即可从零切图、抠白底加贴纸边、校验并打包完整 `.cur/.ani` + UTF-16LE `Install.inf` 安装包；产出的 `skins/<skin-id>/` 文件夹同时可直接导入 macOS 版 `CursorSkin.app`！
  - **macOS**：原生 AppKit 皮肤中心实时换肤，默认零依赖使用系统 CoreSVG。
- **单模型一站式 AI 友好**：推荐使用支持画图的多模态 AI（**豆包 / ChatGPT / Gemini**）直接生成纯白底 Q 版四宫格图，再用 `tools/slice_sheet.py` 一键切图、抠白底、加贴纸白边并封装为 15 态 SVG，效果媲美商业贴纸（不依赖纯文本模型盲写复杂人物 SVG）。
- **自动校验**：15 个标准槽位、SVG 存在性与 `viewBox`、动效帧、热区范围、`macIds` 重复映射，一条命令全部检查。
- **统一 macOS 皮肤中心**：多皮肤切换、导入本地皮肤文件夹、`28pt–64pt` 实时无损缩放、一键启用、登录自动保持、一键还原默认皮肤。
- **零第三方依赖**：全程只用 Python 3.9+ 标准库（Windows 自动用预装 Edge，macOS 自动用 CoreSVG）。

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

| 平台 | 使用方式 | 制作 / 构建支持 |
|---|---|---|
| **Windows 10 / 11** | 解压指针包 → 右键 `Install.inf` →「安装」→ 在鼠标设置里选择方案 | ✅ **可直接从零制作、抠图、校验、生成 5×3 验收图与 `Windows指针包.zip`**（只需 Python 3.9+，自动使用系统自带 Edge，零第三方依赖） |
| **Windows 7** | 按 `安装与Win7手动替换教程.txt` 在控制面板逐个替换 | 安装同上（或使用 Chrome/Edge 渲染打包） |
| **macOS 14+** | 打开 `CursorSkin.app`，切换皮肤或点击「+ 导入皮肤文件夹…」 | ✅ 支持全套制作、校验、Windows 指针包与重新编译 `CursorSkin.app` |

> **Windows 用户完全不需要 Mac**：你在 Windows 上跑完 `python tools/build_all.py <skin-id>` 后，不仅立刻得到完整的 `dist/windows/<皮肤名>-Windows指针包.zip`，生成的 `skins/<skin-id>/` 目录本身也可以直接发给 Mac 用户，在 `CursorSkin.app` 中点击「+ 导入皮肤文件夹…」免编译直接使用。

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

## 5 步用一个 AI 模型制作你的专属 15 态指针皮肤（Win / Mac 通用）

- 完整手册：[`docs/MAKE_SKIN_WITH_DEEPSEEK.md`](docs/MAKE_SKIN_WITH_DEEPSEEK.md)
- 空白脚手架：[`skins/_template/`](skins/_template/)
- 可复用 Agent Skill：[`.agents/skills/cursor-skin-maker/SKILL.md`](.agents/skills/cursor-skin-maker/SKILL.md)

> **强烈推荐路线**：把本仓库链接直接发给**同时支持画图与写代码的多模态 AI（如豆包、ChatGPT、Gemini）**，走 **「AI 生成纯白底 Q 版四宫格图 → `tools/slice_sheet.py` 一键切图抠白底加贴纸边 → `validate_skin.py` → `build_all.py`」** 一站式完成，颜值稳定达到商业 Q 版贴纸水准！  
> *(如果使用纯文本模型如 DeepSeek，建议让它负责写生图 Prompt、配置 `skin.json` 与校验打包，或仅用于极简几何/像素风纯矢量；不要强求纯文本模型盲写复杂人物 SVG。)*

| 步骤 | 你和 AI 要做的 | 关键产出 / 闸门 |
|---|---|---|
| **1. 角色 DNA + 15 态提案** | 把角色设定和首轮提示发给 AI（豆包 / ChatGPT / Gemini 等） | 3–4 个视觉锚点、3–4 色色板、15 态动作/道具/遮挡/热区表；**必须等用户确认后再出图** |
| **2. 核心 3 态校准** | 先生成 `01_arrow`、`02_ibeam`、`06_size_we` 纯白底图并抠图打包 | 512px 看结构，40/48px 看桌面可读性；浅色/深色底都清晰 |
| **3. 批量出图 + 一键切图抠图** | 分批生成其余 12 态纯白底图（支持 2×2 四宫格），用 `tools/slice_sheet.py` 或 `tools/build_chibi_svg.py` 跨平台自动抠白底加贴纸边 | 自动生成 15 张 256×256 SVG + 动效帧 |
| **4. `skin.json` + 热区 + 校验** | 从 `skins/_template/skin.json` 复制配置，浏览器 `preview/` 校准 15 个热区 | `python3 tools/validate_skin.py <skin-id>`（Windows 用 `python`）必须 **0 errors** |
| **5. 一键构建 + 双端即用** | 运行 `build_all.py`（Win / Mac 均可），检查验收图并安装试用 | 产出 `dist/verification/<skin-id>_sheet15.png`、`dist/windows/<皮肤名>-Windows指针包.zip` 及可导入 macOS `CursorSkin.app` 的 `skins/<skin-id>/` |

### 第一轮发给豆包 / ChatGPT / Gemini 的最短提示

```text
请先阅读本仓库的 README.md、docs/MAKE_SKIN_WITH_DEEPSEEK.md 和 skins/_template/skin.json。

我的角色设定：【角色名 + 3 个外形特征 + 性格 + 主色偏好】。
制作路线：默认走「插画贴纸路线」（生成纯 #FFFFFF 白底、无地面阴影的 Q 版图，支持 2x2 四宫格批量出图，后续用 tools/slice_sheet.py 或 tools/build_chibi_svg.py 自动切图抠白底加贴纸边）。
我的电脑系统：【Windows 10/11 或 macOS】。

现在只执行 Phase 1：输出 3–4 个视觉锚点、3–4 色色板、15 态动作创意表和风险清单。
不要生成图片或代码。输出后停下来等我确认。
```

完整版 Kickoff Prompt、批次 Prompt、校验报错自修复 Prompt 都在手册第 4 节。

---

## 构建与校验

### 环境要求（Windows & macOS 均零第三方依赖）

- **Windows 10 / 11**：Python 3.9+ + 系统预装的 Microsoft Edge（或 Chrome / Brave），**无需 Mac、无需 `pip install`**；以下命令在 Windows 上把 `python3` 换成 `python` 即可。
- **macOS 14+**：Python 3.9+ + Xcode Command Line Tools（`clang`，默认走极速进程内 `CoreSVG`；若无 `clang` 也会自动回退到 Chrome/Edge）。
- **Linux**：Python 3.9+ + Chromium / Chrome / Edge。

### 命令速查

| 目的 | 命令（Windows 将 `python3` 换为 `python`） |
|---|---|
| **四宫格/九宫格 AI 图一键切图+抠白底+封装 SVG** | `python3 tools/slice_sheet.py raw.png --grid 2x2 --out-dir skins/<id>/svg --names 01_arrow,02_ibeam,03_hand,04_wait` |
| **单张白底 AI 图抠图+加贴纸边+封装 SVG** | `python3 tools/build_chibi_svg.py raw/01_arrow.png skins/<id>/svg/01_arrow.svg` |
| 校验单个皮肤 | `python3 tools/validate_skin.py <skin-id>` |
| 校验全部皮肤（自动跳过 `_template`） | `python3 tools/validate_skin.py --all` |
| 校验任意目录 | `python3 tools/validate_skin.py --path <dir>` |
| 一键构建全部皮肤（Win 自动出 Windows 包，Mac 出双端） | `python3 tools/build_all.py --all` |
| 一键构建单个皮肤 | `python3 tools/build_all.py <skin-id>` |
| 只生成 15 态验收图 | `python3 tools/verify_sheet.py <skin-id>`（或 `--all`） |
| 只打包 Windows 指针包 | `python3 tools/build_pack.py <skin-id>`（或 `--all`） |
| 只构建统一 macOS App（仅 macOS 需要） | `python3 tools/build_mac_app.py` |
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
│   ├── validate_skin.py                    # 皮肤合规校验器（跨平台）
│   ├── slice_sheet.py                      # 2×2 / 3×3 网格图一键切图 + 抠白底 + 封装 SVG（跨平台）
│   ├── build_chibi_svg.py                  # 单张白底插画抠图 + 贴纸边 → SVG（跨平台）
│   ├── browser_worker.py                   # Windows / Linux 零依赖无头 Edge/Chrome 渲染与抠图引擎
│   ├── tool_utils.py                       # 跨平台后端自动路由
│   ├── build_all.py                        # 一键构建（Win 自动出 Windows 包，Mac 出双端）
│   ├── verify_sheet.py                     # 15 态验收图（跨平台）
│   ├── build_pack.py                       # Windows 指针包（跨平台）
│   ├── build_mac_app.py                    # 统一 macOS App（macOS 专用）
│   ├── svg2png.m                           # macOS CoreSVG 极速渲染器源码
│   └── cutout_sticker.m                    # macOS 原生贴纸抠图源码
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

### 创建和打包皮肤一定要用 macOS 吗？

**不需要！Windows 10 / 11 和 macOS 都可以完整制作、抠图、校验并打包。** Windows 上只需安装 Python 3.9+，脚本会自动调用系统预装的 Microsoft Edge（或 Chrome）完成网格切图、抠白底加贴纸边、生成 5×3 验收图和打包 `Windows指针包.zip`（零 `pip install` 依赖）。唯一只在 macOS 上跑的是重新编译 `CursorSkin.app`，但 Windows 上生成的 `skins/<skin-id>/` 文件夹本身就可以直接导入现成的 macOS `CursorSkin.app` 使用。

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
