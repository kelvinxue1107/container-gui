# Container GUI (Community Edition)

Container GUI is a native macOS application that provides a clean, user-friendly graphical interface for managing OCI containers and virtual machines using Apple's native virtualization technologies.

![App Interface Mockup](assets/app_interface.png)

---

## Key Features

* **Native macOS Design:** Designed specifically for macOS 15 utilizing a split-pane layout (`NavigationSplitView`) for smooth navigation.
* **Dashboard Monitoring:** Real-time polling (every 8 seconds) displaying disk usage and system virtualization status.
* **Resources Manager:**
  * **Containers:** View status, configuration details, and logs.
  * **Images:** Lists cached and active OCI images.
  * **Volumes:** Displays byte-formatted volume capacities and mount status indicators (`In Use` or `Unused`).
  * **Networks:** Configures and lists container network environments.
* **Virtual Machine controls:** Controls machine lifecycle (Start, Stop, and deletion prompts) with CPU and Memory resource allocation layouts.
* **Registry Integration:** Local credential management mapped to `docker.io` and `ghcr.io` endpoints, keeping credentials securely in the macOS Keychain.
* **Progress Tracking & Safety Alerts:** Custom progress bar loaders for pulled images or launched containers with active cancellation controls.

---

## Requirements

* **Operating System:** macOS 15.0 or later.
* **Development Environment:** Xcode 16.0+ or Swift 6.0+ Command Line Tools (to build from source).

---

## Build and Run

To compile and package the Community Edition into a standalone disk image (`Container.dmg`):

```bash
# 1. Clone the repository (Community Edition)
git clone https://github.com/kelvinxue1107/container-gui.git
cd container-gui

# 2. Run the build script
./scripts/build-gui.sh
```

Once the compilation completes, the packaged application package will be available in the root directory as **`Container.dmg`**. Double-click the DMG and drag **Container** into your Applications folder.

---

## Running Downloaded Releases (Bypassing macOS Gatekeeper)

Because this Community Edition is distributed directly as an unsigned binary, macOS Gatekeeper will block it upon first launch with a warning saying: *"Container cannot be opened because the developer cannot be verified."*

To run the downloaded release, use **one** of the following options:

### Method 1: Right-Click Open (Easiest)
1. Drag **Container** from the mounted DMG into your **Applications** folder.
2. In Finder, open the **Applications** folder.
3. **Right-click** (or Control-click) **Container.app** and select **Open** from the menu.
4. A confirmation dialog will appear. Click **Open** again. macOS will remember this choice and open the app normally in the future.

### Method 2: Terminal Command
Run this command in your Terminal to strip the quarantine attribute:
```bash
xattr -d com.apple.quarantine /Applications/Container.app
```

---

## How to Add Images/Screenshots to this README

To display screenshots in this `README.md`:

1. Place your screenshot image inside the `assets/` folder of the repository (e.g. `assets/app_interface.png`).
2. Use standard markdown syntax to reference the image:
   ```markdown
   ![Alt Text](assets/image_name.png)
   ```
3. When you push the changes to GitHub, the image will render automatically on your repository page.

---

## License

This software is open-source and licensed under the **Apache License 2.0**. For details, see the [LICENSE](LICENSE) file.
