# `skins/_template/` · 空白皮肤脚手架

这是 CursorSkin 的 **空白 15 态皮肤模板**，用于从零开始制作一套跨平台鼠标指针皮肤。

它不包含任何成品图形，只提供**补齐 15 张 SVG 后即可跑通校验与构建流程的 `skin.json` 骨架**。

> `_template` 以 `_` 开头，`python3 tools/validate_skin.py --all`、`python3 tools/build_all.py --all` 和 `CursorSkin.app` 都会自动跳过它，因此模板缺少 SVG 不会污染正常构建。

完整创作流程见 [`docs/MAKE_SKIN_WITH_DEEPSEEK.md`](../../docs/MAKE_SKIN_WITH_DEEPSEEK.md)。

---

## 1. 复制模板

在仓库根目录执行（macOS / Linux）：

```bash
cp -R skins/_template "skins/my-cursor-skin"
```

Windows PowerShell：

```powershell
Copy-Item -Recurse skins\_template skins\my-cursor-skin
```

然后把 `skins/my-cursor-skin/skin.json` 里的 `"id"` 改成与文件夹同名的 `"my-cursor-skin"`，或把文件夹改成你想要的 ID。

复制完成后，把新目录里的 `README.md` 改写成你自己皮肤的说明（或直接删除），`svg/.gitkeep` 可保留也可删除；真正参与构建的是 `skin.json` 与 `svg/` 下的 SVG。

**皮肤 ID 规则**：只能使用小写字母、数字和单个连字符，必须匹配 `^[a-z0-9]+(?:-[a-z0-9]+)*$`，并且必须与 `skins/<skin-id>/` 文件夹名完全一致。推荐 `my-cursor-skin`、`orange-cat`、`cloud-bunny` 这类全小写短名。

---

## 2. 补齐 15 个标准状态

把 15 张主 SVG 放进 `skins/<skin-id>/svg/`，文件名必须与 `skin.json` 的 `"file"` 字段一致：

| # | 文件 | 状态 | Windows 槽位 |
|---|---|---|---|
| 01 | `01_arrow.svg` | 正常选择 | `Arrow` |
| 02 | `02_ibeam.svg` | 文字输入 | `IBeam` |
| 03 | `03_hand.svg` | 链接选择 | `Hand` |
| 04 | `04_wait.svg` | 忙碌等待 | `Wait` |
| 05 | `05_no.svg` | 禁止操作 | `No` |
| 06 | `06_size_we.svg` | 横向拉伸 | `SizeWE` |
| 07 | `07_size_ns.svg` | 纵向拉伸 | `SizeNS` |
| 08 | `08_size_all.svg` | 移动 | `SizeAll` |
| 09 | `09_size_nwse.svg` | 斜向拉伸↘ | `SizeNWSE` |
| 10 | `10_size_nesw.svg` | 斜向拉伸↗ | `SizeNESW` |
| 11 | `11_crosshair.svg` | 精准选择 | `Crosshair` |
| 12 | `12_pen.svg` | 手写 | `NWPen` |
| 13 | `13_help.svg` | 帮助选择 | `Help` |
| 14 | `14_app_starting.svg` | 后台运行 | `AppStarting` |
| 15 | `15_up_arrow.svg` | 候选 | `UpArrow` |

本模板预置了 2 组 4 帧动效示例：

- `04_wait_f1.svg` ~ `04_wait_f4.svg`
- `14_app_starting_f1.svg` ~ `14_app_starting_f4.svg`

所以模板路线共需要 **15 + 8 = 23 张 SVG**。如果你给 `01_arrow` 或 `03_hand` 也加动效，记得同时补帧文件，并把对应 `winFile` 改成 `.ani`。

所有 SVG 必须满足：

- `viewBox="0 0 256 256"`，并建议同时写 `width="256" height="256"`；
- 主体图形控制在安全区 `[18, 238]` 内，四周预留至少 16px 给贴纸描边；
- 不要使用 CoreSVG 不支持的复杂滤镜、外链图片或 SMIL 动画；
- `#silhouette` 这类轮廓层只能包含扁平图元，**严禁嵌套 `<use>`**。

