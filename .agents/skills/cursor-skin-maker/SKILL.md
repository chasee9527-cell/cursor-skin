---
name: cursor-skin-maker
description: Design, generate, validate, and package a 15-state macOS + Windows cursor skin from a character idea using a single multimodal AI (Doubao, ChatGPT, Gemini) or DeepSeek, on either Windows or macOS. Use for cursor skin creation, sprite sheet slicing, white-background die-cut sticker packaging, hotspot calibration, animation frames, or build QA.
---

# Cursor Skin Maker

把任意原创角色变成一套 **15 态、Windows + macOS 双端均可完整制作与使用** 的鼠标指针皮肤。

## 何时使用

- 用户想在 **Windows 或 macOS** 上从零设计并打包一套 15 态鼠标指针皮肤；
- 用户用单个支持生图的多模态 AI（豆包、ChatGPT、Gemini）直接生图 + 切图抠白底加贴纸边 + 打包；
- 用户有一张角色图/一段角色设定，想做成 `.cur/.ani` + `Install.inf` + macOS 可导入皮肤包；
- 用户要修改 `skins/<skin-id>/`、校准热区、补动效或排错。

## 硬性规则

1. **一次只服务一个皮肤**：目标目录固定为 `skins/<skin-id>/`，ID 必须匹配 `^[a-z0-9]+(?:-[a-z0-9]+)*$` 且与文件夹同名。
2. **先提案后绘制**：Phase 1 输出角色 DNA、色板、15 态创意表后，必须停下来等待用户明确确认。未确认不得写任何 SVG。
3. **不要改引擎**：除非用户明确要求，否则不要改 `mac-app/`、`tools/`、`preview/`、`showcase/`，也不要改其他皮肤。
4. **模板优先**：从 `skins/_template/` 复制骨架；`_template` 会被 `--all`、构建脚本和 App 自动跳过。
5. **校验闸门**：`python3 tools/validate_skin.py <skin-id>` 必须 **0 errors**，之后才允许 `python3 tools/build_all.py <skin-id>`。
6. **双端都是一等公民**：每个状态都要同时产出 Windows 槽位与 macOS `macIds`，不能只做一端。
7. **零隐私**：不要写入私有路径、机器名、真实人名、聊天记录或未授权的商业素材。
8. **不执行 `git push`**，除非用户明确要求。

## 五阶段工作流（严格顺序）

### Phase 1 · 角色 DNA 与 15 态创意提案（确认闸门）

先读：

- `README.md`
- `docs/MAKE_SKIN_WITH_DEEPSEEK.md`
- `skins/_template/skin.json`
- `skins/fang-black-cat/skin.json`（纯矢量参考）
- `skins/xiao-zhui/skin.json`（插画贴纸参考）

产出：

1. **3–4 个视觉锚点**：缩小到 `32–40px` 仍能认出角色的特征，例如轮廓、耳朵/尾巴、面部符号、标志配饰。每个锚点写清“必须保留什么 / 允许怎么变形”。
2. **3–4 色克制色板**：给出 `ink`、`accent`、`cream`、`stickerBg`、`canvasBg`、`cardBg` 的 HEX。避免纯 `#000000` / `#FFFFFF`，避免高饱和杂色与复杂渐变。
3. **15 态创意表**：逐状态写出：
   - 4–6 字动作文案；
   - 道具形态；
   - 角色/道具的前后遮挡；
   - 表情；
   - 热区语义（点击尖端、工字杠中心、箭杆中心等）；
   - 可用性铁律如何满足。
4. **风险清单**：列出最容易被画坏的 2–3 处，例如细长工字杠、四向箭头尖端、斜向拉伸的远侧肢体。

输出后 **停止**，明确请求用户确认。用户未回复“确认/可以/继续”之前，不得进入 Phase 2。

### Phase 2 · 核心 3 态定调

只画三个状态：

- `01_arrow`：确立角色与箭头的比例、主互动梗、贴纸描边粗细；
- `02_ibeam`：确立独立工字杠与角色的“给字让路”空隙；
- `06_size_we`：确立双手/双爪抓握道具的前后层级与对称透视。

每张都要在以下条件检查后才继续：

