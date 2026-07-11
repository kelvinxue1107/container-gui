#if PREMIUM
import SwiftUI

struct ProxySettingsView: View {
    @StateObject private var manager = ProxySettingsManager()
    @State private var showingSaveFeedback = false
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Image(systemName: "network.badge.shield.half.filled")
                            .font(.largeTitle)
                            .foregroundColor(.blue)
                        Text("Proxy Settings")
                            .font(.system(.title, design: .rounded))
                            .fontWeight(.bold)
                    }
                    Text("Configure and validate connection settings to bypass registry network bottlenecks or local GFW limitations.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                Divider()
                
                // Status Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("Connection Status")
                        .font(.headline)
                    
                    HStack {
                        let activeProxy = UserDefaults.standard.string(forKey: "httpProxy") ?? ""
                        if activeProxy.isEmpty {
                            Image(systemName: "bolt.horizontal.fill")
                               .foregroundColor(.gray)
                            Text("Direct Connection (No proxy configured)")
                                .fontWeight(.medium)
                            Spacer()
                            Text("Inactive")
                                .font(.caption)
                                .fontWeight(.bold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.gray.opacity(0.2))
                                .cornerRadius(5)
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Traffic routed through proxy")
                                    .fontWeight(.medium)
                                Text(activeProxy)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text("Active")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(.green)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.green.opacity(0.15))
                                .cornerRadius(5)
                        }
                    }
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .shadow(color: Color.black.opacity(0.03), radius: 3, x: 0, y: 1)
                }
                
                // Configuration Input
                VStack(alignment: .leading, spacing: 12) {
                    Text("Proxy Configuration")
                        .font(.headline)
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Proxy Server Address")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        TextField("e.g. http://127.0.0.1:10808 or socks5://127.0.0.1:10808", text: $manager.proxyString)
                            .textFieldStyle(.roundedBorder)
                            .disabled(manager.isTesting)
                        
                        if let validationError = manager.validationError {
                            HStack(spacing: 5) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.red)
                                Text(validationError)
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                            .padding(.top, 2)
                        } else if !manager.proxyString.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text("Format validated")
                                    .font(.caption)
                                    .foregroundColor(.green)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .shadow(color: Color.black.opacity(0.03), radius: 3, x: 0, y: 1)
                }
                
                // Actions Block
                HStack(spacing: 12) {
                    Button(action: {
                        Task {
                            await manager.testConnection()
                        }
                    }) {
                        HStack {
                            if manager.isTesting {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.trailing, 5)
                            } else {
                                Image(systemName: "play.network.fill")
                            }
                            Text("Test Connection")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(manager.proxyString.isEmpty || !manager.isValid || manager.isTesting)
                    
                    Button(action: {
                        manager.saveSettings()
                        withAnimation {
                            showingSaveFeedback = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation {
                                showingSaveFeedback = false
                            }
                        }
                    }) {
                        HStack {
                            Image(systemName: "lock.doc.fill")
                            Text("Save & Apply")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!manager.isValid || manager.isTesting)
                    
                    if !manager.proxyString.isEmpty {
                        Button(action: {
                            manager.clearSettings()
                        }) {
                            HStack {
                                Image(systemName: "trash")
                                Text("Disable Proxy")
                            }
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(.red)
                        .disabled(manager.isTesting)
                    }
                    
                    if showingSaveFeedback {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Saved and applied to daemon!")
                                .font(.subheadline)
                                .foregroundColor(.green)
                        }
                        .transition(.opacity)
                    }
                    
                    Spacer()
                }
                
                // Test Results Banner
                if let testResult = manager.testResult {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: manager.testSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(manager.testSuccess ? .green : .red)
                                .font(.title3)
                            Text(manager.testSuccess ? "Connection Verification Passed" : "Connection Verification Failed")
                                .font(.headline)
                                .foregroundColor(manager.testSuccess ? .green : .red)
                        }
                        
                        Text(testResult)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.leading, 28)
                        
                        Text("Tested destination: https://registry-1.docker.io/v2/")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 28)
                            .padding(.top, 2)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(manager.testSuccess ? Color.green.opacity(0.08) : Color.red.opacity(0.08))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(manager.testSuccess ? Color.green.opacity(0.3) : Color.red.opacity(0.3), lineWidth: 1)
                    )
                }
                
                // Guide tips
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tips & Usage Guide")
                        .font(.headline)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        BulletPoint(text: "Format must explicitly include the scheme prefix (e.g., http://, https://, socks5://).")
                        BulletPoint(text: "Verify that your proxy application (e.g. Clash, V2ray, Shadowsocks) is running and listening on the designated port.")
                        BulletPoint(text: "Saved proxy rules automatically propagate as system variables to container pulls, runs, and builds.")
                    }
                }
                .padding()
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(10)
            }
            .padding(30)
            .frame(maxWidth: 800)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct BulletPoint: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
                .foregroundColor(.blue)
                .font(.headline)
            Text(text)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
}
#endif
