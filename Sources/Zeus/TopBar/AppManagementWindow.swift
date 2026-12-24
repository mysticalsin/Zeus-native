import AppKit
import SwiftUI
import ZeusCore

/// Dedicated 6-tab native macOS window for the on-demand App Management Suite (#57-#62):
/// Updates, Cleaner, Messaging Downloads, App Uninstaller (with pre-Trash leftover sheet),
/// Full Homebrew Manager, and searchable TCP/UDP Port Manager.
struct AppManagementWindowView: View {
    @Bindable var controller: MaintenanceController

    @State private var selectedCleanerPaths: Set<String> = []
    @State private var cleanerCategoryFilter: MaintenanceModels.CleanerCategory?
    @State private var selectedMessagingPaths: Set<String> = []
    @State private var messagingAppFilter: String = "All"
    @State private var messagingQuery: String = ""
    @State private var appSearchQuery: String = ""
    @State private var selectedUninstallLeftovers: Set<String> = []
    @State private var brewSearchQuery: String = ""
    @State private var brewShowInstalled = false
    @State private var portSearchQuery: String = ""
    @State private var portProtocolFilter: MaintenanceModels.PortProtocol?
    @State private var processSearchQuery: String = ""
    @State private var processSort: MaintenanceModels.ProcessSort = .cpu

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            Group {
                switch controller.activeTab {
                case .updates: updatesTab
                case .cleaner: cleanerTab
                case .messages: messagesTab
                case .uninstaller: uninstallerTab
                case .homebrew: homebrewTab
                case .ports: portsTab
                case .processes: processesTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let message = controller.busyMessage ?? controller.lastStatus {
                Divider()
                HStack(spacing: 8) {
                    if controller.busyMessage != nil {
                        ProgressView().controlSize(.small)
                    }
                    Text(message)
                        .font(TopBarStyle.label(11))
                        .foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .background(Color(hex: 0x11131A))
        .preferredColorScheme(.dark)
        .onChange(of: controller.pendingUninstallLeftovers) { _, items in
            selectedUninstallLeftovers = Set(items.map(\.path))
        }
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(Array(MaintenanceController.Tab.allCases.enumerated()), id: \.element.id) { idx, tab in
                let isSelected = controller.activeTab == tab
                Button { controller.activeTab = tab } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.rawValue)
                            .font(TopBarStyle.label(11, .medium))
                    }
                    .foregroundStyle(isSelected ? Theme.accent : Theme.cloudSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Theme.accent.opacity(0.18) : Color.white.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                .accessibilityLabel(tab.rawValue)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: #57 Unified App Updates

    private var updatesTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Check All Updates") { controller.checkInstalledAppUpdates() }
                    .buttonStyle(GSButtonStyle())
                if controller.appUpdates.contains(where: { $0.source == .homebrew || $0.source == .macAppStore }) {
                    Button("Update All") { controller.updateAllManagedApps() }
                        .buttonStyle(GSButtonStyle(prominent: true))
                }
                Spacer()
                Text("\(controller.appUpdates.count) available")
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudQuiet)
            }
            .padding(12)
            Divider()
            if controller.appUpdates.isEmpty {
                emptyState(symbol: "arrow.down.circle", title: "No updates loaded")
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(controller.appUpdates) { notice in
                            HStack(spacing: 10) {
                                Text(notice.source.rawValue)
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.accent.opacity(0.15)))
                                Text(notice.appName)
                                    .font(TopBarStyle.label(12, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(notice.installedVersion) → \(notice.latestVersion)")
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                Button(notice.source == .sparkle || notice.source == .githubRelease ? "Download" : "Update") {
                                    controller.runSingleUpdate(notice)
                                }
                                .buttonStyle(GSButtonStyle())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: #58 Cleaner

    private var filteredCleaner: [MaintenanceModels.CleanerCandidate] {
        controller.cleanerCandidates.filter { item in
            cleanerCategoryFilter == nil || item.category == cleanerCategoryFilter
        }
    }

    private var cleanerTab: some View {
        let items = filteredCleaner
        let visibleSet = Set(items.map(\.path))
        let visibleSelected = selectedCleanerPaths.intersection(visibleSet)
        let selectedBytes = items
            .filter { visibleSelected.contains($0.path) }
            .reduce(UInt64(0)) { $0 + $1.bytes }
        let selectable = CleanerSafetyPolicy.selectableByAll(items)
        let allVisibleSelected = !selectable.isEmpty && selectable.isSubset(of: visibleSelected)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("Category", selection: $cleanerCategoryFilter) {
                    Text("All").tag(MaintenanceModels.CleanerCategory?.none)
                    ForEach(MaintenanceModels.CleanerCategory.allCases) { cat in
                        Text(cat.title).tag(MaintenanceModels.CleanerCategory?.some(cat))
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                Picker("Age", selection: $controller.cleanerMinAgeDays) {
                    Text("All ages").tag(0)
                    Text("7+ days").tag(7)
                    Text("30+ days").tag(30)
                    Text("90+ days").tag(90)
                }
                .labelsHidden()
                .frame(width: 105)

                Button("Scan") {
                    selectedCleanerPaths.removeAll()
                    controller.scanCleanerCandidates(minAgeDays: controller.cleanerMinAgeDays)
                }
                .buttonStyle(GSButtonStyle())

                Spacer()

                if !items.isEmpty {
                    Button(allVisibleSelected ? "Deselect All" : "Select All") {
                        if allVisibleSelected {
                            selectedCleanerPaths.subtract(visibleSet)
                        } else {
                            selectedCleanerPaths.formUnion(selectable)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }

                Button("Move to Trash (\(MaintenanceModels.formatByteCount(selectedBytes)))") {
                    let toTrash = visibleSelected
                    selectedCleanerPaths.subtract(toTrash)
                    controller.trashCleanerPaths(toTrash)
                }
                .buttonStyle(GSButtonStyle(destructive: true))
                .disabled(visibleSelected.isEmpty)
            }
            .padding(12)
            Divider()
            if items.isEmpty {
                if !controller.cleanerCandidates.isEmpty {
                    emptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "No items match this category",
                        actionTitle: "Reset filters"
                    ) {
                        cleanerCategoryFilter = nil
                    }
                } else {
                    emptyState(symbol: "sparkles", title: "No cleaner items scanned")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(items) { item in
                            let checked = selectedCleanerPaths.contains(item.path)
                            HStack(spacing: 10) {
                                Button {
                                    if checked { selectedCleanerPaths.remove(item.path) }
                                    else { selectedCleanerPaths.insert(item.path) }
                                } label: {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(checked ? Theme.accent : Theme.cloudQuiet)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Select \(item.name)")
                                .accessibilityValue(checked ? "Selected" : "Unselected")

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(TopBarStyle.label(11.5, .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    Text("\(item.category.title)  \(item.ageDays)d")
                                        .font(TopBarStyle.label(9.5).monospacedDigit())
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                                Spacer()
                                Text(MaintenanceModels.formatByteCount(item.bytes))
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                Button { controller.revealInFinder(path: item.path) } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Reveal \(item.name) in Finder")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: #59 Messaging Downloads

    private var filteredMessaging: [MaintenanceModels.MessagingDownloadItem] {
        MaintenanceModels.filterMessagingDownloads(
            controller.messagingDownloads,
            appFilter: messagingAppFilter,
            query: messagingQuery
        )
    }

    private var messagesTab: some View {
        let items = filteredMessaging
        let visibleSet = Set(items.map(\.path))
        let visibleSelected = selectedMessagingPaths.intersection(visibleSet)
        let selectedBytes = items
            .filter { visibleSelected.contains($0.path) }
            .reduce(UInt64(0)) { $0 + $1.bytes }
        let allVisibleSelected = !items.isEmpty && visibleSelected.count == items.count
        let hasActiveFilters = messagingAppFilter != "All" || !messagingQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Picker("App", selection: $messagingAppFilter) {
                        ForEach(["All", "Messages", "WhatsApp", "Telegram", "Slack", "Discord"], id: \.self) { app in
                            Text(app).tag(app)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 115)

                    Picker("Age", selection: $controller.messagingMinAgeDays) {
                        Text("All ages").tag(0)
                        Text("7+ days").tag(7)
                        Text("30+ days").tag(30)
                        Text("90+ days").tag(90)
                    }
                    .labelsHidden()
                    .frame(width: 95)

                    Picker("Min size", selection: $controller.messagingMinMegabytes) {
                        Text("Any size").tag(0)
                        Text("1+ MB").tag(1)
                        Text("10+ MB").tag(10)
                        Text("50+ MB").tag(50)
                    }
                    .labelsHidden()
                    .frame(width: 95)

                    TextField("Filter", text: $messagingQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 110, maxWidth: 200)

                    Spacer()

                    Button("Scan") {
                        selectedMessagingPaths.removeAll()
                        controller.scanMessagingDownloads(
                            minAgeDays: controller.messagingMinAgeDays,
                            minMegabytes: controller.messagingMinMegabytes
                        )
                    }
                    .buttonStyle(GSButtonStyle())
                }

                HStack(spacing: 8) {
                    Text("\(items.count) attachment\(items.count == 1 ? "" : "s")")
                        .font(TopBarStyle.label(11).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                    Spacer()
                    if !items.isEmpty {
                        Button(allVisibleSelected ? "Deselect All" : "Select All") {
                            if allVisibleSelected {
                                selectedMessagingPaths.subtract(visibleSet)
                            } else {
                                selectedMessagingPaths.formUnion(visibleSet)
                            }
                        }
                        .buttonStyle(GSButtonStyle())
                    }
                    Button("Move to Trash (\(MaintenanceModels.formatByteCount(selectedBytes)))") {
                        let toTrash = visibleSelected
                        selectedMessagingPaths.subtract(toTrash)
                        controller.trashMessagingPaths(toTrash)
                    }
                    .buttonStyle(GSButtonStyle(destructive: true))
                    .disabled(visibleSelected.isEmpty)
                }
            }
            .padding(12)
            Divider()
            if items.isEmpty {
                if !controller.messagingDownloads.isEmpty && hasActiveFilters {
                    emptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "No attachments match your filters",
                        actionTitle: "Reset filters"
                    ) {
                        messagingAppFilter = "All"
                        messagingQuery = ""
                    }
                } else {
                    emptyState(symbol: "message", title: "No messaging downloads scanned")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(items) { item in
                            let checked = selectedMessagingPaths.contains(item.path)
                            HStack(spacing: 10) {
                                Button {
                                    if checked { selectedMessagingPaths.remove(item.path) }
                                    else { selectedMessagingPaths.insert(item.path) }
                                } label: {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(checked ? Theme.accent : Theme.cloudQuiet)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Select \(item.name)")
                                .accessibilityValue(checked ? "Selected" : "Unselected")

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(TopBarStyle.label(11.5, .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    Text("\(item.app)  \(item.ageDays)d")
                                        .font(TopBarStyle.label(9.5).monospacedDigit())
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                                Spacer()
                                Text(MaintenanceModels.formatByteCount(item.bytes))
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                Button { controller.revealInFinder(path: item.path) } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Reveal \(item.name) in Finder")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: #60 App Uninstaller

    private var filteredApps: [MaintenanceModels.InstalledAppSummary] {
        let q = appSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return controller.installedApps }
        return controller.installedApps.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }
    }

    private var uninstallerTab: some View {
        VStack(spacing: 0) {
            if let target = controller.pendingUninstallApp {
                uninstallPreviewPanel(app: target)
            } else {
                HStack(spacing: 8) {
                    TextField("Search apps", text: $appSearchQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                    Button("Scan Installed Apps") { controller.refreshInstalledApps() }
                        .buttonStyle(GSButtonStyle())
                    Spacer()
                    Text("\(filteredApps.count) apps")
                        .font(TopBarStyle.label(11).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                }
                .padding(12)
                Divider()
                if filteredApps.isEmpty {
                    if !controller.installedApps.isEmpty {
                        emptyState(
                            symbol: "magnifyingglass",
                            title: "No apps match \"\(appSearchQuery)\"",
                            actionTitle: "Reset search"
                        ) {
                            appSearchQuery = ""
                        }
                    } else {
                        emptyState(symbol: "trash", title: "Scan to browse installed apps")
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(filteredApps) { app in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(app.name)
                                            .font(TopBarStyle.label(12, .medium))
                                            .foregroundStyle(Theme.cloudPrimary)
                                        Text("\(app.bundleID)  v\(app.version)")
                                            .font(TopBarStyle.label(9.5).monospacedDigit())
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(MaintenanceModels.formatByteCount(app.sizeBytes))
                                        .font(TopBarStyle.label(11).monospacedDigit())
                                        .foregroundStyle(Theme.cloudSecondary)
                                    Button("Inspect Leftovers") {
                                        controller.prepareUninstall(app: app)
                                    }
                                    .buttonStyle(GSButtonStyle())
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                            }
                        }
                        .padding(12)
                    }
                }
            }
        }
    }

    private func uninstallPreviewPanel(app: MaintenanceModels.InstalledAppSummary) -> some View {
        let leftoverBytes = controller.pendingUninstallLeftovers
            .filter { selectedUninstallLeftovers.contains($0.path) }
            .reduce(UInt64(0)) { $0 + $1.bytes }
        let totalReclaimed = app.sizeBytes + leftoverBytes
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Back") { controller.clearPendingUninstall() }
                    .buttonStyle(GSButtonStyle())
                    .keyboardShortcut(.cancelAction)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name)
                        .font(TopBarStyle.label(13, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Text("\(app.path)  (\(MaintenanceModels.formatByteCount(app.sizeBytes)))")
                        .font(TopBarStyle.label(10).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                }
                Spacer()
                Button("Move to Trash (\(MaintenanceModels.formatByteCount(totalReclaimed)))") {
                    controller.confirmUninstallToTrash(app: app, selectedLeftoverPaths: selectedUninstallLeftovers)
                }
                .buttonStyle(GSButtonStyle(destructive: true))
            }
            .padding(12)
            Divider()
            if controller.pendingUninstallLeftovers.isEmpty {
                emptyState(symbol: "checkmark.circle", title: "No ~/Library leftovers found")
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(controller.pendingUninstallLeftovers) { item in
                            let checked = selectedUninstallLeftovers.contains(item.path)
                            HStack(spacing: 10) {
                                Button {
                                    if checked { selectedUninstallLeftovers.remove(item.path) }
                                    else { selectedUninstallLeftovers.insert(item.path) }
                                } label: {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(checked ? Theme.accent : Theme.cloudQuiet)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Select \(item.name)")
                                .accessibilityValue(checked ? "Selected" : "Unselected")

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(TopBarStyle.label(11.5, .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                    Text("\(item.bucket)  \(item.path)")
                                        .font(TopBarStyle.label(9.5))
                                        .foregroundStyle(Theme.cloudQuiet)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(MaintenanceModels.formatByteCount(item.bytes))
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
        .onExitCommand { controller.clearPendingUninstall() }
    }

    // MARK: #61 Full Homebrew Manager

    private var homebrewTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search formulae & casks", text: $brewSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit { controller.searchBrew(query: brewSearchQuery) }
                Button("Search") { controller.searchBrew(query: brewSearchQuery) }
                    .buttonStyle(GSButtonStyle())
                Button("Outdated") {
                    brewShowInstalled = false
                    controller.checkHomebrew()
                }
                .buttonStyle(GSButtonStyle(prominent: !brewShowInstalled))
                .accessibilityAddTraits(!brewShowInstalled ? [.isSelected] : [])
                Button("Installed") {
                    brewShowInstalled = true
                    controller.loadInstalledBrew()
                }
                .buttonStyle(GSButtonStyle(prominent: brewShowInstalled))
                .accessibilityAddTraits(brewShowInstalled ? [.isSelected] : [])
                if !controller.brewOutdated.isEmpty {
                    Button("Upgrade All") { controller.upgradeAllBrew() }
                        .buttonStyle(GSButtonStyle())
                }
                Spacer()
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVStack(spacing: 6) {
                    if !controller.brewSearchResults.isEmpty {
                        sectionTitle("Search Results")
                        ForEach(controller.brewSearchResults) { pkg in
                            HStack {
                                Text(pkg.kind == .cask ? "Cask" : "Formula")
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 52, alignment: .leading)
                                Text(pkg.name)
                                    .font(TopBarStyle.label(12, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                Spacer()
                                Button("Install") { controller.installBrewPackage(name: pkg.name, kind: pkg.kind) }
                                    .buttonStyle(GSButtonStyle())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }

                    if brewShowInstalled {
                        sectionTitle("Installed (\(controller.brewInstalled.count))")
                        ForEach(controller.brewInstalled) { pkg in
                            HStack {
                                Text(pkg.kind == .cask ? "Cask" : "Formula")
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(Theme.cloudQuiet)
                                    .frame(width: 52, alignment: .leading)
                                Text(pkg.name)
                                    .font(TopBarStyle.label(12, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                Spacer()
                                Text(pkg.version)
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                Button("Uninstall") { controller.uninstallBrewPackage(name: pkg.name, kind: pkg.kind) }
                                    .buttonStyle(GSButtonStyle(destructive: true))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    } else if !controller.brewOutdated.isEmpty {
                        sectionTitle("Outdated (\(controller.brewOutdated.count))")
                        ForEach(controller.brewOutdated) { pkg in
                            HStack {
                                Text(pkg.name)
                                    .font(TopBarStyle.label(12, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                Spacer()
                                Text("\(pkg.installedVersion) → \(pkg.currentVersion)")
                                    .font(TopBarStyle.label(11).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                Button("Upgrade") { controller.upgradeBrewItem(pkg) }
                                    .buttonStyle(GSButtonStyle())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    } else if controller.brewSearchResults.isEmpty {
                        emptyState(symbol: "shippingbox", title: "Search or check Homebrew packages")
                    }
                }
                .padding(12)
            }
        }
    }

    // MARK: #62 Port Manager (TCP + UDP, Full Searchable List, Stop + Force Kill)

    private var filteredPorts: [MaintenanceModels.ListeningPort] {
        MaintenanceModels.filterPorts(
            controller.ports,
            query: portSearchQuery,
            protocolFilter: portProtocolFilter
        )
    }

    private var portsTab: some View {
        let hasActiveFilters = portProtocolFilter != nil || !portSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search port, PID, process, path", text: $portSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                Picker("Protocol", selection: $portProtocolFilter) {
                    Text("TCP + UDP").tag(MaintenanceModels.PortProtocol?.none)
                    Text("TCP").tag(MaintenanceModels.PortProtocol?.some(.tcp))
                    Text("UDP").tag(MaintenanceModels.PortProtocol?.some(.udp))
                }
                .labelsHidden()
                .frame(width: 105)
                Button("Scan Ports") { controller.refreshPorts() }
                    .buttonStyle(GSButtonStyle())
                Spacer()
                Text("\(filteredPorts.count) listeners")
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudQuiet)
            }
            .padding(12)
            Divider()
            if filteredPorts.isEmpty {
                if !controller.ports.isEmpty && hasActiveFilters {
                    emptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "No ports match your filters",
                        actionTitle: "Reset filters"
                    ) {
                        portSearchQuery = ""
                        portProtocolFilter = nil
                    }
                } else {
                    emptyState(symbol: "network", title: "No listening ports scanned")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(filteredPorts) { item in
                            HStack(spacing: 10) {
                                Text(item.protocolKind.rawValue)
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(item.protocolKind == .tcp ? Theme.accent : Theme.cloudSecondary)
                                    .frame(width: 32, alignment: .leading)
                                Text(":\(item.port)")
                                    .font(TopBarStyle.label(12, .semibold).monospacedDigit())
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .frame(width: 56, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(item.processName)  (PID \(item.pid))")
                                        .font(TopBarStyle.label(11.5, .medium).monospacedDigit())
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    if !item.commandLine.isEmpty {
                                        Text(item.commandLine)
                                            .font(TopBarStyle.label(9.5))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if item.canSafelyStop {
                                    Button("Stop") { controller.stopPort(pid: item.pid) }
                                        .buttonStyle(GSButtonStyle())
                                    Button("Force Kill") { controller.forceKillPort(pid: item.pid) }
                                        .buttonStyle(GSButtonStyle(destructive: true))
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: Process Killer

    private var filteredProcesses: [MaintenanceModels.RunningProcessItem] {
        MaintenanceModels.filterProcesses(
            controller.runningProcesses,
            query: processSearchQuery,
            sort: processSort
        )
    }

    private var processesTab: some View {
        let items = filteredProcesses
        let hasQuery = !processSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search name, PID, command", text: $processSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 230)
                Picker("Sort", selection: $processSort) {
                    ForEach(MaintenanceModels.ProcessSort.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
                Button("Scan Processes") { controller.refreshProcesses() }
                    .buttonStyle(GSButtonStyle())
                Spacer()
                Text("\(items.count) processes")
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudQuiet)
            }
            .padding(12)
            Divider()
            if items.isEmpty {
                if !controller.runningProcesses.isEmpty && hasQuery {
                    emptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "No processes match your search",
                        actionTitle: "Clear search"
                    ) {
                        processSearchQuery = ""
                    }
                } else {
                    emptyState(
                        symbol: "cpu",
                        title: "No processes scanned yet",
                        actionTitle: "Scan Processes"
                    ) {
                        controller.refreshProcesses()
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(items) { item in
                            HStack(spacing: 10) {
                                Text(String(format: "%.1f%%", item.cpuPercent))
                                    .font(TopBarStyle.label(10.5, .semibold).monospacedDigit())
                                    .foregroundStyle(item.cpuPercent >= 50 ? Theme.accent : Theme.cloudSecondary)
                                    .frame(width: 48, alignment: .trailing)
                                Text(MaintenanceModels.formatByteCount(item.memoryBytes))
                                    .font(TopBarStyle.label(10.5).monospacedDigit())
                                    .foregroundStyle(Theme.cloudQuiet)
                                    .frame(width: 64, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(item.name)  (PID \(item.pid))")
                                        .font(TopBarStyle.label(11.5, .medium).monospacedDigit())
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    if !item.commandLine.isEmpty {
                                        Text(item.commandLine)
                                            .font(TopBarStyle.label(9.5))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if item.canSafelyStop {
                                    Button("Stop") { controller.stopProcess(pid: item.pid, name: item.name) }
                                        .buttonStyle(GSButtonStyle())
                                    Button("Force Kill") { controller.forceKillProcess(pid: item.pid, name: item.name) }
                                        .buttonStyle(GSButtonStyle(destructive: true))
                                } else {
                                    Text("Protected")
                                        .font(TopBarStyle.label(9.5, .semibold))
                                        .foregroundStyle(Theme.cloudQuiet)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white.opacity(0.06)))
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(TopBarStyle.label(10.5, .semibold))
                .foregroundStyle(Theme.cloudSecondary)
            Spacer()
        }
        .padding(.top, 4)
    }

    private func emptyState(symbol: String, title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(Theme.cloudQuiet)
            Text(title)
                .font(TopBarStyle.label(12))
                .foregroundStyle(Theme.cloudSecondary)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(GSButtonStyle())
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
