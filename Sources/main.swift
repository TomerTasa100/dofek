import AppKit

if Diagnostics.run(CommandLine.arguments) { exit(0) }

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
if CommandLine.arguments.contains("--check-hover") { DispatchQueue.main.async { delegate.checkHover() } }
if CommandLine.arguments.contains("--check-strip") { DispatchQueue.main.async { delegate.checkStrip() } }
application.run()
