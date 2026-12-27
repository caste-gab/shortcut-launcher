import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import ShortcutCore
import SystemConfiguration

/// An app that the user can close.
struct OpenApplication: Identifiable, Equatable {
    let id: pid_t
    let name: String
    /// Its names in the other languages of the user.
    var otherNames: [String] = []
    let url: URL?
}

/// How the search talks to the Mac itself.
@MainActor
struct MacControl {
    /// The apps to close, the one in front first. It takes the installed ones, which it finds among the open ones.
    let openApplications: ([InstalledApplication]) -> [OpenApplication]
    /// Asks the app to quit, as its own menu does: it can still ask what to save. False when it could not be asked.
    let quit: (OpenApplication) -> Bool
    /// Empty when this Mac does not have it.
    let status: (MacStatusKind) -> [MacStatus]
    let isDark: () -> Bool
    /// Calls back, with what to tell the user, only if it does not work.
    let run: (MacCommand, @escaping @MainActor (String) -> Void) -> Void
}

/// A function that is part of macOS, but not promised to the apps: it can be missing after an update.
func systemFunction<Function>(_ name: String, in framework: String, as type: Function.Type) -> Function? {
    guard let library = dlopen("/System/Library/PrivateFrameworks/\(framework).framework/\(framework)", RTLD_LAZY),
          let symbol = dlsym(library, name) else { return nil }
    return unsafeBitCast(symbol, to: type)
}

