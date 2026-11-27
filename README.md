# 尖牙黑猫 · 15 态鼠标指针复刻与可扩展多皮肤引擎

一套 **1:1 视觉复刻 + 跨平台可运行 + 面向后续新角色可扩展** 的鼠标指针制作与打包工程。

## 目录结构

```
├── skins/
│   └── fang-black-cat/          # 第 1 套皮肤：尖牙黑猫（15 张矢量 SVG + 8 张动画帧 + skin.json）
├── mac-app/
│   └── main.m                   # 原生 macOS 14+/15+/26 AppKit 独立应用源码（支持实时无损调大小）
├── tools/
│   ├── svg2png.m                # 高速进程内 CoreSVG 矢量渲染器
│   ├── build_pack.py            # Windows 多分辨率 .cur/.ani + UTF-16LE Install.inf 打包器
│   ├── build_mac_app.py         # macOS 独立 .app + .icns 打包器
│   ├── verify_sheet.py          # 5×3 15 态高清视觉验收图生成器
│   └── build_all.py             # 一键构建全平台产物
├── preview/index.html           # 本地交互式真实指针手感与热区验收工作台
├── showcase/index.html          # 小红书同款 8 张 3:4 展示图生成器
└── dist/
    ├── macos/尖牙黑猫.app        # 双击即用 macOS 独立应用（含 ZIP）
    ├── windows/尖牙黑猫-Windows指针包/  # Win10/11 右键安装 + Win7 手动教程（含 ZIP）
    └── verification/            # 高清验收图
```

## 快速使用

### 1. macOS（直接在本机启用）
1. 双击打开 `dist/macos/尖牙黑猫.app`。
2. 拖动窗口内「指针尺寸」滑块（28pt–64pt，或点选 小/标准/略大/大）。
3. 点击 **「启用皮肤」** 即刻全系统生效；点击 **「恢复系统默认」** 即刻还原。
4. 可勾选 **「开机自动保持此皮肤」**（写入标准用户级 LaunchAgent，无需关闭 SIP）。
> 提示：请确保 macOS「系统设置 → 辅助功能 → 显示 → 指针」的指针大小与颜色保持系统默认，以免系统辅助缩放覆盖自定义皮肤。

### 2. Windows 10 / 11（& Win7）
1. 将 `dist/windows/尖牙黑猫-Windows指针包.zip` 复制到 Windows 电脑并解压。
2. 右键点击 `Install.inf` → 选择「安装」（Win11 先点「显示更多选项」→「安装」）。
3. 按 `Win + R` 输入 `main.cpl` 回车 →「指针」→ 方案选「尖牙黑猫」→「应用」。
4. 调节大小：Windows 10/11「设置 → 辅助功能 → 鼠标指针和触控」可直接平滑缩放（内置 32/48/64/96px 四档高清位图）。

### 3. 本地交互验收台 & 小红书 8 图展示生成器
在项目根目录运行：
```bash
python3 -m http.server 8765
```
然后打开浏览器访问：
- 交互手感与热区测试：`http://127.0.0.1:8765/preview/`
- 小红书同款 8 张 3:4 展示图：`http://127.0.0.1:8765/showcase/`

---

## 如何扩展你的第二套新形象皮肤

当需要为新角色（如橘猫、柴犬、IP 形象等）制作一套完整指针时：
1. 复制 `skins/fang-black-cat/` 为 `skins/<new-skin-id>/`。
2. 编辑 `skin.json`（修改名称、3 色色板、15 态热区与文案）并替换 `svg/` 下的 15 张 SVG。
3. 一条命令自动产出 **Windows 安装包 + macOS 独立 `.app` + 15 宫格验收图 + 小红书 8 张展示图**：
```bash
python3 tools/build_all.py <new-skin-id>
```
访问 `preview/?skin=<new-skin-id>` 与 `showcase/?skin=<new-skin-id>` 即可直接预览新皮肤。