- `512px` 大图：结构、耳朵/头发走向、遮挡层级、描边粗细；
- `40px` 与 `48px` 实寸图：浅色底 + 深色底都清晰；
- `02_ibeam` 必须把工字杠放在角色贴纸轮廓之外，并留出明显空隙；
- 热区落在语义尖端/中心，不靠“图案中心”猜。

### Phase 3 · 分批完成剩余 12 态 + 4 帧动效

按三批推进，每批完成立刻渲染检查，不要一次画完再返工：

- **Batch A**：`03_hand`、`04_wait`、`05_no`
- **Batch B**：`07_size_ns`、`08_size_all`、`09_size_nwse`、`10_size_nesw`
- **Batch C**：`11_crosshair`、`12_pen`、`13_help`、`14_app_starting`、`15_up_arrow`

动效要求：

- 默认做 `04_wait` 与 `14_app_starting` 两组 4 帧；
- 可选给 `01_arrow`、`03_hand` 加 4 帧；
- 命名固定为 `<file>_f1.svg` ~ `<file>_f4.svg`；
- **零漂移**：以定稿主图为底座，只动道具/指针/局部表情；角色外轮廓与锚点位置不得逐帧位移；
- `frameDurationMs` 建议：`04_wait` 160、`14_app_starting` 220、可选 `03_hand` 180、可选 `01_arrow` 260；
- 动效状态的 `winFile` 必须改成 `.ani`，`frames` 必须列全 4 帧。

### Phase 4 · `skin.json`、热区与自动校验

1. 从 `skins/_template/skin.json` 复制并修改，保持 15 个标准状态完整。
2. 设置：
   - `id` = 文件夹名；
   - `name` / `subtitle` / `tagline` / `version`；
   - 6 个 `palette` 键与 `paletteLabels`；
   - 每个状态的 `caption`、`hotspot`、`winFile`、`macIds`；
   - 动效的 `frames` 与 `frameDurationMs`。
3. 热区坐标系为 `256×256`，左上角 `(0,0)`，取值 `0`–`255`。
4. 启动预览：

   ```bash
   python3 -m http.server 8765
   ```

   打开 `http://127.0.0.1:8765/preview/?skin=<skin-id>`，在 `32/40/48/56px`、浅色/纯白/深色背景下逐项检查点击尖端、文字让路、准星中空、四向箭头尖端。

5. 运行校验：

   ```bash
   python3 tools/validate_skin.py <skin-id>
   ```

   必须修到 **0 errors**。常见错误：ID 与文件夹不一致、缺 SVG、`viewBox` 不是 `0 0 256 256`、动效缺帧、`winFile` 扩展名错误、`macId` 重复。

### Phase 5 · 一键构建与视觉 QA

前置条件：Phase 4 校验 0 errors。

```bash
python3 tools/build_all.py <skin-id>
```

检查：

- `dist/verification/<skin-id>_sheet15.png`：15 态整体统一、无裁边、道具遮挡正确；
- `dist/macos/CursorSkin.app` 与 `dist/macos/CursorSkin-macOS.zip`：统一皮肤中心；
- `dist/windows/<皮肤名>-Windows指针包/` 与同名 `.zip`：15 个 `.cur/.ani`、UTF-16LE `Install.inf`、`安装与Win7手动替换教程.txt`；
- 可选：`http://127.0.0.1:8765/showcase/?skin=<skin-id>` 检查 8 图展示页。

交付前在 macOS 与 Windows 两端都实际验证：切换、调大小、启用、还原、Windows 10/11 右键安装、Windows 7 手动替换。

## 两条创作路线（优先路线 B）

### 路线 B · AI 生图插画贴纸（**默认首选，强烈推荐单模型一站式**，参考 `xiao-zhui`）

适合：所有可爱角色、Q 版人物/萌宠、商业贴纸质感。**支持生图的多模态模型（豆包 / ChatGPT / Gemini）应默认选择此路线**，不要手写复杂人物 SVG。

1. 生成 **纯 `#FFFFFF` 白底、完整全身、无地面阴影** 的高清角色图（支持单张，或按 `2×2` 四宫格 / `3×3` 九宫格批量出图以保持画风统一）；
2. **批量四宫格一键切图 + 抠白底 + 加贴纸边封装 SVG**（Windows / macOS 通用，零第三方依赖）：

   ```bash
   python3 tools/slice_sheet.py raw/batch1.png --grid 2x2 --out-dir skins/<skin-id>/svg --names 01_arrow,02_ibeam,03_hand,04_wait
   ```

