import SwiftUI
import ContainerAPIClient
import ContainerResource
import ContainerizationOCI
import Containerization
import ContainerImagesServiceClient
import MachineAPIClient
import Foundation
import Darwin

public func getHostCPUTopology() -> String {
    var performanceCores: Int32 = 0
    var efficiencyCores: Int32 = 0
    var size = MemoryLayout<Int32>.size
    
    sysctlbyname("hw.perflevel0.physicalcpu", &performanceCores, &size, nil, 0)
    sysctlbyname("hw.perflevel1.physicalcpu", &efficiencyCores, &size, nil, 0)
    
    if performanceCores > 0 || efficiencyCores > 0 {
        return "Host Mac: \(performanceCores) Performance, \(efficiencyCores) Efficiency Cores"
    }
    return "Host Mac: Apple Silicon"
}

extension ContainerSnapshot: Identifiable {}
extension MachineSnapshot: Identifiable {
    public var id: String { return configuration.id }
}
extension ClientImage: Identifiable {
    public var id: String { return reference }
}
extension RegistryResource: Hashable {
    public static func == (lhs: RegistryResource, rhs: RegistryResource) -> Bool {
        return lhs.name == rhs.name
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }
}

private func resolveContainerPath() -> String {
    let searchPaths = [
        "/usr/bin/container",
        "/usr/local/bin/container",
        "/opt/homebrew/bin/container"
    ]
    for path in searchPaths {
        if FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
    }
    return "/usr/bin/container" // Fallback
}

private func configureProcessEnvironment(_ process: Foundation.Process) {
    var env = ProcessInfo.processInfo.environment
    let paths = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin", "/opt/homebrew/bin"]
    let existingPath = env["PATH"] ?? ""
    env["PATH"] = (paths + [existingPath]).joined(separator: ":")
    
    // Inject httpProxy if present in UserDefaults
    #if PREMIUM
    if let proxy = UserDefaults.standard.string(forKey: "httpProxy"), !proxy.isEmpty {
        env["HTTP_PROXY"] = proxy
        env["HTTPS_PROXY"] = proxy
        env["ALL_PROXY"] = proxy
        env["http_proxy"] = proxy
        env["https_proxy"] = proxy
        env["all_proxy"] = proxy
    }
    #endif
    
    process.environment = env
}

