<p align="center">
  <img src="Sources/ClipletKit/Resources/AppIcon.png" width="92" alt="拾片应用图标">
</p>

<h1 align="center">Cliplet · 拾片</h1>

<p align="center">
  <strong>macOS 原生剪贴板管理器</strong><br>
  按 <kbd>⌥ V</kbd> 找回之前复制的内容，按 <kbd>↩</kbd> 粘贴到当前应用。<br>
  剪贴板历史只保存在这台 Mac 上。
</p>

<p align="center">
  <a href="https://github.com/xgenya/cliplet/releases/latest"><strong>下载 Mac 版</strong></a> ·
  <a href="#安装">安装</a> ·
  <a href="#快捷键">快捷键</a> ·
  <a href="#隐私">隐私</a> ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-171717?logo=apple" alt="macOS 26 或更高版本">
  <img src="https://img.shields.io/badge/Apple_Silicon-M1%2B-17666C" alt="Apple Silicon M1 或更新机型">
  <a href="https://github.com/xgenya/cliplet/actions/workflows/ci.yml"><img src="https://github.com/xgenya/cliplet/actions/workflows/ci.yml/badge.svg" alt="macOS 持续集成"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-17666C" alt="MIT 许可证"></a>
</p>

![拾片历史窗口。左侧是置顶的旅行指南、周末行程和最近复制的内容，右侧预览富士山日出明信片](assets/screenshots/zh-Hans/history.webp)

## 安装

需要搭载 **Apple Silicon（M1 或更新芯片）且运行 macOS 26 或更高版本**的 Mac。下载后即可安装，无需 Xcode。

