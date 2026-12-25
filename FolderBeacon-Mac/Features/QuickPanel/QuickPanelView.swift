import SwiftUI

struct QuickPanelView: View {
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject var state: AppState
    @ObservedObject var projects: ProjectFolderStore
    @ObservedObject var display: PanelDisplaySettings
    var movePanel: (CGSize) -> Void
    @AppStorage("PathPilot.showFinderWindows") private var showFinderWindows = true
    @AppStorage("PathPilot.showRecentFolders") private var showRecentFolders = true
    @State private var query = ""
    @State private var selectedResultID: String?
    @State private var keyboardScrollTarget: String?
    // Keep rows under the pointer stable while navigation updates recent history.
    @State private var sessionRecentFolders: [RecentFolder]
    @State private var displayedSessionGeneration = 0
    @FocusState private var searchFocused: Bool
    @StateObject private var searchModel: QuickPanelSearchModel

    init(state: AppState, projects: ProjectFolderStore, display: PanelDisplaySettings, movePanel: @escaping (CGSize) -> Void) {
        self.state = state
        self.projects = projects
        self.display = display
        self.movePanel = movePanel
        _sessionRecentFolders = State(initialValue: state.recentStore.entries)
        let model = QuickPanelSearchModel(service: state.folderSearch)
        model.onResponse = { response in state.recordSearchResponse(response) }
        _searchModel = StateObject(wrappedValue: model)
    }

    private struct FolderResult: Identifiable, Hashable {
        let id: String; let name: String; let url: URL; let kind: Kind
        enum Kind: String { case path, current, finder, favorite, recent, localIndex = "local_index" }
    }

    private var searchableResults: [FolderResult] {
        var result: [FolderResult] = []
        func append(_ name: String, _ url: URL, _ kind: FolderResult.Kind) {
            guard !result.contains(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) else { return }
            result.append(FolderResult(id: "\(kind)-\(url.path)", name: name, url: url, kind: kind))
        }
        if let first = state.finderFolders.first { append(first.windowName, first.url, .current) }
        if showFinderWindows { state.finderFolders.forEach { append($0.windowName, $0.url, .finder) } }
        projects.folders.forEach { append($0.name, $0.url, .favorite) }
        if showRecentFolders { sessionRecentFolders.prefix(5).forEach { append($0.displayName, URL(fileURLWithPath: $0.path), .recent) } }
        return result
    }

    private var defaultResults: [FolderResult] {
        // Keep keyboard navigation in the same order as contextBrowser's sections.
        let items = searchableResults
        return items.filter { $0.kind == .current || $0.kind == .finder }
            + items.filter { $0.kind == .recent }
            + items.filter { $0.kind == .favorite }
    }