---

## 3. 逐字段修改 `skin.json`

### 3.1 顶层字段

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 皮肤唯一 ID，必须与文件夹同名，全小写 + 连字符 |
| `name` | 是 | 皮肤显示名，会用于 Windows 包名和 App 列表 |
| `subtitle` | 是 | 角色特征摘要，显示在 App 头部与展示图 |
| `tagline` | 是 | 一句封面标语 |
| `version` | 是 | 语义化版本，例如 `1.0.0` |
| `palette` | 是 | 6 个颜色键，见下表 |
| `paletteLabels` | 建议 | 预览台色卡，数组元素为 `["标签", "#HEX"]` |
| `showcase` | 建议 | 8 图展示页文案，可留空由页面回退到通用文案 |
| `defaultLogicalSize` | 是 | 默认逻辑尺寸，合法范围 `28`–`64`，推荐 `40` |
| `cursors` | 是 | **必须正好 15 项**，对应 15 个标准 Windows 槽位 |

`palette` 的 6 个键：

| 键 | 用途 |
|---|---|
| `ink` | 主描边 / 最深色，避免纯 `#000000` |
| `accent` | 唯一高饱和强调色，用于禁止牌、箭头、重点道具 |
| `cream` | 浅色主体 / 贴纸缓冲色 |
| `stickerBg` | 贴纸内层缓冲白边，通常是带一点暖调的近白色 |
| `canvasBg` | 验收图与展示页画布底色 |
| `cardBg` | App / 预览卡片底色 |

### 3.2 每个 `cursors[]` 条目

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 状态 ID，保持模板中的 15 个值不变 |
| `file` | 是 | `svg/` 下的主文件名，不带 `.svg` |
| `label` | 是 | 中文状态名，显示在 App 与验收图 |
| `caption` | 是 | 4–6 字动作文案 |
| `hotspot` | 是 | `[x, y]`，坐标系为 256×256，左上角为 `(0, 0)`，取值 `0`–`255` |
| `winSlot` | 是 | Windows 标准槽位名，保持模板值不变 |
| `winFile` | 是 | 输出到 Windows 包的文件名；静态状态用 `.cur`，动效状态用 `.ani` |
| `macIds` | 是 | macOS 系统光标槽位数组；**37 个的权威映射已预置，不要随意删减** |
| `frames` | 动效必填 | 4 帧文件名数组，不含 `.svg`，例如 `["04_wait_f1", ...]` |
| `frameDurationMs` | 动效必填 | 每帧时长（毫秒），必须大于 `0` |

> `12_pen` / `NWPen` 的 `macIds` 按权威映射保持为空数组。macOS 没有稳定公开的“手写笔”系统槽位，这不是遗漏。

### 3.3 预置的 37 个 macOS `macIds`

模板已按内置皮肤 `xiao-zhui` 的权威映射预置 **37 个 macOS 槽位**，覆盖新旧别名与上下文光标：

- `01_arrow`: 2 个
- `02_ibeam`: 4 个
- `03_hand`: 1 个
- `04_wait`: 1 个
- `05_no`: 2 个
- `06_size_we`: 6 个
- `07_size_ns`: 6 个
- `08_size_all`: 3 个
- `09_size_nwse`: 3 个
- `10_size_nesw`: 3 个
- `11_crosshair`: 2 个
- `12_pen`: 0 个
- `13_help`: 1 个
- `14_app_starting`: 1 个
- `15_up_arrow`: 2 个

合计 **37** 个。不要在两个状态中重复使用同一个 `macId`，校验器会报错。

---

## 4. 校准热区

热区是“点击真正生效的那个像素”，不是图案中心。典型规则：

- `01_arrow`：箭头最左上尖端；
- `02_ibeam`：独立工字杠的正中心；
- `03_hand`：举起的指尖顶部；
- `12_pen`：笔尖最左下角；
- `15_up_arrow`：朝上箭头的最顶端；
- 双向箭头、十字箭头、准星、禁止牌：语义道具的几何中心。

