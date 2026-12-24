import Foundation

/// Launch arguments such as `-demo YES`, used by CI for screenshots and videos.
/// They only work in debug builds; a release build ignores them all.
enum LaunchOptions {
    static func flag(_ name: String) -> Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: name)
        #else
        return false
        #endif
    }

    static func string(_ name: String) -> String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: name)
        #else
        return nil
        #endif
    }

    static func number(_ name: String) -> Double? {
        #if DEBUG
        return UserDefaults.standard.object(forKey: name) == nil ? nil : UserDefaults.standard.double(forKey: name)
        #else
        return nil
        #endif
    }
}
