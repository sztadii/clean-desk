import AppKit
import SwiftUI

struct DeskView: View {
    @ObservedObject var store: AppStore
    let quit: () -> Void
    @State private var showingCloseAllConfirmation = false
    @State private var expandedFavouriteID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: Page = .dashboard
    @Environment(\.colorScheme) private var colorScheme

    private var palette: PanelPalette { PanelPalette(colorScheme: colorScheme) }
    private enum Page { case dashboard, apps, settings }
    private var accent: Color { palette.accent }
    private var danger: Color { palette.danger }
    private var keptApps: [SavedApplication] {
        store.protectedApps
    }
    private var otherOpenApps: [ManagedApplication] {
        store.applications.filter { !store.isProtected($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if store.needsOnboarding {
                    OnboardingView(store: store)
                } else {
                    switch page {
                    case .dashboard:
                        dashboard
                    case .apps:
                        AppPickerView(store: store) { page = .dashboard }
                    case .settings:
                        SettingsView(store: store) { page = .dashboard }
                    }
                }
            }
            reportBanner
        }
        .frame(width: PanelLayout.width, height: PanelLayout.height)
        .background(PanelBackground())
        .tint(accent)
        .contentShape(Rectangle())
        .onChange(of: store.isCleaning) { _, isCleaning in
            if isCleaning { page = .dashboard }
        }
        .alert("Close all apps?", isPresented: $showingCloseAllConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Close all", role: .destructive) { store.clean(.closeAll) }
        } message: {
            Text(store.cleanDesktopEnabled
                 ? "All open apps, including favourites, will be asked to quit. Desktop files will also be moved to Trash."
                 : "All open apps, including favourites, will be asked to quit.")
        }
        .contextMenu {
            Button("Quit", action: quit)
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            toolbar
                .zIndex(1)

            ScrollView {
                VStack(spacing: PanelLayout.sectionSpacing) {
                    VStack(spacing: keptApps.isEmpty ? 4 : PanelLayout.headerSpacing) {
                        sectionHeading("Favourites", count: keptApps.count, isKept: true)
                        VStack(spacing: PanelLayout.rowSpacing) {
                            ForEach(keptApps) { app in savedRow(app) }
                            if keptApps.isEmpty {
                                emptyState("No apps selected")
                            }
                        }
                    }

                    if !otherOpenApps.isEmpty {
                        VStack(spacing: PanelLayout.headerSpacing) {
                            sectionHeading("Other open apps", count: otherOpenApps.count, isKept: false)
                            VStack(spacing: PanelLayout.rowSpacing) {
                                ForEach(otherOpenApps) { app in closingRow(app) }
                            }
                        }
                    }
                }
                .padding(.horizontal, PanelLayout.inset).padding(.bottom, PanelLayout.inset)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var reportBanner: some View {
        Group {
            if let report = store.report, !report.isSuccess {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.circle").foregroundStyle(danger)
                            Text(report.message)
                                .font(.system(size: 11)).foregroundStyle(danger).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Button(action: store.dismissReport) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(danger)
                                .frame(width: 28, height: 28)
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(AppRowStyle(tint: danger, cornerRadius: 7))
                    }

                    if report.desktopAccessDenied {
                        Button(action: store.grantDesktopAccess) {
                            Text("Grant Desktop access…")
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(accent)
                        .pointingHand(isEnabled: !store.isCleaning && !store.isGrantingDesktopAccess)
                        .disabledWithReason(store.desktopSettingsDisabledReason)
                    }
                }
                .padding(10)
                .background(PanelSurface(tint: danger))
                .padding(.horizontal, PanelLayout.inset).padding(.bottom, PanelLayout.inset)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: PanelLayout.headerSpacing) {
            ForEach(CleanupMode.allCases, id: \.self) { mode in
                cleanButton(mode)
            }

            Button { page = .settings } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 32, height: 32)
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(AppRowStyle(tint: accent, cornerRadius: 8))
            .disabledWithReason(store.cleaningDisabledReason, alignment: .bottomTrailing)
        }
        .padding(PanelLayout.inset)
    }

    private func cleanButton(_ mode: CleanupMode) -> some View {
        Button { cleanDesk(mode) } label: {
            HStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityHidden(true)
                Text(mode.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity).frame(height: 50)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(CleanDeskButtonStyle(isDestructive: mode.isDestructive))
        .disabledWithReason(store.cleanupDisabledReason(mode))
    }

    private func sectionHeading(_ title: String, count: Int, isKept: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 7) {
                Text(title).font(.system(size: 12, weight: .semibold))
                CountBadge(count: count, tint: isKept ? accent : danger)
            }
            Spacer()
            if isKept {
                Button(action: chooseApplication) {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 72, height: 36)
                        .background(PanelSurface(tint: accent, cornerRadius: 10))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(AppRowStyle(tint: accent, cornerRadius: 10)).disabledWithReason(store.cleaningDisabledReason)
            }
        }
        .foregroundStyle(isKept ? accent : danger)
        .frame(height: PanelLayout.headerHeight)
    }

    private func savedRow(_ app: SavedApplication) -> some View {
        let expanded = expandedFavouriteID == app.id
        return VStack(spacing: 0) {
            HStack(spacing: 11) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        expandedFavouriteID = expanded ? nil : app.id
                    }
                } label: {
                    HStack(spacing: 11) {
                        AppGlyph(image: app.icon)
                        Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 8)
                        if store.needsOpening(app) {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill").font(.system(size: 8)).accessibilityHidden(true)
                                Text("Will open").font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(accent)
                            .fixedSize()
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, PanelLayout.rowInset)
                    .frame(height: PanelLayout.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(AppRowStyle(tint: accent))
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                membershipButton(app.name, selected: true) {
                    if expanded { expandedFavouriteID = nil }
                    store.removeProtection(app)
                }
            }
            .padding(.trailing, PanelLayout.rowInset)

            if expanded {
                VStack(spacing: 8) {
                    Divider()
                    favouriteToggle("Open if closed", app: app, option: \.openIfClosed, enabled: app.shouldOpen)
                    favouriteToggle("Hide", app: app, option: \.hideOnCleanup, enabled: app.shouldHide)
                }
                .padding(.horizontal, PanelLayout.rowInset)
                .padding(.bottom, PanelLayout.rowInset)
                .transition(.opacity)
            }
        }
        .background(PanelSurface(tint: accent))
        .disabledWithReason(store.cleaningDisabledReason)
    }

