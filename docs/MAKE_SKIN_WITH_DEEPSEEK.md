# 用 AI（豆包 / ChatGPT / Gemini / DeepSeek）从零制作 15 态跨平台指针皮肤

> 本手册面向 **没有任何现成指针素材** 的普通用户与 AI 会话（**Windows 10/11 与 macOS 均可从头到尾独立完成，零第三方依赖**）：你只需要一个原创角色设定（或一张自己有权使用的角色图），就可以用**单个支持生图的多模态模型（推荐豆包 / ChatGPT / Gemini）**一站式完成设计、生图、一键切图抠白底加贴纸边、校验与双端打包。
>
> 全程不需要购买成品指针包，也不需要拥有 Mac。仓库里的 `tools/`、`mac-app/`、`preview/`、`showcase/` 已经提供了跨平台引擎；你只需要专注“角色 + 15 个动作 + 一份 `skin.json`”。

---

## 目录

1. [两条创作路线](#1-两条创作路线)
2. [开工前 10 分钟](#2-开工前-10-分钟)
3. [强制五阶段工作流](#3-强制五阶段工作流)
4. [可直接复制的 DeepSeek 提示词](#4-可直接复制的-deepseek-提示词)
5. [15 态可用性与热区权威表](#5-15-态可用性与热区权威表)
6. [37 个 macOS `macIds` 权威映射](#6-37-个-macos-macids-权威映射)
7. [`skin.json` 字段参考](#7-skinjson-字段参考)
8. [CoreSVG 与跨平台避坑清单](#8-coresvg-与跨平台避坑清单)
9. [常见问题排查](#9-常见问题排查)
10. [最终交付清单](#10-最终交付清单)

---

## 1. 两条创作路线（强烈推荐路线 B）

同一个角色可以用两种方式变成指针。**如果你使用的是豆包、ChatGPT、Gemini 等支持生图的多模态模型，请直接选择「路线 B · AI 生图插画贴纸」**；纯文本模型盲写复杂人物 SVG 容易走形，仅建议用路线 A 做极简几何/像素图标。

| 维度 | 路线 B · AI 生图插画贴纸（**默认首选**） | 路线 A · 纯矢量 SVG（极简备选） |
|---|---|---|
| 参考皮肤 | `skins/xiao-zhui/`（小追） | `skins/fang-black-cat/`（尖牙黑猫） |
| 画风 | Q 版插画、商业贴纸、细线稿 + 柔光，颜值稳定 | 扁平、图标化、极简几何/像素轮廓 |
| 生产方式 | AI 直接生纯白底单图或 `2×2` 四宫格图，再用 `slice_sheet.py` / `build_chibi_svg.py` 一键切图抠白底加贴纸边 | 手写 `<path>` / `<use>` 代码 |
| 适用模型 | **豆包 / ChatGPT / Gemini（单模型一站式）** | 仅适合极简图形（不推荐纯文本模型盲写复杂人物） |
| 平台支持 | **Windows & macOS 零依赖通用** | **Windows & macOS 零依赖通用** |
| 关键工具 | `tools/slice_sheet.py`、`tools/build_chibi_svg.py` | 手写 SVG |

### 1.1 路线 A：纯矢量 SVG

DeepSeek 直接输出符合 CoreSVG 规范的 256×256 SVG。核心是“**贴纸双层轮廓 + 顶层精细图形**”：

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <defs>
    <!-- 只允许扁平图元：path / ellipse / circle / rect。严禁在内部再嵌套 <use>！ -->
    <g id="silhouette">
      <path d="..."/>
      <ellipse .../>
    </g>
  </defs>

  <!-- 外层精致描边 -->
  <use href="#silhouette" fill="#D8D2C6" stroke="#D8D2C6"
       stroke-width="16" stroke-linejoin="round" stroke-linecap="round"/>
  <!-- 中层贴纸缓冲边 -->
  <use href="#silhouette" fill="#FFFDF8" stroke="#FFFDF8"
       stroke-width="13.5" stroke-linejoin="round" stroke-linecap="round"/>

  <!-- 顶层：角色本体、五官、道具、独立工字杠 -->
  <path .../>
</svg>
```

路线 A 的要点：

- 所有主图统一 `viewBox="0 0 256 256"`；
- 主体坐标控制在 `[18, 238]`，给外圈描边留 ≥16px；
- 道具外描边约 `6.0–6.8px`，细节 `3.8–4.4px`，内部结构线 `2.0–2.5px`；
- 速度线、强调楔形、`02_ibeam` 的工字杠放在贴纸轮廓**外面**；
- 深色肢体互相叠压时，用 `2.0–2.5px` 浅色弧线勾出结构；
- 优先用 Bézier 曲线画耳朵、尾巴、发梢，避免生硬三角形。

### 1.2 路线 B：插画贴纸

先得到“**纯白背景、完整全身、无地面阴影**”的角色图，再用工具做白底镂空 + 贴纸光环，最后封装成 SVG。

#### 第一步：准备角色图

每张图建议满足：

- 纯白或近白背景（`#FFFFFF` 附近），不要渐变背景、不要场景、不要投影；
- 角色完整入画，耳朵/头发/尾巴/道具不要贴边或被裁切；
- 与指针语义匹配的动作清晰，缩小后仍能看懂；
- 15 态使用同一套线稿粗细、同一套配色、同一套五官比例；
- 输出至少 `1024×1024`，最终打包尺寸建议 `512px`；
- 只使用自己绘制、自己拍摄或有明确授权的素材。

#### 第二步：跨平台一键切图 + 抠白底 + 贴纸光环（Windows & macOS 通用）

仓库内置了两套零依赖跨平台工具（macOS 自动走原生 `cutout_sticker`，Windows/Linux 自动调用系统预装的 Edge/Chrome Canvas 引擎，无需 `pip install`）：

- **批量四宫格 / 九宫格一键切图封装**（推荐：4 张 `2×2` 四宫格即可集齐全部 15 态！）：

```bash
python3 tools/slice_sheet.py \
  "skins/my-cursor-skin/raw/batch1.png" \
  --grid 2x2 \
  --out-dir "skins/my-cursor-skin/svg" \
  --names 01_arrow,02_ibeam,03_hand,04_wait \
  --rim-hex BDD6EE
```

- **单张白底图抠图封装**：

```bash
python3 tools/build_chibi_svg.py \
  "skins/my-cursor-skin/raw/01_arrow.png" \
  "skins/my-cursor-skin/svg/01_arrow.svg" \
  --box 16,16,224,224 \
  --white-r 9.5 \
  --rim-r 12.2 \
  --rim-hex BDD6EE \
  --thresh 236
```

参数说明：

| 参数 | 默认值 | 作用 |
|---|---|---|
| `--box x,y,w,h` | `16,16,224,224` | 角色图在 256 画布中的放置区域；四周留白防裁边 |
| `--white-r` | `9.5` | 内层白色贴纸缓冲半径 |
| `--rim-r` | `12.2` | 外层贴纸描边半径 |
| `--rim-hex` | `BDD6EE` | 贴纸外圈颜色，建议取自角色 `ink` 或 `cream` 的浅色变体 |
| `--thresh` | `236` | 近白判定阈值；背景不干净时适当降低，误删浅色角色时提高 |
| `--seed x,y` | 无 | 额外洪水填充种子（0–1 归一化坐标），可重复传入，用于清理被角色包围的白洞 |

需要给某张图叠加独立矢量元素（例如 `02_ibeam` 的工字杠）时，在 Python 中调用：

```python
from tools.build_chibi_svg import pack_cursor_svg

pack_cursor_svg(
    "skins/my-cursor-skin/raw/02_ibeam.png",
    "skins/my-cursor-skin/svg/02_ibeam.svg",
    box="16,16,224,224",
    white_r=9.5,
    rim_r=12.2,
    rim_hex="BDD6EE",
    overlay_after='<path d="..." fill="#2B2B2B"/>',  # 工字杠必须在贴纸轮廓之外
)
```

路线 B 的注意点：

- 贴纸光环不能把工字杠包进去，否则文字被挡；
- 位图必须内嵌为 `data:image/png;base64,...`，不要引用外部文件；
- 15 张图总大小可能达到数 MB，构建前先确认 `CursorSkin.app` 体积可接受；
- 不要用带版权风险的明星、品牌、影视角色；使用自己的原创角色或已授权素材。

---

## 2. 开工前 10 分钟

### 2.1 环境要求（Windows 10/11 与 macOS 均可完整制作与打包）

- **Windows 10 / 11**：Python 3.9+ + 系统预装的 Microsoft Edge（或 Chrome / Brave），**零 `pip install` 依赖、无需 Mac**；终端命令把 `python3` 替换为 `python` 即可完整完成切图抠图、校验、5×3 验收图和 `Windows指针包.zip` 打包（生成的 `skins/<skin-id>/` 目录也能直接导入 macOS `CursorSkin.app`）。
- **macOS 14+**：Python 3.9+ + Xcode Command Line Tools（`clang`，默认走极速进程内 `CoreSVG`；若无 `clang` 自动回退到 Chrome/Edge），并可额外重编统一 `CursorSkin.app`。
- **Linux**：Python 3.9+ + Chromium / Chrome / Edge。
- 如需手动指定渲染后端，可设置环境变量 `CURSORSKIN_RENDERER=browser` 或 `CURSORSKIN_BROWSER=<浏览器路径>`。

### 2.2 先确认基线可运行

在仓库根目录：

```bash
python3 tools/validate_skin.py --all
python3 -m http.server 8765
```

浏览器打开：

```text
http://127.0.0.1:8765/preview/?skin=fang-black-cat
http://127.0.0.1:8765/preview/?skin=xiao-zhui
```

能正常看到 15 态与动效，再开始做自己的皮肤。

### 2.3 复制模板

```bash
cp -R skins/_template "skins/my-cursor-skin"
```

把 `skins/my-cursor-skin/skin.json` 的 `"id"` 改成 `"my-cursor-skin"`，或把文件夹改成你想要的 ID。

复制后可以把新目录里的模板 `README.md` 改写成你自己的皮肤说明，`svg/.gitkeep` 可保留也可删除；构建只读取 `skin.json` 与 `svg/` 下的 SVG。

**ID 规则**：`^[a-z0-9]+(?:-[a-z0-9]+)*$`，全小写、数字、单个连字符，且必须与文件夹同名。

`skins/_template/` 以 `_` 开头，`python3 tools/validate_skin.py --all`、`python3 tools/build_all.py --all` 和 `CursorSkin.app` 都会自动跳过它。所以你复制出来的新目录不会被模板干扰。

### 2.4 目标目录

最终至少包含：

```text
skins/my-cursor-skin/
├── skin.json
└── svg/
    ├── 01_arrow.svg
    ├── 02_ibeam.svg
    ├── 03_hand.svg
    ├── 04_wait.svg
    ├── 04_wait_f1.svg ... 04_wait_f4.svg
    ├── 05_no.svg
    ├── 06_size_we.svg
    ├── 07_size_ns.svg
    ├── 08_size_all.svg
    ├── 09_size_nwse.svg
    ├── 10_size_nesw.svg
    ├── 11_crosshair.svg
    ├── 12_pen.svg
    ├── 13_help.svg
    ├── 14_app_starting.svg
    ├── 14_app_starting_f1.svg ... 14_app_starting_f4.svg
    └── 15_up_arrow.svg
```

模板默认只带 `04_wait` 与 `14_app_starting` 两组动效，共 **23 张 SVG**。如果你给 `01_arrow` 或 `03_hand` 也加 4 帧动效，再各加 4 张，并把 `winFile` 改成 `.ani`。

---

## 3. 强制五阶段工作流

> **铁律**：五个阶段必须按顺序执行，每一阶段都有明确闸门。任何“直接开画 15 张”“先打包再补校验”的做法都会导致返工。

| 阶段 | 产出 | 通过条件 |
|---|---|---|
| Phase 1 | 角色 DNA、色板、15 态创意表 | **用户明确确认**，否则停止 |
| Phase 2 | `01_arrow`、`02_ibeam`、`06_size_we` | 512px 与 40/48px 双底检查通过 |
| Phase 3 | 剩余 12 态 + 4 帧动效 | 三批逐批视觉自检通过 |
| Phase 4 | `skin.json` + 热区 + 校验 | `validate_skin.py` 为 0 errors |
| Phase 5 | 双端产物 + 视觉 QA | 验收图、App、Windows 包全部通过 |

### Phase 1：角色 DNA 与 15 态创意提案（确认闸门）

本阶段**不写任何 SVG**。DeepSeek 只做设计提案，用户确认后才允许进入下一阶段。

#### 3.1.1 提炼 3–4 个视觉锚点

锚点不是“颜色好看”，而是**缩小到 32–40px 仍能认出是谁**的识别特征。每个锚点写清：

- 必须保留的形状/位置/方向；
- 允许随动作变化的范围；
- 在哪些状态下最容易画坏。

可用维度：

- **轮廓锚点**：耳朵、角、尾巴、发型、帽子、翅膀；
- **面部锚点**：眼型、瞳色、眉毛、腮红、标志表情；
- **符号锚点**：额头图案、胸口徽章、围巾、耳机、发饰；
- **动作锚点**：习惯性托腮、抱臂、翘尾巴、头顶小动物。

#### 3.1.2 制定 3–4 色克制色板

一套皮肤的主色不超过 3–4 个，背景色从浅色主色派生。避免纯 `#000000`、纯 `#FFFFFF`、霓虹撞色与复杂渐变。

| 键 | 角色 | 建议 |
|---|---|---|
| `ink` | 最深描边/主墨色 | 带一点色相的深色，如 `#2B2B2B`、`#252221` |
| `accent` | 唯一高饱和强调色 | 用于禁止牌、箭头、重点道具；全皮肤只用一个主强调色 |
| `cream` | 浅色主体/次强调 | 带暖调或冷调的浅色，避免死白 |
| `stickerBg` | 贴纸内层缓冲白边 | 近白但带一点底色，如 `#FFFDF8` |
| `canvasBg` | 验收图/展示页画布 | 由 `cream` 派生的更浅色 |
| `cardBg` | App/预览卡片 | 由 `canvasBg` 派生，略带灰度 |

同时给出：

- `paletteLabels`：4 组 `["标签", "#HEX"]`，用于预览台色卡；
- 明确“浅色桌面 / 深色桌面”下的边缘策略：外层描边颜色、缓冲边宽度、深色叠深色的勾线颜色。

#### 3.1.3 输出《15 态动作创意规划表》

DeepSeek 必须逐状态填写下表，不能只写“画一个可爱的猫”：

| # | 状态 | 动作（4–6 字） | 道具 | 前后遮挡 | 表情 | 热区 | 可用性检查 |
|---|---|---|---|---|---|---|---|
| 01 | 正常选择 | 例：咬住箭头 | 左上大箭头 | 箭头尖端在前，角色在右后方 | 半眯眼 | 箭头左上尖端 | 尖端与左缘无遮挡 |
| 02 | 文字输入 | 例：侧卧让字 | 独立工字杠 | 工字杠在贴纸外，角色在右 | 安静 | 工字杠中心 | 与角色留 ≥8px 空隙 |
| 03 | 链接选择 | 例：举起肉垫 | 无/强调短线 | 爪尖最上 | 期待 | 爪尖顶部 | 顶部 3 枚短线不遮指尖 |
| … | … | … | … | … | … | … | … |

15 行的完整可用性约束见 [第 5 节](#5-15-态可用性与热区权威表)。DeepSeek 的提案必须逐条对照，不能遗漏 `02_ibeam`、`08_size_all`、`11_crosshair` 这几条硬规则。

#### 3.1.4 风险清单

要求 DeepSeek 额外指出 2–3 个最可能翻车的点，例如：

- 工字杠太粗/太近，挡住文字；
- 四向箭头被角色挡住一个尖端；
- 斜向拉伸的远侧肢体层级错误；
- 深色角色在深色桌面上糊成一团；
- 贴纸外框在 256 画布边缘被裁切。

#### 3.1.5 确认闸门

把角色 DNA、色板、15 态表、风险清单一起发给用户，然后**停下来**。

只有用户明确回复“确认 / 可以 / 继续 / 就按这个做”，才进入 Phase 2。用户提出修改时，只改提案，不画图。

### Phase 2：核心 3 态校准

只制作三个状态，用来锁定整套皮肤的比例、线条和遮挡语言：

1. `01_arrow.svg`：确立角色与箭头的比例、主互动梗、贴纸描边粗细；
2. `02_ibeam.svg`：确立“给字让路”的独立工字杠与空隙；
3. `06_size_we.svg`：确立双手/双爪抓握道具的前后层级与对称透视。

#### 3.2.1 三种尺寸都要看

```bash
mkdir -p dist/qa

# 512px：看结构、耳朵/头发走向、遮挡层级
./tools/svg2png skins/my-cursor-skin/svg/01_arrow.svg dist/qa/01_arrow_512.png 512

# 40px / 48px：看真实桌面可读性
./tools/svg2png skins/my-cursor-skin/svg/01_arrow.svg dist/qa/01_arrow_40.png 40
./tools/svg2png skins/my-cursor-skin/svg/01_arrow.svg dist/qa/01_arrow_48.png 48
```

如果 `tools/svg2png` 尚不存在，先手动编译：

```bash
clang -O2 -fobjc-arc -framework Cocoa tools/svg2png.m -o tools/svg2png
```

需要同时看浅色/深色底时，把下面内容保存为 `dist/qa/jobs.json`：

```json
[
  {"svg": "skins/my-cursor-skin/svg/01_arrow.svg", "out": "dist/qa/01_arrow_512_light.png", "size": 512, "bg": "FAF8F2"},
  {"svg": "skins/my-cursor-skin/svg/01_arrow.svg", "out": "dist/qa/01_arrow_512_dark.png",  "size": 512, "bg": "1B1B1F"},
  {"svg": "skins/my-cursor-skin/svg/01_arrow.svg", "out": "dist/qa/01_arrow_40_dark.png",  "size": 40,  "bg": "1B1B1F"}
]
```

```bash
./tools/svg2png dist/qa/jobs.json
```

#### 3.2.2 校准检查项

- 耳朵/角的生长角度是否自然，缩小后是否还认得出；
- 角色与箭头的比例是否协调，箭头是否被角色压得太小；
- 贴纸外框是否四周均匀，没有被 256 画布裁切；
- 主描边是否过粗（≥8.5px 会显笨重）或过细（32px 下会糊）；
- `02_ibeam` 工字杠是否完全独立、上下留白、深色编辑器下仍可见；
- `06_size_we` 左右箭头尖端是否完整露出，双爪/双手是否同轴；
- 深色叠深色处是否有浅色结构线，避免糊成一团。

**只有这三张在 512px 与 40/48px 双底都通过，才允许画剩余 12 态。**

### Phase 3：分批完成剩余 12 态 + 4 帧动效

按三批推进，每批完成立刻渲染检查：

- **Batch A**：`03_hand`、`04_wait`、`05_no`
- **Batch B**：`07_size_ns`、`08_size_all`、`09_size_nwse`、`10_size_nesw`
- **Batch C**：`11_crosshair`、`12_pen`、`13_help`、`14_app_starting`、`15_up_arrow`

#### 3.3.1 每批的验收动作

1. 生成该批 SVG；
2. 渲染 512px 与 40/48px；
3. 对照 Phase 1 的 15 态表和视觉锚点逐只检查；
4. 确认统一线宽、统一配色、统一贴纸边；
5. 通过后再进入下一批；不要“全画完再一起看”。

#### 3.3.2 4 帧动效

默认做两组：

- `04_wait_f1.svg` ~ `04_wait_f4.svg`（建议 `frameDurationMs: 160`）
- `14_app_starting_f1.svg` ~ `14_app_starting_f4.svg`（建议 `220`）

可选：

- `01_arrow` 4 帧（建议 `260`）
- `03_hand` 4 帧（建议 `180`）

**零漂移规则**：

- 以定稿主图为唯一底座，复制出 4 帧后只修改道具、指针、表情、局部高光；
- 角色外轮廓、耳朵、身体重心、贴纸外框在 4 帧中必须完全重合；
- 不要逐帧重新居中或重新缩放；
- F4 → F1 必须能无缝循环；
- 动效只做“轻微呼吸/转动/闪烁”，不要大幅位移，避免桌面干扰；
- `frames` 数组必须列全 4 帧，`winFile` 改为 `.ani`，`frameDurationMs > 0`。

#### 3.3.3 动效自检

- 在预览台中观察完整循环，确认无跳帧；
- 逐帧对比角色底座，确认 0 像素漂移；
- 在 32px 下确认动效仍然可读，不会变成闪烁噪点；
- 若某一帧道具超出安全区，缩小道具而不是裁画布。

### Phase 4：`skin.json`、热区标定与自动校验

#### 3.4.1 从模板开始

复制 `skins/_template/skin.json`，保持 15 个 `cursors` 条目完整。逐项修改：

- `id`：与文件夹同名；
- `name`、`subtitle`、`tagline`、`version`；
- `palette` 六键与 `paletteLabels`；
- 每个状态的 `caption`、`hotspot`、`winFile`；
- 动效的 `frames`、`frameDurationMs`；
- `macIds` 保持模板中的 37 个权威映射，不要随意删除。

字段的完整说明见 [第 7 节](#7-skinjson-字段参考)。

#### 3.4.2 热区坐标

- 坐标系固定为 `256×256`，左上角 `(0,0)`，右下角 `(255,255)`；
- `hotspot` 必须在 `0..255` 范围内；
- 热区是“点击生效点”，不是图案中心：
  - `01_arrow`：箭头最左上尖端；
  - `03_hand`：举起的指尖顶部；
  - `12_pen`：笔尖最左下角；
  - `15_up_arrow`：朝上箭头最顶端；
  - `02_ibeam`：工字杠正中心；
  - 双向箭头、十字箭头、准星、禁止牌：语义道具几何中心。

#### 3.4.3 校验

```bash
python3 -m json.tool skins/my-cursor-skin/skin.json >/dev/null
python3 tools/validate_skin.py my-cursor-skin
```

必须修到 **0 errors**。常见错误与修复：

| 报错方向 | 根因 | 修复 |
|---|---|---|
| `id` 不匹配 | JSON `id` 与文件夹名不同 | 改成完全一致 |
| 缺少 SVG | `file`/`frames` 指向不存在的文件 | 补齐 `svg/` 文件或修正字段 |
| `viewBox` 错误 | 不是 `0 0 256 256` | 统一画布 |
| 动效缺帧 | `frames` 少于 2 或文件缺失 | 补 4 帧并核对命名 |
| `winFile` 扩展名错误 | 动效不是 `.ani`，静态不是 `.cur` | 按规则改后缀 |
| `macId` 重复 | 两个状态用了同一个系统槽位 | 删除重复项，保持 37 个权威映射 |
| 槽位缺失/重复 | 15 个 `winSlot` 不完整 | 对照模板补齐 |
| 热区越界 | 超出 `0..255` | 改回安全区坐标 |

校验器可通过 `--path` 检查任意目录：

```bash
python3 tools/validate_skin.py --path skins/my-cursor-skin
```

#### 3.4.4 预览台实寸测试

```bash
python3 -m http.server 8765
```

打开：

```text
http://127.0.0.1:8765/preview/?skin=my-cursor-skin
```

逐项检查：

- 开启热区准星，确认 15 个光标点击点精准；
- 在 `32 / 40 / 48 / 56px` 下分别感受真实手感；
- 切换浅色 / 纯白 / 深色背景，检查边缘与对比度；
- 在文字区域、文件夹、窗口边缘、链接上实际悬停；
- 确认 `02_ibeam` 不挡字、`11_crosshair` 中心透空、`08_size_all` 四个尖端都可见。

### Phase 5：一键跨平台构建与视觉 QA

#### 3.5.1 一键构建

前置条件：Phase 4 校验 0 errors。

```bash
python3 tools/build_all.py my-cursor-skin
```

它会依次执行：

1. 校验 `my-cursor-skin`；
2. 生成 15 态验收图；
3. 打包 Windows 指针包；
4. 重建统一 macOS `CursorSkin.app`。

构建全部皮肤：

```bash
python3 tools/build_all.py --all
```

#### 3.5.2 检查验收图

打开：

```text
dist/verification/my-cursor-skin_sheet15.png
```

逐项检查：

- 15 态画风是否统一；
- 五官、耳朵、发梢、尾巴是否走形；
- 道具遮挡层级是否正确；
- 四向/斜向箭头尖端是否完整；
- 贴纸外框是否被裁切；
- 整体留白是否均匀。

#### 3.5.3 检查 macOS App

打开 `dist/macos/CursorSkin.app`（显示名 `CursorSkin 指针皮肤中心`）：

- 左侧列表应出现 `my-cursor-skin`（如果重新构建过 App）；
- 也可以点击 `+ 导入皮肤文件夹…`，直接选择 `skins/my-cursor-skin/`（必须包含 `skin.json` 与 `svg/`）；
- 点击「启用皮肤」，确认全系统生效；
- 拖动 `28pt–64pt` 滑块，确认实时无损缩放；
- 测试 `32 / 40 / 48 / 56` 预设；
- 勾选「开机自动保持此皮肤」，确认 LaunchAgent 生效；
- 点击「还原默认皮肤」，确认恢复为 macOS 系统默认指针。

> 如果 App 没有被 Gatekeeper 放行：右键点击 `CursorSkin.app` →「打开」。
>
> 如果启用后部分系统窗口仍显示原生黑箭头：保持「系统设置 → 辅助功能 → 显示 → 指针」的大小与颜色为默认。

#### 3.5.4 检查 Windows 包

产物：

```text
dist/windows/我的指针皮肤-Windows指针包/
dist/windows/我的指针皮肤-Windows指针包.zip
```

应包含：

- 15 个 `.cur`/`.ani` 文件，多分辨率 `32/48/64/96px`；
- UTF-16LE 的 `Install.inf`（Windows 10/11 右键安装）；
- `安装与Win7手动替换教程.txt`。

Windows 10 / 11 测试：

1. 解压 ZIP；
2. 右键 `Install.inf` →「安装」（Win11 先「显示更多选项」→「安装」）；
3. `Win + R` → `main.cpl` →「指针」→ 选择方案 →「应用」；
4. 在「设置 → 辅助功能 → 鼠标指针和触控」拖动大小，确认多档位图清晰。

Windows 7 测试：

1. 把 15 个 `.cur/.ani` 复制到 `C:\Windows\Cursors\<皮肤名>\`；
2. 控制面板 → 鼠标 → 指针；
3. 逐个「浏览」选择对应文件；
4. 「另存为」保存方案 →「应用」。

#### 3.5.5 检查展示页

```text
http://127.0.0.1:8765/showcase/?skin=my-cursor-skin
```

确认 8 张 3:4 展示图能正常读取该皮肤的 `showcase` 文案；如果某些字段留空，页面会回退到通用文案。

#### 3.5.6 最终验收

- [ ] 15 个标准状态齐全；
- [ ] 37 个 `macIds` 与模板一致；
- [ ] 所有动效 4 帧、零漂移、循环无跳帧；
- [ ] 热区在 32/40/48/56px 下全部准确；
- [ ] 浅色/纯白/深色桌面均清晰；
- [ ] `validate_skin.py` 0 errors；
- [ ] `build_all.py` 成功；
- [ ] `dist/verification/<skin-id>_sheet15.png` 通过；
- [ ] macOS App 启用、调大小、导入、还原通过；
- [ ] Windows 10/11 右键安装通过；
- [ ] Windows 7 手动替换流程通过；
- [ ] 没有私有路径、个人信息或未授权素材。

---

## 4. 可直接复制的 DeepSeek 提示词

### 4.1 第一轮 Kickoff Prompt

把下面整段发给 DeepSeek，替换 `【】` 中的内容。若已附角色图，注明“参考图已附”。

```text
你是我的「15 态跨平台鼠标指针皮肤」设计与工程搭档。请先完整阅读当前仓库里的：
- README.md
- docs/MAKE_SKIN_WITH_DEEPSEEK.md
- skins/_template/skin.json
- 参考皮肤：skins/fang-black-cat/（纯矢量路线）、skins/xiao-zhui/（插画贴纸路线）

【我的角色】
- 角色名 / 皮肤 ID：______
- 一句话设定：______
- 3 个外形特征：______
- 性格与动作习惯：______
- 参考图：已附 / 没有（仅文字设定）
- 绝对不能改的视觉锚点：______
- 主色偏好（可留空）：______
- 制作路线：A 纯矢量 SVG / B 插画贴纸（二选一）
- 目标平台：macOS + Windows

【本轮只执行 Phase 1，不要写任何 SVG】
请输出：
1. 3–4 个缩小到 32–40px 仍可辨识的角色视觉锚点，并说明每个锚点最容易被画坏的地方；
2. 一套 3–4 色克制色板，给出 ink / accent / cream / stickerBg / canvasBg / cardBg 的十六进制值，并说明浅色与深色桌面下的边缘策略；
3. 完整的《15 态动作创意规划表》，每行包含：状态、4–6 字动作、道具、前后遮挡、表情、热区、可用性检查；
4. 2–3 个最可能翻车的风险点。

输出后停下来等我确认。未经我明确回复「确认」，不得进入 Phase 2，不得绘制或生成任何 SVG。
```

### 4.2 Phase 2 启动 Prompt

```text
Phase 1 已确认。现在只执行 Phase 2：核心 3 态校准。

请严格按已确认的角色 DNA、色板和 15 态表，制作：
1. skins/my-cursor-skin/svg/01_arrow.svg
2. skins/my-cursor-skin/svg/02_ibeam.svg
3. skins/my-cursor-skin/svg/06_size_we.svg

要求：
- 全部 viewBox="0 0 256 256"；
- 主体在 [18,238] 安全区内；
- 贴纸轮廓用 #silhouette + 两层 <use>，且 #silhouette 内不得嵌套 <use>；
- 02_ibeam 的工字杠必须在贴纸轮廓之外，与角色留出明显空隙；
- 06_size_we 左右箭头尖端必须完整露出；
- 不要做其他 12 态，不要写 skin.json。

完成后请：
- 分别渲染 512px 与 40px/48px；
- 报告三张图在浅色/深色底下的可读性；
- 指出仍不确定、需要我确认的细节。
```

### 4.3 批次绘制 Prompt

```text
Phase 2 已通过。现在执行 Phase 3 的 Batch A，只做：
- 03_hand
- 04_wait
- 05_no

沿用已确认的角色 DNA、色板、线宽和贴纸语言。
04_wait 需要 4 帧零漂移动效：04_wait_f1..f4，frameDurationMs=160。
其余两态先做静态主图。

完成后：
1. 逐张渲染 512px 与 40px；
2. 对照 15 态表检查热区语义与遮挡；
3. 报告本批的统一性与风险；
4. 等我确认后再进入 Batch B。
```

### 4.4 校验报错后的自修复 Prompt

把 `validate_skin.py` 的完整输出粘进去：

````text
我运行了：

python3 tools/validate_skin.py my-cursor-skin

输出如下：

```text
【粘贴完整输出】
```

请按以下要求修复：
1. 逐条列出每个 error 的根因，不要只说“已修复”；
2. 只修改 skins/my-cursor-skin/ 下的文件，不要动 tools/、mac-app/、其他皮肤；
3. 不得删除 15 个标准状态、不得删减 37 个 macIds、不得改 winSlot；
4. 修完重新运行 python3 tools/validate_skin.py my-cursor-skin，直到 0 errors；
5. 最终输出：错误清单 → 修复动作 → 最终校验结果。
````

### 4.5 视觉自检 Prompt

```text
请以“验收员”而不是“作者”的视角审查这 3 张图：
- dist/qa/01_arrow_512.png
- dist/qa/02_ibeam_512.png
- dist/qa/06_size_we_512.png

按以下顺序逐项打分并给出修改建议：
1. 32–40px 缩小后角色是否还认得出？3–4 个视觉锚点是否都在？
2. 浅色/深色背景下外轮廓是否清晰？有没有糊边或脏边？
3. 02_ibeam 的工字杠是否独立、是否挡字？
4. 06_size_we 左右箭头尖端是否完整？双爪是否同轴？
5. 贴纸外框是否均匀、是否被画布裁切？
6. 线宽是否统一？有没有明显粗细跳变？
7. 有没有与已确认色板不一致的颜色？

不要笼统说“好看/可爱”，必须指出具体坐标、比例或图层问题。
```

### 4.6 使用提示词的原则

- **一次只推进一个阶段**，不要把“设计 + 画 15 张 + 打包”塞进一轮；
- 每轮都要求 DeepSeek **先复述已确认的锚点/色板/规则**，防止上下文漂移；
- 每次修改都要求输出“改了什么、为什么、如何验证”；
- 不要让 DeepSeek 自行删减 `macIds`、`winSlot` 或 15 态数量；
- 校验器输出是唯一可信的完成标准，不以“看起来可以”代替 0 errors。

---

## 5. 15 态可用性与热区权威表

> 指针首先是高频生产力工具，其次才是装饰。任何“可爱但挡字/挡点击”的设计都必须重做。

| # | 文件 / `winSlot` | 必须保留的功能锚点 | 热区 | 构图与可用性铁律 | 常见失败 |
|---|---|---|---|---|---|
| 01 | `01_arrow` / `Arrow` | 左上指向大箭头 | 箭头最左上尖端 | 角色依附在箭头右侧/后侧，不得遮挡左上尖端和左侧点击缘；箭头比例要一眼可辨 | 角色压住尖端；箭头被缩得太小 |
| 02 | `02_ibeam` / `IBeam` | 左侧独立竖直工字杠 `I` | 工字杠正中心 | **给字让路**：工字杠独立于贴纸轮廓之外，与角色留出明显空隙；工字杠加极淡浅色边，兼顾深色编辑器 | 工字杠被包进贴纸；太粗/太近挡字 |
| 03 | `03_hand` / `Hand` | 高举的爪/手/指向部位 | 举起指尖顶部 | 指向明确；顶部可加 3 枚粗楔形强调短线，但不得遮住指尖 | 指尖不够突出；强调线糊成一团 |
| 04 | `04_wait` / `Wait` | 圆钟/加载/等待道具（4 帧） | 道具圆心 | 角色可环抱、蜷身或趴在道具上；动效轻微、不刺眼、零漂移 | 动效幅度过大；角色逐帧漂移 |
| 05 | `05_no` / `No` | 鲜明强调色禁止牌 `⊘` + 斜杠 | 禁止牌圆心 | 禁止圆环占比要大；角色从顶部探头/趴沿，不得遮挡斜杠语义 | 圆环太小；角色挡住斜杠 |
| 06 | `06_size_we` / `SizeWE` | 水平双向箭头 `↔` | 双向箭正中心 | 角色趴/挂在箭杆上方；左右箭头尖端完全露出 | 左/右尖端被身体挡住 |
| 07 | `07_size_ns` / `SizeNS` | 竖直双向箭头 `↕` | 双向箭正中心 | 角色修长贴靠箭杆一侧；上下尖端完全露出；可做“一手绕后、一手抱前”的层次 | 角色挡住上/下尖端 |
| 08 | `08_size_all` / `SizeAll` | 四向十字箭头 `✥` | 十字中心 | **四向箭置前**；上下左右 4 个箭头尖端必须全部清晰可辨；角色在后方环抱 | 任意一个尖端被遮挡 |
| 09 | `09_size_nwse` / `SizeNWSE` | 左上↔右下斜向箭 `↖↘` | 斜箭正中心 | 角色骑跨/攀附斜杆；远侧肢体从杆下探出时层级正确 | 远侧肢体穿模；斜杆被截断 |
| 10 | `10_size_nesw` / `SizeNESW` | 左下↔右上斜向箭 `↙↗` | 斜箭正中心 | 可基于 09 镜像微调；左右对称美观，不得裁边 | 镜像后五官/符号方向错乱 |
| 11 | `11_crosshair` / `Crosshair` | 中空十字准星圆环 | 准星圆心 | **中心必须留空透视**，不要用实心色块糊死；角色在后方扶圈瞄准 | 中心被角色或实心填充堵住 |
| 12 | `12_pen` / `NWPen` | 左下指向铅笔/画笔 | 笔尖最左下角 | 笔尖轮廓锐利清晰；角色从右上方抱笔/扶笔/啃笔 | 笔尖被角色挡住；笔尖不锐利 |
| 13 | `13_help` / `Help` | 左下紧凑箭头 + 右上醒目 `?` | 左下箭头尖端 | 左下箭头保持点击精度；右上 `?` 清楚可读；角色可抬头/托腮 | `?` 太小；左下箭头被角色遮挡 |
| 14 | `14_app_starting` / `AppStarting` | 左侧大箭头 + 右侧沙漏/等待物（4 帧） | 左侧箭头尖端 | 左箭头右沙漏分工明确；保留日常点击精度；沙漏动效轻微 | 沙漏抢占箭头位置；动效过亮 |
| 15 | `15_up_arrow` / `UpArrow` | 顶部朝上粗箭头 `↑` | 上箭头最顶端 | 角色在正下方仰头/托举；箭头尖端上方留足呼吸感 | 顶部被裁切；箭头不够粗 |

### 5.1 通用可用性规则

1. **功能锚点优先**：先保证箭头尖端、工字杠、准星、双向箭尖端，再考虑角色构图。
2. **32px 可读性**：所有关键结构在 32px 下仍能分辨；细节不能依赖 1px 线。
3. **浅深双底**：外描边 + 贴纸缓冲边要保证浅色和深色桌面上都不糊。
4. **不要挡住点击区**：角色不能覆盖热区尖端周围 2–3px 的关键区域。
5. **动效克制**：等待/后台运行类动效只做轻微循环，不产生大幅位移或闪烁。
6. **同一角色**：15 态的五官比例、配色、线宽、贴纸边必须一致，不能像 15 个不同角色。
7. **方向锁死**：角色额头的符号、发缝、单眼 Wink 等有方向性的锚点，镜像动作时不得左右颠倒。

---

## 6. 37 个 macOS `macIds` 权威映射

macOS 的光标槽位既有 `com.apple.coregraphics.*` 旧别名，也有 `com.apple.cursor.N` 上下文槽位。**必须同时覆盖新旧别名**，否则新版 macOS 可能回落到系统原生黑箭头。

以下映射与内置皮肤 `skins/xiao-zhui/skin.json` 完全一致，也是 `skins/_template/skin.json` 的预置值。合计 **37 个**。

| # | 状态 | 数量 | 权威 `macIds` |
|---|---|---|---|
| 01 | `01_arrow` | 2 | `com.apple.coregraphics.ArrowS`<br>`com.apple.coregraphics.Arrow` |
| 02 | `02_ibeam` | 4 | `com.apple.coregraphics.IBeamS`<br>`com.apple.coregraphics.IBeam`<br>`com.apple.coregraphics.IBeamXOR`<br>`com.apple.cursor.26` |
| 03 | `03_hand` | 1 | `com.apple.cursor.13` |
| 04 | `04_wait` | 1 | `com.apple.coregraphics.Wait` |
| 05 | `05_no` | 2 | `com.apple.cursor.3`<br>`com.apple.cursor.25` |
| 06 | `06_size_we` | 6 | `com.apple.cursor.17`<br>`com.apple.cursor.18`<br>`com.apple.cursor.19`<br>`com.apple.cursor.27`<br>`com.apple.cursor.28`<br>`com.apple.cursor.38` |
| 07 | `07_size_ns` | 6 | `com.apple.cursor.21`<br>`com.apple.cursor.22`<br>`com.apple.cursor.23`<br>`com.apple.cursor.31`<br>`com.apple.cursor.32`<br>`com.apple.cursor.36` |
| 08 | `08_size_all` | 3 | `com.apple.coregraphics.Move`<br>`com.apple.cursor.11`<br>`com.apple.cursor.39` |
| 09 | `09_size_nwse` | 3 | `com.apple.cursor.33`<br>`com.apple.cursor.34`<br>`com.apple.cursor.35` |
| 10 | `10_size_nesw` | 3 | `com.apple.cursor.29`<br>`com.apple.cursor.30`<br>`com.apple.cursor.37` |
| 11 | `11_crosshair` | 2 | `com.apple.cursor.20`<br>`com.apple.cursor.7` |
| 12 | `12_pen` | 0 | 无（macOS 没有稳定公开的笔形系统槽位，保持空数组） |
| 13 | `13_help` | 1 | `com.apple.cursor.40` |
| 14 | `14_app_starting` | 1 | `com.apple.cursor.4` |
| 15 | `15_up_arrow` | 2 | `com.apple.cursor.24`<br>`com.apple.coregraphics.ArrowCtx` |

### 6.1 易错点

- `09_size_nwse` 是 **33 / 34 / 35**，不是 37；
- `10_size_nesw` 是 **29 / 30 / 37**，不是 33/34/35；
- `05_no` 同时映射 **3 / 25**；
- `11_crosshair` 同时映射 **20 / 7**；
- `08_size_all` 是 **Move / 11 / 39**；
- `15_up_arrow` 是 **24 / ArrowCtx**，不要漏掉 `ArrowCtx`；
- `12_pen` 的 `macIds` 为空是预期行为；
- 同一个 `macId` 不能出现在两个状态中，校验器会报错。

### 6.2 为什么需要这么多别名

- 不同 macOS 版本对 `coregraphics.*` 与 `cursor.N` 的解析优先级不同；
- 同一语义在不同 App（浏览器、编辑器、设计软件）里可能请求不同上下文槽位；
- 漏注册某个别名时，系统会静默回落到原生黑箭头，用户会以为“皮肤没生效”。

**不要为了“看起来简洁”而删减映射。** 37 个是经过实机验证的最小完整集合。

---

## 7. `skin.json` 字段参考

### 7.1 顶层结构

```json
{
  "id": "my-cursor-skin",
  "name": "我的指针皮肤",
  "subtitle": "角色锚点 · 主色 · 标志动作",
  "tagline": "把你的角色放进每一次点击",
  "version": "1.0.0",
  "palette": {
    "ink": "#2B2B2B",
    "accent": "#4F8EF7",
    "cream": "#F7F3EA",
    "stickerBg": "#FFFDF8",
    "canvasBg": "#FAF8F2",
    "cardBg": "#EFEAE0"
  },
  "paletteLabels": [
    ["主墨色", "#2B2B2B"],
    ["主题强调", "#4F8EF7"],
    ["奶白缓冲", "#F7F3EA"],
    ["画布底色", "#FAF8F2"]
  ],
  "showcase": {},
  "defaultLogicalSize": 40,
  "cursors": []
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 皮肤唯一 ID，必须与 `skins/<id>/` 文件夹同名 |
| `name` | 是 | 显示名，用于 Windows 包名与 App 列表 |
| `subtitle` | 是 | 角色特征摘要 |
| `tagline` | 是 | 封面标语 |
| `version` | 是 | 语义化版本，如 `1.0.0` |
| `palette` | 是 | 六键颜色对象 |
| `paletteLabels` | 建议 | 预览台色卡 |
| `showcase` | 建议 | 8 图展示页文案 |
| `defaultLogicalSize` | 是 | 默认逻辑尺寸，`28..64` |
| `cursors` | 是 | 正好 15 项 |

### 7.2 `palette` 六键

| 键 | 用途 | 约束 |
|---|---|---|
| `ink` | 主描边/最深色 | 避免纯黑，带一点色相 |
| `accent` | 唯一高饱和强调色 | 全皮肤统一 |
| `cream` | 浅色主体/次强调 | 避免纯白 |
| `stickerBg` | 贴纸内层缓冲边 | 近白、带底色 |
| `canvasBg` | 验收图画布 | 由 `cream` 派生 |
| `cardBg` | App/预览卡片 | 与 `canvasBg` 有区分 |

### 7.3 `cursors[]` 条目

```json
{
  "id": "wait",
  "file": "04_wait",
  "label": "忙碌等待",
  "caption": "等待道具",
  "hotspot": [128, 128],
  "winSlot": "Wait",
  "winFile": "04_wait.ani",
  "frames": ["04_wait_f1", "04_wait_f2", "04_wait_f3", "04_wait_f4"],
  "frameDurationMs": 160,
  "macIds": ["com.apple.coregraphics.Wait"]
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 15 个固定状态 ID 之一 |
| `file` | 是 | `svg/` 下主文件名，不含 `.svg` |
| `label` | 是 | 中文状态名 |
| `caption` | 是 | 4–6 字动作文案 |
| `hotspot` | 是 | `[x, y]`，`0..255` |
| `winSlot` | 是 | Windows 标准槽位 |
| `winFile` | 是 | 静态 `.cur`，动效 `.ani` |
| `frames` | 动效必填 | 4 帧文件名数组 |
| `frameDurationMs` | 动效必填 | 每帧毫秒数，`>0` |
| `macIds` | 是 | macOS 槽位数组，保持 37 个权威映射 |

### 7.4 15 个固定 `id` 与 `winSlot`

| `id` | `file` | `winSlot` | 默认 `winFile` |
|---|---|---|---|
| `arrow` | `01_arrow` | `Arrow` | `01_arrow.cur` |
| `ibeam` | `02_ibeam` | `IBeam` | `02_ibeam.cur` |
| `hand` | `03_hand` | `Hand` | `03_hand.cur` |
| `wait` | `04_wait` | `Wait` | `04_wait.ani` |
| `no` | `05_no` | `No` | `05_no.cur` |
| `size_we` | `06_size_we` | `SizeWE` | `06_size_we.cur` |
| `size_ns` | `07_size_ns` | `SizeNS` | `07_size_ns.cur` |
| `size_all` | `08_size_all` | `SizeAll` | `08_size_all.cur` |
| `size_nwse` | `09_size_nwse` | `SizeNWSE` | `09_size_nwse.cur` |
| `size_nesw` | `10_size_nesw` | `SizeNESW` | `10_size_nesw.cur` |
| `crosshair` | `11_crosshair` | `Crosshair` | `11_crosshair.cur` |
| `pen` | `12_pen` | `NWPen` | `12_pen.cur` |
| `help` | `13_help` | `Help` | `13_help.cur` |
| `app_starting` | `14_app_starting` | `AppStarting` | `14_app_starting.ani` |
| `up_arrow` | `15_up_arrow` | `UpArrow` | `15_up_arrow.cur` |

### 7.5 动效字段

- `frames` 至少 2 帧，推荐 4 帧；
- 每个帧文件必须存在于 `svg/`；
- `winFile` 必须以 `.ani` 结尾；
- `frameDurationMs > 0`；
- Windows `.ani` 的帧间隔由构建脚本换算，不需要手写 jiffies；
- macOS App 按 `frameDurationMs` 播放，不要在 SVG 里写 SMIL/CSS 动画。

### 7.6 `showcase` 字段

`showcase` 用于 8 图展示页文案，常用键：

- `slide2Title`、`slide2Cap1`、`slide2Cap2`、`slide2Cap3`、`slide2Cap4`
- `slide4Title`、`slide4Sub`、`slide4Foot`
- `slide5Title`、`slide5Cap`
- `slide6Title`、`slide6Cap`
- `slide7Title`、`slide7Cap`

缺失时页面会回退到通用文案，不影响构建。

---

## 8. CoreSVG 与跨平台避坑清单

### 8.1 SVG / CoreSVG

- [ ] **`#silhouette` 内绝不嵌套 `<use>`**。CoreSVG 不会展开嵌套 `<use>`，会导致整层贴纸轮廓消失。
- [ ] 统一 `viewBox="0 0 256 256"`，建议同时写 `width="256" height="256"`。
- [ ] 主体控制在 `[18, 238]` 安全区，四周至少 16px 缓冲。
- [ ] 不用复杂滤镜（`feGaussianBlur`、`feMorphology` 等）、不用外链图片、不用 SMIL/CSS 动画。
- [ ] `<text>` 尽量转成路径，避免 CoreSVG 字体缺失导致文字不显示。
- [ ] 贴纸双层轮廓用 `<use href="#silhouette">` + 粗描边实现，不要用滤镜膨胀。
- [ ] 强调短线、独立工字杠、分离道具放在贴纸轮廓外。
- [ ] 深色叠深色处用 2.0–2.5px 浅色弧线勾结构。
- [ ] 避免纯黑 `#000000` / 纯白 `#FFFFFF` 大面积填充，使用带色相的 `ink` / `cream`。
- [ ] 同一 SVG 内不要复用重复 `id`；验收图会做前缀重写，但独立渲染时重复 ID 仍可能出问题。
- [ ] 位图路线必须内嵌 `data:image/png;base64,...`，不要引用外部文件。
- [ ] 文件命名使用小写 ASCII + 下划线 + 数字，避免空格与中文文件名。

### 8.2 Windows 打包

- [ ] `Install.inf` 必须 **UTF-16LE + BOM + CRLF**，不要用 UTF-8 另存，否则中文方案名乱码。
- [ ] `.cur` 使用 32-bit BGRA DIB + 1-bit AND mask，兼容 Windows 7/10/11。
- [ ] 每个 `.cur` 内置 `32/48/64/96px` 多分辨率，适配 100%–200% DPI 与系统指针放大。
- [ ] `.ani` 使用 RIFF `ACON`/`anih`，4 帧，帧间隔由 `frameDurationMs` 换算。
- [ ] 动效状态的 `winFile` 必须是 `.ani`；静态状态必须是 `.cur`。
- [ ] 15 个槽位文件必须全部存在，缺一个都会导致方案不完整。
- [ ] ZIP 解压后保持目录结构，不要直接在压缩包内右键安装。
- [ ] Win7 使用 `安装与Win7手动替换教程.txt` 手动替换，并复制到 `C:\Windows\Cursors\<皮肤名>\`。
- [ ] 热区按 256 坐标系归一化后映射到各分辨率，构建脚本会处理；仍应在预览台实寸校准。

### 8.3 macOS App

- [ ] 统一 App 输出为 `dist/macos/CursorSkin.app` 与 `dist/macos/CursorSkin-macOS.zip`。
- [ ] 显示名为 `CursorSkin 指针皮肤中心`。
- [ ] 内置皮肤从 `Contents/Resources/skins/` 读取，`_` 开头目录自动跳过。
- [ ] 导入皮肤必须同时包含 `skin.json` 与 `svg/`，且引用的 SVG 全部存在。
- [ ] 导入的皮肤放在用户级 `imported-skins/<skin-id>/`，不会改写仓库内置皮肤。
- [ ] 尺寸滑块范围 `28pt–64pt`，支持 `32/40/48/56` 预设。
- [ ] 「启用皮肤」全局生效；「还原默认皮肤」可一键恢复 macOS 默认指针。
- [ ] 勾选「开机自动保持此皮肤」会写入用户级 LaunchAgent。
- [ ] 首次打开如被 Gatekeeper 拦截：右键 →「打开」。
- [ ] 如果部分系统窗口仍显示原生黑箭头：保持「系统设置 → 辅助功能 → 显示 → 指针」的大小与颜色为默认。
- [ ] 恢复功能依赖会话快照；测试前先记录启用前状态，异常时重新打开 App 执行还原。

### 8.4 小尺寸与视觉

- [ ] 在 32px 下检查：箭头尖端、工字杠、准星、四向箭头是否仍可辨。
- [ ] 在 40/48px 下检查：角色五官、耳朵、发梢是否糊成一团。
- [ ] 浅色 / 纯白 / 深色三种背景都要检查边缘。
- [ ] 不要用 1px 细线做关键结构，缩小后必然消失。
- [ ] 贴纸外框四边留白均匀，不能被 256 画布裁平。
- [ ] 15 态整体放在一张 5×3 验收图上，检查画风统一性。
- [ ] 动效逐帧对比底座，确认零漂移。

### 8.5 版权与开源合规

- [ ] 只使用自己绘制、自己拍摄或有明确授权的角色/素材。
- [ ] 不使用真实明星肖像、品牌吉祥物、影视/游戏角色。
- [ ] 不把未授权的商业字体转成路径后分发。
- [ ] 在皮肤 README 或发布页注明素材来源与许可。
- [ ] 仓库代码使用 MIT License；角色素材的许可由作者单独说明。

---

## 9. 常见问题排查

### Q1：`validate_skin.py` 报 `id` 与文件夹不匹配

把 `skin.json` 的 `"id"` 改成 `skins/` 下文件夹名，或把文件夹改成 `id`。两者必须完全一致。

### Q2：报缺少 SVG，但我明明放了图

检查：

- 文件是否在 `skins/<id>/svg/` 下；
- 文件名是否与 `file`/`frames` 完全一致（大小写敏感）；
- 是否误放了 `.SVG` 大写后缀；
- 是否把 `file` 写成了带 `.svg` 的完整文件名（字段要求不带后缀）。

### Q3：贴纸外框在 PNG / App 里消失

几乎都是 `#silhouette` 内嵌套了 `<use>`。把轮廓层改成纯 `path/ellipse/circle/rect`。

### Q4：32px 下指针糊成一团

- 加大主体与关键道具的比例；
- 减少细节线；
- 加粗外轮廓与贴纸缓冲边；
- 把五官简化为 2–3 个大色块；
- 不要在 32px 下依赖 1px 线。

### Q5：`02_ibeam` 挡字

工字杠必须在贴纸轮廓外，并与角色留出明显空隙。工字杠本身加极淡浅色边，保证深色编辑器可见。不要把工字杠和角色合并成一个贴纸。

### Q6：`11_crosshair` 中心被堵住

准星中心必须透空。角色只能扶圈，不能填充圆心。用 `fill="none"` 的圆环 + 十字线，不要用实心圆。

### Q7：`08_size_all` 有一个箭头尖端被角色挡住

四向箭必须置前，角色在后方环抱。把角色整体后移/缩小，或把四向箭单独放到最上层。

### Q8：Windows 方案名乱码

`Install.inf` 必须是 UTF-16LE 带 BOM + CRLF。不要用编辑器另存为 UTF-8。构建脚本已处理，手动修改时尤其注意。

### Q9：Windows 右键 `Install.inf` 没有“安装”

- 确认解压到本地文件夹，不要在 ZIP 预览里操作；
- Win11 先点「显示更多选项」→「安装」；
- 仍不行时使用 `安装与Win7手动替换教程.txt` 手动替换。

### Q10：macOS 启用后部分 App 还是黑箭头

- 确认 37 个 `macIds` 完整；
- 确认「系统设置 → 辅助功能 → 显示 → 指针」的大小/颜色为默认；
- 某些 App 会缓存光标，切换皮肤后重启该 App；
- 仍不行时还原后重新启用。

### Q11：`CursorSkin.app` 列表里没有我的皮肤

- 内置皮肤需要重新运行 `python3 tools/build_all.py <skin-id>` 或 `python3 tools/build_mac_app.py` 才会打进 App；
- 也可以直接用 `+ 导入皮肤文件夹…` 选择 `skins/<skin-id>/`；
- 确认目录里有 `skin.json` 与 `svg/`，且 `validate_skin.py` 0 errors；
- `_template` 这类 `_` 开头目录会被自动跳过。

### Q12：动效循环时角色抖动/漂移

- 4 帧必须基于同一底座，只动道具/局部；
- 不要逐帧重新居中或缩放；
- 检查 F4 → F1 是否有位置跳变；
- 检查每帧安全区是否一致。

### Q13：Windows 或 macOS 构建时报渲染器 / 浏览器 / `clang` 错误

- **Windows / Linux**：确认本机已安装 Microsoft Edge、Chrome 或 Chromium；若安装在非默认目录，设置环境变量 `CURSORSKIN_BROWSER="C:\path\to\msedge.exe"` 后重跑。
- **macOS**：安装 Xcode Command Line Tools（`xcode-select --install`），或设置 `CURSORSKIN_RENDERER=browser` 使用 Chrome/Edge 渲染。

### Q14：想加第 3 组/第 4 组动效

可以。给 `01_arrow` 或 `03_hand` 补 4 帧，设置 `frames` 与 `frameDurationMs`，把 `winFile` 改成 `.ani`。重新校验、重新构建即可。注意 App 与预览台都会按 `frameDurationMs` 播放。

### Q15：模板本身校验失败，是不是坏了

不是。`skins/_template/` 故意不带 SVG，且以 `_` 开头，`--all`、构建脚本和 App 都会跳过它。复制成 `skins/<id>/` 并补齐 SVG 后再校验。

---

## 10. 最终交付清单

### 10.1 文件

- [ ] `skins/<skin-id>/skin.json` 合法、字段完整；
- [ ] `skins/<skin-id>/svg/` 下 15 个主 SVG 齐全；
- [ ] 如做动效，4 帧文件齐全且命名正确；
- [ ] 没有把 `raw/`、模型草图、参考图或私人物料提交进 Git；
- [ ] 皮肤 README / 发布页注明素材来源与许可。

### 10.2 校验

```bash
python3 -m json.tool skins/<skin-id>/skin.json >/dev/null
python3 tools/validate_skin.py <skin-id>
```

结果必须为 **0 errors**。

### 10.3 构建

```bash
python3 tools/build_all.py <skin-id>
```

确认产物：

- `dist/verification/<skin-id>_sheet15.png`
- `dist/windows/<皮肤名>-Windows指针包/`
- `dist/windows/<皮肤名>-Windows指针包.zip`
- `dist/macos/CursorSkin.app`
- `dist/macos/CursorSkin-macOS.zip`

### 10.4 实机验收

- [ ] macOS：App 识别皮肤、启用、调大小、还原、导入、LaunchAgent；
- [ ] Windows 10/11：右键 `Install.inf` 安装、方案切换、大小调节；
- [ ] Windows 7：手动替换 15 个文件；
- [ ] 浅色 / 纯白 / 深色桌面；
- [ ] 32 / 40 / 48 / 56px；
- [ ] 文字输入、链接悬停、窗口边缘拖拽、文件夹选择；
- [ ] 动效循环无跳帧、零漂移。

### 10.5 发布

- [ ] 更新 `README.md` 的内置皮肤列表（如果希望它成为官方示例）；
- [ ] 提交清晰 commit，说明新增皮肤 ID 与验证结果；
- [ ] 不执行 `git push`，除非维护者明确要求；
- [ ] 在发布页写清 macOS 与 Windows 的安装方式、已知限制与素材许可。

---

**祝你的角色顺利住进每一次点击。**
