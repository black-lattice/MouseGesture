import GestureCore
import SwiftUI

struct GestureRulesView: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences
    @State private var showingCatalog = false
    @State private var catalogCategory: ActionCategory? = .system
    @State private var selectedRule: EffectiveGestureRule?

    private var bundleID: String? {
        preferences.editingBundleID.isEmpty ? nil : preferences.editingBundleID
    }

    var body: some View {
        if showingCatalog {
            Section {
                Button {
                    state.stopRecording()
                    showingCatalog = false
                } label: {
                    Label("返回已配置手势", systemImage: "chevron.left")
                }
            }
            ActionListView(state: state, preferences: preferences, category: $catalogCategory)
        } else {
            let rules = preferences.effectiveGestureRules(for: bundleID).filter {
                bundleID == nil || $0.action.isAvailable(in: bundleID)
            }
            Section {
                HStack {
                    Text("已配置手势").font(.headline)
                    Spacer()
                    Button("录制或编辑手势…") { showingCatalog = true }
                        .buttonStyle(.borderedProminent)
                }
                if rules.isEmpty {
                    Text("尚未配置手势。点击“录制或编辑手势”选择功能，或录入应用自己的快捷键。")
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    HStack(spacing: 16) {
                        Text(rule.arrows)
                            .font(.system(.title3, design: .monospaced))
                            .frame(width: 98, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rule.title)
                            if bundleID != nil {
                                Text(sourceDescription(rule)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if rule.isApplicationSpecific {
                            Button(rule.globalTitle == nil ? "移除专属手势" : "恢复全局") {
                                state.stopRecording()
                                preferences.clearGesture(pattern: rule.pattern)
                            }
                        } else if bundleID != nil {
                            Button("指定专属动作…") { selectedRule = rule }
                                .accessibilityLabel("为手势\(rule.arrows)指定专属动作")
                        }
                    }
                }
            }
            .sheet(item: $selectedRule) { rule in
                GestureOverrideView(rule: rule, preferences: preferences) {
                    var draft = CustomActionDraft()
                    draft.directions = rule.pattern.compactMap { Direction(rawValue: String($0)) }
                    if let empty = state.draftModels.first(where: { model in
                        model.value.name.isEmpty && model.value.shortcut == nil && model.value.directions.isEmpty
                    }) {
                        empty.value.directions = draft.directions
                    } else {
                        state.customDrafts.insert(draft, at: 0)
                    }
                    catalogCategory = .custom
                    showingCatalog = true
                }
            }
        }
    }

    private func sourceDescription(_ rule: EffectiveGestureRule) -> String {
        if let title = rule.globalTitle { return "应用专属 · 覆盖全局“\(title)”" }
        return rule.isApplicationSpecific ? "应用专属" : "继承全局"
    }
}

private struct GestureOverrideView: View {
    let rule: EffectiveGestureRule
    @ObservedObject var preferences: Preferences
    let onCustom: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedAction: GestureAction?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("指定专属动作").font(.title2.bold())
            ApplicationLabel(id: preferences.editingBundleID)
            LabeledContent("手势", value: rule.arrows)
            LabeledContent("全局动作", value: rule.title)
            Picker("专属动作", selection: $selectedAction) {
                Text("选择功能").tag(Optional<GestureAction>.none)
                ForEach(ActionCategory.allCases.filter { $0 != .custom }) { category in
                    let actions = GestureAction.available.filter {
                        $0.category == category && $0.isAvailable(in: preferences.editingBundleID)
                    }
                    if !actions.isEmpty {
                        Section(category.title) {
                            ForEach(actions) { action in
                                Text(action.title).tag(Optional(action))
                            }
                        }
                    }
                }
            }
            Button("使用自定义快捷键…") {
                dismiss()
                onCustom()
            }
            if let selectedAction, !preferences.gestures(for: selectedAction).isEmpty {
                Text("保存后，“\(selectedAction.title)”在此应用中的手势将从 \(preferences.gestures(for: selectedAction)) 改为 \(rule.arrows)。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存专属动作") {
                    guard let selectedAction else { return }
                    let directions = rule.pattern.compactMap { Direction(rawValue: String($0)) }
                    if preferences.bind(directions, to: selectedAction) { dismiss() }
                    else { error = "此手势已有专属绑定，请返回查看。" }
                }
                .keyboardShortcut(.defaultAction).disabled(selectedAction == nil)
            }
        }
        .padding(24).frame(width: 460)
    }
}