private func cleanProcessErrorMessage(_ rawError: String) -> String {
    let lines = rawError.components(separatedBy: .newlines)
    let cleanLines = lines.filter { line in
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        // Filter out terminal progress indicators like [1/6] Fetching image...
        if trimmed.hasPrefix("[") && trimmed.contains("]") {
            return false
        }
        return true
    }
    
    if cleanLines.isEmpty {
        return lines.last(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? rawError
    }
    
    return cleanLines.joined(separator: "\n")
}

private func runProcessAndCaptureError(arguments: [String]) async -> String? {
    await Task.detached(priority: .background) { () -> String? in
        let process = Foundation.Process()
        process.executableURL = URL(fileURLWithPath: resolveContainerPath())
        process.arguments = arguments
        configureProcessEnvironment(process)
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let cleaned = cleanProcessErrorMessage(output)
                return cleaned.isEmpty ? "Process failed with exit code \(process.terminationStatus)" : cleaned
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }.value
}

private func runProcessWithProgress(
    process: Foundation.Process,
    arguments: [String],
    onProgress: @MainActor @escaping (Double?, String) -> Void
) async -> String? {
    await Task.detached(priority: .background) { () -> String? in
        process.executableURL = URL(fileURLWithPath: resolveContainerPath())
        process.arguments = arguments
        configureProcessEnvironment(process)
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        do {
            try process.run()
            
            let fileHandle = pipe.fileHandleForReading
            var outputData = Data()
            
            for try await line in fileHandle.bytes.lines {
                if let lineData = line.data(using: .utf8) {
                    outputData.append(lineData)
                    outputData.append(contentsOf: [10]) // newline
                }
                
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }
                
                if trimmed.hasPrefix("[") {
                    let scanner = Scanner(string: trimmed)
                    _ = scanner.scanString("[")
                    if let currentVal = scanner.scanInt(),
                       scanner.scanString("/") != nil,
                       let totalVal = scanner.scanInt(),
                       scanner.scanString("]") != nil {
                        
                        let remaining = scanner.string.suffix(from: scanner.currentIndex)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        
                        let fraction = Double(currentVal) / Double(max(1, totalVal))
                        await onProgress(fraction, remaining)
                    } else {
                        await onProgress(nil, trimmed)
                    }
                } else {
                    await onProgress(nil, trimmed)
                }
            }
            
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                if process.terminationReason == .uncaughtSignal {
                    return "Operation cancelled by user"
                }
                let output = String(data: outputData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let cleaned = cleanProcessErrorMessage(output)
                return cleaned.isEmpty ? "Process failed with exit code \(process.terminationStatus)" : cleaned
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }.value
}

// MARK: - Startup Health Check Manager

enum CheckStatus: Equatable {
    case pending
    case checking
    case passed(String)
    case failed(String)
    
    var isPassed: Bool {
        if case .passed = self { return true }
        return false
    }
    
    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
    
    var detail: String {
        switch self {
        case .pending: return "Waiting..."
        case .checking: return "Checking..."
        case .passed(let msg): return msg
        case .failed(let msg): return msg
        }
    }
}

@MainActor
class StartupCheckManager: ObservableObject {
    @Published var macOSCheck: CheckStatus = .pending
    @Published var cliCheck: CheckStatus = .pending
    @Published var daemonCheck: CheckStatus = .pending
    @Published var readyCheck: CheckStatus = .pending
    @Published var systemHealth: SystemHealth?
    @Published var diskUsage: DiskUsageStats?
    
    var allPassed: Bool {
        macOSCheck.isPassed && cliCheck.isPassed && daemonCheck.isPassed && readyCheck.isPassed
    }
    
    func runChecks() {
        Task {
            // Step 1: Check macOS version
            macOSCheck = .checking
            try? await Task.sleep(for: .milliseconds(400))
            
            let osVersion = ProcessInfo.processInfo.operatingSystemVersion
            let versionString = "\(osVersion.majorVersion).\(osVersion.minorVersion)"
            
            if osVersion.majorVersion >= 15 {
                macOSCheck = .passed("macOS \(versionString)")
            } else {
                macOSCheck = .failed("macOS 15+ required. Current: \(versionString)")
                return
            }
            
            // Step 2: Check container CLI is installed
            cliCheck = .checking
            try? await Task.sleep(for: .milliseconds(400))
            
            let cliInstalled = checkContainerCLI()
            if cliInstalled {
                cliCheck = .passed("Installed")
            } else {
                cliCheck = .failed("Apple Container is not installed.")
                return
            }
            
            // Step 3: Connect to container daemon
            daemonCheck = .checking
            
            var daemonConnected = false
            for attempt in 1...3 {
                do {
                    let health = try await ClientHealthCheck.ping(timeout: .seconds(5))
                    self.systemHealth = health
                    daemonCheck = .passed("Connected (v\(health.apiServerVersion))")
                    daemonConnected = true
                    break
                } catch {
                    if attempt < 3 {
                        try? await Task.sleep(for: .seconds(2))
                    }
                }
            }
            
            if !daemonConnected {
                daemonCheck = .failed("Daemon is not running.")
                return
            }
            
            // Step 4: All systems go
            readyCheck = .checking
            try? await Task.sleep(for: .milliseconds(300))
            
            // Fetch disk usage for the dashboard
            do {
                self.diskUsage = try await ClientDiskUsage.get()
            } catch {
                // Non-fatal, dashboard can still show without disk usage
            }
            
            readyCheck = .passed("All systems operational")
        }
    }
    
    func startDaemon() {
        Task {
            daemonCheck = .checking
            
            // Run `container system start` off the main actor to avoid blocking UI
            let (terminationStatus, output) = await Task.detached { () -> (Int32, String) in
                let proc = Process()
                
                let searchPaths = [
                    "/usr/bin/container",
                    "/usr/local/bin/container",
                    "/opt/homebrew/bin/container"
                ]
                var resolvedPath = "/usr/bin/container"
                for path in searchPaths {
                    if FileManager.default.isExecutableFile(atPath: path) {
                        resolvedPath = path
                        break
                    }
                }
                
                proc.executableURL = URL(fileURLWithPath: resolvedPath)
                proc.arguments = ["system", "start"]
                
                var env = ProcessInfo.processInfo.environment
                let paths = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin", "/opt/homebrew/bin"]
                let existingPath = env["PATH"] ?? ""
                env["PATH"] = (paths + [existingPath]).joined(separator: ":")
                proc.environment = env
                
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return (proc.terminationStatus, text)
                } catch {
                    return (-99, error.localizedDescription)
                }
            }.value
            
            if terminationStatus != 0 {
                daemonCheck = .failed("Failed to start daemon (code \(terminationStatus)): \(output.prefix(150))")
                return
            }
            
            // Retry ping — the XPC service needs time to register with launchd
            var connected = false
            for attempt in 1...6 {
                let delay = Double(attempt) * 1.5  // 1.5s, 3s, 4.5s, 6s, 7.5s, 9s
                try? await Task.sleep(for: .seconds(delay))
                
                do {
                    let health = try await ClientHealthCheck.ping(timeout: .seconds(5))
                    self.systemHealth = health
                    daemonCheck = .passed("Connected (v\(health.apiServerVersion))")
                    connected = true
                    break
                } catch {
                    // Keep retrying
                    daemonCheck = .checking
                }
            }
            
            if !connected {
                daemonCheck = .failed("Daemon started but not yet responsive. Click to retry.")
                return
            }
            
            // Proceed to step 4
            readyCheck = .checking
            try? await Task.sleep(for: .milliseconds(300))
            do {
                self.diskUsage = try await ClientDiskUsage.get()
            } catch {}
            readyCheck = .passed("All systems operational")
        }
    }
    
    func openDownloadPage() {
        if let url = URL(string: "https://github.com/apple/container") {
            NSWorkspace.shared.open(url)
        }
    }
    
    private func checkContainerCLI() -> Bool {
        let searchPaths = [
            "/usr/bin/container",
            "/usr/local/bin/container",
            "/opt/homebrew/bin/container"
        ]
        for path in searchPaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                return true
            }
        }
        // Fallback: try `which`
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = ["container"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}

@MainActor
class SystemManager: ObservableObject {
    @Published var systemHealth: SystemHealth?
    @Published var diskUsage: DiskUsageStats?
    @Published var errorMessage: String?
    
    func fetchSystemStatus() {
        Task {
            do {
                self.systemHealth = try await ClientHealthCheck.ping(timeout: .seconds(10))
                self.diskUsage = try await ClientDiskUsage.get()
                self.errorMessage = nil
            } catch {
                self.systemHealth = nil
                self.diskUsage = nil
                self.errorMessage = "Failed to fetch system status: \(error.localizedDescription)"
            }
        }
    }
    
    func pruneSystem() async throws {
        let errorMsg = await Task.detached(priority: .background) { () -> String? in
            let pruners = [
                ["prune"],
                ["image", "prune", "-a"],
                ["volume", "prune"],
                ["network", "prune"]
            ]
            do {
                for p in pruners {
                    let proc = Foundation.Process()
                    proc.executableURL = URL(fileURLWithPath: resolveContainerPath())
                    proc.arguments = p
                    configureProcessEnvironment(proc)
                    try proc.run()
                    proc.waitUntilExit()
                }
                return nil
            } catch {
                return "Pruning failed: \(error.localizedDescription)"
            }
        }.value
        
        if let errorMsg {
            self.errorMessage = errorMsg
            throw NSError(domain: "SystemManager", code: -1, userInfo: [NSLocalizedDescriptionKey: errorMsg])
        } else {
            self.errorMessage = nil
            fetchSystemStatus()
        }
    }
}

@MainActor
class ContainerManager: ObservableObject {
    @Published var containers: [ContainerSnapshot] = []
    @Published var cpuUsage: [String: Double] = [:]
    @Published var memoryUsage: [String: UInt64] = [:]
    @Published var networkRx: [String: UInt64] = [:]
    @Published var networkTx: [String: UInt64] = [:]
    @Published var errorMessage: String?
    @Published var isRunningAction = false
    @Published var actionProgress: Double? = nil
    @Published var actionStatus: String = ""
    
    private let client = ContainerClient()
    private var lastStats: [String: (ContainerResource.ContainerStats, Date)] = [:]
    private var pollingTask: Task<Void, Never>?
    private var activeProcess: Foundation.Process?
    
    func fetchContainers() {
        Task {
            do {
                self.containers = try await client.list()
                self.errorMessage = nil
                startPollingStats()
            } catch {
                self.errorMessage = "Failed to fetch containers: \(error.localizedDescription)"
            }
        }
    }
    
    func startPollingStats() {
        pollingTask?.cancel()
        pollingTask = Task {
            while !Task.isCancelled {
                let runningContainers = containers.filter { $0.status == .running }
                for container in runningContainers {
                    do {
                        let stats2 = try await client.stats(id: container.id)
                        let now = Date()
                        if let (stats1, prevTime) = lastStats[container.id] {
                            let timeInterval = now.timeIntervalSince(prevTime)
                            if timeInterval > 0, let cpu1 = stats1.cpuUsageUsec, let cpu2 = stats2.cpuUsageUsec {
                                let cpuDelta = Double(cpu2 > cpu1 ? cpu2 - cpu1 : 0)
                                let timeDeltaUsec = timeInterval * 1_000_000.0
                                let cpuPercent = (cpuDelta / timeDeltaUsec) * 100.0
                                self.cpuUsage[container.id] = cpuPercent
                             }
                        }
                        self.lastStats[container.id] = (stats2, now)
                        if let mem = stats2.memoryUsageBytes {
                            self.memoryUsage[container.id] = mem
                        }
                        if let rx = stats2.networkRxBytes {
                            self.networkRx[container.id] = rx
                        }
                        if let tx = stats2.networkTxBytes {
                            self.networkTx[container.id] = tx
                        }
                    } catch {
                        // ignore errors for specific containers
                    }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
    
    deinit {
        pollingTask?.cancel()
    }
    
    @Published var containerLogs: [String: String] = [:]
    @Published var containerInspect: [String: String] = [:]
    
    func fetchLogs(id: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["logs", id]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to load logs: \(error.localizedDescription)"
                }
            }.value
            self.containerLogs[id] = result
        }
    }
    
    func fetchInspect(id: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["inspect", id]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to inspect container: \(error.localizedDescription)"
                }
            }.value
            self.containerInspect[id] = result
        }
    }
    
    func runContainer(name: String, image: String, entrypoint: String, ports: String, volumes: String, env: String, useRosetta: Bool) {
        self.isRunningAction = true
        self.actionProgress = nil
        self.actionStatus = "Preparing container launch..."
        
        let proc = Foundation.Process()
        self.activeProcess = proc
        
        Task {
            var args = ["run", "-d"]
            if !name.isEmpty { args.append(contentsOf: ["--name", name]) }
            if !entrypoint.isEmpty { args.append(contentsOf: ["--entrypoint", entrypoint]) }
            if !ports.isEmpty { args.append(contentsOf: ["-p", ports]) }
            if !volumes.isEmpty { args.append(contentsOf: ["-v", volumes]) }
            if !env.isEmpty { args.append(contentsOf: ["-e", env]) }
            if useRosetta { args.append("--rosetta") }
            args.append(image)
            
            let errorMsg = await runProcessWithProgress(process: proc, arguments: args) { progress, status in
                self.actionProgress = progress
                self.actionStatus = status
            }
            
            self.activeProcess = nil
            self.isRunningAction = false
            self.actionProgress = nil
            self.actionStatus = ""
            if let errorMsg {
                self.errorMessage = "Failed to run container: \(errorMsg)"
            } else {
                self.errorMessage = nil
                fetchContainers()
            }
        }
    }
    
    func cancelRunningAction() {
        activeProcess?.terminate()
        activeProcess = nil
    }
    
    func pruneContainers() {
        Task {
            let errorMsg = await runProcessAndCaptureError(arguments: ["prune"])
            if let errorMsg {
                self.errorMessage = "Failed to prune containers: \(errorMsg)"
            } else {
                self.errorMessage = nil
                fetchContainers()
            }
        }
    }
    
    func killContainer(id: String) {
        Task {
            let errorMsg = await runProcessAndCaptureError(arguments: ["kill", id])
            if let errorMsg {
                self.errorMessage = "Failed to kill container: \(errorMsg)"
            } else {
                self.errorMessage = nil
                fetchContainers()
            }
        }
    }
    
    func startContainer(id: String) {
        Task {
            do {
                let process = try await client.bootstrap(id: id, stdio: [nil, nil, nil])
                try await process.start()
                fetchContainers()
            } catch {
                self.errorMessage = "Failed to start container \(id): \(error.localizedDescription)"
            }
        }
    }
    
    func stopContainer(id: String) {
        Task {
            do {
                try await client.stop(id: id)
                fetchContainers()
            } catch {
                self.errorMessage = "Failed to stop container \(id): \(error.localizedDescription)"
            }
        }
    }
    
    func deleteContainer(id: String) {
        Task {
            do {
                try await client.delete(id: id, force: true)
                fetchContainers()
            } catch {
                self.errorMessage = "Failed to delete container \(id): \(error.localizedDescription)"
            }
        }
    }
    
    func updateContainer(id: String, newName: String, cpus: Int, memoryBytes: UInt64) {
        self.isRunningAction = true
        self.actionStatus = "Updating container settings..."
        Task {
            do {
                guard let container = containers.first(where: { $0.id == id }) else {
                    await MainActor.run {
                        self.errorMessage = "Container not found"
                        self.isRunningAction = false
                    }
                    return
                }
                
                let wasRunning = (container.status == .running)
                
                if wasRunning {
                    await MainActor.run { self.actionStatus = "Stopping container..." }
                    try await client.stop(id: id)
                }
                
                await MainActor.run { self.actionStatus = "Preparing new configuration..." }
                var newConfig = container.configuration
                newConfig.id = newName
                newConfig.resources.cpus = cpus
                newConfig.resources.memoryInBytes = memoryBytes
                
                // Update network hostname option if it matches the old container ID
                newConfig.networks = newConfig.networks.map { attachment in
                    if attachment.options.hostname == id {
                        let newOptions = AttachmentOptions(
                            hostname: newName,
                            macAddress: attachment.options.macAddress,
                            mtu: attachment.options.mtu
                        )
                        return AttachmentConfiguration(network: attachment.network, options: newOptions)
                    }
                    return attachment
                }
                
                // Delete old container first to free up the ID/name/hostnames
                await MainActor.run { self.actionStatus = "Deleting old container..." }
                try await client.delete(id: id, force: true)
                
                let defaultKernel = try await ClientKernel.getDefaultKernel(for: SystemPlatform.current)
                
                await MainActor.run { self.actionStatus = "Recreating container..." }
                try await client.create(configuration: newConfig, options: .default, kernel: defaultKernel)
                
                if wasRunning {
                    await MainActor.run { self.actionStatus = "Restarting container..." }
                    let process = try await client.bootstrap(id: newName, stdio: [nil, nil, nil])
                    try await process.start()
                }
                
                await MainActor.run {
                    self.errorMessage = nil
                    self.isRunningAction = false
                    fetchContainers()
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "Failed to update container: \(error.localizedDescription)"
                    self.isRunningAction = false
                    fetchContainers()
                }
            }
        }
    }
    
    func mountVolumeToContainer(containerId: String, volume: VolumeConfiguration, destination: String) {
        self.isRunningAction = true
        self.actionStatus = "Mounting volume to container..."
        Task {
            do {
                guard let container = containers.first(where: { $0.id == containerId }) else {
                    await MainActor.run {
                        self.errorMessage = "Container not found"
                        self.isRunningAction = false
                    }
                    return
                }
                
                let wasRunning = (container.status == .running)
                
                if wasRunning {
                    await MainActor.run { self.actionStatus = "Stopping container..." }
                    try await client.stop(id: containerId)
                }
                
                await MainActor.run { self.actionStatus = "Preparing new configuration..." }
                var newConfig = container.configuration
                
                let newMount = Filesystem.volume(
                    name: volume.name,
                    format: volume.format,
                    source: volume.source,
                    destination: destination,
                    options: []
                )
                
                newConfig.mounts.removeAll { $0.destination == destination || $0.volumeName == volume.name }
                newConfig.mounts.append(newMount)
                
                // Delete old container first to free up the ID/name/hostnames
                await MainActor.run { self.actionStatus = "Deleting old container..." }
                try await client.delete(id: containerId, force: true)
                
                let defaultKernel = try await ClientKernel.getDefaultKernel(for: SystemPlatform.current)
                
                await MainActor.run { self.actionStatus = "Recreating container..." }
                try await client.create(configuration: newConfig, options: .default, kernel: defaultKernel)
                
                if wasRunning {
                    await MainActor.run { self.actionStatus = "Restarting container..." }
                    let process = try await client.bootstrap(id: containerId, stdio: [nil, nil, nil])
                    try await process.start()
                }
                
                await MainActor.run {
                    self.errorMessage = nil
                    self.isRunningAction = false
                    fetchContainers()
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "Failed to mount volume: \(error.localizedDescription)"
                    self.isRunningAction = false
                    fetchContainers()
                }
            }
        }
    }
}

