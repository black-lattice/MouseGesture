import AppKit
import GestureCore

struct ApplicationProfile: Codable {
    var bindings: [GestureBinding] = []
    var shortcuts: [String: KeyboardShortcut] = [:]
    var customActions: [CustomAction] = []
    var mouseBindings: [String: MouseButtonBinding] = [:]
}

enum ScopedGestureAction: Equatable {
    case builtIn(GestureAction)
    case custom(CustomAction)

    var title: String {
        switch self {
        case .builtIn(let action): return action.title
        case .custom(let action): return action.name
        }
    }

    var requiresTargetWindow: Bool {
        switch self {
        case .builtIn(let action): return action.requiresTargetWindow
        case .custom: return true
        }
    }

    func isAvailable(in bundleID: String?) -> Bool {
        switch self {
        case .builtIn(let action): return action.isAvailable(in: bundleID)
        case .custom: return true
        }
    }
}

struct EffectiveGestureRule: Identifiable {
    let pattern: String
    let action: ScopedGestureAction
    let isApplicationSpecific: Bool
    let globalTitle: String?

    var id: String { pattern }
    var title: String { action.title }
    var arrows: String { pattern.compactMap { Direction(rawValue: String($0))?.arrow }.joined(separator: " ") }
}

private extension ApplicationProfile {
    // Older preferences can contain placeholders or repeated entries. Custom actions and
    // the first entry of each kind keep the same priority as the original lookup.
    func actionsByPattern(matching pattern: String?) -> [String: ScopedGestureAction] {
        var result: [String: ScopedGestureAction] = [:]
        for binding in bindings.reversed() where pattern == nil || binding.pattern == pattern {
            result[binding.pattern] = .builtIn(binding.action)
        }
        for custom in customActions.reversed() where !custom.pattern.isEmpty && (pattern == nil || custom.pattern == pattern) {
            result[custom.pattern] = .custom(custom)
        }
        return result
    }
}

enum TrailColor: String, Codable, CaseIterable, Identifiable {
    case teal, blue, orange, pink, white
    var id: String { rawValue }
    var title: String {
        switch self {
        case .teal: return "青色"
        case .blue: return "蓝色"
        case .orange: return "橙色"
        case .pink: return "粉色"
        case .white: return "白色"
        }
    }
    var color: NSColor {
        switch self {
        case .teal: return .systemTeal
        case .blue: return .systemBlue
        case .orange: return .systemOrange
        case .pink: return .systemPink
        case .white: return .white
        }
    }
}

extension Preferences {
    func effectiveGestureRules(for bundleID: String?, matching pattern: String? = nil) -> [EffectiveGestureRule] {
        let global = globalProfile.actionsByPattern(matching: pattern)
        let local = bundleID.flatMap { profiles[$0]?.actionsByPattern(matching: pattern) } ?? [:]
        return Set(global.keys).union(local.keys).sorted().compactMap { pattern in
            let override = local[pattern]
            guard let action = override ?? global[pattern], action != .builtIn(.none) else { return nil }
            let inherited = global[pattern]
            return EffectiveGestureRule(pattern: pattern, action: action, isApplicationSpecific: override != nil,
                                        globalTitle: override != nil && inherited != .builtIn(.none) ? inherited?.title : nil)
        }
    }

    func scopedAction(for directions: [Direction], bundleID: String?) -> ScopedGestureAction {
        guard !directions.isEmpty else { return .builtIn(.none) }
        let pattern = directions.map(\.rawValue).joined()
        return effectiveGestureRules(for: bundleID, matching: pattern).first?.action ?? .builtIn(.none)
    }

    func action(for directions: [Direction], bundleID: String?) -> GestureAction {
        guard case .builtIn(let action) = scopedAction(for: directions, bundleID: bundleID) else { return .none }
        return action
    }

    func customAction(for directions: [Direction], bundleID: String?) -> CustomAction? {
        guard case .custom(let action) = scopedAction(for: directions, bundleID: bundleID) else { return nil }
        return action
    }

    func title(for directions: [Direction], bundleID: String?) -> String {
        scopedAction(for: directions, bundleID: bundleID).title
    }

    func shortcut(for action: GestureAction, bundleID: String?) -> KeyboardShortcut? {
        bundleID.flatMap { profiles[$0]?.shortcuts[action.rawValue] }
            ?? globalProfile.shortcuts[action.rawValue] ?? .standard(for: action)
    }

    func mouseBinding(for button: MouseButton, bundleID: String?) -> MouseButtonBinding {
        var binding = bundleID.flatMap { profiles[$0]?.mouseBindings[button.rawValue] }
            ?? globalProfile.mouseBindings[button.rawValue] ?? MouseButtonBinding(buttonNumber: button.defaultNumber)
        binding.buttonNumber = globalProfile.mouseBindings[button.rawValue]?.buttonNumber ?? button.defaultNumber
        return binding
    }

    var excludedApplications: [String] {
        Array(Set(excludedBundleIDs.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init))).sorted()
    }

    func setExcluded(_ bundleID: String, excluded: Bool) {
        var values = Set(excludedApplications)
        if excluded { values.insert(bundleID) } else { values.remove(bundleID) }
        excludedBundleIDs = values.sorted().joined(separator: "\n")
    }

    var triggerTitle: String {
        if triggerButton == 1 { return "右键" }
        if triggerButton == 2 { return "中键" }
        return "鼠标按键 \(triggerButton)"
    }
}