改完 `hotspot` 后启动预览台：

```bash
python3 -m http.server 8765
```

浏览器打开：

```text
http://127.0.0.1:8765/preview/?skin=my-cursor-skin
```

在 `32px / 40px / 48px / 56px` 下分别检查浅色、纯白、深色背景，确认点击尖端不偏移、`02_ibeam` 不挡字、`11_crosshair` 中心透空、`08_size_all` 四个箭头尖端都露出来。

---

## 5. 校验与构建

先校验单个皮肤：

```bash
python3 tools/validate_skin.py my-cursor-skin
```

必须修到 **0 errors** 再构建。常用修复：

- `id` 与文件夹名不一致 → 改成一致；
- 缺少 SVG → 补齐 `svg/` 下对应文件；
- `viewBox` 不是 `0 0 256 256` → 修正画布；
- 动效 `winFile` 不是 `.ani` → 改成 `.ani` 并补齐 `frames`；
- 静态 `winFile` 不是 `.cur` → 改成 `.cur`；
- 同一 `macId` 被两个状态使用 → 删除重复项。

一键构建：

```bash
python3 tools/build_all.py my-cursor-skin
```

构建完成后检查：

- `dist/verification/my-cursor-skin_sheet15.png`：15 态 5×3 验收总图（Windows & macOS 均生成）；
- `dist/windows/我的指针皮肤-Windows指针包/` 与同名 `.zip`：15 个 `.cur/.ani` + UTF-16LE `Install.inf` + `安装与Win7手动替换教程.txt`（Windows & macOS 均生成）；
- `dist/macos/CursorSkin.app` 与 `dist/macos/CursorSkin-macOS.zip`：统一皮肤中心（macOS 上自动重编；Windows 上自动跳过，生成的 `skins/my-cursor-skin/` 目录可直接导入现成 macOS `CursorSkin.app`）。

也可以只跑某一步：

```bash
python3 tools/verify_sheet.py my-cursor-skin
python3 tools/build_pack.py my-cursor-skin
python3 tools/build_mac_app.py
```

预览 8 图展示页：

```text
http://127.0.0.1:8765/showcase/?skin=my-cursor-skin
```

---

## 6. 交付前自检清单

- [ ] `python3 -m json.tool skins/my-cursor-skin/skin.json >/dev/null` 通过；
- [ ] `python3 tools/validate_skin.py my-cursor-skin` 为 0 errors；
- [ ] 15 个 `winSlot` 正好各出现一次，没有多余或重复；
- [ ] 37 个 `macIds` 与模板保持一致；
- [ ] 所有 `hotspot` 在 256 坐标系内，并在预览台实寸校准；
- [ ] 浅色 / 纯白 / 深色桌面下轮廓都清晰；
- [ ] `02_ibeam` 工字杠与角色之间有明显空隙；
- [ ] 4 帧动效循环无跳帧，角色底座零漂移；
- [ ] Windows 包内 15 个 `.cur/.ani` 齐全，`Install.inf` 为 UTF-16LE；
- [ ] `dist/verification/<skin-id>_sheet15.png` 整体画风统一、无裁边；
- [ ] `CursorSkin.app` 能识别该皮肤，导入、启用、调大小、还原均正常；
- [ ] 提交前确认没有把 `skins/<skin-id>/raw/`、模型草图或私人物料提交进 Git。

---

## 7. 相关文档

- 完整五阶段创作手册：[`docs/MAKE_SKIN_WITH_DEEPSEEK.md`](../../docs/MAKE_SKIN_WITH_DEEPSEEK.md)
- 可复用 Agent 技能：[`../../.agents/skills/cursor-skin-maker/SKILL.md`](../../.agents/skills/cursor-skin-maker/SKILL.md)
- 纯矢量参考皮肤：`skins/fang-black-cat/`
- 插画贴纸参考皮肤：`skins/xiao-zhui/`
- 项目主页：[`README.md`](../../README.md)
