# DSH Approval Popup

A Windows system-level approval window for **DeepSeek Harness (DSH)**.

模型请求权限时，在 Windows 桌面右下角弹出一个独立、置顶、可覆盖其他应用的审批窗口，并播放 Windows 11 通知音。窗口内容和 DSH 内置审批卡一致，支持“拒绝 / 允许一次”。

## 功能

- **系统级置顶窗口**：由 Host 插件启动 Windows PowerShell + WPF 辅助进程创建，不依赖浏览器，可显示在 DSH 窗口之外。
- **对话内说明**：在可能触发权限审批的工具调用前，要求模型先用一两句话说明要做什么、为什么需要、影响什么。该要求通过系统提示词注入，属于模型指令约束，不能保证每次 100% 自动生成。
- **一致的审批内容**：请求原因或工具名、相关命令、拒绝 / 允许一次。
- **主题适配**：窗口内容跟随 Windows 应用深色/浅色主题，标题栏使用 Windows 11 深色模式和圆角。
- **通知音**：播放系统自带的 `C:\Windows\Media\Windows Notify System Generic.wav`。
- **安全回退**：原生窗口 6 秒内未就绪，或 20 秒内未作答，会关闭原生窗口并回退到 DSH 页面内弹窗，避免审批卡死。
- **多语言**：批准文案支持中文、英文、日文、西班牙文、法文、德文、俄文和葡萄牙文。

## 系统要求

- Windows 10 / 11
- DSH Desktop，包含插件管理功能
- Windows PowerShell 5.1（系统自带）

## 安装

### 从 Release 包安装

1. 下载 Release 中的 `dsh-approval-popup-1.1.0.tgz`。
2. 解压后进入解压出的 `package` 目录。
3. 打开 DSH 的 **设置 → 插件 → 添加插件**，选择该目录。
4. **重启 DSH**，让 Host 半和浏览器半都加载新版本。

### 从源码安装

克隆本仓库后，在 DSH 的 **设置 → 插件 → 添加插件** 中选择仓库根目录，然后重启 DSH。

## 关闭

在 **设置 → 插件** 中禁用或移除 `dsh-approval-popup`。禁用后不再创建原生窗口，权限审批仍由 DSH 原有界面处理。

## 工作原理

- Host 半监听 `approval/request` 事件，并把请求内容交给本地的 `native/approval-window-simple.ps1`。
- 该脚本用 WPF 创建一个独立的 `Topmost` 窗口，并把用户选择写回临时结果文件。
- 如果脚本启动失败、窗口未就绪或用户 20 秒内未作答，Host 会调用 `next()`，让 DSH 原有的页面内审批流程继续处理。
- Host 还通过 `systemPrompt.section()` 注入一条提示词，要求模型在请求权限前先在对话中说明意图。

## 已知限制

- 仅支持 Windows。
- 原生窗口是标准独立窗口，会出现在任务栏，不是无边框悬浮层。
- 需要额外启动一个 PowerShell 进程；某些安全软件可能对这类子进程进行拦截。
- “先说明再请求权限”目前是模型指令约束，不是硬性拦截；模型偶尔可能不遵守。
- 原生窗口依赖 DSH 的 `approval/request` 事件；DSH 大版本更新后如果事件或系统提示词 API 变化，可能需要适配。

## 安全与隐私

- 插件不发起网络请求，不收集遥测，不上传审批内容。
- 审批内容只在本机进程之间通过临时文件传递，完成后删除临时目录。
- 通知音来自本机 Windows Media 目录，插件不打包或分发该音频文件。
- 原生窗口启动的辅助脚本只读取插件传入的请求 JSON，并写入用户选择结果。

## 许可证

[MIT](LICENSE)

---

## English

DSH Approval Popup shows a Windows-level always-on-top approval window at the bottom-right of the desktop whenever DeepSeek Harness asks for permission. It mirrors the in-app approval card, plays the Windows 11 notification sound, and falls back to the in-page popup if the native window cannot open or is not answered within 20 seconds.

The Host plugin also injects a system prompt request asking the model to briefly explain in the conversation what it is about to do, why it needs permission, and what it affects before making the tool call.

Requirements: Windows 10/11 and DSH Desktop with plugin management. Download the release `.tgz`, extract it, add the `package` directory via **Settings → Plugins → Add plugin**, and restart DSH. Disable or remove `dsh-approval-popup` to turn it off.
