import AppKit

let application = NSApplication.shared
#if DEBUG
// Development aid: SNOWY_DEBUG_REGULAR=1 gives a test copy a Dock icon, so tools that only
// see regular apps can inspect its panel. Release builds are always menu-bar-only.
application.setActivationPolicy(ProcessInfo.processInfo.environment["SNOWY_DEBUG_REGULAR"] == nil ? .accessory : .regular)
#else
application.setActivationPolicy(.accessory)
#endif
let delegate = AppDelegate()
application.delegate = delegate
application.run()
