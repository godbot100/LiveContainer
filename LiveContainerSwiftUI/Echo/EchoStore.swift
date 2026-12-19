//
//  EchoStore.swift
//  Echo Launcher
//
//  Keeps the Echo client libraries (EchoIOS, and EchoGfx for the PC-shader renderer) in place for the
//  installed game, from the copies shipped in this launcher or from the server manifest, and hands the
//  game IPA to LiveContainer's own installer.
//
//  Where the libraries live depends on the game build:
//  - A build whose executable already loads Frameworks/EchoIOS.dylib (every Echo test IPA): the libraries
//    inside the installed game's Frameworks folder are the ones that load, so they are managed there.
//    Each new launcher build replaces EchoIOS once with the copy it ships, so a library update reaches the
//    game without a new game IPA; a server manifest that lists the library still has the last word.
//    EchoGfx is tied to the build's shader paks: the build's own copy stays (see EmbeddedFile.replacesInGame).
//    EchoGfx is loaded weakly by EchoIOS, so renaming it to ".disabled" is what switches to the stock renderer.
//  - A plain build: the libraries go in LiveContainer's global tweak folder, where ".disabled" is skipped too.
//

import Foundation
import CryptoKit
import SwiftUI

@MainActor
final class EchoStore: ObservableObject {
    static let manifestKey = "EchoManifestURL"
    static let rendererKey = "EchoRenderer"
    static let installedGameKey = "EchoInstalledGameSHA256"
    static let embeddedKeyPrefix = "EchoEmbeddedSHA256:"
    static let embeddedInGameKeyPrefix = "EchoEmbeddedInGameSHA256:"
    static let embeddedInGameStampPrefix = "EchoEmbeddedInGameInstall:"
    static let manifestCacheKey = "EchoManifestCache"
    static let serverPaksKey = "EchoServerPaks"
    static let encryptedPaksKey = "EchoEncryptedPaks"
    static let jitDefaultsKey = "EchoJITDefaultsApplied"
    static let jitOffForIOS26Key = "EchoJITOffForIOS26"
    static let encryptedPakList = "encpaks.manifest"
    /// The server's own copy of the list; "encpaks.manifest" is written from it for the chosen renderer.
    static let encryptedServerList = "encpaks.server"
    /// The Fortnite iOS client id: the backend reads a login on it with an iOS user agent as an iOS login.
    static let iosGameClientId = "3446cd72694c4a4485d81b77adbb2141"
    static let managedArgumentsKey = "EchoManagedArguments"
    static let pcMeshesOffKey = "EchoPcMeshesOff"
    static let rendererArgument = "-metalmrt"
    static let embeddedGfxSettings = "3 2 1\n"

    /// Client libraries shipped inside the launcher, used until a manifest supplies newer ones.
    /// Stored in the app bundle as "<name>.bin" so the build does not treat them as code to link.
    /// `replacesInGame` lists the only in-game copies (by SHA-256) this file may replace; nil replaces any.
    /// EchoGfx belongs to the game build's shader paks, so the build's own copy is kept. The one copy the
    /// launcher does replace is EchoGfx 12, which earlier launcher builds wrongly put over newer ones.
    struct EmbeddedFile {
        var name: String
        var renderer: String?
        var replacesInGame: Set<String>? = nil
    }
    static let embeddedFiles = [
        EmbeddedFile(name: "EchoIOS.dylib", renderer: nil),
        EmbeddedFile(name: "EchoGfx.dylib", renderer: "echo",
                     replacesInGame: ["6f9ec3177afbd942f6493f583ee25f17592bebf7d378713aa41a1fc5c6866be5"]),
    ]

    /// Small content paks shipped inside the launcher and copied into the game's paks folder (stored as
    /// "<name>.bin"). The styles panel art (tab, button and tile materials, the styles badge) comes this way.
    static let embeddedPaks = ["pakchunkstylesui-iosclient_p.pak", "pakchunkstylesui-iosclient_p.sig"]

    /// Paks shipped inside the launcher that are only loaded with the Stock renderer; on the Echo renderer they are
    /// renamed to ".disabled" like the PC-renderer paks are on Stock. pakchunkzznative1 is the stock-renderer shader
    /// proof: one UI material whose pixel shaders were cut down from the PC ones. pakchunkzznative2, 3 and 4 are the
    /// first batch of world materials (static, instanced and spline meshes) with vertex, pixel, shadow and depth shaders
    /// cut down from the PC ones: 2 and 3 hold the snow-map set, 4 the other map sets and the child instances of the
    /// converted masters. pakchunkzznative5 is the UI batch: the 161 UI (Slate) materials with their PC shaders as
    /// stock-renderer maps and their child instances; EchoIOS draws the friends panel with real materials on Stock
    /// only while this pak is in the paks folder (test builds only).
    static let embeddedStockPaks = ["pakchunkzznative1-iosclient_p.pak", "pakchunkzznative1-iosclient_p.sig",
                                    "pakchunkzznative2-iosclient_p.pak", "pakchunkzznative2-iosclient_p.sig",
                                    "pakchunkzznative3-iosclient_p.pak", "pakchunkzznative3-iosclient_p.sig",
                                    "pakchunkzznative4-iosclient_p.pak", "pakchunkzznative4-iosclient_p.sig",
                                    "pakchunkzznative5-iosclient_p.pak", "pakchunkzznative5-iosclient_p.sig"]
    static let stockOnlyPaks = ["pakchunkzznative"]

    static func savedManifestAddress() -> String {
        let saved = UserDefaults.standard.string(forKey: EchoStore.manifestKey) ?? ""
        return saved.isEmpty ? EchoAPI.defaultBackend + EchoAPI.manifestPath : saved
    }

