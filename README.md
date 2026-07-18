# Container GUI (Community Edition)

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md)

Container GUI is a native macOS application that provides a clean, user-friendly graphical interface for managing OCI containers and virtual machines using Apple's native virtualization technologies.


---

## 📸 Application Screenshots

### 📊 Real-Time Dashboard
Monitor virtual machine instances, active containers, capacity parameters, and disk space usage in real time with automated background polling.
![Dashboard](assets/Dashboard.png)

### 📦 OCI Image Library
Browse local cached OCI images, inspect tags, reference paths, and verify mounting flags.
![Image Library](assets/Image_List.png)

### ⏳ Interactive Image Pull Progress
Track download and extraction steps line-by-line with real-time timers and visual progress indications.
<p align="center">
  <img src="assets/Pull_Image_01.png" width="48%" alt="Pull Image Progress View" />
  <img src="assets/Pull_Image_02.png" width="48%" alt="Pull Image Complete" />
</p>

### 🔑 Registry Credentials Manager
Configure fallback credential mappings securely tied to the macOS Keychain to authenticate against public endpoints.
![Registry Configuration](assets/Registry_Option.png)

---

## ✨ Key Features

* **Native macOS Experience:** Built entirely in SwiftUI for macOS 15, optimized for speed, low energy consumption, and high responsiveness.
* **Container Management Optimization (v1.0.1):** Real-time Host CPU topology display, container platform OS/Arch indicators, dynamic CPU/Memory/Name editing with formatting validation, and direct volume mounting from the volume panel.
* **Dashboard Stats:** High-performance background timers (every 8 seconds) monitoring disk space and active vm parameters.
* **Volume Mounting Badges:** Exposures for volume sizes and mount status checks (showing `In Use` or `Unused` based on live container configurations).
* **Virtual Machine controls:** Boot, stop, and clean up daemon-managed virtual machines in a few clicks.
* **Secure Keychain Store:** Keeps your credentials encrypted inside the native macOS System Keychain.
* **Subprocess Progress & Error Capture:** Exposes complete error messages (via stderr parsing) rather than silent process crashes.

---

## ⚙️ Requirements

* **Operating System:** macOS 15.0 or later.
* **Build toolchain:** Xcode 16.0+ or Swift 6.0+ Command Line Tools (to compile from source).

---

## 🛠️ Build and Run

To compile and package the Community Edition into a standalone disk image (`Container.dmg`):

```bash
# 1. Clone the repository (Community Edition)
git clone https://github.com/kelvinxue1107/container-gui.git
cd container-gui

# 2. Run the build script
./scripts/build-gui.sh
```

The output file **`Container.dmg`** will be generated in your project root. Double-click it to mount, then drag **Container** into your **Applications** folder.

---

## 🛡️ Running Downloaded Releases (Bypassing macOS Gatekeeper)

Because this Community Edition is distributed as an unsigned application, macOS Gatekeeper will block it on first launch with a warning: *"Container cannot be opened because the developer cannot be verified."*

To run the app, choose **one** of these options:

### Method 1: Right-Click Open (Easiest)
1. Drag **Container** from the DMG into your **Applications** folder.
2. Open your **Applications** folder in Finder.
3. **Right-click** (or Control-click) **Container.app** and select **Open**.
4. Click **Open** in the confirmation dialog. macOS will save a permanent exception and open it normally going forward.

### Method 2: Terminal Command
Clear the macOS quarantine flag from the application bundle using Terminal:
```bash
xattr -d com.apple.quarantine /Applications/Container.app
```

---

## 📄 License

This software is open-source and licensed under the **Apache License 2.0**. For details, see the [LICENSE](LICENSE) file.