@MainActor
class RegistryManager: ObservableObject {
    @Published var registries: [RegistryResource] = []
    @Published var errorMessage: String?
    
    private let keychain = KeychainHelper(securityDomain: "com.apple.container.registry")
    
    func fetchRegistries() {
        #if PREMIUM
        do {
            let infos = try keychain.list()
            var list = infos.map { RegistryResource(from: $0) }
            
            if !list.contains(where: { $0.name == "docker.io" }) {
                list.append(RegistryResource(
                    hostname: "docker.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                ))
            }
            if !list.contains(where: { $0.name == "ghcr.io" }) {
                list.append(RegistryResource(
                    hostname: "ghcr.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                ))
            }
            
            self.registries = list
            self.errorMessage = nil
        } catch {
            self.registries = [
                RegistryResource(
                    hostname: "docker.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                ),
                RegistryResource(
                    hostname: "ghcr.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                )
            ]
            self.errorMessage = nil
        }
        #else
        // Community Edition: only docker.io and ghcr.io
        do {
            let infos = try keychain.list()
            let list = infos.map { RegistryResource(from: $0) }
            
            let allowedHostnames = ["docker.io", "ghcr.io"]
            var filteredList = list.filter { allowedHostnames.contains($0.name) }
            
            for host in allowedHostnames {
                if !filteredList.contains(where: { $0.name == host }) {
                    filteredList.append(RegistryResource(
                        hostname: host,
                        username: "anonymous",
                        creationDate: Date(),
                        modificationDate: Date()
                    ))
                }
            }
            self.registries = filteredList
            self.errorMessage = nil
        } catch {
            self.registries = [
                RegistryResource(
                    hostname: "docker.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                ),
                RegistryResource(
                    hostname: "ghcr.io",
                    username: "anonymous",
                    creationDate: Date(),
                    modificationDate: Date()
                )
            ]
            self.errorMessage = nil
        }
        #endif
    }
    
    func deleteRegistry(_ registry: RegistryResource) {
        do {
            try keychain.delete(hostname: registry.name)
            fetchRegistries()
        } catch {
            self.errorMessage = "Failed to delete registry: \(error.localizedDescription)"
        }
    }
    
    func addRegistry(server: String, user: String, pass: String) {
        #if PREMIUM
        do {
            try keychain.save(hostname: server, username: user, password: pass)
            fetchRegistries()
            self.errorMessage = nil
        } catch {
            self.errorMessage = "Failed to add registry: \(error.localizedDescription)"
        }
        #else
        self.errorMessage = "Adding custom registries is not supported in this version."
        #endif
    }
    
    func updateRegistry(server: String, user: String, pass: String) {
        do {
            try keychain.save(hostname: server, username: user, password: pass)
            fetchRegistries()
            self.errorMessage = nil
        } catch {
            self.errorMessage = "Failed to update registry: \(error.localizedDescription)"
        }
    }
    
    func testRegistryConnection(server: String, user: String, pass: String) async -> (Bool, String) {
        await Task.detached(priority: .background) { () -> (Bool, String) in
            let process = Foundation.Process()
            process.executableURL = URL(fileURLWithPath: resolveContainerPath())
            process.arguments = ["registry", "login", server, "--username", user, "--password-stdin"]
            configureProcessEnvironment(process)
            
            let inPipe = Pipe()
            let outPipe = Pipe()
            process.standardInput = inPipe
            process.standardOutput = outPipe
            process.standardError = outPipe
            
            do {
                try process.run()
                if let data = (pass + "\n").data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                    try inPipe.fileHandleForWriting.close()
                }
                process.waitUntilExit()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if process.terminationStatus == 0 {
                    return (true, "Connection successful! Login succeeded.")
                } else {
                    let errMsg = output.isEmpty ? "Registry login failed (exit code \(process.terminationStatus))." : output
                    return (false, errMsg)
                }
            } catch {
                return (false, "Failed to run login test: \(error.localizedDescription)")
            }
        }.value
    }
}

@MainActor
class VolumeManager: ObservableObject {
    @Published var volumes: [VolumeConfiguration] = []
    @Published var volumeUsage: [String: Bool] = [:]
    @Published var errorMessage: String?
    
    private let containerClient = ContainerClient()
    
    func fetchVolumes() {
        Task {
            do {
                let vols = try await ClientVolume.list()
                let containers = (try? await containerClient.list()) ?? []
                let activeVolumeNames = Set(containers.flatMap { $0.configuration.mounts.compactMap { $0.volumeName } })
                
                self.volumes = vols
                var usage: [String: Bool] = [:]
                for v in vols {
                    usage[v.name] = activeVolumeNames.contains(v.name)
                }
                self.volumeUsage = usage
                self.errorMessage = nil
            } catch {
                self.errorMessage = "Failed to fetch volumes: \(error.localizedDescription)"
            }
        }
    }
    
    @Published var volumeInspect: [String: String] = [:]
    
    func deleteVolume(id: String) {
        Task {
            do {
                try await ClientVolume.delete(name: id)
                fetchVolumes()
            } catch {
                self.errorMessage = "Failed to delete volume: \(error.localizedDescription)"
            }
        }
    }
    
    func createVolume(name: String, size: String) {
        Task {
            do {
                var opts: [String: String] = [:]
                if !size.isEmpty { opts["size"] = size }
                _ = try await ClientVolume.create(name: name, driver: "local", driverOpts: opts, labels: [:])
                fetchVolumes()
            } catch {
                self.errorMessage = "Failed to create volume: \(error.localizedDescription)"
            }
        }
    }
    
    func fetchInspect(name: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["volume", "inspect", name]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to inspect volume: \(error.localizedDescription)"
                }
            }.value
            self.volumeInspect[name] = result
        }
    }
    
    func pruneVolumes() {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["volume", "prune"]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to prune volumes: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchVolumes()
            }
        }
    }
}

@MainActor
class NetworkManager: ObservableObject {
    @Published var networks: [NetworkResource] = []
    @Published var errorMessage: String?
    
