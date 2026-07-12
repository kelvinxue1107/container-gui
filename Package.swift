// swift-tools-version: 6.2
//===----------------------------------------------------------------------===//
// Copyright © 2026 Apple Inc. and the container project authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//===----------------------------------------------------------------------===//

import PackageDescription
import Foundation

let isPremium = ProcessInfo.processInfo.environment["BUILD_PREMIUM"] != nil

let package = Package(
    name: "container-gui",
    platforms: [.macOS("15")],
    products: [
        .executable(name: "container-gui", targets: ["container-gui"])
    ],
    dependencies: [
        // Depend on the core daemon/client repository
        .package(url: "https://github.com/kelvinxue1107/container.git", branch: "gui-container"),
        .package(url: "https://github.com/apple/containerization.git", exact: "0.35.0")
    ],
    targets: [
        .executableTarget(
            name: "container-gui",
            dependencies: [
                .product(name: "ContainerAPIClient", package: "container"),
                .product(name: "ContainerImagesService", package: "container"),
                .product(name: "MachineAPIClient", package: "container"),
                .product(name: "ContainerResource", package: "container"),
                .product(name: "ContainerizationOS", package: "containerization")
            ],
            path: "Sources",
            swiftSettings: isPremium ? [.define("PREMIUM")] : []
        )
    ]
)