1. 从[最新发布页](https://github.com/xgenya/cliplet/releases/latest)下载同一版本的 `Cliplet-<版本号>.zip` 和 `SHA256SUMS`。把两个文件放在同一个文件夹中，保留原文件名。
2. 在终端中校验 ZIP 的 SHA-256。如果两个文件都在默认的「下载」文件夹，运行以下命令。

   ```bash
   cd ~/Downloads
   shasum -a 256 -c SHA256SUMS
   ```

   确认对应的 ZIP 显示 `OK` 后再继续。若校验失败，请重新下载这两个文件。
3. 解压 ZIP，将 **Cliplet.app** 拖到「应用程序」文件夹并打开。拾片会常驻菜单栏，从启动时开始记录新复制的内容。

> [!IMPORTANT]
> 发布包使用 **Ad-hoc 签名**，未经 Apple 公证。若首次打开时 macOS 提示无法验证开发者，请先确认下载来源可信且校验通过，再前往「系统设置 → 隐私与安全性」，点按「仍要打开」并按提示确认。详见 [Apple 的安全打开指南](https://support.apple.com/zh-cn/102445)。

**自动粘贴**需要在「系统设置 → 隐私与安全性 → 辅助功能」中授权拾片。若更新后自动粘贴失效，请重新授权。也可以按 <kbd>⌘ ↩</kbd> 仅复制选中内容，再按 <kbd>⌘ V</kbd> 手动粘贴。

## 找回复制过的内容

在任意应用中按 <kbd>⌥ V</kbd> 打开历史，输入几个字搜索，用 ↑ 和 ↓ 选择并预览，按 <kbd>↩</kbd> 粘贴到刚才的应用。历史按日期分组，置顶条目始终排在最前面。

### 单次纯文本粘贴

选中文本、链接、邮箱或颜色，按住 <kbd>⇧</kbd>，底部按钮会切换为「粘贴为纯文本」。点按按钮或按 <kbd>⇧ ↩</kbd>，仅本次去掉格式，保留原有的缩进和换行。原始记录和默认偏好保持不变。关闭自动粘贴后，同一操作会将纯文本复制到剪贴板。

### 连续粘贴

点按窗口底部的「连续粘贴」或按 <kbd>⇧ ⌘ P</kbd>。粘贴后，面板会保留位置、搜索条件和选中项。可以在目标应用里移动光标，再双击另一条记录，或按 <kbd>⌥ V</kbd> 回到面板用键盘继续选择。关闭面板时，连续粘贴自动结束。

### 搜索图片里的文字

下图中，搜索「富士」也能找到标题为「日出明信片」的图片，因为图上写着「富士山」。拾片使用 Apple Vision 在本机识别文字和二维码。按 <kbd>⌘ K</kbd> 打开操作面板，选择「复制图片或二维码中的文字」即可提取识别结果。

![深色模式中搜索「富士」找到日出明信片，操作面板提供复制图片或二维码中文字的选项](assets/screenshots/zh-Hans/actions.webp)

### 按类型筛选

点按「全部类型」或按 <kbd>⌘ P</kbd>，可在文本、链接、邮箱、颜色、图片和文件之间切换。右侧会显示来源应用和复制时间，方便区分相似条目。拾片会保留 RTF 和 HTML 富文本格式，若只想粘贴文字，可在「设置 → 剪贴板」中开启「优先使用纯文本」。

| 文件 | 颜色 |
| :---: | :---: |
| ![文件筛选结果中选中了一次从访达复制的三个文件](assets/screenshots/zh-Hans/files.webp) | ![颜色筛选结果中显示选中的珊瑚色和对应的十六进制色值](assets/screenshots/zh-Hans/colors.webp) |
| 按 **⌘ O** 在访达中显示文件。 | 先看色块，再粘贴十六进制色值。 |

## 快捷键

全局快捷键可以在「设置 → 通用」中修改。其他快捷键在历史窗口内生效。

| 快捷键 | 操作 |
| --- | --- |
| `⌥ V` | 显示或隐藏剪贴板历史 |
| `↑` / `↓` | 选择条目 |
| `↩` | 粘贴到当前应用 |
| `⇧ ↩` | 仅本次粘贴为纯文本 |
| `⌘ ↩` | 仅复制到剪贴板 |
| `⇧ ⌘ P` | 开启或关闭连续粘贴 |
| `⌘ K` | 打开或关闭操作面板 |
| `⌘ .` | 置顶或取消置顶 |
| `⌘ E` | 重命名条目 |
| `⌘ O` | 打开链接或在访达中显示文件 |
| `⌘ P` | 切换内容类型 |
| `⌃ X` | 删除选中的条目 |
| `Esc` | 关闭操作面板或历史窗口 |

## 隐私

历史记录和附件保存在 `~/Library/Application Support/Cliplet/`。拾片不上传剪贴板内容，不提供云同步，也不收集使用分析数据。**历史文件未单独加密。**

- **排除指定应用。** 在「设置 → 隐私」中添加不想记录的应用。拾片默认排除 Apple 密码、钥匙串访问、1Password、Bitwarden 和 LastPass，也会跳过带有受支持敏感标记的剪贴板内容。
- **限制历史记录。** 在「设置 → 历史记录」中选择保留期限和条数上限。应用新设置前，拾片会显示将要删除的未置顶条数，请你确认。清空历史时会保留置顶条目。

![隐私设置中显示自动粘贴权限，以及自定义排除的备忘录、密码和邮件](assets/screenshots/zh-Hans/settings.webp)

拾片根据前台应用推断复制来源。切换应用时可能漏记一次复制，后台应用也能写入剪贴板。处理敏感信息前，建议从菜单栏**暂停记录**。

*截图来自原生应用的预览模式，使用示例数据和自定义设置。可以在「设置 → 通用」中调整液态玻璃的清晰度和窗口打开动画。*

<details>
<summary>存储与故障排查</summary>

- 拾片只读取当前目录中的 v1 历史文件。历史目录、`history.json`、`Payloads` 和引用的附件不能是符号链接。加载失败或发现重复条目标识时，拾片会保留文件并停止写入。修复后请重新启动应用。
- 若无法写入剪贴板，历史窗口会保持打开并显示错误提示。富文本附件损坏时，可以尝试开启「优先使用纯文本」。
- 排除规则按应用的 Bundle ID 匹配，忽略大小写。移除排除规则时，拾片会跳过该应用在排除期间复制但尚未处理的内容。

</details>

## 开发

拾片基于 SwiftUI、AppKit 和 Apple 系统框架构建，没有第三方 Swift 包依赖。从源码构建需要 **Xcode 26+**、Swift 6.2+ 和命令行工具。

```bash
git clone https://github.com/xgenya/cliplet.git
cd cliplet
make app
open build/Cliplet.app
```

`make app` 使用 `SIGNING_IDENTITY` 指定的证书，未设置时采用 Ad-hoc 签名。日常开发可用 `make run-dev-app` 启动 **Cliplet Dev**，它有独立的应用身份和历史目录。

<details>
<summary>测试、预览与发布</summary>

| 命令 | 用途 |
| --- | --- |
| `make build` | 构建 Debug 可执行文件 |
| `make format` | 格式化 Swift 源码 |
| `make check` | 运行格式检查、仓库检查和回归测试 |
| `make package-test` | 检查干净打包和移动后的启动行为 |
| `make performance` | 在 Release 模式下测量性能 |
| `make run-app` / `make run-dev-app` | 构建并启动正式版或开发版 |
| `make release` | 在本地生成并验证 `build/releases/<版本号>/` 下的发布包 |

内置预览模式使用内存中的示例数据，不读取真实历史，也不监听剪贴板。追加 `--settings-preview` 可预览设置窗口。

```bash
make dev-app
"build/Cliplet Dev.app/Contents/MacOS/Cliplet" --ui-preview --light
```

`make release` 要求工作区干净，当前提交的标签为 `v` 加 `VERSION` 文件中的版本号。推送匹配的标签会触发 [Publish Cliplet release](https://github.com/xgenya/cliplet/actions/workflows/release.yml)，也可以手动选择已有标签。工作流将应用 ZIP 和 `SHA256SUMS` 发布到 GitHub Release，在 Actions 中单独归档调试符号和构建信息。

</details>

欢迎阅读[贡献指南](CONTRIBUTING.md)、[架构说明](docs/ARCHITECTURE.md)、[路线图](docs/ROADMAP.md)和[更新记录](CHANGELOG.md)。[报告问题](https://github.com/xgenya/cliplet/issues)时，请附上 macOS 和拾片版本，并用示例数据说明复现步骤。请勿在截图或日志中包含真实剪贴板内容。

拾片的灵感来自 Raycast 的剪贴板历史功能。它是独立开发的应用，与 Raycast 无隶属关系。

[MIT 许可证](LICENSE) · © 2026 Cliplet contributors