    private var results: [FolderResult] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return defaultResults }
        return searchModel.response.results.prefix(50).map { result in
            let kind: FolderResult.Kind
            if result.sources.contains(.directPath) { kind = .path }
            else if result.sources.contains(.favorite) { kind = .favorite }
            else if result.sources.contains(.recent) { kind = .recent }
            else if result.sources.contains(.finder) { kind = .finder }
            else { kind = .localIndex }
            return FolderResult(id: result.id, name: result.name, url: result.url, kind: kind)
        }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
        VStack(spacing: 0) {
            Color.clear.frame(height: 6)
            .contentShape(Rectangle())
            .gesture(DragGesture()
                .onChanged { movePanel($0.translation) }
                .onEnded { _ in state.finishQuickPanelDrag() })

            HStack(spacing: 8) {
                QuickPanelSearchIcon()
                TextField(L10n.string("Search folders or paths…"), text: $query)
                    .textFieldStyle(.plain).focused($searchFocused)
                    .font(.system(size: 15, weight: .medium))
                    .onSubmit { openSelection() }
                    // TextField normally consumes arrow keys to move its text
                    // cursor. FolderBeacon uses them to navigate its result list.
                    .onKeyPress(.upArrow) { moveSelection(.up); return .handled }
                    .onKeyPress(.downArrow) { moveSelection(.down); return .handled }
                    .onKeyPress(.escape) { state.dismissQuickPanel(); return .handled }
                if state.isFileDialogActive {
                    Button { state.shrinkQuickPanel() } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(L10n.string("Shrink to Search Bar"))
                    .accessibilityLabel(L10n.string("Shrink to Search Bar"))
                }
                Menu {
                    Toggle(L10n.string("Compact Mode"), isOn: $display.compactMode)
                    Divider()
                    if let app = state.currentException {
                        Button(L10n.format("Stop showing automatically in %@", app.name)) { state.excludeCurrentApplication() }
                    }
                    Button(L10n.string("Manage App Exceptions…")) { state.openAutoShowSettings() }
                } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L10n.string("Auto Show Options"))
            }
            .quickPanelSearchField()
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { searchFocused = true })

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            ScrollView {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    contextBrowser
                } else if searchModel.isSearching && results.isEmpty {
                    ProgressView(L10n.string("Searching folders…")).controlSize(.small).padding(.top, 24)
                } else if results.isEmpty {
                    ContentUnavailableView(searchModel.response.configuredRootCount == 0 ? L10n.string("Add a search folder to find folders inside it.") : L10n.format("No folders found for %@", query), systemImage: "magnifyingglass", description: Text(L10n.string("Try another folder name or path.")))
                        .padding(.top, 8)
                } else {
                    VStack(spacing: 0) {
                        resultRows(results)
                        if searchModel.response.isIndexing { Text(L10n.string("Building folder index…")) .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6) }
                    }
                }
            }
            .id(state.quickPanelSessionGeneration)
        }
        .onChange(of: keyboardScrollTarget) { _, id in
            guard let id else { return }
            // Only keyboard navigation should scroll; reveal with minimum movement.
            scrollProxy.scrollTo(id)
        }
        .onChange(of: resultIDs) { _, ids in
            if let selectedResultID, ids.contains(selectedResultID) { return }
            selectedResultID = ids.first
        }
        }
        .frame(width: QuickPanelLayout.fullSize.width, height: QuickPanelLayout.fullSize.height)
        .quickPanelBackground()
        .preferredColorScheme(.dark)
        .onAppear {
            if displayedSessionGeneration != state.quickPanelSessionGeneration { resetForNewSession() }
            else { selectedResultID = results.first?.id }
            searchFocused = state.quickPanelShouldFocusSearch
        }
        .onChange(of: state.quickPanelSearchFocusGeneration) { _, _ in
            searchFocused = state.quickPanelShouldFocusSearch
        }
        .onChange(of: state.quickPanelSessionGeneration) { _, _ in
            resetForNewSession()
        }
        .onChange(of: query) { _, value in
            keyboardScrollTarget = nil
            let isEmpty = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            state.recordSearchUsage(isEmpty: isEmpty)
            selectedResultID = isEmpty ? defaultResults.first?.id : nil
            searchModel.search(value, context: searchContext)
        }
        .onDisappear { searchModel.cancel() }
        .onMoveCommand { direction in moveSelection(direction) }
        .onExitCommand { state.dismissQuickPanel() }
    }

    private var searchContext: FolderSearchContext {
        FolderSearchContext(
            finderFolders: state.finderFolders.map { ($0.windowName, $0.url) },
            favorites: projects.folders.map { ($0.name, $0.url) },
            recent: sessionRecentFolders.map { ($0.displayName, URL(fileURLWithPath: $0.path), $0.lastUsedAt) }
        )
    }

    private var resultIDs: [String] { results.map(\.id) }

    private func resetForNewSession() {
        displayedSessionGeneration = state.quickPanelSessionGeneration
        keyboardScrollTarget = nil
        sessionRecentFolders = state.recentStore.entries
        searchModel.reset()
        query = ""
        selectedResultID = defaultResults.first?.id
    }

    @ViewBuilder private var contextBrowser: some View {
        if defaultResults.isEmpty {
            ContentUnavailableView(L10n.string("No folders yet"), systemImage: "folder", description: Text(L10n.string("Start typing to find a folder, or add frequently used folders to Favorites.")))
                .padding(.top, 8)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                section(L10n.string("Finder Windows"), rows: defaultResults.filter { $0.kind == .current || $0.kind == .finder })
                section(L10n.string("Recent"), rows: defaultResults.filter { $0.kind == .recent })
                section(L10n.string("Favorites"), rows: defaultResults.filter { $0.kind == .favorite })
            }.padding(.bottom, 4)
        }
    }

    @ViewBuilder private func section(_ title: String, rows: [FolderResult]) -> some View {
        if !rows.isEmpty {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
            resultRows(rows)
        }
    }

    private func resultRows(_ rows: [FolderResult]) -> some View {
        ForEach(rows) { row in
            QuickPanelFolderRow(name: row.name, path: row.url.path, isFavorite: row.kind == .favorite, isSelected: row.id == selectedResultID,
                onSelect: { keyboardScrollTarget = nil; selectedResultID = row.id; searchFocused = true },
                onOpen: { selectedResultID = row.id; open(row, via: "click") })
            .padding(.horizontal, 8).id(row.id).help(row.url.path)
            .contextMenu { Button(L10n.string("Open in Finder")) { state.capturePanelEvent(.openInFinder); NSWorkspace.shared.open(row.url) }; Button(L10n.string("Copy Path")) { state.capturePanelEvent(.copyPath); NSPasteboard.general.clearContents(); NSPasteboard.general.setString(row.url.path, forType: .string) } }
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let visibleResults = results
        guard !visibleResults.isEmpty else { return }
        let currentIndex = selectedResultID.flatMap { id in visibleResults.firstIndex(where: { $0.id == id }) }
        switch direction {
        case .up: selectedResultID = visibleResults[max(0, (currentIndex ?? 0) - 1)].id
        case .down: selectedResultID = visibleResults[min(visibleResults.count - 1, (currentIndex ?? -1) + 1)].id
        default: return
        }
        keyboardScrollTarget = selectedResultID
    }
    private func openSelection() { guard let selectedResultID, let row = results.first(where: { $0.id == selectedResultID }) else { return }; open(row, via: "enter") }
    private func open(_ row: FolderResult, via: String) { state.navigateFromQuickPanel(to: row.url, resultKind: row.kind.rawValue, via: via) }

    private func searchScore(_ result: FolderResult, query: String) -> Int {
        let name = result.name.lowercased()
        var score: Int
        if name == query { score = 1_000 }
        else if name.hasPrefix(query) { score = 700 }
        else { score = 400 }

        switch result.kind {
        case .path: score += 2_000
        case .favorite: score += 100
        case .recent: score += 70
        case .current: score += 90
        case .finder: score += 80
        case .localIndex: break
        }
        return score
    }

    private func directPathResult(_ value: String) -> FolderResult? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") else { return nil }
        let expanded = NSString(string: trimmed).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        return FolderResult(id: "path-\(url.path)", name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent, url: url, kind: .path)
    }
}

struct QuickPanelFolderRow: View {
    let name: String
    let path: String
    let isFavorite: Bool
    let isSelected: Bool
    var onSelect: () -> Void = {}
    var onOpen: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isFavorite ? "star.fill" : "folder.fill").foregroundStyle(isFavorite ? .yellow : .accentColor).frame(width: 18)
            Text(name).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Text(NSString(string: path).abbreviatingWithTildeInPath)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .frame(minWidth: 120, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle())
        .background(isSelected ? Color.accentColor.opacity(0.32) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onTapGesture(count: 2, perform: onOpen)
        // Simultaneous, so selection does not wait for a possible second click.
        .simultaneousGesture(TapGesture().onEnded(onSelect))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onOpen)
    }
}

// The compact row and the full panel share these so the search field does not move or restyle when opening.
struct QuickPanelSearchIcon: View {
    var body: some View { Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 15, weight: .medium)) }
}

extension View {
    func quickPanelSearchField() -> some View {
        padding(.horizontal, 13).padding(.vertical, 7)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .padding(.horizontal, 12)
    }

    func quickPanelBackground() -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