    private let client = NetworkClient()
    
    func fetchNetworks() {
        Task {
            do {
                self.networks = try await client.list()
                self.errorMessage = nil
            } catch {
                self.errorMessage = "Failed to fetch networks: \(error.localizedDescription)"
            }
        }
    }
    
    @Published var networkInspect: [String: String] = [:]
    
    func deleteNetwork(id: String) {
        Task {
            do {
                try await client.delete(id: id)
                fetchNetworks()
            } catch {
                self.errorMessage = "Failed to delete network: \(error.localizedDescription)"
            }
        }
    }
    
    func createNetwork(name: String) {
        Task {
            do {
                let config = try NetworkConfiguration(name: name, mode: .nat, plugin: "container-network-vmnet")
                _ = try await client.create(configuration: config)
                fetchNetworks()
            } catch {
                self.errorMessage = "Failed to create network: \(error.localizedDescription)"
            }
        }
    }
    
    func createNetworkAdvanced(name: String, plugin: String, subnet: String, isInternal: Bool) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                var args = ["network", "create"]
                if isInternal { args.append("--internal") }
                if !plugin.isEmpty { args.append(contentsOf: ["--plugin", plugin]) }
                if !subnet.isEmpty { args.append(contentsOf: ["--subnet", subnet]) }
                args.append(name)
                process.arguments = args
                configureProcessEnvironment(process)
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to create network: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchNetworks()
            }
        }
    }
    
    func fetchInspect(name: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["network", "inspect", name]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to inspect network: \(error.localizedDescription)"
                }
            }.value
            self.networkInspect[name] = result
        }
    }
    
    func pruneNetworks() {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["network", "prune"]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to prune networks: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchNetworks()
            }
        }
    }
}

