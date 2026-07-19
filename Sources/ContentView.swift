import SwiftUI
import ContainerAPIClient
import ContainerResource
import MachineAPIClient

enum NavigationItem: String, CaseIterable, Hashable {
    // Dashboard
    case dashboard = "Dashboard"
    
    // Resources
    case containers = "Containers"
    case images = "Images"
    case volumes = "Volumes"
    case networks = "Networks"
    
    // Settings
    case machines = "Machines"
    case registries = "Registries"
    case builder = "Builder"
    case proxy = "Proxy Settings"
    
    var iconName: String {
        switch self {
        case .dashboard: return "gauge.medium"
        case .containers: return "cube.box"
        case .images: return "photo.stack"
        case .volumes: return "externaldrive.fill"
        case .networks: return "network"
        case .machines: return "desktopcomputer"
        case .registries: return "server.rack"
        case .builder: return "hammer.fill"
        case .proxy: return "network.badge.shield.half.filled"
        }
    }
}

struct ContentView: View {
    @State private var selection: NavigationItem? = .dashboard
    @StateObject private var containerManager = ContainerManager()

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("System") {
                    NavigationLink(value: NavigationItem.dashboard) {
                        Label(NavigationItem.dashboard.rawValue, systemImage: NavigationItem.dashboard.iconName)
                    }
                }
                
                Section("Resources") {
                    ForEach([NavigationItem.containers, .images, .volumes, .networks], id: \.self) { item in
                        NavigationLink(value: item) {
                            Label(item.rawValue, systemImage: item.iconName)
                        }
                    }
                }
                
                Section("Settings") {
                    #if PREMIUM
                    let settingsItems = [NavigationItem.machines, .registries, .builder, .proxy]
                    #else
                    let settingsItems = [NavigationItem.machines, .registries, .builder]
                    #endif
                    ForEach(settingsItems, id: \.self) { item in
                        NavigationLink(value: item) {
                            Label(item.rawValue, systemImage: item.iconName)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Container")
        } detail: {
            if let selection = selection {
                switch selection {
                case .dashboard:
                    DashboardView()
                case .containers:
                    ContainersView(manager: containerManager)
                case .images:
                    ImagesView()
                case .volumes:
                    VolumesView(containerManager: containerManager)
                case .networks:
                    NetworksView()
                case .machines:
                    MachinesView()
                case .registries:
                    RegistriesView()
                case .builder:
                    BuilderView()
                case .proxy:
                    #if PREMIUM
                    ProxySettingsView()
                    #else
                    EmptyView()
                    #endif
                }
            } else {
                Text("Select an item from the sidebar")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
    }
}

// MARK: - Helper Formatting
func parseMemoryLimit(_ string: String) -> UInt64? {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard !trimmed.isEmpty else { return nil }
    
    let suffix = trimmed.suffix(while: { !$0.isNumber })
    let numericPart = trimmed.prefix(trimmed.count - suffix.count)
    
    guard let value = Double(numericPart), value > 0 else { return nil }
    
    switch suffix {
    case "B", "":
        return UInt64(value)
    case "K", "KB", "KI", "KIB":
        return UInt64(value * 1024)
    case "M", "MB", "MI", "MIB":
        return UInt64(value * 1024 * 1024)
    case "G", "GB", "GI", "GIB":
        return UInt64(value * 1024 * 1024 * 1024)
    case "T", "TB", "TI", "TIB":
        return UInt64(value * 1024 * 1024 * 1024 * 1024)
    default:
        return nil
    }
}

func formatMemoryBytesToUserString(_ bytes: UInt64) -> String {
    if bytes % (1024 * 1024 * 1024) == 0 {
        return "\(bytes / (1024 * 1024 * 1024))G"
    } else if bytes % (1024 * 1024) == 0 {
        return "\(bytes / (1024 * 1024))M"
    } else if bytes % 1024 == 0 {
        return "\(bytes / 1024)K"
    } else {
        return "\(bytes)"
    }
}

func formatBytes(_ bytes: UInt64?) -> String {
    guard let bytes = bytes else { return "--" }
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: Int64(bytes))
}

func formatReclaimable(_ reclaimable: UInt64, total: UInt64) -> String {
    let sizeStr = formatBytes(reclaimable)
    if total == 0 { return "\(sizeStr) (0%)" }
    let percentage = min(100, Int(round(Double(reclaimable) / Double(total) * 100.0)))
    return "\(sizeStr) (\(percentage)%)"
}

func formatImageName(_ reference: String) -> String {
    let ref = reference
    if ref.hasPrefix("docker.io/library/") {
        return String(ref.dropFirst("docker.io/library/".count))
    }
    let parts = ref.components(separatedBy: "/")
    if parts.count > 1 {
        let first = parts[0]
        if first.contains(".") || first.contains(":") || first == "localhost" {
            return parts.dropFirst().joined(separator: "/")
        }
    }
    return ref
}

func formatMountedVolumes(_ container: ContainerSnapshot, availableVolumes: [VolumeConfiguration]) -> String {
    let volumeMounts = container.configuration.mounts.filter { $0.volumeName != nil }
    if volumeMounts.isEmpty {
        return "--"
    }
    
    return volumeMounts.map { mount in
        let name = mount.volumeName!
        let dest = mount.destination
        if let vol = availableVolumes.first(where: { $0.name == name }),
           let size = vol.sizeInBytes {
            return "\(name) (\(dest)): \(formatBytes(size))"
        }
        return "\(name) (\(dest))"
    }.joined(separator: ", ")
}

// MARK: - Views

struct DashboardView: View {
    @StateObject private var startupManager = StartupCheckManager()
    @StateObject private var systemManager = SystemManager()
    @State private var isPruning = false
    @State private var showDashboardContent = false
    @State private var showingPruneConfirmation = false
    
    private let timer = Timer.publish(every: 8.0, on: .main, in: .common).autoconnect()
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("System Dashboard")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    Spacer()
                    if showDashboardContent {
                        Button(action: {
                            showingPruneConfirmation = true
                        }) {
                            Label(isPruning ? "Pruning..." : "Prune System", systemImage: "trash.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(isPruning)
                    }
                }
                
                if let error = systemManager.errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .padding()
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(8)
                }
                
                // Startup Health Checks
                VStack(alignment: .leading, spacing: 0) {
                    StartupCheckRow(
                        step: 1,
                        title: "macOS Compatibility",
                        status: startupManager.macOSCheck,
                        action: nil
                    )
                    
                    StartupCheckRow(
                        step: 2,
                        title: "Container CLI",
                        status: startupManager.cliCheck,
                        action: startupManager.cliCheck.isFailed ? {
                            startupManager.openDownloadPage()
                        } : nil,
                        actionLabel: "Download Container"
                    )
                    
                    StartupCheckRow(
                        step: 3,
                        title: "Container Daemon",
                        status: startupManager.daemonCheck,
                        action: startupManager.daemonCheck.isFailed ? {
                            startupManager.startDaemon()
                        } : nil,
                        actionLabel: "Start Daemon"
                    )
                    
                    StartupCheckRow(
                        step: 4,
                        title: "System Ready",
                        status: startupManager.readyCheck,
                        action: nil
                    )
                }
                .padding()
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                
                // Full dashboard content — revealed after all checks pass
                if showDashboardContent {
                    if let health = startupManager.systemHealth {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("System Information")
                                .font(.title2)
                                .fontWeight(.bold)
                                .padding(.top, 10)
                            
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                                DashboardCard(title: "Status", value: "Running", icon: "checkmark.circle.fill", color: .green)
                                DashboardCard(title: "API Version", value: health.apiServerVersion, icon: "server.rack", color: .blue)
                                DashboardCard(title: "App Root", value: health.appRoot.path, icon: "folder", color: .orange)
                                DashboardCard(title: "Build", value: health.apiServerBuild, icon: "hammer", color: .purple)
                            }
                        }
                    }
                    
                    if let df = startupManager.diskUsage {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Disk Usage Breakdown")
                                .font(.title2)
                                .fontWeight(.bold)
                                .padding(.top, 10)
                            
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 15) {
                                DiskUsageCard(title: "Images", total: df.images.total, active: df.images.active, size: df.images.sizeInBytes, reclaimable: df.images.reclaimable)
                                DiskUsageCard(title: "Containers", total: df.containers.total, active: df.containers.active, size: df.containers.sizeInBytes, reclaimable: df.containers.reclaimable)
                                DiskUsageCard(title: "Local Volumes", total: df.volumes.total, active: df.volumes.active, size: df.volumes.sizeInBytes, reclaimable: df.volumes.reclaimable)
                            }
                        }
                    }
                }
                
                Spacer()
            }
            .padding()
        }
        .navigationTitle("Dashboard")
        .onAppear { startupManager.runChecks() }
        .onReceive(timer) { _ in
            if showDashboardContent && !isPruning {
                startupManager.runChecks()
            }
        }
        .onChange(of: startupManager.allPassed) { _, passed in
            if passed {
                withAnimation(.easeInOut(duration: 0.5)) {
                    showDashboardContent = true
                }
            }
        }
        .alert("Prune System?", isPresented: $showingPruneConfirmation) {
            Button("Prune Everything", role: .destructive) {
                Task {
                    isPruning = true
                    do {
                        try await systemManager.pruneSystem()
                    } catch {}
                    isPruning = false
                    startupManager.runChecks()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to prune your system? This will permanently delete all stopped containers, unused networks, unused volumes, and all images without at least one container instance.")
        }
    }
}

