# Container GUI (社区版)

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md)

Container GUI 是一款原生 macOS 应用程序，为使用 Apple 原生虚拟化技术和 OCI 标准管理容器和虚拟机提供了一个干净、易用的图形界面。

---

## 📸 应用截图

### 📊 实时仪表板
通过自动后台轮询，实时监控虚拟机实例、活动容器、容量参数和磁盘空间使用情况。
![Dashboard](assets/Dashboard.png)

### 📦 OCI 镜像库
浏览本地缓存的 OCI 镜像，检查标签、引用路径并验证挂载标志。
![Image Library](assets/Image_List.png)

### ⏳ 交互式镜像拉取进度
通过实时计时器和视觉进度指示，逐行跟踪下载和提取步骤。
<p align="center">
  <img src="assets/Pull_Image_01.png" width="48%" alt="拉取镜像进度视图" />
  <img src="assets/Pull_Image_02.png" width="48%" alt="拉取镜像完成" />
</p>

### 🔑 注册表凭据管理器
配置安全绑定到 macOS 钥匙串的备用凭证映射，以对公共端点进行身份验证。
![Registry Configuration](assets/Registry_Option.png)

---

## ✨ 核心特性

* **原生 macOS 体验：** 完全使用 SwiftUI 针对 macOS 15 构建，优化了运行速度、低能耗和高响应性。
* **仪表板统计：** 高性能后台定时器（每 8 秒）监控磁盘空间和活动虚拟机参数。
* **卷挂载徽章：** 展示卷大小和挂载状态检查（根据实时容器配置显示 `In Use` 或 `Unused`）。
* **虚拟机控制：** 只需点击几下即可启动、停止和清理守护进程管理的虚拟机。
* **安全的钥匙串存储：** 将您的凭据加密保存在原生的 macOS 系统钥匙串中。
* **子进程进度与错误捕获：** 暴露完整的错误消息（通过 stderr 解析）而不是静默的进程崩溃。

---

## ⚙️ 系统要求

* **操作系统：** macOS 15.0 或更高版本。
* **构建工具链：** Xcode 16.0+ 或 Swift 6.0+ 命令行工具（用于从源码编译）。

---

## 🛠️ 构建和运行

要将社区版编译并打包成独立的磁盘映像（`Container.dmg`）：

```bash
# 1. 克隆仓库（社区版）
git clone https://github.com/kelvinxue1107/container-gui.git
cd container-gui

# 2. 运行构建脚本
./scripts/build-gui.sh
```

输出文件 **`Container.dmg`** 将在您的项目根目录下生成。双击它挂载，然后将 **Container** 拖入您的 **应用程序** 文件夹。

---

## 🛡️ 运行已下载的发布版 (绕过 macOS Gatekeeper)

由于此社区版直接作为未签名的应用程序分发，macOS Gatekeeper 将在首次启动时阻止它，并显示警告：*“无法打开 Container，因为无法验证开发者。”*

要运行该应用程序，请选择以下**一种**方法：

### 方法 1：右键打开（最简单）
1. 将 **Container** 从 DMG 拖到您的**应用程序**文件夹中。
2. 在 Finder 中打开您的**应用程序**文件夹。
3. **右键单击**（或按住 Control 键单击）**Container.app** 并选择**打开**。
4. 确认对话框将出现。再次点击**打开**。macOS 会保存永久例外，此后即可正常打开。

### 方法 2：终端命令
使用终端清除应用程序包中的 macOS 隔离标志：
```bash
xattr -d com.apple.quarantine /Applications/Container.app
```

---

## 📄 许可协议

本软件开源，并在 **Apache License 2.0** 许可下发布。详情请参阅 [LICENSE](LICENSE) 文件。
