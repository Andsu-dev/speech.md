import AppKit
import ApplicationServices

@MainActor
enum CorrectionWatcher {
    static func watch(pasted: String, onCorrection: (String, String) -> Void) async {
        try? await Task.sleep(for: .milliseconds(300))
        guard let element = focusedElement(), !isSecure(element),
              let app = NSWorkspace.shared.frontmostApplication else { return }
        AXUIElementSetMessagingTimeout(element, 0.5)

        var baseline: [Character] = []
        var region: Range<Int>?
        for _ in 0..<3 {
            guard let value = value(of: element) else { return }
            if let range = value.range(of: pasted, options: .backwards) {
                let start = value.distance(from: value.startIndex, to: range.lowerBound)
                region = start..<(start + pasted.count)
                baseline = Array(value)
                break
            }
            try? await Task.sleep(for: .seconds(1))
        }
        guard var region else { return }

        for _ in 0..<15 {
            try? await Task.sleep(for: .seconds(1))
            guard NSWorkspace.shared.frontmostApplication == app,
                  let focused = focusedElement(), CFEqual(focused, element),
                  let value = value(of: element) else { break }
            let current = Array(value)
            guard current != baseline else { continue }
            guard let moved = track(region, from: baseline, to: current) else { return }
            region = moved
            baseline = current
        }

        guard region.upperBound <= baseline.count,
              let (wrong, right) = substitution(from: pasted, to: String(baseline[region])) else { return }
        onCorrection(wrong, right)
    }

    private static func focusedElement() -> AXUIElement? {
        var focused: CFTypeRef?
        let system = AXUIElementCreateSystemWide()
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        return (focused as! AXUIElement)
    }

    private static func isSecure(_ element: AXUIElement) -> Bool {
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return subrole as? String == kAXSecureTextFieldSubrole
    }

    private static func value(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func track(_ region: Range<Int>, from old: [Character], to new: [Character]) -> Range<Int>? {
        let limit = min(old.count, new.count)
        var prefix = 0
        while prefix < limit, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let oldEnd = old.count - suffix
        let delta = new.count - old.count

        if oldEnd <= region.lowerBound {
            return (region.lowerBound + delta)..<(region.upperBound + delta)
        }
        if prefix >= region.upperBound {
            return region
        }
        if prefix >= region.lowerBound, oldEnd <= region.upperBound {
            return region.lowerBound..<(region.upperBound + delta)
        }
        return nil
    }

    private static func substitution(from pasted: String, to edited: String) -> (String, String)? {
        let old = pasted.split(whereSeparator: \.isWhitespace)
        let new = edited.split(whereSeparator: \.isWhitespace)
        var prefix = 0
        while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(old.count, new.count) - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }

        let removed = old[prefix..<(old.count - suffix)]
        let added = new[prefix..<(new.count - suffix)]
        guard (1...3).contains(removed.count), (1...3).contains(added.count),
              old.count <= 3 || removed.count * 2 <= old.count else { return nil }

        let edges = CharacterSet.punctuationCharacters.union(.symbols)
        let wrong = removed.joined(separator: " ").trimmingCharacters(in: edges)
        let right = added.joined(separator: " ").trimmingCharacters(in: edges)
        guard !wrong.isEmpty, !right.isEmpty, wrong != right, right.count <= 40 else { return nil }
        if wrong.lowercased() == right.lowercased() {
            let isProperNounFix = right.first?.isUppercase == true && wrong.first?.isUppercase == false
            return isProperNounFix ? (wrong, right) : nil
        }
        return similarity(wrong.lowercased(), right.lowercased()) >= 0.4 ? (wrong, right) : nil
    }

    private static func similarity(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }
}
