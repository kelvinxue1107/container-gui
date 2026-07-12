# Container GUI (社區版)

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md)

Container GUI 是一款原生 macOS 應用程式，為使用 Apple 原生虛擬化技術和 OCI 標準管理容器和虛擬機器提供了一個乾淨、易用的圖形介面。

---

## 📸 應用程式截圖

### 📊 即時儀表板
透過自動背景輪詢，即時監控虛擬機器實例、活動容器、容量參數和磁碟空間使用情況。
![Dashboard](assets/Dashboard.png)

### 📦 OCI 映像庫
瀏覽本地快取的 OCI 映像，檢查標籤、引用路徑並驗證掛載標誌。
![Image Library](assets/Image_List.png)

### ⏳ 互動式映像拉取進度
透過即時計時器和視覺進度指示，逐行追蹤下載和提取步驟。
<p align="center">
  <img src="assets/Pull_Image_01.png" width="48%" alt="拉取映像進度視圖" />
  <img src="assets/Pull_Image_02.png" width="48%" alt="拉取映像完成" />
</p>

### 🔑 註冊表憑證管理器
配置安全繫結到 macOS 鑰匙圈的備用憑證對應，以對公共端點進行身份驗證。
![Registry Configuration](assets/Registry_Option.png)

---

## ✨ 核心特性

* **原生 macOS 體驗：** 完全使用 SwiftUI 針對 macOS 15 建構，優化了執行速度、低能耗和高響應性。
* **儀表板統計：** 高效能背景定時器（每 8 秒）監控磁碟空間和活動虛擬機器參數。
* **卷掛載徽章：** 展示卷大小和掛載狀態檢查（根據即時容器配置顯示 `In Use` 或 `Unused`）。
* **虛擬機器控制：** 只需點擊幾下即可啟動、停止和清理精靈程序管理的虛擬機器。
* **安全的鑰匙圈儲存：** 將您的憑證加密保存在原生的 macOS 系統鑰匙圈中。
* **子程序進度與錯誤捕獲：** 暴露完整的錯誤訊息（透過 stderr 解析）而不是靜默的程序崩潰。

---

## ⚙️ 系統要求

* **作業系統：** macOS 15.0 或更高版本。
* **建構工具鏈：** Xcode 16.0+ 或 Swift 6.0+ 命令列工具（用於從源碼編譯）。

---

## 🛠️ 建構和運行

要將社區版編譯並打包成獨立的磁碟映像（`Container.dmg`）：

```bash
# 1. 克隆倉庫（社區版）
git clone https://github.com/kelvinxue1107/container-gui.git
cd container-gui

# 2. 運行建構腳本
./scripts/build-gui.sh
```

輸出文件 **`Container.dmg`** 將在您的專案根目錄下生成。雙擊它掛載，然後將 **Container** 拖入您的 **應用程式** 資料夾。

---

## 🛡️ 運行已下載的發布版 (繞過 macOS Gatekeeper)

由於此社區版直接作為未簽名的應用程式分發，macOS Gatekeeper 將在首次啟動時阻止它，並顯示警告：*“無法打開 Container，因為無法驗證開發者。”*

要運行該應用程式，請選擇以下**一種**方法：

### 方法 1：右鍵打開（最簡單）
1. 將 **Container** 從 DMG 拖到您的**應用程式**資料夾中。
2. 在 Finder 中打開您的**應用程式**資料夾。
3. **右鍵單擊**（或按住 Control 鍵單擊）**Container.app** 並選擇**打開**。
4. 確認對話方塊將出現。再次點擊**打開**。macOS 會儲存永久例外，此後即可正常打開。

### 方法 2：終端命令
使用終端清除應用程式包中的 macOS 隔離標誌：
```bash
xattr -d com.apple.quarantine /Applications/Container.app
```

---

## 📄 許可協定

本軟體開源，並在 **Apache License 2.0** 許可下發布。詳情請參閱 [LICENSE](LICENSE) 文件。
