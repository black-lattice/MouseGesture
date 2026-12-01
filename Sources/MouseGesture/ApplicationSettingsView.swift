import SwiftUI
import UniformTypeIdentifiers

enum ApplicationIdentity {
    static func url(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static func name(_ id: String) -> String {
        guard let url = url(id) else { return id }
        return FileManager.default.displayName(atPath: url.path)
    }
    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.title = "选择应用"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}

struct ApplicationLabel: View {
    let id: String
    var body: some View {
        HStack(spacing: 8) {
            if let url = ApplicationIdentity.url(id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "app.dashed").frame(width: 24, height: 24).accessibilityHidden(true)
            }
            Text(ApplicationIdentity.name(id)).help(id)
        }
    }
}

struct ApplicationProfileView: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences
    @State private var confirmDelete = false
    @State private var runningIDs: [String] = []

    var body: some View {
        Section("应用范围") {
            HStack {
                Picker("编辑范围", selection: Binding(get: { preferences.editingBundleID }, set: { id in
                    state.editProfile(for: id.isEmpty ? nil : id)
                })) {
                    Text("全局配置").tag("")
                    ForEach(preferences.profiles.keys.sorted(by: appNameOrder), id: \.self) { id in
                        Text(ApplicationIdentity.name(id)).tag(id)
                    }
                }
                Menu("添加应用") {
                    if !runningIDs.isEmpty {
                        Section("正在运行") {
                            ForEach(runningIDs, id: \.self) { id in
                                Button(ApplicationIdentity.name(id)) { state.editProfile(for: id) }
                            }
                        }
                    }
                    Button("选择其他应用…") {
                        state.stopRecording()
                        if let id = ApplicationIdentity.choose() { state.editProfile(for: id) }
                    }
                }.fixedSize()
                if !preferences.editingBundleID.isEmpty {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("删除专属配置").help("删除此应用的专属配置")
                }
            }
            if preferences.excludes(preferences.editingBundleID) {
                HStack {
                    Label("此应用已停用手势和鼠标按键绑定。", systemImage: "pause.circle")
                    Spacer()
                    Button("在此应用中启用") {
                        preferences.setExcluded(preferences.editingBundleID, excluded: false)
                    }
                }
            } else {
                Text(preferences.editingBundleID.isEmpty
                     ? "全局绑定适用于所有应用。添加应用后，可以为它单独指定动作。"
                     : "在此应用窗口内开始绘制时，优先使用专属绑定，其余手势沿用全局配置。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear { updateRunningApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            updateRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            updateRunningApps()
        }
        .alert("删除此应用的专属配置？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                let id = preferences.editingBundleID
                state.editProfile(for: nil)
                preferences.profiles.removeValue(forKey: id)
            }
        } message: { Text("该应用将恢复使用全局配置。") }
    }

    private func appNameOrder(_ lhs: String, _ rhs: String) -> Bool {
        ApplicationIdentity.name(lhs).localizedStandardCompare(ApplicationIdentity.name(rhs)) == .orderedAscending
    }

    private func updateRunningApps() {
        let ids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .compactMap(\.bundleIdentifier)
        runningIDs = Set(ids).sorted(by: appNameOrder)
    }
}

struct ExcludedApplicationsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences
    var body: some View {
        Section("排除应用（所有配置共用）") {
            ForEach(preferences.excludedApplications, id: \.self) { id in
                HStack {
                    ApplicationLabel(id: id)
                    Spacer()
                    Button("移除") { preferences.setExcluded(id, excluded: false) }
                        .accessibilityLabel("移除排除应用 \(ApplicationIdentity.name(id))")
                }
            }
            Button("添加排除应用") {
                state.stopRecording()
                if let id = ApplicationIdentity.choose() { preferences.setExcluded(id, excluded: true) }
            }
            Text("排除的应用保留原生鼠标行为。也可从菜单栏直接停用当前应用的手势。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
