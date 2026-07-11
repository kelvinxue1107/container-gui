#if PREMIUM
import SwiftUI
import Foundation

@MainActor
class ProxySettingsManager: ObservableObject {
    @Published var proxyString: String = "" {
        didSet {
            validateProxy()
        }
    }
    
    @Published var isValid: Bool = true
    @Published var validationError: String? = nil
    
    // Testing states
    @Published var isTesting: Bool = false
    @Published var testResult: String? = nil
    @Published var testSuccess: Bool = false
    
    init() {
        self.proxyString = UserDefaults.standard.string(forKey: "httpProxy") ?? ""
        validateProxy()
    }
    
    func saveSettings() {
        let trimmed = proxyString.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed, forKey: "httpProxy")
        applyProxyToDaemon(proxy: trimmed)
    }
    
    func clearSettings() {
        self.proxyString = ""
        UserDefaults.standard.removeObject(forKey: "httpProxy")
        applyProxyToDaemon(proxy: "")
    }
    
    private func applyProxyToDaemon(proxy: String) {
        let fileManager = FileManager.default
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let containerRoot = appSupport?.appendingPathComponent("com.apple.container") else { return }
        
        let plistURLs = [
            containerRoot.appendingPathComponent("apiserver/apiserver.plist"),
            containerRoot.appendingPathComponent("plugin-state/container-core-images/service.plist"),
            containerRoot.appendingPathComponent("plugin-state/machine-apiserver/service.plist")
        ]
        
        let proxyKeys = ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"]
        
        for url in plistURLs {
            guard fileManager.fileExists(atPath: url.path) else { continue }
            
            do {
                let data = try Data(contentsOf: url)
                var plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] ?? [:]
                
                var env = plist["EnvironmentVariables"] as? [String: String] ?? [:]
                
                if proxy.isEmpty {
                    for key in proxyKeys {
                        env.removeValue(forKey: key)
                    }
                } else {
                    for key in proxyKeys {
                        env[key] = proxy
                    }
                }
                
                plist["EnvironmentVariables"] = env
                
                let updatedData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try updatedData.write(to: url)
                
                restartLaunchdService(plistPath: url.path)
            } catch {
                print("Failed to modify plist at \(url.path): \(error.localizedDescription)")
            }
        }
    }
    
    private func restartLaunchdService(plistPath: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", "launchctl unload \"\(plistPath)\" && launchctl load \"\(plistPath)\""]
        
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            print("Failed to restart service at \(plistPath): \(error.localizedDescription)")
        }
    }
    
    func validateProxy() {
        let trimmed = proxyString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            self.isValid = true
            self.validationError = nil
            return
        }
        
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            self.isValid = false
            self.validationError = "Invalid URL format. Must be a valid URL (e.g. http://127.0.0.1:10808)"
            return
        }
        
        let validSchemes = ["http", "https", "socks5", "socks5h", "socks4", "socks4a"]
        guard validSchemes.contains(scheme) else {
            self.isValid = false
            self.validationError = "Unsupported scheme '\(scheme)'. Supported: http, https, socks5, socks4"
            return
        }
        
        guard let host = url.host, !host.isEmpty else {
            self.isValid = false
            self.validationError = "Missing host name (e.g. 127.0.0.1 or localhost)"
            return
        }
        
        guard url.port != nil else {
            self.isValid = false
            self.validationError = "Missing port number (e.g. :10808)"
            return
        }
        
        self.isValid = true
        self.validationError = nil
    }
    
    func testConnection() async {
        let trimmed = proxyString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host, let port = url.port else {
            self.testSuccess = false
            self.testResult = "Cannot test: invalid proxy configuration"
            return
        }
        
        self.isTesting = true
        self.testResult = nil
        
        let successResult = await Task.detached(priority: .background) { () -> (Bool, String) in
            var proxyDict: [AnyHashable: Any] = [:]
            let scheme = url.scheme?.lowercased() ?? "http"
            
            if scheme.hasPrefix("socks") {
                proxyDict[kCFStreamPropertySOCKSProxyHost as String] = host
                proxyDict[kCFStreamPropertySOCKSProxyPort as String] = port
            } else if scheme == "https" {
                proxyDict[kCFNetworkProxiesHTTPSEnable as String] = 1
                proxyDict[kCFNetworkProxiesHTTPSProxy as String] = host
                proxyDict[kCFNetworkProxiesHTTPSPort as String] = port
            } else {
                proxyDict[kCFNetworkProxiesHTTPEnable as String] = 1
                proxyDict[kCFNetworkProxiesHTTPProxy as String] = host
                proxyDict[kCFNetworkProxiesHTTPPort as String] = port
            }
            
            let config = URLSessionConfiguration.default
            config.connectionProxyDictionary = proxyDict
            config.timeoutIntervalForRequest = 8.0
            
            let session = URLSession(configuration: config)
            guard let testURL = URL(string: "https://registry-1.docker.io/v2/") else {
                return (false, "Invalid internal test URL")
            }
            
            do {
                let (_, response) = try await session.data(for: URLRequest(url: testURL))
                if let httpResponse = response as? HTTPURLResponse {
                    if httpResponse.statusCode == 200 || httpResponse.statusCode == 401 {
                        return (true, "Successfully connected to Docker registry via proxy!")
                    } else {
                        return (true, "Connected via proxy (Status code: \(httpResponse.statusCode))")
                    }
                }
                return (true, "Connection succeeded")
            } catch {
                return (false, "Failed to connect via proxy: \(error.localizedDescription)")
            }
        }.value
        
        self.isTesting = false
        self.testSuccess = successResult.0
        self.testResult = successResult.1
    }
}
#endif