3. **单张白底图抠图 + 贴纸边封装 SVG**（Windows / macOS 通用）：

   ```bash
   python3 tools/build_chibi_svg.py \
     skins/<skin-id>/raw/01_arrow.png \
     skins/<skin-id>/svg/01_arrow.svg \
     --box 16,16,224,224 \
     --white-r 9.5 \
     --rim-r 12.2 \
     --rim-hex BDD6EE \
     --thresh 236
   ```

4. `02_ibeam` 的工字杠建议用独立矢量图形放在贴纸之外；需要叠加时，在 Python 中调用 `pack_cursor_svg(..., overlay_before=..., overlay_after=...)`，不要把工字杠塞进角色贴纸里。`11_crosshair` 中心圆可用 `--seed 0.5,0.65` 精准镂空。

### 路线 A · 纯矢量 SVG（备选，仅适合极简几何/像素/符号角色，参考 `fang-black-cat`）

> 警告：纯文本模型盲写复杂 Q 版人物 SVG 极易走形，复杂角色请务必走路线 B！

- 直接写 256×256 SVG；
- 双层 `<use href="#silhouette">` 做贴纸缓冲边；
- `#silhouette` 只放 `path/ellipse/circle/rect` 等扁平图元；
- 主体在 `[18, 238]` 安全区内；
- 描边建议：道具外轮廓 6.0–6.8px，细节 3.8–4.4px，内部结构 2.0–2.5px。

## 15 态可用性速查

| # | 文件 | 热区锚点 | 不可违反的规则 |
|---|---|---|---|
| 01 | `01_arrow` | 箭头最左上尖端 | 尖端与左侧点击缘不可被角色遮挡 |
| 02 | `02_ibeam` | 工字杠正中心 | 工字杠独立于贴纸外，给文字让路；深色编辑器也要有浅边 |
| 03 | `03_hand` | 举起指尖顶部 | 指向明确，顶部可加 3 枚强调短线 |
| 04 | `04_wait` | 等待道具圆心 | 4 帧轻微循环，不刺眼、不漂移 |
| 05 | `05_no` | 禁止牌圆心 | 圆环占比大，斜杠语义不可遮挡 |
| 06 | `06_size_we` | 双向箭正中心 | 左右箭头尖端完全露出 |
| 07 | `07_size_ns` | 双向箭正中心 | 角色贴靠箭杆一侧，上下尖端清晰 |
| 08 | `08_size_all` | 十字中心 | **上下左右 4 个箭头尖端全部可辨**，角色在后方 |
| 09 | `09_size_nwse` | 斜箭正中心 | 远侧肢体从杆下探出时层级正确 |
| 10 | `10_size_nesw` | 斜箭正中心 | 可基于 09 镜像，但不得裁边 |
| 11 | `11_crosshair` | 准星圆心 | **中心必须透空**，不能用实心糊死 |
| 12 | `12_pen` | 笔尖最左下角 | 笔尖锐利，角色从右上方抱笔 |
| 13 | `13_help` | 左下箭头尖端 | 左下紧凑箭头 + 右上醒目 `?` |
| 14 | `14_app_starting` | 左侧箭头尖端 | 左箭头右沙漏分工明确，4 帧 |
| 15 | `15_up_arrow` | 上箭头最顶端 | 顶部留呼吸感，角色在下方托举 |

## 目录与 JSON 约定

```text
skins/<skin-id>/
├── skin.json
├── svg/
│   ├── 01_arrow.svg ... 15_up_arrow.svg
│   └── <动效>_f1.svg ... _f4.svg
└── raw/                 # 可选，原始插画；已被 .gitignore 排除
```

- 顶层必填：`id`、`name`、`subtitle`、`tagline`、`version`、`palette`、`defaultLogicalSize`、`cursors`。
- 建议同时提供：`paletteLabels`、`showcase`。
- `palette` 必含：`ink`、`accent`、`cream`、`stickerBg`、`canvasBg`、`cardBg`。
- `defaultLogicalSize` 合法范围 `28`–`64`。
- `cursors` 必须正好 15 项，`winSlot` 必须正好覆盖 15 个标准槽位，不得重复。

## macOS 37 槽位（权威映射）

保持 `skins/_template/skin.json` 中的映射不变：

