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
        }
    }
}

struct ContentView: View {
    @State private var selection: NavigationItem? = .dashboard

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
                    ForEach([NavigationItem.machines, .registries, .builder], id: \.self) { item in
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
                    ContainersView()
                case .images:
                    ImagesView()
                case .volumes:
                    VolumesView()
                case .networks:
                    NetworksView()
                case .machines:
                    MachinesView()
                case .registries:
                    RegistriesView()
                case .builder:
                    BuilderView()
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

// MARK: - Views

struct DashboardView: View {
    @StateObject private var startupManager = StartupCheckManager()
    @State private var isPruning = false
    @State private var showDashboardContent = false
    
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
                            isPruning = true
                            let pruner = SystemManager()
                            pruner.pruneSystem()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                isPruning = false
                                startupManager.runChecks()
                            }
                        }) {
                            Label(isPruning ? "Pruning..." : "Prune System", systemImage: "trash.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(isPruning)
                    }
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
        .onChange(of: startupManager.allPassed) { _, passed in
            if passed {
                withAnimation(.easeInOut(duration: 0.5)) {
                    showDashboardContent = true
                }
            }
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
    @State private var showingCreate = false
    @State private var newName = ""
    @State private var newSize = ""
    @State private var selectedVolumeForInspect: VolumeConfiguration?
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.volumes) {
                TableColumn("Name", value: \.name)
                TableColumn("Driver", value: \.driver)
                TableColumn("Actions") { volume in
                    HStack {
                        Button("Inspect") {
                            selectedVolumeForInspect = volume
                            manager.fetchInspect(name: volume.name)
                        }
                        Button("Delete") { manager.deleteVolume(id: volume.name) }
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
            Button(action: { manager.pruneVolumes() }) {
                Label("Prune Unused", systemImage: "trash")
            }
            Button(action: { manager.fetchVolumes() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchVolumes() }
        .sheet(isPresented: $showingCreate) {
            Form {
                Section(header: Text("Create Volume")) {
                    TextField("Volume Name", text: $newName)
                    TextField("Size (e.g. 10G)", text: $newSize)
                    HStack {
                        Button("Cancel") { showingCreate = false }
                        Spacer()
                        Button("Create") {
                            manager.createVolume(name: newName, size: newSize)
                            showingCreate = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 300)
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
            Form {
                Section(header: Text("Create Network")) {
                    TextField("Network Name", text: $newName)
                    TextField("Plugin Name", text: $newPlugin)
                    TextField("Subnet CIDR (optional)", text: $newSubnet)
                    Toggle("Internal (Host-only)", isOn: $isInternal)
                    
                    HStack {
                        Button("Cancel") { showingCreate = false }
                        Spacer()
                        Button("Create") {
                            manager.createNetworkAdvanced(name: newName, plugin: newPlugin, subnet: newSubnet, isInternal: isInternal)
                            showingCreate = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 320)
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
                TableColumn("Actions") { machine in
                    HStack {
                        if machine.status.rawValue == "running" {
                            Button("Stop") { manager.stopMachine(id: machine.id) }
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
                        
                        Button("Delete") { manager.deleteMachine(id: machine.id) }
                            .foregroundColor(.red)
                    }
                }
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
            Form {
                Section(header: Text("Create Machine")) {
                    TextField("Name (optional)", text: $newName)
                    TextField("Image (e.g. alpine:3.22)", text: $newImage)
                    TextField("CPUs (optional)", text: $newCPUs)
                    TextField("Memory (optional)", text: $newMemory)
                    HStack {
                        Button("Cancel") { showingCreate = false }
                        Spacer()
                        Button("Create") {
                            manager.createMachine(name: newName, image: newImage, cpus: newCPUs, memory: newMemory)
                            showingCreate = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newImage.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 300)
        }
        .sheet(item: $selectedMachineForConfigure) { machine in
            Form {
                Section(header: Text("Configure Machine: \(machine.id)")) {
                    TextField("CPUs", text: $configCPUs)
                    TextField("Memory (e.g. 2G)", text: $configMemory)
                    Toggle("Nested Virtualization", isOn: $configVirtualization)
                    TextField("Custom Kernel Path", text: $configKernel)
                    Picker("Home Mount Mode", selection: $configHomeMount) {
                        Text("Read-Write (rw)").tag("rw")
                        Text("Read-Only (ro)").tag("ro")
                        Text("None").tag("none")
                    }
                    
                    HStack {
                        Button("Cancel") { selectedMachineForConfigure = nil }
                        Spacer()
                        Button("Apply Changes") {
                            manager.setMachineConfig(id: machine.id, cpus: configCPUs, memory: configMemory, virtualization: configVirtualization, kernel: configKernel, homeMount: configHomeMount)
                            selectedMachineForConfigure = nil
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding()
            .frame(width: 320)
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
            Form {
                Section(header: Text("Start Builder VM")) {
                    TextField("CPUs limit (default: 2)", text: $startCPUs)
                    TextField("Memory limit (default: 2048mb)", text: $startMemory)
                    HStack {
                        Button("Cancel") { showingStart = false }
                        Spacer()
                        Button("Start") {
                            manager.startBuilder(cpus: startCPUs, memory: startMemory)
                            showingStart = false
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding()
            .frame(width: 300)
        }
    }
}

// MARK: - Core & Resource Views

struct ContainersView: View {
    @StateObject private var manager = ContainerManager()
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
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.containers) {
                TableColumn("ID") { container in
                    Text(container.id.prefix(8))
                        .font(.system(.body, design: .monospaced))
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
                TableColumn("Memory") { container in
                    if container.status == .running {
                        Text(formatBytes(manager.memoryUsage[container.id]))
                    } else {
                        Text("--")
                    }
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
            Button(action: { manager.fetchContainers() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear {
            manager.fetchContainers()
        }
        .sheet(isPresented: $showingCreate) {
            Form {
                Section(header: Text("Run Container")) {
                    TextField("Name (optional)", text: $containerName)
                    TextField("Image Name (e.g. nginx:alpine)", text: $containerImage)
                    TextField("Entrypoint Override", text: $containerEntrypoint)
                    TextField("Publish Ports (e.g. 8080:80)", text: $containerPorts)
                    TextField("Volumes (e.g. host_path:container_path)", text: $containerVolumes)
                    TextField("Env Variables (e.g. KEY=VAL)", text: $containerEnv)
                    Toggle("Use Rosetta translation", isOn: $useRosetta)
                    
                    HStack {
                        Button("Cancel") { showingCreate = false }
                        Spacer()
                        Button("Run") {
                            manager.runContainer(name: containerName, image: containerImage, entrypoint: containerEntrypoint, ports: containerPorts, volumes: containerVolumes, env: containerEnv, useRosetta: useRosetta)
                            showingCreate = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(containerImage.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 350)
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
            Form {
                Section(header: Text("Pull Image")) {
                    TextField("Image Reference (e.g. alpine:latest)", text: $newReference)
                    HStack {
                        Button("Cancel") { showingPull = false }
                        Spacer()
                        Button("Pull") {
                            manager.pullImage(reference: newReference)
                            showingPull = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newReference.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 300)
        }
        .sheet(isPresented: $showingBuild) {
            Form {
                Section(header: Text("Build OCI Image")) {
                    TextField("Context Folder Path (default: .)", text: $buildContext)
                    TextField("Image Tag (e.g. custom:latest)", text: $buildTag)
                    TextField("Dockerfile Path (optional)", text: $buildDockerfile)
                    TextField("CPUs (default: 2)", text: $buildCPUs)
                    TextField("Memory limit (default: 2048MB)", text: $buildMemory)
                    
                    if manager.isBuilding {
                        ProgressView("Building image...")
                    }
                    
                    if !manager.buildLogs.isEmpty {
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
                    
                    HStack {
                        Button("Cancel") { showingBuild = false }
                        Spacer()
                        Button(manager.isBuilding ? "Building..." : "Build") {
                            manager.buildImage(contextDir: buildContext, tag: buildTag, dockerfile: buildDockerfile, cpus: buildCPUs, memory: buildMemory)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(manager.isBuilding || buildTag.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 500)
        }
        .sheet(item: $selectedImageForTag) { image in
            Form {
                Section(header: Text("Tag Image: \(image.reference)")) {
                    TextField("Target Tag (e.g. my-registry.com/app:v1)", text: $tagTarget)
                    HStack {
                        Button("Cancel") { selectedImageForTag = nil }
                        Spacer()
                        Button("Tag") {
                            manager.tagImage(source: image.reference, target: tagTarget)
                            selectedImageForTag = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(tagTarget.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 300)
        }
        .sheet(item: $selectedImageForSave) { image in
            Form {
                Section(header: Text("Export Image: \(image.reference)")) {
                    TextField("Output Tar Path (e.g. ~/Desktop/image.tar)", text: $savePath)
                    HStack {
                        Button("Cancel") { selectedImageForSave = nil }
                        Spacer()
                        Button("Export") {
                            manager.saveImage(reference: image.reference, outputPath: savePath)
                            selectedImageForSave = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(savePath.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 320)
        }
        .sheet(isPresented: $showingLoad) {
            Form {
                Section(header: Text("Import (Load) Image")) {
                    TextField("Input Tar Path (e.g. ~/Desktop/image.tar)", text: $loadPath)
                    HStack {
                        Button("Cancel") { showingLoad = false }
                        Spacer()
                        Button("Import") {
                            manager.loadImage(inputPath: loadPath)
                            showingLoad = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(loadPath.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 320)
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
    @State private var newServer = ""
    @State private var newUser = ""
    @State private var newPass = ""
    
    var body: some View {
        VStack {
            if let error = manager.errorMessage {
                Text(error).foregroundColor(.red).padding()
            }
            
            Table(manager.registries) {
                TableColumn("Server") { registry in
                    Text(registry.name)
                }
                TableColumn("Username") { registry in
                    Text(registry.username)
                }
                TableColumn("Actions") { registry in
                    Button("Delete") {
                        manager.deleteRegistry(registry)
                    }
                    .foregroundColor(.red)
                }
            }
        }
        .navigationTitle("Registries")
        .toolbar {
            Button(action: { showingAdd = true }) {
                Label("Add", systemImage: "plus")
            }
            Button(action: { manager.fetchRegistries() }) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .onAppear { manager.fetchRegistries() }
        .sheet(isPresented: $showingAdd) {
            Form {
                Section(header: Text("Add Registry")) {
                    TextField("Server (e.g. docker.io)", text: $newServer)
                    TextField("Username", text: $newUser)
                    SecureField("Password", text: $newPass)
                    HStack {
                        Button("Cancel") { showingAdd = false }
                        Spacer()
                        Button("Add") {
                            manager.addRegistry(server: newServer, user: newUser, pass: newPass)
                            showingAdd = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newServer.isEmpty || newUser.isEmpty)
                    }
                }
            }
            .padding()
            .frame(width: 300)
        }
    }
}
