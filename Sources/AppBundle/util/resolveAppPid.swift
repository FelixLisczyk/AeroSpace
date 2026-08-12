import AppKit
import Darwin
import Foundation

private let invalidPid: pid_t = -1

/// `NSRunningApplication.processIdentifier` returns `-1` for apps whose LaunchServices registration
/// never got its pid field populated, even though the process is alive and answers AX requests
/// under its real pid.
///
/// Xcode's Device Hub (`com.apple.dt.Devices`) is such an app: its bundle executable is a
/// trampoline that replaces its own process image via `POSIX_SPAWN_SETEXEC`, and the resulting
/// LaunchServices record carries the correct pid in its audit token but not in the pid field.
/// Without a real pid, `AXUIElementCreateApplication` and `AXObserverCreate` both fail, the app is
/// never registered, and it never shows up in `list-apps`.
///
/// Fall back to `CGWindowList`, which reports the true owner pid of every window. The candidate is
/// confirmed by comparing executable paths, because the window owner name alone can't tell two
/// copies of the same app apart (two Xcode installs both name their Device Hub "Device Hub").
@MainActor func resolveAppPid(of nsApp: NSRunningApplication) -> pid_t? {
    let pid = nsApp.processIdentifier
    if pid != invalidPid { return pid }
    guard let execPath = nsApp.executableURL?.path else { return nil }

    // Deliberately not .optionOnScreenOnly: the app may only have windows on another macOS space.
    // (windowLevelCache.swift asks for on-screen windows because it reports on-screen levels)
    let options = CGWindowListOption(arrayLiteral: .excludeDesktopElements)
    guard let cfArray = CGWindowListCopyWindowInfo(options, CGWindowID(0)) as? [CFDictionary] else { return nil }

    var checked: Set<pid_t> = []
    var candidates: Set<pid_t> = []
    for elem in cfArray {
        let dict = elem as NSDictionary
        guard let _ownerPid = dict[kCGWindowOwnerPID] else { continue }
        let ownerPid = ((_ownerPid as! CFNumber) as NSNumber).int32Value
        if ownerPid == invalidPid || !checked.insert(ownerPid).inserted { continue }
        if executablePath(of: ownerPid) == execPath { candidates.insert(ownerPid) }
    }
    // Two running copies of the same bundle share an executable path, so there is no way to tell
    // which one this NSRunningApplication stands for. Better to skip the app than to guess wrong.
    return candidates.count == 1 ? candidates.first : nil
}

private func executablePath(of pid: pid_t) -> String? {
    // PROC_PIDPATHINFO_MAXSIZE (<sys/proc_info.h>) isn't exposed to Swift. It's 4 * MAXPATHLEN
    var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = unsafe proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return String(decoding: buffer[..<Int(length)], as: UTF8.self)
}