@MainActor
class MachineManager: ObservableObject {
    @Published var machines: [MachineSnapshot] = []
    @Published var defaultMachineId: String?
    @Published var errorMessage: String?
    
    private let client = MachineClient()
    
    func fetchMachines() {
        Task {
            do {
                self.machines = try await client.list()
                self.defaultMachineId = try await client.getDefault()
                self.errorMessage = nil
            } catch {
                self.errorMessage = "Failed to fetch machines: \(error.localizedDescription)"
            }
        }
    }
    
    func startMachine(id: String) {
        Task {
            do {
                _ = try await client.boot(id: id)
                fetchMachines()
            } catch {
                self.errorMessage = "Failed to start machine: \(error.localizedDescription)"
            }
        }
    }
    
    func stopMachine(id: String) {
        Task {
            do {
                try await client.stop(id: id)
                fetchMachines()
            } catch {
                self.errorMessage = "Failed to stop machine: \(error.localizedDescription)"
            }
        }
    }
    
    func createMachine(name: String, image: String, cpus: String, memory: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                var args = ["machine", "create", image]
                if !name.isEmpty { args.append(contentsOf: ["--name", name]) }
                if !cpus.isEmpty { args.append(contentsOf: ["--cpus", cpus]) }
                if !memory.isEmpty { args.append(contentsOf: ["--memory", memory]) }
                process.arguments = args
                configureProcessEnvironment(process)
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to create machine: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchMachines()
            }
        }
    }
    
    @Published var machineInspect: [String: String] = [:]
    @Published var machineLogs: [String: String] = [:]
    
    func deleteMachine(id: String) {
        Task {
            do {
                try await client.delete(id: id)
                fetchMachines()
            } catch {
                self.errorMessage = "Failed to delete machine: \(error.localizedDescription)"
            }
        }
    }
    
    func fetchInspect(id: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["machine", "inspect", id]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to inspect machine: \(error.localizedDescription)"
                }
            }.value
            self.machineInspect[id] = result
        }
    }
    
    func fetchLogs(id: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["machine", "logs", id]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to load logs: \(error.localizedDescription)"
                }
            }.value
            self.machineLogs[id] = result
        }
    }
    
    func setDefaultMachine(id: String) {
        Task {
            do {
                try await client.setDefault(id: id)
                fetchMachines()
            } catch {
                self.errorMessage = "Failed to set default machine: \(error.localizedDescription)"
            }
        }
    }
    
    func setMachineConfig(id: String, cpus: String, memory: String, virtualization: Bool, kernel: String, homeMount: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                var args = ["machine", "set", "-n", id]
                if !cpus.isEmpty { args.append("cpus=\(cpus)") }
                if !memory.isEmpty { args.append("memory=\(memory)") }
                args.append("virtualization=\(virtualization ? "true" : "false")")
                if !kernel.isEmpty { args.append("kernel=\(kernel)") }
                if !homeMount.isEmpty { args.append("home-mount=\(homeMount)") }
                process.arguments = args
                configureProcessEnvironment(process)
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to configure machine: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchMachines()
            }
        }
    }
}