    private func favouriteToggle(
        _ title: String, app: SavedApplication, option: WritableKeyPath<SavedApplication, Bool?>, enabled: Bool
    ) -> some View {
        Toggle(isOn: Binding(
            get: { enabled },
            set: { store.updateFavourite(app, option, enabled: $0) }
        )) {
            Text(title)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
        }
        .toggleStyle(.switch)
        .controlSize(.regular)
        .pointingHand(isEnabled: !store.isCleaning)
    }

    private func closingRow(_ app: ManagedApplication) -> some View {
        HStack(spacing: 11) {
            AppGlyph(image: app.icon)
            Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer(minLength: 8)
            membershipButton(app.name, selected: false) { store.toggleProtection(app) }
        }
        .padding(.horizontal, PanelLayout.rowInset).frame(height: PanelLayout.rowHeight)
        .background(PanelSurface(tint: danger))
        .disabledWithReason(store.cleaningDisabledReason)
    }

    private func membershipButton(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let tint = selected ? accent : danger
        return Button(action: action) {
            RowAction(symbol: selected ? "minus" : "plus", tint: tint)
                .contentShape(Circle())
        }
        .buttonStyle(AppRowStyle(tint: tint, cornerRadius: 12))
        .accessibilityLabel(selected ? "Remove \(name) from favourites" : "Add \(name) to favourites")
    }

    private func chooseApplication() { page = .apps }

    private func cleanDesk(_ mode: CleanupMode) {
        page = .dashboard
        guard store.canClean(mode) else { return }
        if mode == .closeAll && store.confirmCloseAll {
            showingCloseAllConfirmation = true
        } else {
            store.clean(mode)
        }
    }

    private func emptyState(_ title: String) -> some View {
        Text(title).font(.system(size: 12)).foregroundStyle(palette.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
    }

}