// MARK: - Startup Check Row

struct StartupCheckRow: View {
    let step: Int
    let title: String
    let status: CheckStatus
    var action: (() -> Void)? = nil
    var actionLabel: String = ""
    
    var body: some View {
        HStack(spacing: 14) {
            // Status indicator
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.15))
                    .frame(width: 36, height: 36)
                
                Group {
                    switch status {
                    case .pending:
                        Text("\(step)")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                    case .checking:
                        ProgressView()
                            .controlSize(.small)
                    case .passed:
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.green)
                    case .failed:
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.red)
                    }
                }
            }
            
            // Title and detail
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(status.detail)
                    .font(.subheadline)
                    .foregroundColor(statusDetailColor)
            }
            
            Spacer()
            
            // Action button (if failed and action available)
            if status.isFailed, let action = action {
                Button(action: action) {
                    Text(actionLabel)
                        .font(.subheadline)
                        .fontWeight(.medium)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 10)
        .animation(.easeInOut(duration: 0.3), value: status)
    }
    
    private var statusColor: Color {
        switch status {
        case .pending: return .gray
        case .checking: return .blue
        case .passed: return .green
        case .failed: return .red
        }
    }
    
    private var statusDetailColor: Color {
        switch status {
        case .pending: return .secondary
        case .checking: return .blue
        case .passed: return .green
        case .failed: return .red
        }
    }
}

struct DashboardCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .font(.title2)
                Text(title)
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.title3)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.1), radius: 5, x: 0, y: 2)
    }
}

struct DiskUsageCard: View {
    let title: String
    let total: Int
    let active: Int
    let size: UInt64
    let reclaimable: UInt64
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundColor(.primary)
            
            Divider()
            
            LabeledContent("Total Count", value: "\(total)")
            LabeledContent("Active Count", value: "\(active)")
            LabeledContent("Total Size", value: formatBytes(size))
            LabeledContent("Reclaimable", value: formatReclaimable(reclaimable, total: size))
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(10)
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
    }
}

struct VolumesView: View {
    @StateObject private var manager = VolumeManager()
    @ObservedObject var containerManager: ContainerManager
    @State private var showingCreate = false
    @State private var newName = ""
    @State private var newSize = ""
    @State private var selectedVolumeForInspect: VolumeConfiguration?
    @State private var volumeToDelete: String? = nil
    @State private var showingPruneConfirmation = false
    
