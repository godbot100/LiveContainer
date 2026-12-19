//
//  EchoHomeView.swift
//  Echo Launcher
//
//  The Echo shell, laid out like the PC launcher: a floating rail, the hero and news on Home,
//  Builds, Store, Servers, Profile and Settings, with the friends pill and the music player on top.
//

import SwiftUI

enum EchoPage: Int, CaseIterable, Identifiable {
    case home, builds, store, servers, profile, settings
    var id: Int { rawValue }

    var icon: EchoIcon {
        switch self {
        case .home: return .home
        case .builds: return .builds
        case .store: return .store
        case .servers: return .servers
        case .profile: return .person
        case .settings: return .settings
        }
    }

    var art: String {
        switch self {
        case .builds: return "EchoBgBuilds"
        case .settings: return "EchoBgSettings"
        default: return "EchoBgHome"
        }
    }
}

/// A graphics change that needs the performance warning before it is applied.
/// One choice of the single graphics picker: which renderer, and whether the PC meshes are on.
struct EchoGraphicsLevel: Identifiable, Equatable {
    var title: String
    var echo: Bool
    var meshes: Bool
    var id: String { title }
}

enum EchoSettingsPage {
    case root, account, mods, downloads, game, appearance, diagnostics, advanced
}

struct EchoHomeView: View {
    @StateObject private var store = EchoStore()
    @StateObject private var account = EchoAccount()
    @State private var autoSignIn = UserDefaults.standard.object(forKey: EchoStore.autoSignInKey) as? Bool ?? true
    @StateObject private var music = EchoMusic()
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage(EchoTheme.themeKey) private var themeName = "Timeless"
    @State private var page: EchoPage = .home
    @State private var settingsPage: EchoSettingsPage = .root
    @State private var article: EchoNewsItem?
    @State private var modsTab = 0
    @State private var mods: [EchoMod] = []
    @State private var launchError = ""
    @State private var showPassword = false
    @State private var report = ""
    @State private var lockerStyles = true
    @State private var pcMenus = true
    @State private var graphicsWarning: EchoGraphicsLevel?