@MainActor
class BuilderManager: ObservableObject {
    @Published var builderContainer: ContainerSnapshot?
    @Published var errorMessage: String?
    
    private let client = ContainerClient()
    
    func fetchStatus() {
        Task {
            do {
                self.builderContainer = try await client.get(id: "buildkit")
                self.errorMessage = nil
            } catch {
                self.builderContainer = nil
                self.errorMessage = "Builder is not running or failed to fetch status."
            }
        }
    }
    
    func startBuilder(cpus: String, memory: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                var args = ["builder", "start"]
                if !cpus.isEmpty { args.append(contentsOf: ["--cpus", cpus]) }
                if !memory.isEmpty { args.append(contentsOf: ["--memory", memory]) }
                process.arguments = args
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to start builder: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchStatus()
            }
        }
    }
    
    func stopBuilder() {
        Task {
            do {
                try await client.stop(id: "buildkit")
                fetchStatus()
            } catch {
                self.errorMessage = "Failed to stop builder: \(error.localizedDescription)"
            }
        }
    }
    
    func deleteBuilder() {
        Task {
            do {
                try await client.delete(id: "buildkit", force: true)
                fetchStatus()
            } catch {
                self.errorMessage = "Failed to delete builder: \(error.localizedDescription)"
            }
        }
    }
}