    @Published var manifestAddress: String = EchoStore.savedManifestAddress()
    @Published var renderer: EchoRenderer = EchoRenderer(rawValue: UserDefaults.standard.string(forKey: EchoStore.rendererKey) ?? "") ?? .echo
    /// The last manifest the server gave, kept on disk so an offline launch applies the same content.
    @Published var manifest: EchoManifest? = UserDefaults.standard.data(forKey: EchoStore.manifestCacheKey).flatMap { try? JSONDecoder().decode(EchoManifest.self, from: $0) }
    @Published var status: String = ""
    @Published var busy = false
    @Published var progress: Double = 0
    /// True while a pak the game needs is being downloaded; Play waits and reads "Installing" meanwhile.
    @Published var installingPaks = false
    /// The download in progress, shown as the bar at the bottom of the Echo page (the PC launcher's task bar).
    @Published var transfer: EchoTransfer?
    private var transferDone: Int64 = 0
    private var speedSample: (at: Date, bytes: Int64)?
    private var lastTransferPublish = Date.distantPast

    /// The installed game's bundle folder, set by the view. nil while no game is installed.
    /// Published so the graphics switches appear as soon as the installed game is known.
    @Published var gameBundle: URL?

    var gameNeedsInstall: Bool {
        guard let game = manifest?.game else { return false }
        return UserDefaults.standard.string(forKey: EchoStore.installedGameKey)?.lowercased() != game.sha256.lowercased()
    }

    // MARK: locations

    private var tweakFolder: URL { LCPath.tweakPath }

    private var gameFrameworks: URL? {
        gameBundle?.appendingPathComponent("Frameworks")
    }

    /// True when the game build loads EchoIOS from its own Frameworks folder.
    var gameCarriesClient: Bool {
        guard let frameworks = gameFrameworks else { return false }
        return FileManager.default.fileExists(atPath: frameworks.appendingPathComponent("EchoIOS.dylib").path)
    }

    /// True when the installed build includes the converted PC shader pak EchoGfx needs.
    var gameHasPcShaders: Bool {
        gameHasPaks(["pakchunkzmetalmrt-iosclient_p.pak"]) || encryptedReady(.pcShaders)
    }

    /// The renderer that will really be used: the PC-shader renderer only on a build that has its shaders.
    var effectiveRenderer: EchoRenderer {
        renderer == .echo && gameHasPcShaders ? .echo : .stock
    }

    // MARK: optional paks

    /// Paks the launcher can switch off by renaming them (and their .sig) to ".disabled", which the game skips.
    static let pcMeshPaks = ["pakchunkpcmeshes"]
    /// The converted PC shaders, materials and textures. They only work with the Echo renderer.
    static let pcRendererPaks = ["pakchunkzmetalmrt", "pakchunkpctex"]

    // MARK: optional downloads

    /// Whether the player wants this optional content. Before they have chosen, what is already there stays.
    func optionalWanted(_ content: EchoOptionalContent) -> Bool {
        if UserDefaults.standard.object(forKey: content.key) != nil {
            return UserDefaults.standard.bool(forKey: content.key)
        }
        return gameHasPaks(content.prefixes)
    }

    private func optionalContent(of pak: EchoManifest.Pak) -> EchoOptionalContent? {
        optionalContent(named: pak.name)
    }

    private func optionalContent(named name: String) -> EchoOptionalContent? {
        EchoOptionalContent.allCases.first { content in content.prefixes.contains { name.hasPrefix($0) } }
    }

    /// The encrypted paks (".echopak") of this content the server offers. They live in the game's data folder,
    /// not its paks folder, and are fetched when the game is started.
    func encryptedPaks(_ content: EchoOptionalContent) -> [EchoManifest.EncryptedPak] {
        (manifest?.encryptedPaks ?? []).filter { $0.name.hasSuffix(".echopak") && optionalContent(named: $0.name) == content }
    }

    /// True when the server offers this content encrypted and the player has installed it. The files themselves
    /// arrive with the next start of the game, so this is the player's choice, not a look at the disk.
    func encryptedReady(_ content: EchoOptionalContent) -> Bool {
        !encryptedPaks(content).isEmpty && UserDefaults.standard.bool(forKey: content.key)
    }

    /// The paks of this content the server offers.
    func optionalPaks(_ content: EchoOptionalContent) -> [EchoManifest.Pak] {
        (manifest?.paks ?? []).filter { optionalContent(of: $0) == content }
    }

    func optionalInstalled(_ content: EchoOptionalContent) -> Bool {
        gameHasPaks(content.prefixes) || encryptedReady(content)
    }

    /// Download size in bytes, when the server says.
    func optionalSize(_ content: EchoOptionalContent) -> Int64 {
        optionalPaks(content).reduce(0) { $0 + ($1.pak.size ?? 0) + ($1.sig?.size ?? 0) }
            + encryptedPaks(content).reduce(0) { $0 + ($1.size ?? 0) }
    }

    /// Installs (downloads) or uninstalls one piece of optional content. Uninstalling deletes its paks only when
    /// the server offers them, so they can always be fetched again; paks that only came with the game build stay.
    func setOptional(_ content: EchoOptionalContent, installed: Bool) async {
        guard !busy else { return }
        UserDefaults.standard.set(installed, forKey: content.key)
        if installed {
            await refresh()
            return
        }
        guard !optionalPaks(content).isEmpty || !encryptedPaks(content).isEmpty, let folder = paksFolder else {
            status = "\(content.title) came with this game build and cannot be removed"
            UserDefaults.standard.removeObject(forKey: content.key)
            return
        }
        do {
            if content == .pcShaders, renderer == .echo {
                setRenderer(.stock)
            }
            var installedPaks = UserDefaults.standard.dictionary(forKey: EchoStore.serverPaksKey) as? [String: String] ?? [:]
            for name in pakFiles(content.prefixes) {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
                installedPaks[name.hasSuffix(".disabled") ? String(name.dropLast(".disabled".count)) : name] = nil
            }
            UserDefaults.standard.set(installedPaks, forKey: EchoStore.serverPaksKey)
            status = "\(content.title) removed"
        } catch {
            status = error.localizedDescription
        }
        objectWillChange.send()
    }

