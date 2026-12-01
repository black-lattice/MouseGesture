import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "cursorarrow.motionlines")
                    .font(.system(size: 28)).foregroundStyle(.teal)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("MouseGesture").font(.title2.bold())
                    Text(statusText).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("启用手势与按键", isOn: $preferences.enabled).toggleStyle(.switch)
            }.padding(.horizontal, 24).padding(.vertical, 16)
            Picker("设置页面", selection: $state.settingsPage) {
                Text("手势").tag(SettingsPage.gestures)
                Text("鼠标按键").tag(SettingsPage.mouseButtons)
                Text("通用").tag(SettingsPage.general)
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
            .padding(.horizontal, 24).padding(.bottom, 14)
            Divider()
            Form {
                if !state.trusted || (!state.running && preferences.enabled) {
                    Section("监听权限") {
                        if !state.trusted {
                            Text("允许辅助功能访问后，即可在其他应用中使用手势与鼠标按键绑定。")
                            Button("打开辅助功能设置") { state.requestPermission() }
                        } else {
                            Text("事件监听未能启动。请重新检测权限，或在系统设置中允许输入监控。")
                            Button("重新检测权限") { state.refreshPermission() }
                            Button("打开输入监控设置") { state.openSettings("Privacy_ListenEvent") }
                        }
                    }
                }
                switch state.settingsPage {
                case .gestures:
                    ApplicationProfileView(state: state, preferences: preferences)
                    GestureRulesView(state: state, preferences: preferences)
                        .id(preferences.editingBundleID)
                case .mouseButtons:
                    ApplicationProfileView(state: state, preferences: preferences)
                    MouseButtonSettingsView(state: state, preferences: preferences)
                case .general:
                    generalSettings
                }
            }
            .formStyle(.grouped)
            .id(state.settingsPage)
        }
        .onChange(of: state.settingsPage) { _ in state.stopRecording() }
        .frame(minWidth: 740, minHeight: 660)
        .onDisappear { state.stopRecording() }
    }

    @ViewBuilder private var generalSettings: some View {
        Section("运行状态") {
            LabeledContent("最近操作", value: state.lastResult)
        }
        GeneralSettingsView(state: state, preferences: preferences)
        Section("识别与显示") {
            Toggle("显示轨迹", isOn: $preferences.showTrail)
            Toggle("显示停顿操作提示", isOn: $preferences.showHint)
            Picker("轨迹颜色", selection: $preferences.trailColor) {
                ForEach(TrailColor.allCases) { Text($0.title).tag($0) }
            }
            LabeledContent("轨迹粗细 \(Int(preferences.trailWidth)) 点") {
                Slider(value: $preferences.trailWidth, in: 2...10, step: 1).frame(width: 220)
                    .accessibilityLabel("轨迹粗细")
            }
            RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: preferences.trailColor.color))
                .frame(width: 160, height: preferences.trailWidth).padding(.vertical, 6)
                .accessibilityLabel("轨迹颜色和粗细预览")
            LabeledContent("最短轨迹 \(Int(preferences.minimumLength)) 点") {
                Slider(value: $preferences.minimumLength, in: 30...140, step: 10)
                    .frame(width: 220).accessibilityLabel("最短轨迹长度")
            }
            Text("绘制键的普通点击在松开时补发。按住 Option 再按绘制键可使用原生拖动。绘制中按 Esc 取消。")
                .foregroundStyle(.secondary)
        }
        ExcludedApplicationsView(state: state, preferences: preferences)
        ConfigurationTransferView(state: state, preferences: preferences)
        Section {
            Button("重置「\(scopeName)」的手势和快捷键") { state.stopRecording(); confirmReset = true }
        }
        .alert("重置「\(scopeName)」的手势和快捷键？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { state.stopRecording(); preferences.restoreDefaults() }
        } message: { Text("将清除当前编辑配置的手势与鼠标按键绑定，并恢复内置快捷键。重置全局配置时也恢复最短轨迹长度。自定义功能的名称和快捷键保留，之后需要重新录制手势。") }
    }

    private var scopeName: String {
        preferences.editingBundleID.isEmpty ? "全局配置" : ApplicationIdentity.name(preferences.editingBundleID)
    }

    private var statusText: String {
        if state.recordingMouseShortcut != nil { return "正在录制鼠标按键快捷键，动作执行已暂停" }
        if state.recordingMouseButton != nil { return "正在识别鼠标按键，动作执行已暂停" }
        if state.customDraft != nil { return "正在编辑自定义功能，动作执行已暂停" }
        if state.gestureRecordingAction != nil { return "正在录制手势，动作执行已暂停" }
        if !state.trusted { return "等待辅助功能授权" }
        if !preferences.enabled { return "手势与按键已暂停" }
        if !state.running { return "事件监听尚未启动" }
        return "正在监听\(preferences.triggerTitle)手势与鼠标按键"
    }
}
