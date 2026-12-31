import AppKit
import NitsCore

// --no-write           never write to a monitor, set the built-in brightness or register the login item
// --open-panel         open the panel at launch
// --render-panel DIR   draw the panel, the settings window, the color picker and the guided setup into PNG files and quit
let arguments = CommandLine.arguments.dropFirst()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

if let index = arguments.firstIndex(of: "--render-panel"), let folder = arguments[(index + 1)...].first {
    try renderPanel(into: URL(filePath: folder))
    exit(0)
}

// Only one copy: the lock is released when the process ends, however it ends.
let lockFile = URL.applicationSupportDirectory.appending(path: "dispsync/app.lock")
try? FileManager.default.createDirectory(at: lockFile.deletingLastPathComponent(), withIntermediateDirectories: true)
let lock = open(lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else {
    FileHandle.standardError.write(Data("Dispsync is already running\n".utf8))
    exit(1)
}

let delegate = AppDelegate(
    noWrite: arguments.contains("--no-write"), opensPanel: arguments.contains("--open-panel"))
app.delegate = delegate
app.run()