extension MacControl {
    static let mac = MacControl(
        openApplications: { runningApplications(among: $0) },
        quit: { application in
            // It may have quit by itself while the list was open.
            guard let running = NSRunningApplication(processIdentifier: application.id), running.bundleURL == application.url else { return true }
            return running.terminate()
        },
        status: { kind in
            switch kind {
            case .battery: battery().map { [$0] } ?? []
            case .disk: disk().map { [$0] } ?? []
            case .address: addresses()
            }
        },
        // Written by macOS only when it is dark.
        isDark: { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" },
        run: { perform($0, onProblem: $1) }
    )

    // MARK: Apps

    private static func runningApplications(among installed: [InstalledApplication]) -> [OpenApplication] {
        let places = Dictionary(installed.map { ($0.url.standardizedFileURL.path, $0) }, uniquingKeysWith: { first, _ in first })
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { application -> OpenApplication? in
            // The Finder is always open, and this app has a Quit command of its own.
            guard let name = application.localizedName, application.processIdentifier != getpid(),
                  application.bundleIdentifier != "com.apple.finder" else { return nil }
            let path = application.bundleURL?.standardizedFileURL.path ?? ""
            // One that lives in the menu bar counts when the user installed it: the others are parts of macOS.
            guard application.activationPolicy == .regular
                || application.activationPolicy == .accessory && places[path] != nil && !path.hasPrefix("/System/") else { return nil }
            // macOS keeps some apps, such as Safari, in another place than the one it shows.
            let known = places[path] ?? installed.first { $0.name == name }
            return OpenApplication(
                id: application.processIdentifier, name: name,
                otherNames: known.map { $0.otherNames + [$0.name] } ?? [], url: application.bundleURL
            )
        }
        .sorted {
            guard ($0.id == front) == ($1.id == front) else { return $0.id == front }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    // MARK: How it is

    private static func battery() -> MacStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return sources.lazy
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .compactMap(battery).first
    }

    /// Nil for the battery of something else, such as a UPS.
    static func battery(_ values: [String: Any]) -> MacStatus? {
        guard values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = values[kIOPSCurrentCapacityKey] as? Int,
              let most = values[kIOPSMaxCapacityKey] as? Int, most > 0 else { return nil }
        /// In minutes. Below zero while macOS works it out.
        func left(_ key: String) -> TimeInterval? {
            (values[key] as? Int).flatMap { $0 > 0 ? TimeInterval($0 * 60) : nil }
        }
        let power: MacStatus.Power = if values[kIOPSPowerSourceStateKey] as? String != kIOPSACPowerValue {
            .battery(left: left(kIOPSTimeToEmptyKey))
        } else if values[kIOPSIsChargingKey] as? Bool == true {
            .charging(left: left(kIOPSTimeToFullChargeKey))
        } else {
            .plugged
        }
        return .battery(level: Int((Double(now) / Double(most) * 100).rounded()), power: power)
    }

    /// The disk with the files of the user. Free is what the Finder says, which counts what macOS can delete by itself.
    private static func disk() -> MacStatus? {
        guard let values = try? URL.homeDirectory.resourceValues(
            forKeys: [.volumeLocalizedNameKey, .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        ), let free = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity else { return nil }
        return .disk(name: values.volumeLocalizedName ?? "Mac", free: free, total: Int64(total))
    }

    /// The addresses of this Mac in the networks it is in. The one seen from the internet is known only outside.
    private static func addresses() -> [MacStatus] {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let names = Dictionary(interfaces.compactMap { interface -> (String, String)? in
            guard let id = SCNetworkInterfaceGetBSDName(interface), let name = SCNetworkInterfaceGetLocalizedDisplayName(interface) else { return nil }
            return (id as String, name as String)
        }, uniquingKeysWith: { first, _ in first })
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap { item -> MacStatus? in
            guard let item, let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { return nil }
            let id = String(cString: item.pointee.ifa_name)
            let isVPN = ["utun", "ipsec", "ppp"].contains { id.hasPrefix($0) }
            guard let network = names[id] ?? (isVPN ? "VPN" : nil) else { return nil }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
            let number = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            // Chosen by the Mac itself when the network gives it none.
            return number.hasPrefix("169.254.") ? nil : .address(number, network: network)
        }
    }

    // MARK: Commands

    private typealias Lock = @convention(c) () -> Int32
    private typealias SetDark = @convention(c) (Bool) -> Void
    private static var lockScreen: Lock? { systemFunction("SACLockScreenImmediate", in: "login", as: Lock.self) }
    private static var setDark: SetDark? { systemFunction("SLSSetAppearanceThemeLegacy", in: "SkyLight", as: SetDark.self) }

    /// The functions that this version of macOS does not have any more.
    static var missingFunctions: [String] {
        [lockScreen == nil ? "lock" : nil, setDark == nil ? "theme" : nil].compactMap { $0 }
    }

    private static func perform(_ command: MacCommand, onProblem: @escaping @MainActor (String) -> Void) {
        Task {
            switch command {
            case .lock:
                _ = lockScreen?()
                // Who locks the screen goes away: if it stayed open, they have to know.
                try? await Task.sleep(for: .seconds(1))
                let session = CGSessionCopyCurrentDictionary() as? [String: Any]
                if session?["CGSSessionScreenIsLocked"] as? Bool != true { onProblem(tr("macOS non ha bloccato lo schermo. Usa ⌃⌘Q.")) }
            case .sleep:
                // Letting go of Return would wake the Mac at once.
                try? await Task.sleep(for: .seconds(1))
                if !sleep() { onProblem(tr("macOS non ha messo il Mac in stop. Usa il menu Apple.")) }
            case .dark, .light:
                guard let setDark else { return onProblem(tr("macOS non mi lascia cambiare il tema. Usa le Impostazioni di Sistema.")) }
                setDark(command == .dark)
            case .emptyTrash:
                let isAllowed = await Task.detached { FinderTrash.isAllowed() }.value
                if !isAllowed {
                    onProblem(tr("Per svuotare il cestino permetti a Shortcut Launcher di usare il Finder: Impostazioni di Sistema → Privacy e sicurezza → Automazione."))
                } else if !FinderTrash.empty() {
                    onProblem(tr("Il Finder non ha risposto. Svuota il cestino dal Finder."))
                }
            }
        }
    }

    private static func sleep() -> Bool {
        let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard connection != 0 else { return false }
        defer { IOServiceClose(connection) }
        return IOPMSleepSystem(connection) == kIOReturnSuccess
    }
}