    private var paksFolder: URL? {
        gameBundle?.appendingPathComponent("cookeddata/fortnitegame/content/paks")
    }

    /// File names in the paks folder that belong to one of the given pak name prefixes, enabled or not.
    private func pakFiles(_ prefixes: [String]) -> [String] {
        guard let folder = paksFolder else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { name in prefixes.contains { name.hasPrefix($0) } }.sorted()
    }

    func gameHasPaks(_ prefixes: [String]) -> Bool {
        !pakFiles(prefixes).isEmpty
    }

    func paksEnabled(_ prefixes: [String]) -> Bool {
        pakFiles(prefixes).contains { $0.hasSuffix(".pak") }
    }

    private func renamePaks(_ prefixes: [String], enabled: Bool) throws {
        guard let folder = paksFolder else { return }
        let fm = FileManager.default
        for name in pakFiles(prefixes) {
            let isDisabled = name.hasSuffix(".disabled")
            if enabled == !isDisabled { continue }
            let target = enabled ? String(name.dropLast(".disabled".count)) : name + ".disabled"
            let to = folder.appendingPathComponent(target)
            if fm.fileExists(atPath: to.path) {
                try fm.removeItem(at: to)
            }
            try fm.moveItem(at: folder.appendingPathComponent(name), to: to)
        }
    }

    var gameHasPcMeshes: Bool { gameHasPaks(EchoStore.pcMeshPaks) || encryptedReady(.pcMeshes) }
    var pcMeshesEnabled: Bool {
        paksEnabled(EchoStore.pcMeshPaks) || (encryptedReady(.pcMeshes) && !UserDefaults.standard.bool(forKey: EchoStore.pcMeshesOffKey))
    }

    func setPcMeshes(_ enabled: Bool) {
        UserDefaults.standard.set(!enabled, forKey: EchoStore.pcMeshesOffKey)
        do {
            try renamePaks(EchoStore.pcMeshPaks, enabled: enabled)
            status = enabled ? "PC meshes: on" : "PC meshes: off"
        } catch {
            status = error.localizedDescription
        }
        objectWillChange.send()
    }

    // MARK: diagnostics