    private var game: LCAppModel? {
        sharedModel.apps.first { app in
            let identifier = (app.appInfo.bundleIdentifier() ?? "").lowercased()
            let name = (app.appInfo.displayName() ?? "").lowercased()
            return identifier.contains("fortnite") || name.contains("fortnite")
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            ZStack {
                EchoBackground(art: page.art, remote: page == .home ? article?.image : nil)
                if wide {
                    HStack(spacing: 0) {
                        rail(vertical: true)
                        pageContent(wide: true)
                    }
                } else {
                    VStack(spacing: 0) {
                        pageContent(wide: false)
                        rail(vertical: false)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if account.signedIn {
                    EchoFriendsPill(account: account).padding(.top, 14).padding(.trailing, 20)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                EchoMusicPlayer(music: music).padding(.bottom, wide ? 14 : 72).padding(.trailing, 20)
            }
            .overlay(alignment: .bottom) {
                if let transfer = store.transfer {
                    EchoTransferBar(transfer: transfer)
                        .padding(.horizontal, 20)
                        .padding(.bottom, wide ? 14 : 128)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.35), value: store.transfer != nil)
        }
        .id(themeName)
        .alert(item: $graphicsWarning) { level in
            Alert(
                title: Text("Performance warning"),
                message: Text("\(level.title.hasSuffix("Graphics") ? level.title : level.title + " graphics") are much heavier than the stock ones. Expect a lower frame rate, faster battery drain and a device that can get hot. Take a break if it becomes uncomfortable to hold."),
                primaryButton: .default(Text("Turn on")) { applyGraphics(level) },
                secondaryButton: .cancel())
        }
        .preferredColorScheme(.dark)
        .modifier(EchoHideTabBar())
        .task {
            await prepareClient(checkServer: true)
            // PC menu features (settings rows, music packs, the Winter lobby, Lobby9/Locker6/Shop12 hooks) need
            // EchoIOS's native wrapping; it is off in EchoIOS unless echo-ios.ini turns it on
            store.ensureClientSetting("PcNativeWrap", true, in: gameContainer)
            await syncGamePaks()
        }
        .task {
            await account.refreshAll()
        }
        .onChange(of: sharedModel.apps.count) { _ in
            // a freshly installed game has none of the server's paks yet: they are all fetched now, before the first
            // Play (which stays disabled while they download)
            Task {
                await prepareClient(checkServer: true)
                await syncGamePaks()
            }
        }
    }

    // MARK: rail

    private func railButton(_ item: EchoPage) -> some View {
        EchoIconButton(icon: item.icon, size: 46, active: page == item) {
            withAnimation(.easeOut(duration: 0.25)) {
                page = item
                settingsPage = .root
                article = nil
            }
        }
    }

    @ViewBuilder
    private func rail(vertical: Bool) -> some View {
        let main: [EchoPage] = [.home, .builds, .store, .servers]
        if vertical {
            VStack(spacing: 6) {
                ForEach(main) { railButton($0) }
                Spacer().frame(height: 10)
                railButton(.profile)
                railButton(.settings)
            }
            .padding(6)
            .echoSurface(radius: 100)
            .padding(.horizontal, 14)
        } else {
            HStack(spacing: 6) {
                ForEach(main) { railButton($0) }
                railButton(.profile)
                railButton(.settings)
            }
            .padding(6)
            .echoSurface(radius: 100)
            .padding(.bottom, 8)
        }
    }

    // MARK: pages

    @ViewBuilder
    private func pageContent(wide: Bool) -> some View {
        switch page {
        case .home:
            if let article {
                scrollPage { EchoArticlePage(account: account, item: article, open: { self.article = $0 }, close: { self.article = nil }) }
            } else if wide {
                HStack(alignment: .center, spacing: 24) {
                    hero
                    EchoHomeNews(account: account, open: { article = $0 })
                        .frame(maxWidth: 440)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                scrollPage {
                    hero
                    EchoHomeNews(account: account, open: { article = $0 })
                }
            }
        case .servers: scrollPage { EchoServersPage(account: account, openStore: { page = .store }) }
        case .store: scrollPage { EchoStorePage(account: account) }
        case .builds: scrollPage { buildsPage }
        case .profile: scrollPage { EchoProfilePage(account: account) }
        case .settings: scrollPage { settingsContent }
        }
    }

    private func scrollPage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content()
            }
            .padding(24)
            .padding(.top, 20)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let logo = EchoTheme.image("EchoLogo", "png") {
                    Image(uiImage: logo).resizable().scaledToFit().frame(width: 78, height: 78)
                }
                Text("ECHO").font(EchoTheme.heading(96)).foregroundColor(.white)
            }
            .shadow(color: Color.black.opacity(0.35), radius: 12, y: 4)
            Text(game == nil ? "SEASON 3 · NOT INSTALLED" : "SEASON 3 · READY TO PLAY")
                .font(EchoTheme.caps(18))
                .foregroundColor(.white)
            if !account.signedIn {
                Button(account.busy ? "SIGNING IN…" : "SIGN IN") {
                    Task { await account.signIn() }
                }
                .buttonStyle(EchoPrimaryButtonStyle())
                .disabled(account.busy)
                if game != nil {
                    Button(store.installingPaks ? "Installing…" : "Play without signing in") {
                        Task { await play() }
                    }
                    .buttonStyle(EchoButtonStyle(kind: .ghost))
                    .disabled(store.busy)
                }
            } else if game != nil {
                Button(store.installingPaks ? "INSTALLING…" : "PLAY") {
                    Task { await play() }
                }
                .buttonStyle(EchoPrimaryButtonStyle())
                .disabled(store.busy)
            } else {
                Button("INSTALL") {
                    page = .builds
                }
                .buttonStyle(EchoPrimaryButtonStyle())
            }
            if game != nil {
                Button(action: {
                    withAnimation(.easeOut(duration: 0.25)) {
                        page = .settings
                        settingsPage = .downloads
                        article = nil
                    }
                }) {
                    HStack(spacing: 8) {
                        EchoGlyph(icon: .download, size: 16)
                        Text("Optional downloads")
                    }
                }
                .buttonStyle(EchoButtonStyle(kind: .ghost))
                VStack(alignment: .leading, spacing: 8) {
                    graphicsControls
                }
                .frame(maxWidth: 460, alignment: .leading)
            }
            if !launchError.isEmpty {
                Text(launchError).font(EchoTheme.label(13)).foregroundColor(EchoTheme.red)
            }
            if !store.status.isEmpty {
                Text(store.status).font(EchoTheme.label(13)).foregroundColor(EchoTheme.dim)
            }
            EchoAccountNotices(account: account)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The graphics choices this game build offers, lightest first.
    private var graphicsLevels: [EchoGraphicsLevel] {
        var levels = [EchoGraphicsLevel(title: "Stock", echo: false, meshes: false)]
        if store.gameHasPcMeshes { levels.append(EchoGraphicsLevel(title: "PC meshes", echo: false, meshes: true)) }
        if store.gameHasPcShaders { levels.append(EchoGraphicsLevel(title: "PC shaders", echo: true, meshes: false)) }
        if store.gameHasPcMeshes && store.gameHasPcShaders { levels.append(EchoGraphicsLevel(title: "Full PC Graphics", echo: true, meshes: true)) }
        return levels
    }

    private func applyGraphics(_ level: EchoGraphicsLevel) {
        if (store.renderer == .echo) != level.echo {
            store.setRenderer(level.echo ? .echo : .stock)
        }
        if store.gameHasPcMeshes, store.pcMeshesEnabled != level.meshes {
            store.setPcMeshes(level.meshes)
        }
        reloadMods()
    }

    /// One picker for the renderer and the PC meshes, shared by Home and Settings. A heavier choice asks first.
    @ViewBuilder
    private var graphicsControls: some View {
        let levels = graphicsLevels
        if levels.count > 1 {
            Text("GRAPHICS").font(EchoTheme.caps(13)).foregroundColor(EchoTheme.dim)
            EchoPillPicker(options: levels.map { $0.title }, selection: Binding(
                get: { levels.firstIndex { $0.echo == (store.renderer == .echo) && $0.meshes == store.pcMeshesEnabled } ?? 0 },
                set: { index in
                    let level = levels[index]
                    let heavier = (level.echo && store.renderer != .echo) || (level.meshes && !store.pcMeshesEnabled)
                    if heavier { graphicsWarning = level } else { applyGraphics(level) }
                }))
        }
        if store.effectiveRenderer == .echo || store.pcMeshesEnabled {
            Text("PC-level graphics are on: lower frame rate, more battery use, and the device can get hot.")
                .font(EchoTheme.label(12, weight: 600))
                .foregroundColor(EchoTheme.yellow)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionRow(_ icon: EchoIcon, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            EchoGlyph(icon: icon, size: 24).foregroundColor(EchoTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased()).font(EchoTheme.title(16)).foregroundColor(.white)
                Text(subtitle).font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
            }
            Spacer()
            EchoGlyph(icon: .forward, size: 18).foregroundColor(EchoTheme.dim)
        }
        .padding(14)
        .echoSurface()
    }

    @ViewBuilder
    private var buildsPage: some View {
        EchoPageHeader(title: "Builds", subtitle: "Manage your builds.")
        if sharedModel.apps.isEmpty {
            EchoEmptyState(icon: .builds, title: "No builds", text: "No build is installed yet.")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(sharedModel.apps, id: \.self) { app in
                    VStack(alignment: .leading, spacing: 4) {
                        Color.clear
                            .aspectRatio(0.75, contentMode: .fit)
                            .overlay(LinearGradient(colors: [EchoTheme.accent.opacity(0.55), EchoTheme.tint], startPoint: .top, endPoint: .bottom))
                            .overlay(Text("3.6").font(EchoTheme.heading(54)).foregroundColor(.white))
                            .overlay(alignment: .topTrailing) { EchoTag(text: "Installed", badge: true).padding(8) }
                        Text((app.appInfo.displayName() ?? "Build").uppercased())
                            .font(EchoTheme.title(15)).foregroundColor(.white).lineLimit(1)
                            .padding(.horizontal, 10)
                        Text(app.appInfo.bundleIdentifier() ?? "")
                            .font(EchoTheme.label(10)).foregroundColor(EchoTheme.dim).lineLimit(1)
                            .padding(.horizontal, 10).padding(.bottom, 10)
                    }
                    .echoSurface(radius: EchoTheme.radiusLarge)
                }
            }
        }
        EchoSectionTitle(text: "Add a build")
        Button(action: { sharedModel.selectedTab = .apps }) {
            actionRow(.add, "Import from device", "Opens the app list. Tap + there and choose the Fortnite 3.6 IPA.")
        }
        .buttonStyle(.plain)
        Button(action: { Task { await store.installGame() } }) {
            actionRow(.download, "Download build", store.manifest?.game == nil ? "No build is published on the Echo server yet." : "Fortnite 3.6 from the Echo server.")
        }
        .buttonStyle(.plain)
        .disabled(store.busy || store.manifest?.game == nil)
        if store.busy {
            ProgressView().tint(EchoTheme.accent)
        }
    }

    // MARK: settings

    private func settingsTile(_ title: String, _ subtitle: String, _ icon: EchoIcon, _ target: EchoSettingsPage) -> some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.25)) { settingsPage = target }
            if target == .mods { reloadMods() }
        }) {
            VStack(alignment: .leading, spacing: 8) {
                EchoGlyph(icon: icon, size: 26).foregroundColor(EchoTheme.accent)
                Text(title.uppercased()).font(EchoTheme.title(18)).foregroundColor(.white)
                Text(subtitle).font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim).lineLimit(2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .echoSurface(radius: EchoTheme.radiusLarge)
        }
        .buttonStyle(.plain)
    }

    private func backHeader(_ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .top) {
            EchoPageHeader(title: title, subtitle: subtitle)
            Button(action: { withAnimation(.easeOut(duration: 0.25)) { settingsPage = .root } }) {
                Label { Text("Settings") } icon: { EchoGlyph(icon: .back, size: 16) }
                    .font(EchoTheme.label(13, weight: 600))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .echoSurface(radius: 100)
            }
            .buttonStyle(.plain)
        }
    }

    private func copyRow(_ title: String, _ value: String, shown: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
                Text(shown).font(EchoTheme.label(15, weight: 600)).foregroundColor(.white).lineLimit(1)
            }
            Spacer()
            EchoIconButton(icon: .copy, size: 36) { UIPasteboard.general.string = value }
        }
        .padding(14)
        .echoSurface()
    }

    @ViewBuilder
    private var settingsContent: some View {
        switch settingsPage {
        case .root:
            EchoPageHeader(title: "Settings", subtitle: "Your account, the launcher and how it looks.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                settingsTile("Account", "Sign-in and your game login", .person, .account)
                settingsTile("Mods", "Optional add-ons, applied the next time you launch", .star, .mods)
                settingsTile("Downloads", "Optional PC-quality shaders, textures and meshes", .download, .downloads)
                settingsTile("Game", "How Echo starts up and behaves in game", .game, .game)
                settingsTile("Appearance", "The launcher's colour theme", .palette, .appearance)
                settingsTile("Diagnostics", "What the launcher set up, and the game's own logs", .stats, .diagnostics)
                settingsTile("Advanced", "Certificates, app list and the LiveContainer settings", .build, .advanced)
            }
        case .account:
            backHeader("Account", "Sign-in and your game login")
            if !account.signedIn {
                EchoSignInPrompt(account: account, text: "Sign in with the Discord account you use for Echo.")
            } else {
                copyRow("Signed in as", account.username, shown: account.username)
                if !account.gameEmail.isEmpty {
                    EchoSectionTitle(text: "Game sign-in")
                    copyRow("Email", account.gameEmail, shown: account.gameEmail)
                    copyRow("Password", account.gamePassword, shown: showPassword ? account.gamePassword : String(repeating: "•", count: 10))
                    Button(showPassword ? "Hide password" : "Show password") {
                        showPassword.toggle()
                    }
                    .buttonStyle(EchoButtonStyle(kind: .ghost))
                    Toggle(isOn: Binding(get: { autoSignIn }, set: { on in
                        autoSignIn = on
                        UserDefaults.standard.set(on, forKey: EchoStore.autoSignInKey)
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sign in to the game automatically").font(EchoTheme.label(14, weight: 600)).foregroundColor(.white)
                            Text("Play passes this sign-in to the game, so its login screen is skipped.").font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
                        }
                    }
                    .tint(EchoTheme.accent)
                }
                Button("Sign out") {
                    account.signOut()
                }
                .buttonStyle(EchoButtonStyle(kind: .danger))
                EchoAccountNotices(account: account)
            }
        case .mods:
            backHeader("Mods", "Optional add-ons, applied the next time you launch")
            EchoPillPicker(options: ["Installed \(mods.count)", "Marketplace"], selection: $modsTab)
            if modsTab == 0 {
                if mods.isEmpty {
                    EchoEmptyState(icon: .star, title: "No mods", text: "Nothing is installed.")
                }
                ForEach(mods) { mod in
                    Toggle(isOn: Binding(get: { mod.enabled }, set: { setMod(mod, enabled: $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mod.title.uppercased()).font(EchoTheme.title(16)).foregroundColor(mod.enabled ? .white : EchoTheme.dim)
                            Text("Applied next launch").font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
                        }
                    }
                    .tint(EchoTheme.accent)
                    .padding(14)
                    .echoSurface()
                }
            } else {
                EchoEmptyState(icon: .builds, title: "Marketplace", text: "Nothing for iOS is published in the Echo mod catalog yet.")
            }
        case .downloads:
            backHeader("Downloads", "Optional content. Install what you want, remove it again at any time")
            ForEach(EchoOptionalContent.allCases) { content in
                let installed = store.optionalInstalled(content)
                // offered as plain paks or as encrypted ones; the server now sends the PC content encrypted only
                let offered = !store.optionalPaks(content).isEmpty || !store.encryptedPaks(content).isEmpty
                let size = store.optionalSize(content)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(content.title.uppercased()).font(EchoTheme.title(16)).foregroundColor(.white)
                        Text(content.detail).font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim).fixedSize(horizontal: false, vertical: true)
                        Text(installed ? (offered ? "Installed" : "Installed with this game build")
                                       : (offered ? (size > 0 ? "Not installed · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))" : "Not installed") : "Not on the Echo server yet"))
                            .font(EchoTheme.label(12, weight: 600))
                            .foregroundColor(installed ? EchoTheme.owned : EchoTheme.dim)
                    }
                    Spacer()
                    if offered {
                        Button(action: {
                            Task {
                                await store.setOptional(content, installed: !installed)
                                // encrypted content goes into the game's data folder, so it is fetched (or removed) now
                                // instead of waiting for the next Play
                                if !store.encryptedPaks(content).isEmpty, let game {
                                    game.ensureContainer()
                                    await store.syncEncryptedPaks(in: gameContainer)
                                    if store.status.hasPrefix("Downloading") {
                                        store.status = "\(content.title) \(installed ? "removed" : "installed")"
                                    }
                                }
                                reloadMods()
                            }
                        }) {
                            Text(installed ? "Uninstall" : "Install")
                                .font(EchoTheme.label(13, weight: 600))
                                .foregroundColor(installed ? .white : EchoTheme.accentInk)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(installed ? Color.white.opacity(0.14) : EchoTheme.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.busy)
                    }
                }
                .padding(14)
                .echoSurface()
            }
            if store.busy {
                ProgressView(value: store.progress).tint(EchoTheme.accent)
            }
            if !store.status.isEmpty {
                Text(store.status).font(EchoTheme.label(13)).foregroundColor(EchoTheme.dim)
            }
            Text("Installed content is switched on and off with the Graphics picker on Home.")
                .font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
        case .game:
            backHeader("Game", "How Echo starts up and behaves in game")
            EchoSectionTitle(text: "Graphics")
            graphicsControls
            Text("Stock uses the game's own iOS shaders and switches off EchoGfx and the PC shader, material and texture paks. Echo switches them back on. Changes take effect the next time the game starts.")
                .font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
            EchoSectionTitle(text: "In game")
            Toggle(isOn: Binding(get: { lockerStyles }, set: { on in
                lockerStyles = on
                store.setClientSetting("LockerStyles", on, in: gameContainer)
            })) {
                Text("EDIT STYLES IN THE LOCKER").font(EchoTheme.caps(14)).foregroundColor(.white)
            }
            .tint(EchoTheme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .echoSurface()
            .onAppear { lockerStyles = store.clientSetting("LockerStyles", in: gameContainer, fallback: true) }
            Text("Adds EDIT STYLE to outfits that have styles, the same way as on PC. With a controller: R2 opens it, the d-pad moves between styles, A saves. Switch it off if the game stops starting or the locker misbehaves.")
                .font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
            Toggle(isOn: Binding(get: { pcMenus }, set: { on in
                pcMenus = on
                store.setClientSetting("PcNativeWrap", on, in: gameContainer)
            })) {
                Text("PC MENUS AND WINTER LOBBY").font(EchoTheme.caps(14)).foregroundColor(.white)
            }
            .tint(EchoTheme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .echoSurface()
            .onAppear { pcMenus = store.clientSetting("PcNativeWrap", in: gameContainer, fallback: true) }
            Text("Lets Echo's PC features hook the game's menus: the settings rows, music packs, the Winter (Christmas) lobby and parts of the lobby, locker and shop. Switch it off if the game stops starting.")
                .font(EchoTheme.label(12)).foregroundColor(EchoTheme.dim)
            EchoSectionTitle(text: "Server")
            TextField("https://", text: $store.manifestAddress)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .font(EchoTheme.label(14))
                .foregroundColor(.white)
                .padding(14)
                .echoSurface()
            Button("Check for updates") {
                Task { await prepareClient(checkServer: true) }
            }
            .buttonStyle(EchoButtonStyle())
            .disabled(store.busy)
            if !store.status.isEmpty {
                Text(store.status).font(EchoTheme.label(13)).foregroundColor(EchoTheme.dim)
            }
        case .appearance:
            backHeader("Appearance", "The launcher's colour theme")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                ForEach(EchoPalette.all, id: \.name) { palette in
                    Button(action: {
                        EchoTheme.palette = palette
                        themeName = palette.name
                    }) {
                        HStack(spacing: 10) {
                            Circle().fill(palette.accent).frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.white, lineWidth: palette.name == EchoTheme.palette.name ? 2 : 0))
                            Text(palette.name).font(EchoTheme.label(14, weight: 600)).foregroundColor(.white)
                            Spacer()
                        }
                        .padding(12)
                        .echoSurface()
                    }
                    .buttonStyle(.plain)
                }
            }
        case .diagnostics:
            backHeader("Diagnostics", "What the launcher set up, and the game's own logs")
            HStack(spacing: 10) {
                Button("Refresh") { loadReport() }
                    .buttonStyle(EchoButtonStyle(kind: .ghost))
                Button("Copy") { UIPasteboard.general.string = report }
                    .buttonStyle(EchoButtonStyle())
            }
            Text(report.isEmpty ? "Nothing yet." : report)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white)
                .textSelection(.enabled)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .echoSurface()
                .onAppear { loadReport() }
        case .advanced:
            backHeader("Advanced", "Certificates, app list and the LiveContainer settings")
            advancedButton("App list", "Install, sign and manage builds", .apps)
            advancedButton("Tweaks", "Files loaded into the game", .tweaks)
            advancedButton("LiveContainer settings", "Signing certificate, JIT and storage", .settings)
        }
    }

    private func advancedButton(_ title: String, _ subtitle: String, _ tab: LCTabIdentifier) -> some View {
        Button(action: { sharedModel.selectedTab = tab }) {
            actionRow(.build, title, subtitle)
        }
        .buttonStyle(.plain)
    }

    // MARK: actions

    /// Puts the client libraries in place for the installed game and signs the game again when one was added.
    private func prepareClient(checkServer: Bool) async {
        let bundle = game?.appInfo.bundlePath().map { URL(fileURLWithPath: $0) }
        if store.gameBundle != bundle {
            store.gameBundle = bundle
        }
        // EchoGfx and EchoIOS find the game by asking for image 0. Without this LiveContainer setting image 0 is
        // the launcher itself, the hooks attach to nothing and the PC-shader renderer draws wrongly.
        if let game, !game.uiHideLiveContainer {
            game.uiHideLiveContainer = true
        }
        // The game needs no JIT: nothing in it or in EchoIOS writes code, and LiveContainer signs it. Below iOS 26
        // a fresh install still starts it through StikDebug once (JIT switched on, StikDebug the enabler unless one
        // was chosen), which skips signing. iOS 26 only gives JIT to apps with their own StikDebug script, so a game
        // marked "Launch with JIT" there waits for JIT forever: it is switched off once, and never switched on.
        if #available(iOS 26, *) {
            if let game, !UserDefaults.standard.bool(forKey: EchoStore.jitOffForIOS26Key) {
                UserDefaults.standard.set(true, forKey: EchoStore.jitOffForIOS26Key)
                UserDefaults.standard.set(true, forKey: EchoStore.jitDefaultsKey)
                if game.uiIsJITNeeded {
                    game.uiIsJITNeeded = false
                }
            }
        } else if let game, !UserDefaults.standard.bool(forKey: EchoStore.jitDefaultsKey) {
            UserDefaults.standard.set(true, forKey: EchoStore.jitDefaultsKey)
            if LCUtils.appGroupUserDefault.object(forKey: "LCJITEnablerType") == nil {
                LCUtils.appGroupUserDefault.set(JITEnablerType.StikJIT.rawValue, forKey: "LCJITEnablerType")
            }
            if !game.uiIsJITNeeded {
                game.uiIsJITNeeded = true
            }
        }
        var changedGame = store.installEmbedded()
        if checkServer {
            if await store.refresh() { changedGame = true }
        }
        reloadMods()
        // the launcher is open, so no launch is under way: the sign-in is taken off the game's command line
        store.setLaunchSignIn(email: nil, password: nil)
        if changedGame, let game {
            do {
                try await game.forceResign()
            } catch {
                launchError = error.localizedDescription
            }
        }
    }

    private func play() async {
        guard let game else { return }
        launchError = ""
        // iOS 26 starts the game only once LiveContainer can sign it, which needs the signing certificate imported
        if #available(iOS 26, *), LCUtils.certificateData() == nil {
            launchError = "iOS 26 needs LiveContainer's signing certificate before the game can start. Open LiveContainer's own Settings and tap \"Import Certificate from SideStore\" (or \"Import Certificate\"), then press Play again."
            return
        }
        music.stop()
        // every launch asks the server for new libraries and paks first; a failed check never blocks the game
        await prepareClient(checkServer: true)
        // the game's data folder is made now on a fresh install, so the encrypted paks and the client settings
        // are in place for the very first start instead of the second
        await syncGamePaks()
        store.ensureClientSetting("PcNativeWrap", true, in: gameContainer)
        // the game signs in by itself with the account's game sign-in; fetched now if the page has not loaded it yet
        if account.signedIn, account.gameEmail.isEmpty, store.autoSignIn {
            await account.refreshProfile()
        }
        store.setLaunchSignIn(email: account.signedIn ? account.gameEmail : nil, password: account.signedIn ? account.gamePassword : nil)
        if account.signedIn {
            await store.writePakKeySession(in: gameContainer, email: account.gameEmail, password: account.gamePassword)
        }
        // A JIT launch is carried out by the app list screen, which only exists once it has been shown.
        // Without it LiveContainer's launch call returns without doing anything.
        if game.appInfo.isJITNeeded, game.delegate == nil {
            sharedModel.selectedTab = .apps
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        do {
            try await game.runApp()
        } catch {
            store.setLaunchSignIn(email: nil, password: nil)
            launchError = error.localizedDescription
            return
        }
        // a successful launch replaces this screen; still being here means nothing started
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        launchError = "The game did not start. Open Settings, Advanced, App list and start it there once, then try again."
    }

    /// Downloads the encrypted paks the game needs (and any optional content the player installed) into the game's
    /// data folder. Runs as soon as the launcher opens and again once the game is installed, so Play does not have
    /// to wait for them; Play runs it once more to pick up anything the server added since. The data folder is
    /// made here on a fresh install so the paks are in place for the very first start.
    private func syncGamePaks() async {
        guard let game else { return }
        game.ensureContainer()
        await store.syncEncryptedPaks(in: gameContainer)
    }

    /// The game's data folder, once the game has run.
    private var gameContainer: URL? {
        guard let folder = game?.uiDefaultDataFolder, !folder.isEmpty else { return nil }
        var container: URL?
        for root in [LCPath.dataPath, LCPath.lcGroupDataPath] {
            let candidate = root.appendingPathComponent(folder)
            if FileManager.default.fileExists(atPath: candidate.path) { container = candidate }
        }
        return container
    }

    private func loadReport() {
        report = store.diagnostics(hideLiveContainer: game?.uiHideLiveContainer ?? false, container: gameContainer)
    }

    private func reloadMods() {
        mods = EchoMod.installed(in: LCPath.tweakPath)
    }

    private func setMod(_ mod: EchoMod, enabled: Bool) {
        do {
            try mod.setEnabled(enabled, in: LCPath.tweakPath)
        } catch {
            store.status = error.localizedDescription
        }
        reloadMods()
    }
}

