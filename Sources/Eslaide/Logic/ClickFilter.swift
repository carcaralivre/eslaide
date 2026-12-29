/// Decides which mouse clicks to hide from other apps during a slide.
///
/// A press and its release always go together: an app that saw the press must
/// see the release, and one that didn't must not.
struct ClickFilter {
    private var swallowed: Set<Int64> = []

    var isWaitingForRelease: Bool { !swallowed.isEmpty }

    mutating func swallowsPress(of button: Int64, sliding: Bool) -> Bool {
        if sliding { swallowed.insert(button) }
        return sliding
    }

    mutating func swallowsRelease(of button: Int64) -> Bool {
        swallowed.remove(button) != nil
    }
}