    /// What the launcher has set up for the game, as plain text, so a problem can be read off instead of guessed.
    func diagnostics(hideLiveContainer: Bool, container: URL?) -> String {
        let fm = FileManager.default
        var lines: [String] = []
        lines.append("launcher \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?") renderer=\(renderer.rawValue) effective=\(effectiveRenderer.rawValue)")
        lines.append("hideLiveContainer=\(hideLiveContainer)")
        guard let bundle = gameBundle else { return lines.joined(separator: "\n") + "\nno game bundle" }
        lines.append("bundle \(bundle.lastPathComponent)")
        let commandLine = (try? String(contentsOf: bundle.appendingPathComponent("ue4commandline.txt"), encoding: .utf8)) ?? "(missing)"
        let shownCommandLine = commandLine.split(separator: " ").map { $0.hasPrefix("-AUTH_PASSWORD=") ? "-AUTH_PASSWORD=(hidden)" : String($0) }.joined(separator: " ")
        lines.append("commandline: \(shownCommandLine)")
        let settings = (try? String(contentsOf: bundle.appendingPathComponent("echo-gfx.ini"), encoding: .utf8)) ?? "(missing)"
        lines.append("echo-gfx.ini: \(settings.trimmingCharacters(in: .whitespacesAndNewlines))")
        for folder in [bundle.appendingPathComponent("Frameworks"), tweakFolder] {
            let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
            lines.append("\(folder.lastPathComponent): \(names.joined(separator: ", "))")
        }
        lines.append("paks: \(pakFiles(EchoStore.pcRendererPaks + EchoStore.pcMeshPaks).filter { !$0.contains(".sig") }.joined(separator: ", "))")
        guard let container else { return lines.joined(separator: "\n") + "\nno data folder yet (the game has not run)" }
        let documents = container.appendingPathComponent("Documents")
        lines.append("data \(container.lastPathComponent): \(((try? fm.contentsOfDirectory(atPath: documents.path)) ?? []).sorted().joined(separator: ", "))")
        lines.append("--- echo-gfx.log")
        lines.append(EchoStore.tail(documents.appendingPathComponent("echo-gfx.log"), lines: 40, matching: nil))
        if let enumerator = fm.enumerator(at: documents, includingPropertiesForKeys: nil) {
            var seen = 0
            for case let file as URL in enumerator {
                seen += 1
                if seen > 4000 { break }
                if file.lastPathComponent == "FortniteGame.log" {
                    lines.append("--- FortniteGame.log")
                    lines.append(EchoStore.tail(file, lines: 40, matching: ["metalmrt", "ShaderArchive", "LogMetal", "Mounted Pak", "Error"]))
                    break
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func tail(_ file: URL, lines count: Int, matching words: [String]?) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return "(no file)" }
        defer { try? handle.close() }
        let data = handle.readData(ofLength: 4_000_000)
        var rows = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        if let words {
            rows = rows.filter { row in words.contains { row.localizedCaseInsensitiveContains($0) } }
            return rows.prefix(count).map { String($0.prefix(220)) }.joined(separator: "\n")
        }
        return rows.prefix(count).map { String($0.prefix(220)) }.joined(separator: "\n")
    }

    /// Changes whenever the game build is installed again: when its bundle folder and Info.plist were created.
    private var gameInstallStamp: String {
        guard let bundle = gameBundle else { return "" }
        let created = { (url: URL) -> Int in
            let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.creationDate] as? Date
            return Int(date?.timeIntervalSince1970 ?? 0)
        }
        return "\(created(bundle)):\(created(bundle.appendingPathComponent("Info.plist")))"
    }

    private var clientFolder: URL {
        if gameCarriesClient, let frameworks = gameFrameworks { return frameworks }
        return tweakFolder
    }

    /// Name and renderer tag of every client library this launcher manages, embedded or from the manifest.
    private var managedClientFiles: [(name: String, renderer: String?)] {
        var files: [(name: String, renderer: String?)] = EchoStore.embeddedFiles.map { ($0.name, $0.renderer) }
        for file in manifest?.client ?? [] where !files.contains(where: { $0.name == file.name }) {
            files.append((file.name, file.renderer))
        }
        return files
    }

    private func copies(of name: String, in folder: URL) -> (enabled: URL, disabled: URL) {
        (folder.appendingPathComponent(name), folder.appendingPathComponent(name + ".disabled"))
    }

    // MARK: built-in libraries

    /// Puts the libraries shipped in the launcher in place. Returns true when a file inside the game
    /// bundle was added, which means the game needs signing again before it can start without JIT.
    @discardableResult
    func installEmbedded() -> Bool {
        let fm = FileManager.default
        var changedGame = false
        do {
            let inGame = gameCarriesClient
            let folder = clientFolder
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in EchoStore.embeddedFiles {
                guard let source = Bundle.main.url(forResource: file.name, withExtension: "bin") else {
                    status = "\(file.name) is missing from this launcher build"
                    continue
                }
                let target = copies(of: file.name, in: folder)
                let present = fm.fileExists(atPath: target.enabled.path) || fm.fileExists(atPath: target.disabled.path)
                let key = EchoStore.embeddedKeyPrefix + file.name
                if inGame {
                    // the build brought its own copy: keep it, and drop any copy this launcher put in the tweak folder
                    let stray = copies(of: file.name, in: tweakFolder)
                    if UserDefaults.standard.string(forKey: key) != nil {
                        for old in [stray.enabled, stray.disabled] where fm.fileExists(atPath: old.path) {
                            try fm.removeItem(at: old)
                        }
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                    let embeddedHash = try EchoStore.sha256(of: source)
                    let inGameKey = EchoStore.embeddedInGameKeyPrefix + file.name
                    let stampKey = EchoStore.embeddedInGameStampPrefix + file.name
                    // a build installed again brings its own copies back, so what was recorded for the old install no longer holds
                    let recordedStamp = UserDefaults.standard.string(forKey: stampKey)
                    // signing changes a library's bytes, so the hash this launcher recorded when it placed one counts too
                    let placedHash = recordedStamp == nil || recordedStamp == gameInstallStamp
                        ? UserDefaults.standard.string(forKey: inGameKey) ?? "" : ""
                    if recordedStamp != gameInstallStamp {
                        UserDefaults.standard.removeObject(forKey: inGameKey)
                        UserDefaults.standard.set(gameInstallStamp, forKey: stampKey)
                    }
                    if present, UserDefaults.standard.string(forKey: inGameKey) == embeddedHash { continue }
                    let current = fm.fileExists(atPath: target.enabled.path) ? target.enabled : target.disabled
                    let currentHash = present ? (try? EchoStore.sha256(of: current)) : nil
                    if present, currentHash == embeddedHash {
                        UserDefaults.standard.set(embeddedHash, forKey: inGameKey)
                        continue
                    }
                    if present, let replaceable = file.replacesInGame,
                       !replaceable.contains(currentHash ?? ""), !replaceable.contains(placedHash) { continue }
                    for old in [target.enabled, target.disabled] where fm.fileExists(atPath: old.path) {
                        try fm.removeItem(at: old)
                    }
                    try fm.copyItem(at: source, to: target.enabled)
                    UserDefaults.standard.set(embeddedHash, forKey: inGameKey)
                    changedGame = true
                    status = present ? "Updated \(file.name) in the game" : "Added the built-in \(file.name) to the game"
                } else {
                    let embeddedHash = try EchoStore.sha256(of: source)
                    if present, UserDefaults.standard.string(forKey: key) == embeddedHash { continue }
                    for old in [target.enabled, target.disabled] where fm.fileExists(atPath: old.path) {
                        try fm.removeItem(at: old)
                    }
                    try fm.copyItem(at: source, to: target.enabled)
                    UserDefaults.standard.set(embeddedHash, forKey: key)
                    status = "Installed the built-in \(file.name)"
                }
            }
            if let paks = paksFolder, fm.fileExists(atPath: paks.path) {
                for name in EchoStore.embeddedPaks + EchoStore.embeddedStockPaks {
                    guard let source = Bundle.main.url(forResource: name, withExtension: "bin") else { continue }
                    // a stock-only pak sits under its ".disabled" name while the Echo renderer is selected
                    let target = copies(of: name, in: paks)
                    let shipped = try EchoStore.sha256(of: source)
                    let present = [target.enabled, target.disabled].filter { fm.fileExists(atPath: $0.path) }
                    if present.contains(where: { (try? EchoStore.sha256(of: $0)) == shipped }) { continue }
                    for old in present {
                        try fm.removeItem(at: old)
                    }
                    try fm.copyItem(at: source, to: target.enabled)
                    status = "Added \(name) to the game"
                }
            }
            if let bundle = gameBundle {
                let settings = bundle.appendingPathComponent("echo-gfx.ini")
                if !fm.fileExists(atPath: settings.path) {
                    try EchoStore.embeddedGfxSettings.write(to: settings, atomically: true, encoding: .utf8)
                }
            }
            try applyRenderer()
        } catch {
            status = error.localizedDescription
        }
        return changedGame
    }

    // MARK: client settings

    /// EchoIOS reads its switches from "Documents/echo-ios.ini" in the game's data folder ("Key=1" lines).
    private static func clientSettingsFile(in container: URL) -> URL {
        container.appendingPathComponent("Documents/echo-ios.ini")
    }

    func clientSetting(_ key: String, in container: URL?, fallback: Bool) -> Bool {
        guard let container, let text = try? String(contentsOf: EchoStore.clientSettingsFile(in: container), encoding: .utf8) else { return fallback }
        for line in text.components(separatedBy: .newlines) where line.hasPrefix(key + "=") {
            let value = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            return value == "1" || value.lowercased() == "true"
        }
        return fallback
    }

    /// Writes "key=1/0" only when echo-ios.ini does not set the key yet, so a player's own choice stays.
    func ensureClientSetting(_ key: String, _ on: Bool, in container: URL?) {
        guard let container else { return }
        let file = EchoStore.clientSettingsFile(in: container)
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        if text.components(separatedBy: .newlines).contains(where: { $0.hasPrefix(key + "=") }) { return }
        var lines = text.components(separatedBy: .newlines)
        while lines.last == "" { lines.removeLast() }
        lines.append("\(key)=\(on ? 1 : 0)")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    func setClientSetting(_ key: String, _ on: Bool, in container: URL?) {
        guard let container else {
            status = "Start the game once first, then this can be changed"
            return
        }
        let file = EchoStore.clientSettingsFile(in: container)
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var lines = text.components(separatedBy: .newlines).filter { !$0.hasPrefix(key + "=") }
        while lines.last == "" { lines.removeLast() }
        lines.append("\(key)=\(on ? 1 : 0)")
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            status = "Saved. It takes effect the next time the game starts."
        } catch {
            status = error.localizedDescription
        }
    }

    // MARK: renderer

    func saveAddress() {
        UserDefaults.standard.set(manifestAddress.trimmingCharacters(in: .whitespacesAndNewlines), forKey: EchoStore.manifestKey)
    }

    func setRenderer(_ value: EchoRenderer) {
        renderer = value
        UserDefaults.standard.set(value.rawValue, forKey: EchoStore.rendererKey)
        do {
            try applyRenderer()
            status = value == .echo && gameBundle != nil && !gameHasPcShaders
                ? "This build has no PC shader paks, so it stays on the stock renderer"
                : "Renderer: \(value.title)"
        } catch {
            status = error.localizedDescription
        }
    }

    /// Libraries tagged for the other renderer are renamed to ".disabled", and the game's command line
    /// gets or loses the PC-shader renderer argument to match.
    private func applyRenderer() throws {
        let fm = FileManager.default
        let folder = clientFolder
        for file in managedClientFiles {
            let name = try safeName(file.name)
            let target = copies(of: name, in: folder)
            let wanted = file.renderer == nil || file.renderer == effectiveRenderer.rawValue
            if wanted, fm.fileExists(atPath: target.disabled.path), !fm.fileExists(atPath: target.enabled.path) {
                try fm.moveItem(at: target.disabled, to: target.enabled)
            } else if !wanted, fm.fileExists(atPath: target.enabled.path) {
                if fm.fileExists(atPath: target.disabled.path) {
                    try fm.removeItem(at: target.disabled)
                }
                try fm.moveItem(at: target.enabled, to: target.disabled)
            }
        }
        try renamePaks(EchoStore.pcRendererPaks, enabled: effectiveRenderer == .echo)
        try renamePaks(EchoStore.stockOnlyPaks, enabled: effectiveRenderer != .echo)
        if let paks = paksFolder {
            for pak in manifest?.paks ?? [] {
                for name in [pak.name + ".pak", pak.name + ".sig"] {
                    try setFile(try safeName(name), in: paks, enabled: pakWanted(name, renderer: pak.renderer))
                }
            }
        }
        try applyCommandLine()
    }

    /// Whether a pak should be loaded right now: its renderer tag, the PC-renderer paks and the mesh switch decide.
    private func pakWanted(_ name: String, renderer tag: String?) -> Bool {
        if let tag, tag != effectiveRenderer.rawValue { return false }
        if effectiveRenderer != .echo, EchoStore.pcRendererPaks.contains(where: { name.hasPrefix($0) }) { return false }
        if effectiveRenderer == .echo, EchoStore.stockOnlyPaks.contains(where: { name.hasPrefix($0) }) { return false }
        if UserDefaults.standard.bool(forKey: EchoStore.pcMeshesOffKey), EchoStore.pcMeshPaks.contains(where: { name.hasPrefix($0) }) { return false }
        return true
    }

    /// Moves a file between its plain name and its ".disabled" name. Does nothing when it is already right.
    private func setFile(_ name: String, in folder: URL, enabled: Bool) throws {
        let fm = FileManager.default
        let target = copies(of: name, in: folder)
        let from = enabled ? target.disabled : target.enabled
        let to = enabled ? target.enabled : target.disabled
        guard fm.fileExists(atPath: from.path) else { return }
        if fm.fileExists(atPath: to.path) {
            try fm.removeItem(at: from)
            return
        }
        try fm.moveItem(at: from, to: to)
    }

    /// Rewrites the game's command line: everything the launcher manages (the renderer switch and the
    /// arguments the server lists) is taken out and the ones wanted now are put back. Anything else stays.
    static let autoSignInKey = "EchoAutoSignIn"
    private static let signInPrefix = "-AUTH_"
    /// The game sign-in handed over for the launch that is about to happen; never stored.
    private var launchSignIn: (email: String, password: String)?

    /// Whether the launcher signs the game in by itself (Settings, Account). On unless switched off.
    var autoSignIn: Bool {
        UserDefaults.standard.object(forKey: EchoStore.autoSignInKey) as? Bool ?? true
    }

    /// Called right before the game starts with the account's game sign-in, and with nil whenever the launcher
    /// opens: the command line carries the sign-in only for the launch itself and loses it again afterwards.
    /// EchoIOS has to mount the encrypted paks before the game loads its item definitions, about 3 s after it
    /// starts and before its own sign-in, so the launcher signs in as the iOS game first and leaves the session in
    /// "encpaks/session" ("<account id>\n<access token>\n"). EchoIOS reads it once and deletes it at once; a stale
    /// one is removed here. Nothing is written without encrypted paks or the account's game sign-in.
    func writePakKeySession(in container: URL?, email: String, password: String) async {
        guard let container else { return }
        let folder = container.appendingPathComponent("Documents/FortniteGame/Saved/encpaks")
        let file = folder.appendingPathComponent("session")
        try? FileManager.default.removeItem(at: file)
        guard !email.isEmpty, !password.isEmpty,
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(EchoStore.encryptedPakList).path),
              let url = URL(string: EchoAPI.backend + "/account/api/oauth/token") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Fortnite/++Fortnite+Release-3.6-CL-3901517 IOS/\(UIDevice.current.systemVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "password"),
            URLQueryItem(name: "username", value: email),
            URLQueryItem(name: "password", value: password),
            URLQueryItem(name: "client_id", value: EchoStore.iosGameClientId),
        ]
        let encoded = (form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        request.httpBody = encoded.data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = body["access_token"] as? String, let accountId = body["account_id"] as? String,
              !token.isEmpty, !accountId.isEmpty else {
            status = "Could not sign in for the encrypted paks; they load after the game signs in instead"
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: file.path, contents: Data("\(accountId)\n\(token)\n".utf8), attributes: [.posixPermissions: 0o600])
    }

    func setLaunchSignIn(email: String?, password: String?) {
        let usable: (String) -> Bool = { !$0.isEmpty && $0.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'"))) == nil }
        if autoSignIn, let email, let password, usable(email), usable(password) {
            launchSignIn = (email, password)
        } else {
            launchSignIn = nil
        }
        try? applyCommandLine()
    }

    private func applyCommandLine() throws {
        guard let file = gameBundle?.appendingPathComponent("ue4commandline.txt"),
              FileManager.default.fileExists(atPath: file.path) else { return }
        let lists = manifest?.commandLine
        let fromServer = (lists?.all ?? []) + (lists?.echo ?? []) + (lists?.stock ?? [])
        let before = UserDefaults.standard.stringArray(forKey: EchoStore.managedArgumentsKey) ?? []
        let managed = Set(fromServer + before + [EchoStore.rendererArgument])
        var wanted = (lists?.all ?? []) + ((effectiveRenderer == .echo ? lists?.echo : lists?.stock) ?? [])
        if effectiveRenderer == .echo {
            wanted.append(EchoStore.rendererArgument)
        }
        let current = try String(contentsOf: file, encoding: .utf8)
        let words = current.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" }).map(String.init)
        var updated = words.filter { !managed.contains($0) && !$0.hasPrefix(EchoStore.signInPrefix) }
        for argument in wanted where !updated.contains(argument) {
            updated.append(argument)
        }
        // The game's own automatic sign-in reads these three (the PC launcher passes the same kind of arguments).
        if let signIn = launchSignIn {
            updated += ["-AUTH_LOGIN=\(signIn.email)", "-AUTH_PASSWORD=\(signIn.password)", "-AUTH_TYPE=epic"]
        }
        UserDefaults.standard.set(fromServer, forKey: EchoStore.managedArgumentsKey)
        if updated == words { return }
        try updated.joined(separator: " ").write(to: file, atomically: true, encoding: .utf8)
    }

    // MARK: manifest

    private func httpsURL(_ text: String) throws -> URL {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme?.lowercased() == "https" else {
            throw EchoError.message("Every address must use HTTPS: \(text)")
        }
        return url
    }

    private func safeName(_ name: String) throws -> String {
        if name.isEmpty || name.contains("/") || name.contains("\\") || name.hasPrefix(".") {
            throw EchoError.message("The manifest has an invalid file name: \(name)")
        }
        return name
    }

    /// Returns true when a library inside the game bundle was replaced (the game then needs signing again).
    @discardableResult
    func refresh() async -> Bool {
        guard !busy else { return false }
        busy = true
        defer {
            busy = false
            installingPaks = false
        }
        do {
            saveAddress()
            let url = try httpsURL(manifestAddress)
            status = "Checking for updates"
            var request = EchoAPI.request(url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw EchoError.message("The manifest request failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))")
            }
            let decoded = try JSONDecoder().decode(EchoManifest.self, from: data)
            guard decoded.version == 1 else {
                throw EchoError.message("This launcher is too old for the manifest (version \(decoded.version))")
            }
            manifest = decoded
            UserDefaults.standard.set(data, forKey: EchoStore.manifestCacheKey)
            let changedGame = try await syncClient(decoded)
            try await syncPaks(decoded)
            status = decoded.game == nil ? "The server has no game published yet" : (gameNeedsInstall ? "Game install needed" : "Up to date")
            return changedGame
        } catch {
            status = error.localizedDescription
            return false
        }
    }

    private func syncClient(_ manifest: EchoManifest) async throws -> Bool {
        let fm = FileManager.default
        let inGame = gameCarriesClient
        let folder = clientFolder
        var changedGame = false
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = manifest.client ?? []
        for (index, file) in files.enumerated() {
            let name = try safeName(file.name)
            let target = copies(of: name, in: folder)
            let existing = fm.fileExists(atPath: target.enabled.path) ? target.enabled : (fm.fileExists(atPath: target.disabled.path) ? target.disabled : nil)
            if let existing, let have = try? EchoStore.sha256(of: existing), have == file.sha256.lowercased() {
                continue
            }
            status = "Downloading \(name)"
            progress = Double(index) / Double(max(files.count, 1))
            let temp = try await download(try httpsURL(file.url), expecting: file.sha256)
            for old in [target.enabled, target.disabled] where fm.fileExists(atPath: old.path) {
                try fm.removeItem(at: old)
            }
            try fm.moveItem(at: temp, to: target.enabled)
            if inGame { changedGame = true }
        }
        progress = 1
        try applyRenderer()
        return changedGame
    }

    /// Brings the game's paks in line with the server: new and changed ones are downloaded, ones the
    /// launcher put there earlier and the server no longer lists are removed. Paks that came with the
    /// game are never touched. A pak tagged for the other renderer is kept as ".disabled".
    private func syncPaks(_ manifest: EchoManifest) async throws {
        guard let folder = paksFolder, FileManager.default.fileExists(atPath: folder.path) else { return }
        let fm = FileManager.default
        var installed = UserDefaults.standard.dictionary(forKey: EchoStore.serverPaksKey) as? [String: String] ?? [:]
        var listed = Set<String>()
        let paks = manifest.paks ?? []
        // content that is here already counts as installed from now on, so it stays installed when the server
        // moves it from plain paks to encrypted ones
        for content in EchoOptionalContent.allCases where UserDefaults.standard.object(forKey: content.key) == nil && gameHasPaks(content.prefixes) {
            UserDefaults.standard.set(true, forKey: content.key)
        }
        func parts(of pak: EchoManifest.Pak) throws -> [(name: String, file: EchoManifest.RemoteFile)] {
            let base = try safeName(pak.name)
            var parts: [(name: String, file: EchoManifest.RemoteFile)] = [(base + ".pak", pak.pak)]
            if let sig = pak.sig {
                parts.append((base + ".sig", sig))
            }
            return parts
        }
        func isCurrent(_ name: String, _ file: EchoManifest.RemoteFile) -> Bool {
            let target = copies(of: name, in: folder)
            let existing = fm.fileExists(atPath: target.enabled.path) ? target.enabled : (fm.fileExists(atPath: target.disabled.path) ? target.disabled : nil)
            guard let existing, installed[name] == file.sha256.lowercased() else { return false }
            let size = (try? fm.attributesOfItem(atPath: existing.path)[.size] as? NSNumber)?.int64Value
            return file.size == nil || size == file.size
        }
        // optional content is fetched only once the player has installed it (Settings, Downloads)
        let wantedPaks = paks.filter { pak in
            if let content = optionalContent(of: pak) { return optionalWanted(content) }
            return true
        }
        let pending = try wantedPaks.flatMap { try parts(of: $0) }.filter { !isCurrent($0.name, $0.file) }
        if !pending.isEmpty {
            beginTransfer("Installing paks", total: pending.reduce(0) { $0 + ($1.file.size ?? 0) })
        }
        defer { endTransfer() }
        for (index, pak) in wantedPaks.enumerated() {
            for part in try parts(of: pak) {
                let wanted = pakWanted(part.name, renderer: pak.renderer)
                listed.insert(part.name)
                let target = copies(of: part.name, in: folder)
                if !isCurrent(part.name, part.file) {
                    installingPaks = true
                    status = "Downloading \(part.name)"
                    progress = Double(index) / Double(max(paks.count, 1))
                    let temp = try await download(try httpsURL(part.file.url), expecting: part.file.sha256)
                    for old in [target.enabled, target.disabled] where fm.fileExists(atPath: old.path) {
                        try fm.removeItem(at: old)
                    }
                    try fm.moveItem(at: temp, to: wanted ? target.enabled : target.disabled)
                    installed[part.name] = part.file.sha256.lowercased()
                    UserDefaults.standard.set(installed, forKey: EchoStore.serverPaksKey)
                } else {
                    try setFile(part.name, in: folder, enabled: wanted)
                }
            }
        }
        for name in installed.keys where !listed.contains(name) {
            let target = copies(of: name, in: folder)
            for old in [target.enabled, target.disabled] where fm.fileExists(atPath: old.path) {
                try fm.removeItem(at: old)
            }
            installed[name] = nil
        }
        UserDefaults.standard.set(installed, forKey: EchoStore.serverPaksKey)
        progress = 1
        try applyRenderer()
    }

    /// Encrypted paks (".echopak") and their list go into the game's own data folder
    /// ("Documents/FortniteGame/Saved/encpaks"), where EchoIOS checks them, asks the server for the key after
    /// sign-in and mounts them. EchoIOS mounts exactly what "encpaks.manifest" names, so the launcher keeps the
    /// server's list as "encpaks.server" and writes the manifest itself on every start, leaving out the paks the
    /// chosen renderer and graphics level do not use (the same paks a plain copy would be ".disabled" for).
    /// Optional content the player has not installed is not downloaded, and is deleted once uninstalled.
    /// Ones the server no longer lists are removed. A failure never blocks the game.
    func syncEncryptedPaks(in container: URL?) async {
        guard !busy, let container, let files = manifest?.encryptedPaks else { return }
        let fm = FileManager.default
        var installed = UserDefaults.standard.dictionary(forKey: EchoStore.encryptedPaksKey) as? [String: String] ?? [:]
        if files.isEmpty && installed.isEmpty { return }
        busy = true
        defer {
            busy = false
            installingPaks = false
        }
        let folder = container.appendingPathComponent("Documents/FortniteGame/Saved/encpaks")
        let manifestFile = folder.appendingPathComponent(EchoStore.encryptedPakList)
        func place(_ name: String) throws -> URL {
            folder.appendingPathComponent(name == EchoStore.encryptedPakList ? EchoStore.encryptedServerList : try safeName(name))
        }
        // EchoIOS skips a listed pak whose size or tail does not match, so a pak that is half replaced is safe
        func writeManifest(_ listed: Set<String>) throws {
            let server = (try? String(contentsOf: try place(EchoStore.encryptedPakList), encoding: .utf8)) ?? ""
            var kept: [String] = []
            for line in server.split(separator: "\n", omittingEmptySubsequences: true) {
                let name = String(line.split(separator: " ").first ?? "")
                if !name.hasSuffix(".echopak") {
                    kept.append(String(line))
                } else if listed.contains(name), pakWanted(name, renderer: nil), fm.fileExists(atPath: folder.appendingPathComponent(name).path) {
                    kept.append(String(line))
                }
            }
            if !server.isEmpty {
                try (kept.joined(separator: "\n") + "\n").write(to: manifestFile, atomically: true, encoding: .utf8)
            }
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let wanted = files.filter { file in
                if file.name == EchoStore.encryptedPakList { return true }
                guard file.name.hasSuffix(".echopak") else { return false }
                if let content = optionalContent(named: file.name) { return optionalWanted(content) }
                return true
            }
            let listed = Set(wanted.map { $0.name })
            for name in installed.keys where !listed.contains(name) {
                let old = try place(name)
                if fm.fileExists(atPath: old.path) {
                    try fm.removeItem(at: old)
                }
                installed[name] = nil
                UserDefaults.standard.set(installed, forKey: EchoStore.encryptedPaksKey)
            }
            func isCurrent(_ file: EchoManifest.EncryptedPak) -> Bool {
                guard let target = try? place(file.name), fm.fileExists(atPath: target.path),
                      installed[file.name] == file.sha256.lowercased() else { return false }
                let size = (try? fm.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value
                return file.size == nil || size == file.size
            }
            let pending = wanted.filter { !isCurrent($0) }
            if pending.contains(where: { $0.name.hasSuffix(".echopak") }) {
                beginTransfer("Installing paks", total: pending.reduce(0) { $0 + ($1.size ?? 0) })
            }
            defer { endTransfer() }
            var failed: [String] = []
            for (index, file) in wanted.enumerated() {
                let target = try place(file.name)
                if isCurrent(file) { continue }
                installingPaks = true
                status = "Downloading \(file.name)"
                progress = Double(index) / Double(max(wanted.count, 1))
                // one failed pak must not stop the ones after it: each gets a second try, then is left for the next start
                var temp: URL?
                var lastError: Error?
                for _ in 0..<2 where temp == nil {
                    do {
                        temp = try await download(try httpsURL(file.url), expecting: file.sha256)
                    } catch {
                        lastError = error
                    }
                }
                guard let temp else {
                    failed.append("\(file.name) (\(lastError?.localizedDescription ?? "unknown error"))")
                    continue
                }
                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                try fm.moveItem(at: temp, to: target)
                installed[file.name] = file.sha256.lowercased()
                UserDefaults.standard.set(installed, forKey: EchoStore.encryptedPaksKey)
            }
            try writeManifest(listed)
            progress = 1
            if !failed.isEmpty {
                status = "\(failed.count) pak(s) did not download and are tried again next start: " + failed.joined(separator: ", ")
            }
        } catch {
            status = error.localizedDescription
            // a failed download must not leave the other renderer's paks in the list
            try? writeManifest(Set(installed.keys))
        }
    }

    // MARK: game

    func installGame() async {
        guard !busy, let game = manifest?.game else { return }
        busy = true
        defer { busy = false }
        do {
            status = "Downloading Fortnite"
            progress = 0
            beginTransfer("Downloading Fortnite", total: game.size ?? 0)
            defer { endTransfer() }
            let temp = try await download(try httpsURL(game.url), expecting: game.sha256)
            let ipa = FileManager.default.temporaryDirectory.appendingPathComponent("EchoGame.ipa")
            if FileManager.default.fileExists(atPath: ipa.path) {
                try FileManager.default.removeItem(at: ipa)
            }
            try FileManager.default.moveItem(at: temp, to: ipa)
            UserDefaults.standard.set(game.sha256.lowercased(), forKey: EchoStore.installedGameKey)
            status = "Installing Fortnite"
            DataManager.shared.model.selectedTab = .apps
            // the app list only listens once its tab has been shown
            try? await Task.sleep(nanoseconds: 700_000_000)
            NotificationCenter.default.post(name: NSNotification.InstallAppNotification, object: ["url": ipa, "echo": true])
        } catch {
            status = error.localizedDescription
        }
    }

    // MARK: download + integrity

    private func beginTransfer(_ title: String, total: Int64) {
        transferDone = 0
        speedSample = nil
        transfer = EchoTransfer(title: title, received: 0, total: total, bytesPerSecond: 0)
    }

    private func endTransfer() {
        transfer = nil
    }

    /// Publishes at most four times a second; the speed is measured over at least a second and smoothed.
    private func transferProgress(_ received: Int64, final: Bool = false) {
        guard var shown = transfer else { return }
        let now = Date()
        guard final || now.timeIntervalSince(lastTransferPublish) >= 0.25 else { return }
        lastTransferPublish = now
        shown.received = received
        if shown.total < received { shown.total = received }
        if let sample = speedSample {
            let seconds = now.timeIntervalSince(sample.at)
            if seconds >= 1 {
                let measured = Double(max(received - sample.bytes, 0)) / seconds
                shown.bytesPerSecond = shown.bytesPerSecond == 0 ? measured : shown.bytesPerSecond * 0.6 + measured * 0.4
                speedSample = (now, received)
            }
        } else {
            speedSample = (now, received)
        }
        transfer = shown
    }

    private func download(_ url: URL, expecting sha256: String) async throws -> URL {
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("echo-" + UUID().uuidString)
        let base = transferDone
        var observation: NSKeyValueObservation?
        let response: URLResponse = try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: EchoAPI.request(url)) { location, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let location, let response else {
                    continuation.resume(throwing: EchoError.message("Download failed: \(url.lastPathComponent)"))
                    return
                }
                // the system deletes the file once this handler returns, so it is moved here
                do {
                    try FileManager.default.moveItem(at: location, to: kept)
                    continuation.resume(returning: response)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            observation = task.progress.observe(\.completedUnitCount) { progress, _ in
                let bytes = progress.completedUnitCount
                Task { @MainActor in self.transferProgress(base + bytes) }
            }
            task.resume()
        }
        observation?.invalidate()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            try? FileManager.default.removeItem(at: kept)
            throw EchoError.message("Download failed: \(url.lastPathComponent)")
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: kept.path)[.size] as? NSNumber)?.int64Value ?? 0
        transferDone = base + size
        transferProgress(transferDone, final: true)
        let have = try await Task.detached { try EchoStore.sha256(of: kept) }.value
        guard have == sha256.lowercased() else {
            try? FileManager.default.removeItem(at: kept)
            throw EchoError.message("\(url.lastPathComponent) failed its integrity check")
        }
        return kept
    }

    nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One download task as the bar shows it: everything it will fetch, what has arrived, and the current speed.
struct EchoTransfer: Equatable {
    var title: String
    var received: Int64
    var total: Int64
    var bytesPerSecond: Double

    var fraction: Double? { total > 0 ? min(Double(received) / Double(total), 1) : nil }
}
