// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ZTronSerializable",
    // ZTronSQLiteSwift and ZTronMigrations require iOS 15 and macOS 12.
    platforms: [
        .macOS(.v12),
        .iOS(.v15)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.

        // The ZTron nodes (studios down to overlays), their foreign keys, routers and validators, and the ZTron schema
        // migrations. It re-exports ZTronSerializableCore, so `import ZTronSerializable` still gives access to everything
        // the package offered before it was split into products.
        .library(
            name: "ZTronSerializable",
            targets: ["ZTronSerializable"]),
        // Only what it takes to define serializable nodes of your own: `SerializableNode`, `SerializableForeignKeys`,
        // `SerializableNodeHost` and its attachments, `SerializableException`, `ForeignKey` and the positions validator,
        // without any ZTron node, router, validator or dependency on ZTronDataModel.
        .library(
            name: "ZTronSerializableCore",
            targets: ["ZTronSerializableCore"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/NickTheFreak97/SwiftGraph", branch: "msa"
        ),
        // Dependencies declare other packages that this package depends on.
        .package(
            url: "https://github.com/NiccoloBargioni/ZTronDataModel", branch: "main"
        ),
        .package(
            url: "https://github.com/NiccoloBargioni/ZTronRouter", branch: "main"
        ),
        .package(
            url: "https://github.com/NiccoloBargioni/ZTronSQLiteSwift", branch: "main"
        ),
        .package(
            url: "https://github.com/NiccoloBargioni/ZTronMigrations", branch: "main"
        ),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "ZTronSerializableCore",
            dependencies: [
                .product(name: "SQLite", package: "ZTronSQLiteSwift"),
            ],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency=complete")
            ]
        ),
        .target(
            name: "ZTronSerializable",
            dependencies: [
                "ZTronSerializableCore",
                .product(name: "SwiftGraph", package: "SwiftGraph"),
                .product(name: "ZTronDataModel", package: "ZTronDataModel"),
                .product(name: "ZTronRouter", package: "ZTronRouter"),
                .product(name: "SQLite", package: "ZTronSQLiteSwift"),
                .product(name: "ZTronMigrations", package: "ZTronMigrations"),
            ],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency=complete")
            ]
        ),
        .testTarget(
            name: "ZTronSerializableCoreTests",
            dependencies: [
                "ZTronSerializableCore",
                .product(name: "SQLite", package: "ZTronSQLiteSwift"),
            ]
        ),
        .testTarget(
            name: "ZTronSerializableTests",
            dependencies: ["ZTronSerializable"],
            resources: [
                // A production database at schema version 0, for the legacy path of `ZTronSchema.makeMigrations`.
                .copy("Dump")
            ]
        ),
    ]
)