    @State private var selectedVolumeForMount: VolumeConfiguration?
    @State private var mountContainerId = ""
    @State private var mountDestinationPath = ""
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.volumes) {
                TableColumn("Name", value: \.name)
                TableColumn("Driver", value: \.driver)
                TableColumn("Size") { volume in
                    Text(formatBytes(volume.sizeInBytes))
                }
                TableColumn("Status") { volume in
                    let inUse = manager.volumeUsage[volume.name] ?? false
                    Text(inUse ? "In Use" : "Unused")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(inUse ? .green : .secondary)
                }
                TableColumn("Actions") { volume in
                    HStack {
                        Button("Inspect") {
                            selectedVolumeForInspect = volume
                            manager.fetchInspect(name: volume.name)
                        }
                        Button("Mount") {
                            selectedVolumeForMount = volume
                            mountContainerId = containerManager.containers.first?.id ?? ""
                            mountDestinationPath = ""
                            containerManager.fetchContainers()
                        }
                        Button("Delete") {
                            volumeToDelete = volume.name
                        }
                        .foregroundColor(.red)
                    }
                }
            }
        }
        .navigationTitle("Volumes")
        .toolbar {
            Button(action: { showingCreate = true }) {
                Label("Create", systemImage: "plus")
            }
            Button(action: { showingPruneConfirmation = true }) {
                Label("Prune Unused", systemImage: "trash")
            }
            Button(action: { manager.fetchVolumes() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchVolumes() }
        .sheet(isPresented: $showingCreate) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Create Volume")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Volume Name").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. my-data", text: $newName)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Size").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 10G", text: $newSize)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                
                HStack {
                    Button("Cancel") { showingCreate = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Create") {
                        manager.createVolume(name: newName, size: newSize)
                        showingCreate = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .alert("Delete Volume?", isPresented: Binding(
            get: { volumeToDelete != nil },
            set: { if !$0 { volumeToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = volumeToDelete {
                    manager.deleteVolume(id: id)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let id = volumeToDelete {
                Text("Are you sure you want to permanently delete volume '\(id)'? All stored data in this volume will be lost.")
            }
        }
        .alert("Prune Unused Volumes?", isPresented: $showingPruneConfirmation) {
            Button("Prune", role: .destructive) {
                manager.pruneVolumes()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to prune all unused volumes? Any volumes that are not attached to an existing container will be permanently deleted.")
        }
        .sheet(item: $selectedVolumeForInspect) { volume in
            VStack(alignment: .leading, spacing: 10) {
                Text("Inspect Volume: \(volume.name)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.volumeInspect[volume.name] ?? "Loading properties...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedVolumeForInspect = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 500, height: 400)
        }
        .sheet(item: $selectedVolumeForMount) { volume in
            VStack(alignment: .leading, spacing: 15) {
                Text("Mount Volume '\(volume.name)' to Container")
                    .font(.title2)
                    .fontWeight(.bold)
                
                if let error = containerManager.errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(6)
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Select Container").font(.subheadline).foregroundColor(.secondary)
                        Picker("", selection: $mountContainerId) {
                            if containerManager.containers.isEmpty {
                                Text("No containers found").tag("")
                            } else {
                                ForEach(containerManager.containers) { container in
                                    Text(container.id).tag(container.id)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                        .disabled(containerManager.isRunningAction)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Destination Path in Container").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. /data", text: $mountDestinationPath)
                            .textFieldStyle(.roundedBorder)
                            .disabled(containerManager.isRunningAction)
                    }
                }
                
                if let selectedContainer = containerManager.containers.first(where: { $0.id == mountContainerId }) {
                    if selectedContainer.status == .running {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text("Saving will stop, recreate, and restart the container.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Text("Container is stopped. Volume will be attached immediately.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 4)
                    }
                }
                
                if containerManager.isRunningAction {
                    HStack {
                        Spacer()
                        ActionProgressView(status: containerManager.actionStatus, progress: containerManager.actionProgress)
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                
                HStack {
                    Button("Cancel") {
                        if containerManager.isRunningAction {
                            containerManager.cancelRunningAction()
                        } else {
                            selectedVolumeForMount = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    
                    Spacer()
                    
                    Button("Mount") {
                        if !mountContainerId.isEmpty && !mountDestinationPath.isEmpty {
                            containerManager.errorMessage = nil
                            containerManager.mountVolumeToContainer(containerId: mountContainerId, volume: volume, destination: mountDestinationPath.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(mountContainerId.isEmpty || mountDestinationPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || containerManager.isRunningAction)
                }
            }
            .padding()
            .frame(width: 450)
            .onChange(of: containerManager.isRunningAction) { _, isRunning in
                if !isRunning && containerManager.errorMessage == nil {
                    selectedVolumeForMount = nil
                }
            }
        }
    }
}

struct NetworksView: View {
    @StateObject private var manager = NetworkManager()
    @State private var showingCreate = false
    @State private var newName = ""
    @State private var newPlugin = "container-network-vmnet"
    @State private var newSubnet = ""
    @State private var isInternal = false
    @State private var selectedNetworkForInspect: NetworkResource?
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.networks) {
                TableColumn("Name", value: \.name)
                TableColumn("Plugin", value: \.configuration.plugin)
                TableColumn("Actions") { network in
                    HStack {
                        Button("Inspect") {
                            selectedNetworkForInspect = network
                            manager.fetchInspect(name: network.name)
                        }
                        Button("Delete") { manager.deleteNetwork(id: network.name) }
                            .foregroundColor(.red)
                    }
                }
            }
        }
        .navigationTitle("Networks")
        .toolbar {
            Button(action: { showingCreate = true }) {
                Label("Create", systemImage: "plus")
            }
            Button(action: { manager.pruneNetworks() }) {
                Label("Prune Unused", systemImage: "trash")
            }
            Button(action: { manager.fetchNetworks() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchNetworks() }
        .sheet(isPresented: $showingCreate) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Create Network")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Network Name").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. custom-net", text: $newName)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Plugin Name").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. container-network-vmnet", text: $newPlugin)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Subnet CIDR (optional)").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 172.16.0.0/24", text: $newSubnet)
                            .textFieldStyle(.roundedBorder)
                    }
                    Toggle("Internal (Host-only)", isOn: $isInternal)
                        .padding(.top, 5)
                }
                
                HStack {
                    Button("Cancel") { showingCreate = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Create") {
                        manager.createNetworkAdvanced(name: newName, plugin: newPlugin, subnet: newSubnet, isInternal: isInternal)
                        showingCreate = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(item: $selectedNetworkForInspect) { network in
            VStack(alignment: .leading, spacing: 10) {
                Text("Inspect Network: \(network.name)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.networkInspect[network.name] ?? "Loading properties...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedNetworkForInspect = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 500, height: 400)
        }
    }
}

struct MachinesView: View {
    @StateObject private var manager = MachineManager()
    @State private var showingCreate = false
    @State private var showingConfigure = false
    @State private var selectedMachineForLogs: MachineSnapshot?
    @State private var selectedMachineForInspect: MachineSnapshot?
    @State private var selectedMachineForConfigure: MachineSnapshot?
    @State private var machineToDelete: String? = nil
    
    @State private var newName = ""
    @State private var newImage = ""
    @State private var newCPUs = ""
    @State private var newMemory = ""
    
    // Configurations editing state
    @State private var configCPUs = ""
    @State private var configMemory = ""
    @State private var configVirtualization = false
    @State private var configKernel = ""
    @State private var configHomeMount = "rw"
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.machines) {
                TableColumn("ID") { machine in
                    HStack {
                        Text(machine.id)
                        if machine.id == manager.defaultMachineId {
                            Text("(Default)")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }
                    }
                }
                TableColumn("Status") { machine in
                    Text(machine.status.rawValue == "running" ? "Running" : "Stopped")
                        .foregroundColor(machine.status.rawValue == "running" ? .green : .secondary)
                }
                TableColumn("Resources") { machine in
                    Text("\(machine.bootConfig.cpus) CPU\(machine.bootConfig.cpus > 1 ? "s" : "") / \(machine.bootConfig.memory.formatted)")
                }
                TableColumn("Actions") { machine in
                    HStack {
                        if machine.status.rawValue == "running" {
                            Button("Stop") { manager.stopMachine(id: machine.id) }
                        } else {
                            Button("Start") { manager.startMachine(id: machine.id) }
                        }
                        
                        Button("Configure") {
                            selectedMachineForConfigure = machine
                            configCPUs = "\(machine.bootConfig.cpus)"
                            configMemory = machine.bootConfig.memory.formatted
                            configVirtualization = machine.bootConfig.virtualization
                            configKernel = machine.bootConfig.kernelPath?.string ?? ""
                            configHomeMount = machine.bootConfig.homeMount.rawValue
                        }
                        
                        Button("Logs") {
                            selectedMachineForLogs = machine
                            manager.fetchLogs(id: machine.id)
                        }
                        
                        Button("Inspect") {
                            selectedMachineForInspect = machine
                            manager.fetchInspect(id: machine.id)
                        }
                        
                        if machine.id != manager.defaultMachineId {
                            Button("Set Default") {
                                manager.setDefaultMachine(id: machine.id)
                            }
                        }
                        
                        Button("Delete") {
                            machineToDelete = machine.id
                        }
                        .foregroundColor(.red)
                    }
                }
            }
        }
        .alert("Delete Machine?", isPresented: Binding(
            get: { machineToDelete != nil },
            set: { if !$0 { machineToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = machineToDelete {
                    manager.deleteMachine(id: id)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let id = machineToDelete {
                Text("Are you sure you want to permanently delete the virtual machine '\(id)'? This will destroy all containers, images, volumes, and networks nested within this machine VM.")
            }
        }
        .navigationTitle("Machines")
        .toolbar {
            Button(action: { showingCreate = true }) {
                Label("Create", systemImage: "plus")
            }
            Button(action: { manager.fetchMachines() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchMachines() }
        .sheet(isPresented: $showingCreate) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Create Machine")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Name (optional)").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. default-vm", text: $newName)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Image").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. alpine:3.22", text: $newImage)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CPUs (optional)").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 2", text: $newCPUs)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Memory (optional)").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 2048MB", text: $newMemory)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                
                HStack {
                    Button("Cancel") { showingCreate = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Create") {
                        manager.createMachine(name: newName, image: newImage, cpus: newCPUs, memory: newMemory)
                        showingCreate = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newImage.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(item: $selectedMachineForConfigure) { machine in
            VStack(alignment: .leading, spacing: 15) {
                Text("Configure Machine: \(machine.id)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CPUs").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. 2", text: $configCPUs)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Memory").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. 2G", text: $configMemory)
                                .textFieldStyle(.roundedBorder)
                        }
                        Toggle("Nested Virtualization", isOn: $configVirtualization)
                            .padding(.vertical, 4)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Custom Kernel Path").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. /path/to/vmlinuz", text: $configKernel)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Home Mount Mode").font(.subheadline).foregroundColor(.secondary)
                            Picker("", selection: $configHomeMount) {
                                Text("Read-Write (rw)").tag("rw")
                                Text("Read-Only (ro)").tag("ro")
                                Text("None").tag("none")
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(.trailing, 5)
                }
                .frame(maxHeight: 400)
                
                HStack {
                    Button("Cancel") { selectedMachineForConfigure = nil }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Apply Changes") {
                        manager.setMachineConfig(id: machine.id, cpus: configCPUs, memory: configMemory, virtualization: configVirtualization, kernel: configKernel, homeMount: configHomeMount)
                        selectedMachineForConfigure = nil
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 450)
        }
        .sheet(item: $selectedMachineForLogs) { machine in
            VStack(alignment: .leading, spacing: 10) {
                Text("Machine Logs: \(machine.id)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.machineLogs[machine.id] ?? "Loading logs...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedMachineForLogs = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 600, height: 400)
        }
        .sheet(item: $selectedMachineForInspect) { machine in
            VStack(alignment: .leading, spacing: 10) {
                Text("Inspect Machine: \(machine.id)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.machineInspect[machine.id] ?? "Loading properties...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedMachineForInspect = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 500, height: 400)
        }
    }
}

struct BuilderView: View {
    @StateObject private var manager = BuilderManager()
    @State private var showingStart = false
    @State private var startCPUs = "2"
    @State private var startMemory = "2048mb"
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            if let builder = manager.builderContainer {
                Form {
                    Section(header: Text("Builder Status")) {
                        LabeledContent("ID", value: builder.id)
                        LabeledContent("Status", value: builder.status.rawValue.capitalized)
                        HStack {
                            if builder.status.rawValue == "running" {
                                Button("Stop Builder") { manager.stopBuilder() }
                            }
                            Button("Delete Builder") { manager.deleteBuilder() }
                                .foregroundColor(.red)
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                VStack(spacing: 20) {
                    Text("Builder is not running.")
                        .foregroundColor(.secondary)
                        .font(.title3)
                    
                    Button("Start Builder VM") {
                        showingStart = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Builder")
        .toolbar {
            Button(action: { manager.fetchStatus() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchStatus() }
        .sheet(isPresented: $showingStart) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Start Builder VM")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CPUs limit").font(.subheadline).foregroundColor(.secondary)
                        TextField("default: 2", text: $startCPUs)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Memory limit").font(.subheadline).foregroundColor(.secondary)
                        TextField("default: 2048mb", text: $startMemory)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                
                HStack {
                    Button("Cancel") { showingStart = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Start") {
                        manager.startBuilder(cpus: startCPUs, memory: startMemory)
                        showingStart = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 400)
        }
    }
}



struct ActionProgressView: View {
    let status: String
    let progress: Double?
    
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                #if PREMIUM
                if let proxy = UserDefaults.standard.string(forKey: "httpProxy"), !proxy.isEmpty {
                    Image(systemName: "globe.badge.chevron.backward")
                        .foregroundColor(.blue)
                    Text("Proxy: \(proxy)")
                        .foregroundColor(.blue)
                } else {
                    Image(systemName: "bolt.horizontal.fill")
                        .foregroundColor(.secondary)
                    Text("Direct Connection")
                        .foregroundColor(.secondary)
                }
                #else
                Image(systemName: "bolt.horizontal.fill")
                    .foregroundColor(.secondary)
                Text("Direct Connection")
                    .foregroundColor(.secondary)
                #endif
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(NSColor.windowBackgroundColor))
            .cornerRadius(6)
            
            if let fraction = progress {
                VStack(spacing: 6) {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .frame(width: 300)
                    
                    Text(String(format: "%.0f%% Completed", fraction * 100))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            
            Text(status)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 350)
                .lineLimit(2)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Core & Resource Views

struct ContainersView: View {
    @ObservedObject var manager: ContainerManager
    @StateObject private var volumeManager = VolumeManager()
    @State private var showingCreate = false
    @State private var selectedContainerForLogs: ContainerSnapshot?
    @State private var selectedContainerForInspect: ContainerSnapshot?
    
    // Creation parameters
    @State private var containerName = ""
    @State private var containerImage = ""
    @State private var containerEntrypoint = ""
    @State private var containerPorts = ""
    @State private var containerVolumes = ""
    @State private var containerEnv = ""
    @State private var useRosetta = true
    
    // Edit parameters
    @State private var selectedContainerForEdit: ContainerSnapshot?
    @State private var editContainerName = ""
    @State private var editContainerCPUs = ""
    @State private var editContainerMemory = ""
    
    private var isEditNameValid: Bool {
        let trimmed = editContainerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
    
    private var isEditCPUValid: Bool {
        guard let cpuVal = Int(editContainerCPUs.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return cpuVal > 0
    }
    
    private var isEditMemoryValid: Bool {
        return parseMemoryLimit(editContainerMemory) != nil
    }
    
    private var isEditFormValid: Bool {
        return isEditNameValid && isEditCPUValid && isEditMemoryValid
    }
    
    var body: some View {
        VStack {
            HStack {
                Image(systemName: "cpu")
                    .foregroundColor(.accentColor)
                Text(getHostCPUTopology())
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.1))
            .cornerRadius(8)
            .padding([.horizontal, .top])

            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.containers) {
                TableColumn("ID") { container in
                    Text(container.id.prefix(8))
                        .font(.system(.body, design: .monospaced))
                }
                TableColumn("OS") { container in
                    Text(container.platform.os.capitalized)
                }
                TableColumn("Image") { container in
                    Text(formatImageName(container.configuration.image.reference))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                TableColumn("Status") { container in
                    Text(container.status.rawValue.capitalized)
                        .foregroundColor(container.status.rawValue == "running" ? .green : .secondary)
                }
                TableColumn("CPU %") { container in
                    if container.status == .running {
                        Text(String(format: "%.1f%%", manager.cpuUsage[container.id] ?? 0.0))
                    } else {
                        Text("--")
                    }
                }
                TableColumn("Arch") { container in
                    Text(container.platform.architecture)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                TableColumn("Memory") { container in
                    if container.status == .running {
                        Text(formatBytes(manager.memoryUsage[container.id]))
                    } else {
                        Text("--")
                    }
                }
                TableColumn("Volume Size") { container in
                    Text(formatMountedVolumes(container, availableVolumes: volumeManager.volumes))
                        .lineLimit(2)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                TableColumn("Net Rx / Tx") { container in
                    if container.status == .running {
                        Text("\(formatBytes(manager.networkRx[container.id])) / \(formatBytes(manager.networkTx[container.id]))")
                    } else {
                        Text("--")
                    }
                }
                TableColumn("Actions") { container in
                    HStack {
                        if container.status.rawValue != "running" {
                            Button("Start") { manager.startContainer(id: container.id) }
                        } else {
                            Button("Stop") { manager.stopContainer(id: container.id) }
                            Button("Kill") { manager.killContainer(id: container.id) }
                                .foregroundColor(.orange)
                        }
                        
                        Button("Edit") {
                            selectedContainerForEdit = container
                            editContainerName = container.id
                            editContainerCPUs = String(container.configuration.resources.cpus)
                            editContainerMemory = formatMemoryBytesToUserString(container.configuration.resources.memoryInBytes)
                        }
                        
                        Button("Logs") {
                            selectedContainerForLogs = container
                            manager.fetchLogs(id: container.id)
                        }
                        
                        Button("Inspect") {
                            selectedContainerForInspect = container
                            manager.fetchInspect(id: container.id)
                        }
                        
                        Button("Delete") { manager.deleteContainer(id: container.id) }
                            .foregroundColor(.red)
                    }
                }
            }
        }
        .navigationTitle("Containers")
        .toolbar {
            Button(action: { showingCreate = true }) {
                Label("Run Container", systemImage: "play.fill")
            }
            Button(action: { manager.pruneContainers() }) {
                Label("Prune Stopped", systemImage: "trash")
            }
            Button(action: {
                manager.fetchContainers()
                volumeManager.fetchVolumes()
            }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear {
            manager.fetchContainers()
            volumeManager.fetchVolumes()
        }
        .sheet(isPresented: $showingCreate) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Run Container")
                    .font(.title2)
                    .fontWeight(.bold)
                
                if let error = manager.errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(6)
                }
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Name (optional)").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. my-app", text: $containerName)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Image Name").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. nginx:alpine", text: $containerImage)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Entrypoint Override").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. /bin/sh", text: $containerEntrypoint)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Publish Ports").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. 8080:80", text: $containerPorts)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Volumes").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. host_path:container_path", text: $containerVolumes)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Env Variables").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. KEY=VAL", text: $containerEnv)
                                .textFieldStyle(.roundedBorder)
                                .disabled(manager.isRunningAction)
                        }
                        Toggle("Use Rosetta translation", isOn: $useRosetta)
                            .padding(.top, 5)
                            .disabled(manager.isRunningAction)
                    }
                    .padding(.trailing, 5)
                }
                .frame(maxHeight: 400)
                
                if manager.isRunningAction {
                    HStack {
                        Spacer()
                        ActionProgressView(status: manager.actionStatus, progress: manager.actionProgress)
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                
                HStack {
                    Button("Cancel") {
                        if manager.isRunningAction {
                            manager.cancelRunningAction()
                        } else {
                            showingCreate = false
                        }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("Run") {
                        manager.errorMessage = nil
                        manager.runContainer(name: containerName, image: containerImage, entrypoint: containerEntrypoint, ports: containerPorts, volumes: containerVolumes, env: containerEnv, useRosetta: useRosetta)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(containerImage.isEmpty || manager.isRunningAction)
                }
            }
            .padding()
            .frame(width: 450)
            .onChange(of: manager.isRunningAction) { _, isRunning in
                if !isRunning && manager.errorMessage == nil {
                    showingCreate = false
                }
            }
        }
        .sheet(item: $selectedContainerForLogs) { container in
            VStack(alignment: .leading, spacing: 10) {
                Text("Container Logs: \(container.id.prefix(12))")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.containerLogs[container.id] ?? "Loading stdout/stderr logs...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedContainerForLogs = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 600, height: 400)
        }
        .sheet(item: $selectedContainerForInspect) { container in
            VStack(alignment: .leading, spacing: 10) {
                Text("Inspect Container: \(container.id.prefix(12))")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.containerInspect[container.id] ?? "Loading properties...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedContainerForInspect = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 500, height: 400)
        }
        .sheet(item: $selectedContainerForEdit) { container in
            VStack(alignment: .leading, spacing: 15) {
                Text("Edit Container: \(container.id.prefix(12))")
                    .font(.title2)
                    .fontWeight(.bold)
                
                if let error = manager.errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(6)
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Container Name").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. my-app", text: $editContainerName)
                            .textFieldStyle(.roundedBorder)
                            .disabled(manager.isRunningAction)
                        if !editContainerName.isEmpty && !isEditNameValid {
                            Text("⚠️ Name must be alphanumeric with no spaces (hyphens, dots, underscores allowed).")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Allocated CPUs").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 4", text: $editContainerCPUs)
                            .textFieldStyle(.roundedBorder)
                            .disabled(manager.isRunningAction)
                        if !editContainerCPUs.isEmpty && !isEditCPUValid {
                            Text("⚠️ CPUs must be a positive integer.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Allocated Memory").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. 1G or 512M", text: $editContainerMemory)
                            .textFieldStyle(.roundedBorder)
                            .disabled(manager.isRunningAction)
                        if !editContainerMemory.isEmpty && !isEditMemoryValid {
                            Text("⚠️ Memory format is invalid. Use e.g. 512M, 2G.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
                
                if container.status == .running {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("Saving will stop, recreate, and restart this container.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    .padding(.vertical, 4)
                } else {
                    Text("Container is stopped. Changes will take effect immediately.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)
                }
                
                if manager.isRunningAction {
                    HStack {
                        Spacer()
                        ActionProgressView(status: manager.actionStatus, progress: manager.actionProgress)
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                
                HStack {
                    Button("Cancel") {
                        if manager.isRunningAction {
                            manager.cancelRunningAction()
                        } else {
                            selectedContainerForEdit = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    
                    Spacer()
                    
                    Button("Save") {
                        if let cpuVal = Int(editContainerCPUs.trimmingCharacters(in: .whitespacesAndNewlines)),
                           let memVal = parseMemoryLimit(editContainerMemory) {
                            manager.errorMessage = nil
                            manager.updateContainer(id: container.id, newName: editContainerName.trimmingCharacters(in: .whitespacesAndNewlines), cpus: cpuVal, memoryBytes: memVal)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isEditFormValid || manager.isRunningAction)
                }
            }
            .padding()
            .frame(width: 450)
            .onChange(of: manager.isRunningAction) { _, isRunning in
                if !isRunning && manager.errorMessage == nil {
                    selectedContainerForEdit = nil
                }
            }
        }
    }
}

struct ImagesView: View {
    @StateObject private var manager = ImageManager()
    @State private var showingPull = false
    @State private var showingBuild = false
    @State private var showingTag = false
    @State private var showingSave = false
    @State private var showingLoad = false
    @State private var selectedImageForInspect: ClientImage?
    @State private var selectedImageForTag: ClientImage?
    @State private var selectedImageForSave: ClientImage?
    
    @State private var newReference = ""
    
    // Tag configurations
    @State private var tagTarget = ""
    
    // Save/Load paths
    @State private var savePath = ""
    @State private var loadPath = ""
    
    // Build context parameters
    @State private var buildContext = ""
    @State private var buildTag = ""
    @State private var buildDockerfile = ""
    @State private var buildCPUs = ""
    @State private var buildMemory = ""
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.images) {
                TableColumn("Reference", value: \.reference)
                TableColumn("Actions") { image in
                    HStack {
                        Button("Tag") {
                            selectedImageForTag = image
                            tagTarget = ""
                        }
                        Button("Push") {
                            manager.pushImage(reference: image.reference)
                        }
                        Button("Export (Save)") {
                            selectedImageForSave = image
                            savePath = ""
                        }
                        Button("Inspect") {
                            selectedImageForInspect = image
                            manager.fetchInspect(reference: image.reference)
                        }
                        Button("Delete") {
                            manager.deleteImage(id: image.reference)
                        }
                        .foregroundColor(.red)
                    }
                }
            }
        }
        .navigationTitle("Images")
        .toolbar {
            Button(action: { showingPull = true }) {
                Label("Pull Image", systemImage: "square.and.arrow.down")
            }
            Button(action: { showingBuild = true }) {
                Label("Build Context", systemImage: "hammer.fill")
            }
            Button(action: { showingLoad = true }) {
                Label("Import (Load)", systemImage: "square.and.arrow.up")
            }
            Button(action: { manager.pruneImages() }) {
                Label("Prune Unused", systemImage: "trash")
            }
            Button(action: { manager.fetchImages() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchImages() }
        .sheet(isPresented: $showingPull) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Pull Image")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Image Reference").font(.subheadline).foregroundColor(.secondary)
                    TextField("e.g. alpine:latest or ubuntu:22.04", text: $newReference)
                        .textFieldStyle(.roundedBorder)
                        .disabled(manager.isPulling)
                }
                
                if manager.isPulling {
                    HStack {
                        Spacer()
                        ActionProgressView(status: manager.actionStatus, progress: manager.actionProgress)
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                
                HStack {
                    Button("Cancel") {
                        if manager.isPulling {
                            manager.cancelRunningAction()
                        } else {
                            showingPull = false
                        }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button(manager.isPulling ? "Pulling..." : "Pull") {
                        Task {
                            await manager.pullImage(reference: newReference)
                            if manager.errorMessage == nil {
                                showingPull = false
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newReference.isEmpty || manager.isPulling)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(isPresented: $showingBuild) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Build OCI Image")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Context Folder Path").font(.subheadline).foregroundColor(.secondary)
                            TextField("default: .", text: $buildContext)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Image Tag").font(.subheadline).foregroundColor(.secondary)
                            TextField("e.g. custom:latest", text: $buildTag)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Dockerfile Path (optional)").font(.subheadline).foregroundColor(.secondary)
                            TextField("default: ContextPath/Dockerfile", text: $buildDockerfile)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CPUs").font(.subheadline).foregroundColor(.secondary)
                            TextField("default: 2", text: $buildCPUs)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Memory limit").font(.subheadline).foregroundColor(.secondary)
                            TextField("default: 2048MB", text: $buildMemory)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        if manager.isBuilding {
                            ProgressView("Building image...")
                                .padding(.vertical, 5)
                        }
                        
                        if !manager.buildLogs.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Build Output").font(.caption).foregroundColor(.secondary)
                                ScrollView {
                                    Text(manager.buildLogs)
                                        .font(.system(.body, design: .monospaced))
                                        .padding()
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color(NSColor.controlBackgroundColor))
                                        .cornerRadius(8)
                                }
                                .frame(height: 150)
                            }
                        }
                    }
                    .padding(.trailing, 5)
                }
                .frame(maxHeight: 450)
                
                HStack {
                    Button("Cancel") { showingBuild = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button(manager.isBuilding ? "Building..." : "Build") {
                        manager.buildImage(contextDir: buildContext, tag: buildTag, dockerfile: buildDockerfile, cpus: buildCPUs, memory: buildMemory)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(manager.isBuilding || buildTag.isEmpty)
                }
            }
            .padding()
            .frame(width: 500)
        }
        .sheet(item: $selectedImageForTag) { image in
            VStack(alignment: .leading, spacing: 15) {
                Text("Tag Image: \(image.reference)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Target Tag").font(.subheadline).foregroundColor(.secondary)
                    TextField("e.g. my-registry.com/app:v1", text: $tagTarget)
                        .textFieldStyle(.roundedBorder)
                }
                
                HStack {
                    Button("Cancel") { selectedImageForTag = nil }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Tag") {
                        manager.tagImage(source: image.reference, target: tagTarget)
                        selectedImageForTag = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(tagTarget.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(item: $selectedImageForSave) { image in
            VStack(alignment: .leading, spacing: 15) {
                Text("Export Image: \(image.reference)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Output Tar Path").font(.subheadline).foregroundColor(.secondary)
                    TextField("e.g. ~/Desktop/image.tar", text: $savePath)
                        .textFieldStyle(.roundedBorder)
                }
                
                HStack {
                    Button("Cancel") { selectedImageForSave = nil }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Export") {
                        manager.saveImage(reference: image.reference, outputPath: savePath)
                        selectedImageForSave = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(savePath.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(isPresented: $showingLoad) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Import (Load) Image")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Input Tar Path").font(.subheadline).foregroundColor(.secondary)
                    TextField("e.g. ~/Desktop/image.tar", text: $loadPath)
                        .textFieldStyle(.roundedBorder)
                }
                
                HStack {
                    Button("Cancel") { showingLoad = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Import") {
                        manager.loadImage(inputPath: loadPath)
                        showingLoad = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(loadPath.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .sheet(item: $selectedImageForInspect) { image in
            VStack(alignment: .leading, spacing: 10) {
                Text("Inspect Image: \(image.reference)")
                    .font(.title2)
                    .fontWeight(.bold)
                
                ScrollView {
                    Text(manager.imageInspect[image.reference] ?? "Loading properties...")
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                }
                
                HStack {
                    Spacer()
                    Button("Close") { selectedImageForInspect = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 500, height: 400)
        }
    }
}

struct RegistriesView: View {
    @StateObject private var manager = RegistryManager()
    @State private var showingAdd = false
    @State private var selectedRegistry: RegistryResource? = nil
    
    // Form fields for Add
    @State private var newServer = ""
    @State private var newUser = ""
    @State private var newPass = ""
    
    // Editing details state (for currently selected registry)
    @State private var editUser = ""
    @State private var editPass = ""
    
    // Testing state
    @State private var isTesting = false
    @State private var testResultMessage: String? = nil
    @State private var testResultSuccess = false
    
    // Confirmation dialog state
    @State private var registryToDelete: RegistryResource? = nil
    
    var body: some View {
        NavigationSplitView {
            List(manager.registries, selection: $selectedRegistry) { registry in
                NavigationLink(value: registry) {
                    HStack(spacing: 10) {
                        Image(systemName: "server.rack")
                            .foregroundColor(.blue)
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(registry.name)
                                .font(.headline)
                            Text(registry.username)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Registries")
            #if PREMIUM
            .toolbar {
                Button(action: {
                    newServer = ""
                    newUser = ""
                    newPass = ""
                    showingAdd = true
                }) {
                    Label("Add", systemImage: "plus")
                }
            }
            #endif
        } detail: {
            if let registry = selectedRegistry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 25) {
                        let isAnonymous = registry.username == "anonymous"
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text(registry.name)
                                .font(.largeTitle)
                                .fontWeight(.bold)
                            
                            HStack(spacing: 6) {
                                Image(systemName: isAnonymous ? "lock.open.fill" : "lock.shield.fill")
                                    .foregroundColor(isAnonymous ? .gray : .green)
                                Text(isAnonymous ? "Public / Anonymous Registry (No authentication)" : "Stored Securely in macOS Keychain")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Divider()
                        
                        VStack(alignment: .leading, spacing: 15) {
                            Text(isAnonymous ? "Configure Credentials" : "Modify Credentials")
                                .font(.title3)
                                .fontWeight(.semibold)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Username").font(.subheadline).foregroundColor(.secondary)
                                TextField("Username", text: $editUser)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 350)
                            }
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text("New Password / Token (optional)").font(.subheadline).foregroundColor(.secondary)
                                SecureField("Password", text: $editPass)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 350)
                            }
                            
                            HStack(spacing: 12) {
                                Button("Save Changes") {
                                    manager.updateRegistry(server: registry.name, user: editUser, pass: editPass)
                                    selectedRegistry = manager.registries.first(where: { $0.name == registry.name })
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(editUser.isEmpty)
                                
                                Button(action: {
                                    Task {
                                        isTesting = true
                                        testResultMessage = nil
                                        let (success, msg) = await manager.testRegistryConnection(server: registry.name, user: editUser, pass: editPass)
                                        isTesting = false
                                        testResultSuccess = success
                                        testResultMessage = msg
                                    }
                                }) {
                                    if isTesting {
                                        HStack(spacing: 5) {
                                            ProgressView().controlSize(.small)
                                            Text("Testing...")
                                        }
                                    } else {
                                        Text("Test Connection")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isTesting || editUser.isEmpty)
                            }
                        }
                        
                        if let result = testResultMessage {
                            HStack(spacing: 8) {
                                Image(systemName: testResultSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundColor(testResultSuccess ? .green : .red)
                                    .font(.headline)
                                Text(result)
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background((testResultSuccess ? Color.green : Color.red).opacity(0.1))
                            .cornerRadius(8)
                            .frame(maxWidth: 500)
                        }
                        
                        if !isAnonymous {
                            Divider()
                            
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Danger Zone")
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.red)
                                
                                Text("Removing registry credentials will prevent you from pulling private images or pushing images to this server.")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                
                                Button("Remove Credentials") {
                                    registryToDelete = registry
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                            }
                        }
                    }
                    .padding(30)
                }
                .onChange(of: registry) { _, newReg in
                    editUser = newReg.username == "anonymous" ? "" : newReg.username
                    editPass = ""
                    testResultMessage = nil
                }
                .onAppear {
                    editUser = registry.username == "anonymous" ? "" : registry.username
                    editPass = ""
                    testResultMessage = nil
                }
            } else {
                VStack(spacing: 15) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 60))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("Select a Registry")
                        .font(.title2)
                        .fontWeight(.medium)
                        .foregroundColor(.secondary)
                    Text("Select a configured registry endpoint from the sidebar or add a new one to view details.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 300)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            manager.fetchRegistries()
            if selectedRegistry == nil {
                selectedRegistry = manager.registries.first
            }
        }
        .sheet(isPresented: $showingAdd) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Add Registry")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Server").font(.subheadline).foregroundColor(.secondary)
                        TextField("e.g. docker.io", text: $newServer)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Username").font(.subheadline).foregroundColor(.secondary)
                        TextField("Username", text: $newUser)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Password").font(.subheadline).foregroundColor(.secondary)
                        SecureField("Password", text: $newPass)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                
                HStack {
                    Button("Cancel") { showingAdd = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Add") {
                        manager.addRegistry(server: newServer, user: newUser, pass: newPass)
                        showingAdd = false
                        selectedRegistry = manager.registries.first(where: { $0.name == newServer })
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newServer.isEmpty || newUser.isEmpty)
                }
            }
            .padding()
            .frame(width: 400)
        }
        .alert("Remove Credentials?", isPresented: Binding(
            get: { registryToDelete != nil },
            set: { if !$0 { registryToDelete = nil } }
        )) {
            Button("Remove", role: .destructive) {
                if let registry = registryToDelete {
                    manager.deleteRegistry(registry)
                    selectedRegistry = manager.registries.first
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let registry = registryToDelete {
                Text("Are you sure you want to remove the credentials for '\(registry.name)'? You will be logged out of this registry.")
            }
        }
    }
}
