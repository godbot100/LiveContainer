//
//  EchoManifest.swift
//  Echo Launcher
//
//  The update manifest served by the Echo backend. See ECHO.md for the format.
//

import Foundation

struct EchoManifest: Codable {
    struct Game: Codable {
        var build: String
        var url: String
        var sha256: String
        var size: Int64?
    }
    struct RemoteFile: Codable {
        var url: String
        var sha256: String
        var size: Int64?
    }
    struct ClientFile: Codable {
        var name: String
        var build: Int?
        var url: String
        var sha256: String
        /// nil = always used; otherwise only with that renderer ("echo" or "stock")
        var renderer: String?
    }
    struct Pak: Codable {
        var name: String
        var renderer: String?
        var pak: RemoteFile
        var sig: RemoteFile?
    }
    /// An encrypted pak (".echopak") or their list ("encpaks.manifest"). EchoIOS mounts them after sign-in.
    struct EncryptedPak: Codable {
        var name: String
        var url: String
        var sha256: String
        var size: Int64?
    }
    struct CommandLine: Codable {
        var all: [String]?
        var echo: [String]?
        var stock: [String]?
    }

    var version: Int
    var game: Game?
    var client: [ClientFile]?
    var paks: [Pak]?
    var encryptedPaks: [EncryptedPak]?
    var commandLine: CommandLine?
}

/// Optional content the player installs or removes in Settings, Downloads.
enum EchoOptionalContent: String, CaseIterable, Identifiable {
    case pcShaders, pcTextures, pcMeshes
    var id: String { rawValue }
    var key: String { "EchoOptional." + rawValue }
    var prefixes: [String] {
        switch self {
        case .pcShaders: return ["pakchunkzmetalmrt"]
        case .pcTextures: return ["pakchunkpctex"]
        case .pcMeshes: return EchoStore.pcMeshPaks
        }
    }
    var title: String {
        switch self {
        case .pcShaders: return "PC-quality shaders"
        case .pcTextures: return "High-quality textures"
        case .pcMeshes: return "High-quality PC meshes"
        }
    }
    var detail: String {
        switch self {
        case .pcShaders: return "The PC game's shaders and materials for the Echo renderer. Much heavier than the stock graphics."
        case .pcTextures: return "The PC game's full-size textures. Used with the Echo renderer, so install the shaders too."
        case .pcMeshes: return "The PC game's character and world models in place of the mobile ones."
        }
    }
}

enum EchoRenderer: String, CaseIterable, Identifiable {
    case echo
    case stock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .echo: return "Echo (PC shaders)"
        case .stock: return "Stock"
        }
    }
}

enum EchoError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