@MainActor
class ImageManager: ObservableObject {
    @Published var images: [ClientImage] = []
    @Published var errorMessage: String?
    private var activeProcess: Foundation.Process?
    
    func fetchImages() {
        Task {
            do {
                self.images = try await ClientImage.list()
                self.errorMessage = nil
            } catch {
                self.errorMessage = "Failed to fetch images: \(error.localizedDescription)"
            }
        }
    }
    
    @Published var imageInspect: [String: String] = [:]
    @Published var isBuilding = false
    @Published var buildLogs = ""
    @Published var isPulling = false
    @Published var actionProgress: Double? = nil
    @Published var actionStatus: String = ""
    
    func deleteImage(id: String) {
        Task {
            do {
                try await ClientImage.delete(reference: id)
                fetchImages()
            } catch {
                self.errorMessage = "Failed to delete image: \(error.localizedDescription)"
            }
        }
    }
    
    func pullImage(reference: String) async {
        self.isPulling = true
        self.actionProgress = nil
        self.actionStatus = "Preparing image pull..."
        
        let proc = Foundation.Process()
        self.activeProcess = proc
        
        let errorMsg = await runProcessWithProgress(process: proc, arguments: ["image", "pull", reference]) { progress, status in
            self.actionProgress = progress
            self.actionStatus = status
        }
        
        self.activeProcess = nil
        self.isPulling = false
        self.actionProgress = nil
        self.actionStatus = ""
        if let errorMsg {
            self.errorMessage = errorMsg
        } else {
            self.errorMessage = nil
            fetchImages()
        }
    }
    