| 状态 | 数量 | macIds |
|---|---|---|
| `01_arrow` | 2 | `ArrowS`, `Arrow` |
| `02_ibeam` | 4 | `IBeamS`, `IBeam`, `IBeamXOR`, `cursor.26` |
| `03_hand` | 1 | `cursor.13` |
| `04_wait` | 1 | `coregraphics.Wait` |
| `05_no` | 2 | `cursor.3`, `cursor.25` |
| `06_size_we` | 6 | `cursor.17/18/19/27/28/38` |
| `07_size_ns` | 6 | `cursor.21/22/23/31/32/36` |
| `08_size_all` | 3 | `coregraphics.Move`, `cursor.11`, `cursor.39` |
| `09_size_nwse` | 3 | `cursor.33/34/35` |
| `10_size_nesw` | 3 | `cursor.29/30/37` |
| `11_crosshair` | 2 | `cursor.20`, `cursor.7` |
| `12_pen` | 0 | 无（macOS 无稳定公开笔形槽位） |
| `13_help` | 1 | `cursor.40` |
| `14_app_starting` | 1 | `cursor.4` |
| `15_up_arrow` | 2 | `cursor.24`, `coregraphics.ArrowCtx` |

合计 37 个。不要把同一个 `macId` 分配给两个状态。

## CoreSVG 与跨平台检查清单

- [ ] `viewBox="0 0 256 256"`，建议加 `width="256" height="256"`；
- [ ] 主体在 `[18, 238]` 安全区内，贴纸外框不被裁切；
- [ ] `#silhouette` 内没有嵌套 `<use>`（CoreSVG 会整层忽略）；
- [ ] 不用复杂滤镜、`feMorphology`、外链图片、SMIL/CSS 动画；
- [ ] `<text>` 尽量转路径，避免字体缺失；
- [ ] 强调短线/独立道具放在贴纸轮廓外；
- [ ] 深色叠深色处用 2.0–2.5px 浅色弧线勾结构；
- [ ] Windows `Install.inf` 必须 UTF-16LE 带 BOM + `\r\n`，不要另存为 UTF-8；
- [ ] `.cur` 多分辨率 `32/48/64/96`，`.ani` 4 帧、帧间隔正确；
- [ ] macOS 提示用户保持“系统设置 → 辅助功能 → 显示 → 指针”为默认大小/颜色；
- [ ] 首次打开 `.app` 若被 Gatekeeper 拦截，右键 → 打开；
- [ ] 还原功能依赖会话快照，测试时先记录启用前状态。

## 校验与构建命令（Windows & macOS 通用，Windows 将 `python3` 换为 `python`）

```bash
# 1. JSON 语法
python3 -m json.tool skins/<skin-id>/skin.json >/dev/null

# 2. 单皮肤校验，必须 0 errors
python3 tools/validate_skin.py <skin-id>

# 3. 一键构建（Windows 自动出 5x3 验收图 + Windows 指针包；macOS 额外重编 CursorSkin.app）
python3 tools/build_all.py <skin-id>

# 4. 本地预览
python3 -m http.server 8765
# http://127.0.0.1:8765/preview/?skin=<skin-id>
# http://127.0.0.1:8765/showcase/?skin=<skin-id>
```

> 说明：Windows 10/11 无需 macOS，也不需要 `pip install`，脚本会自动使用系统预装的 Microsoft Edge（或 Chrome）完成切图抠图、渲染验收图和打包 `.cur/.ani` + UTF-16LE `Install.inf`。产出的 `skins/<skin-id>/` 文件夹同时可直接导入 macOS `CursorSkin.app`。

辅助命令：

```bash
python3 tools/validate_skin.py --all
python3 tools/validate_skin.py --path <dir>
python3 tools/verify_sheet.py <skin-id>
python3 tools/build_pack.py <skin-id>
python3 tools/build_mac_app.py
```

## 最终回复格式

完成后向用户报告：

1. 皮肤 ID、角色 DNA、色板；
2. 15 态与动效清单；
3. 校验命令与结果（0 errors）；
4. 构建产物路径：验收图、Windows 包、macOS App/ZIP；
5. macOS 与 Windows 的实机验证结果；
6. 已知限制或后续可优化项。

不要在未通过 `python3 tools/validate_skin.py <skin-id>` 时声称“完成”或“可交付”。
