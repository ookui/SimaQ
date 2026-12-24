import AppKit
MainActor.assumeIsolated {
    let application = NSApplication.shared
    let host = Host()
    application.delegate = host
    withExtendedLifetime(host) { application.run() }
}