    func cancelRunningAction() {
        activeProcess?.terminate()
        activeProcess = nil
    }
    
    func fetchInspect(reference: String) {
        Task {
            let result = await Task.detached(priority: .background) { () -> String in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "inspect", reference]
                configureProcessEnvironment(process)
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    return String(data: data, encoding: .utf8) ?? ""
                } catch {
                    return "Failed to inspect image: \(error.localizedDescription)"
                }
            }.value
            self.imageInspect[reference] = result
        }
    }
    
    func pruneImages() {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "prune", "-a"]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to prune images: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchImages()
            }
        }
    }
    
    func tagImage(source: String, target: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "tag", source, target]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to tag image: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchImages()
            }
        }
    }
    
    func pushImage(reference: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "push", reference]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to push image: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
            }
        }
    }
    
    func saveImage(reference: String, outputPath: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "save", "-o", outputPath, reference]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to save image: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
            }
        }
    }
    
    func loadImage(inputPath: String) {
        Task {
            let errorMsg = await Task.detached(priority: .background) { () -> String? in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                process.arguments = ["image", "load", "-i", inputPath]
                configureProcessEnvironment(process)
                do {
                    try process.run()
                    process.waitUntilExit()
                    return nil
                } catch {
                    return "Failed to load image: \(error.localizedDescription)"
                }
            }.value
            
            if let errorMsg {
                self.errorMessage = errorMsg
            } else {
                self.errorMessage = nil
                fetchImages()
            }
        }
    }
    
    func buildImage(contextDir: String, tag: String, dockerfile: String, cpus: String, memory: String) {
        self.isBuilding = true
        self.buildLogs = "Starting build in \(contextDir)...\n"
        Task {
            let result = await Task.detached(priority: .background) { () -> (String, Bool) in
                let process = Foundation.Process()
                process.executableURL = URL(fileURLWithPath: resolveContainerPath())
                var args = ["build"]
                if !tag.isEmpty { args.append(contentsOf: ["-t", tag]) }
                if !dockerfile.isEmpty { args.append(contentsOf: ["-f", dockerfile]) }
                if !cpus.isEmpty { args.append(contentsOf: ["-c", cpus]) }
                if !memory.isEmpty { args.append(contentsOf: ["-m", memory]) }
                args.append(contextDir.isEmpty ? "." : contextDir)
                process.arguments = args
                configureProcessEnvironment(process)
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                
                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let logs = String(data: data, encoding: .utf8) ?? ""
                    return (logs, true)
                } catch {
                    return ("Build failed: \(error.localizedDescription)\n", false)
                }
            }.value
            
            self.isBuilding = false
            if result.1 {
                self.buildLogs += result.0
                fetchImages()
            } else {
                self.buildLogs += result.0
            }
        }
    }
}