struct EchoMod: Identifiable {
    var fileName: String
    var enabled: Bool
    var id: String { fileName }

    var title: String {
        fileName.replacingOccurrences(of: ".dylib", with: "")
    }

    static func installed(in folder: URL) -> [EchoMod] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var found: [EchoMod] = []
        for name in names.sorted() {
            if name.hasSuffix(".dylib.disabled") {
                found.append(EchoMod(fileName: String(name.dropLast(".disabled".count)), enabled: false))
            } else if name.hasSuffix(".dylib"), name != "TweakLoader.dylib" {
                found.append(EchoMod(fileName: name, enabled: true))
            }
        }
        return found
    }

    func setEnabled(_ value: Bool, in folder: URL) throws {
        let on = folder.appendingPathComponent(fileName)
        let off = folder.appendingPathComponent(fileName + ".disabled")
        let fm = FileManager.default
        if value, fm.fileExists(atPath: off.path), !fm.fileExists(atPath: on.path) {
            try fm.moveItem(at: off, to: on)
        } else if !value, fm.fileExists(atPath: on.path) {
            if fm.fileExists(atPath: off.path) {
                try fm.removeItem(at: off)
            }
            try fm.moveItem(at: on, to: off)
        }
    }
}


/// The download bar, as on the PC launcher: what is downloading and its percentage on top, the bar, then the
/// size so far against the whole download and the speed. Shown at the bottom of the page while a download runs.
struct EchoTransferBar: View {
    var transfer: EchoTransfer

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private var sizeText: String {
        let size = transfer.total > 0 ? "\(Self.bytes(transfer.received)) / \(Self.bytes(transfer.total))" : Self.bytes(transfer.received)
        return transfer.bytesPerSecond > 0 ? "\(size) · \(Self.bytes(Int64(transfer.bytesPerSecond)))/s" : size
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(transfer.title).font(EchoTheme.label(14, weight: 600)).foregroundColor(.white).lineLimit(1)
                Spacer(minLength: 0)
                Text(transfer.fraction.map { "\(Int(($0 * 100).rounded(.down)))%" } ?? "Downloading…")
                    .font(EchoTheme.label(12, weight: 600)).foregroundColor(EchoTheme.accent)
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(EchoTheme.accent)
                        .frame(width: proxy.size.width * (transfer.fraction ?? 0))
                        .animation(.easeOut(duration: 0.3), value: transfer.received)
                }
            }
            .frame(height: 5)
            Text(sizeText).monospacedDigit().font(EchoTheme.label(11)).foregroundColor(EchoTheme.dim).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 420)
        .echoSurface(radius: EchoTheme.radiusLarge)
    }
}
