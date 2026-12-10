//
//  ScheduledLocation.swift
//  Andromeda
//
//  Scheduled location tasks executed by a launchd daemon, so they keep
//  firing while the app is suspended or has been swiped away.
//

import Foundation
import CoreLocation
import Combine

// MARK: - Model

enum ScheduleRepeatRule: String, Codable, CaseIterable, Identifiable {
    case once
    case daily
    case weekly

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .once: return String(localized: "Once")
        case .daily: return String(localized: "Daily")
        case .weekly: return String(localized: "Weekly")
        }
    }
}

enum ScheduledAction: String, Codable, CaseIterable, Identifiable {
    case setLocation
    case stopSimulation

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .setLocation: return String(localized: "Set Location")
        case .stopSimulation: return String(localized: "Stop Simulation")
        }
    }
}

struct ScheduledLocation: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var action: ScheduledAction = .setLocation
    /// Stored strictly in WGS-84.
    var latitude: Double = 0
    var longitude: Double = 0
    var altitude: Double = 0
    var repeatRule: ScheduleRepeatRule = .daily
    var hour: Int = 8
    var minute: Int = 0
    /// `Calendar` weekday numbers (1 = Sunday ... 7 = Saturday).
    var weekdays: [Int] = [2, 3, 4, 5, 6]
    /// Only used when `repeatRule == .once`.
    var oneOffDate: Date? = nil
    var isEnabled: Bool = true
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Date helpers (mirrors the daemon's scheduling math)

extension ScheduledLocation {
    static let catchUpWindow: TimeInterval = 12 * 60 * 60

    /// Most recent occurrence that is already due at `now`.
    func mostRecentCandidate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let effectiveNow = now

        switch repeatRule {
        case .once:
            guard let date = oneOffDate, date <= effectiveNow else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, weekdays.contains(weekday) else { continue }
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        }
    }

    /// Next occurrence strictly in the future, used for display.
    func nextFireDate(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch repeatRule {
        case .once:
            guard let date = oneOffDate, date > now else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, weekdays.contains(weekday) else { continue }
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        }
    }

    var timeText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var weekdayText: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let sorted = weekdays.sorted()
        return sorted.compactMap { weekday -> String? in
            guard weekday >= 1 && weekday <= symbols.count else { return nil }
            return symbols[weekday - 1]
        }.joined(separator: " ")
    }

    var repeatDescription: String {
        switch repeatRule {
        case .once:
            guard let date = oneOffDate else { return String(localized: "Once") }
            return String(
                format: String(localized: "Once: %@"),
                ScheduledLocation.dateTimeFormatter.string(from: date)
            )
        case .daily:
            return String(format: String(localized: "Daily at %@"), timeText)
        case .weekly:
            return String(format: String(localized: "Weekly: %@ at %@"), weekdayText, timeText)
        }
    }

    var coordinateText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }

    static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
}

// MARK: - Daemon payload

/// Wire format understood by `GeraniumRootHelper schedulefire`.
struct DaemonSchedulePayload: Codable {
    let id: String
    let name: String
    let enabled: Bool
    let action: String
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let repeatRule: String
    let hour: Int
    let minute: Int
    let weekdays: [Int]
    let year: Int?
    let month: Int?
    let day: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, action, latitude, longitude, altitude
        case repeatRule = "repeat"
        case hour, minute, weekdays, year, month, day
    }

    init(task: ScheduledLocation, calendar: Calendar) {
        id = task.id.uuidString
        name = task.name
        enabled = task.isEnabled
        action = task.action.rawValue
        latitude = task.latitude
        longitude = task.longitude
        altitude = task.altitude
        repeatRule = task.repeatRule.rawValue
        hour = task.hour
        minute = task.minute
        weekdays = task.weekdays
        if task.repeatRule == .once, let date = task.oneOffDate {
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            year = components.year
            month = components.month
            day = components.day
        } else {
            year = nil
            month = nil
            day = nil
        }
    }
}

// MARK: - Manager

final class ScheduledLocationManager: ObservableObject {
    static let shared = ScheduledLocationManager()

    static let daemonLabel = "com.son3ra1n.andromeda.scheduler"
    /// The App Group container is the one filesystem location shared by the
    /// app sandbox and the launchd daemon (important on RootHide, where the
    /// jailbreak and app filesystem views differ).
    static var daemonDirectory: String {
        if let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: sharedUserDefaultsSuiteName
        ) {
            return url.path
        }
        return "/var/mobile/Library/Andromeda"
    }
    static var schedulesPath: String { daemonDirectory + "/schedules.json" }
    static var statePath: String { daemonDirectory + "/schedule-state.json" }
    static var heartbeatPath: String { daemonDirectory + "/app-heartbeat" }
    static var daemonLogPath: String { daemonDirectory + "/daemon.log" }
    static var daemonHeartbeatPath: String { daemonDirectory + "/daemon-heartbeat.json" }

    struct DaemonStatus {
        var lastRunAt: Date?
        var lastAction: String?
        var lastTaskName: String?
        var lastResult: String?
        var lastFiredByID: [String: Date]
    }

    struct CatchUp {
        let task: ScheduledLocation
        let candidate: Date
    }

    @Published private(set) var tasks: [ScheduledLocation] = []
    @Published private(set) var daemonStatus: DaemonStatus? = nil
    @Published private(set) var daemonInstalled: Bool = false
    @Published private(set) var daemonHeartbeatFresh: Bool = false
    @Published private(set) var lastSyncMessage: String = ""
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var diagnosticTail: String = ""

    var isDaemonReady: Bool { daemonHeartbeatFresh || daemonInstalled }

    var enabledTaskCount: Int {
        tasks.filter { $0.isEnabled }.count
    }

    private let fileName = "scheduled_locations.json"
    private let catchUpDefaultsKey = "scheduledLocationCaughtUpByID"
    private let fingerprintDefaultsKey = "scheduledDaemonFingerprint"
    private let installedDefaultsKey = "scheduledDaemonInstalled"
    private let syncQueue = DispatchQueue(label: "com.son3ra1n.andromeda.schedule.sync")
    private var heartbeatTimer: Timer?

    private init() {
        load()
        loadDaemonState()
        refreshDiagnostics()
    }

    // MARK: Persistence

    private var storageURL: URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: sharedUserDefaultsSuiteName
        ) {
            return groupURL.appendingPathComponent(fileName)
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documents.appendingPathComponent(fileName)
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ScheduledLocation].self, from: data) else { return }
        tasks = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(tasks) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    // MARK: Mutations

    func upsert(_ task: ScheduledLocation) {
        var stored = task
        stored.updatedAt = Date()
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = stored
        } else {
            tasks.insert(stored, at: 0)
        }
        save()
        syncDaemon()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where tasks.indices.contains(index) {
            tasks.remove(at: index)
        }
        save()
        syncDaemon()
    }

    func delete(id: UUID) {
        tasks.removeAll { $0.id == id }
        save()
        syncDaemon()
    }

    func setEnabled(id: UUID, enabled: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].isEnabled = enabled
        tasks[index].updatedAt = Date()
        save()
        syncDaemon()
    }

    // MARK: Sync with daemon

    /// Called when the app launches / returns to the foreground: prunes
    /// expired one-off tasks, reinstalls the daemon definition and refreshes
    /// the status read from the daemon state file.
    func resyncOnLaunch(completion: (() -> Void)? = nil) {
        let now = Date()
        var changed = false
        for index in tasks.indices where tasks[index].repeatRule == .once && tasks[index].isEnabled {
            if let date = tasks[index].oneOffDate,
               now.timeIntervalSince(date) > ScheduledLocation.catchUpWindow {
                tasks[index].isEnabled = false
                changed = true
            }
        }
        if changed { save() }
        loadDaemonState()
        refreshDaemonHeartbeat()
        syncDaemon(completion: completion)
    }

    // MARK: Daemon heartbeat

    /// The resident scheduler daemon writes this file every few seconds, so
    /// it is the most reliable indicator that the daemon is actually alive
    /// (and lets manually installed RootHide daemons be detected).
    func refreshDaemonHeartbeat() {
        daemonHeartbeatFresh = Self.heartbeatIsFresh()
    }

    private static func heartbeatIsFresh() -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: daemonHeartbeatPath),
              let modified = attributes[.modificationDate] as? Date else {
            return false
        }
        return Date().timeIntervalSince(modified) < 30
    }

    /// Stable fingerprint of everything that affects the installed daemon.
    private func currentFingerprint(_ snapshot: [ScheduledLocation]? = nil) -> String {
        let calendar = Calendar.current
        let payloads = (snapshot ?? tasks).map { DaemonSchedulePayload(task: $0, calendar: calendar) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(payloads)) ?? Data()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        // Reinstall when the bundled helper binary itself changes (e.g. a
        // development rebuild with the same marketing version).
        let helperPath = RootHelper.whatsthePath()
        let attributes = try? FileManager.default.attributesOfItem(atPath: helperPath)
        let helperSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let helperDate = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(version)|\(helperSize)|\(Int(helperDate))|\(data.base64EncodedString())"
    }

    func syncDaemon(completion: (() -> Void)? = nil) {
        let snapshot = tasks
        DispatchQueue.main.async {
            self.isSyncing = true
        }

        syncQueue.async { [weak self] in
            guard let self = self else { return }
            let calendar = Calendar.current
            let tempDir = FileManager.default.temporaryDirectory
            let helperPath = RootHelper.whatsthePath()

            // 1. Hand the schedules to the daemon through the shared App
            //    Group container (writable by the app, readable by launchd).
            let schedules = snapshot.map { DaemonSchedulePayload(task: $0, calendar: calendar) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var message = ""
            var installed = false
            var cleanupSucceeded = false

            if let data = try? encoder.encode(schedules) {
                let url = URL(fileURLWithPath: Self.schedulesPath)
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                do {
                    try data.write(to: url, options: .atomic)
                } catch {
                    message = String(
                        format: String(localized: "Failed to write schedules: %@"),
                        error.localizedDescription
                    )
                }
            } else {
                message = String(localized: "Failed to encode schedules")
            }

            // 2. Install or remove the launchd daemon depending on whether
            //    at least one enabled, schedulable task exists.
            let schedulable = snapshot.filter { task in
                guard task.isEnabled else { return false }
                switch task.repeatRule {
                case .weekly: return !task.weekdays.isEmpty
                case .once: return task.oneOffDate != nil
                case .daily: return true
                }
            }

            let heartbeatFresh = Self.heartbeatIsFresh()
            if heartbeatFresh {
                // The resident daemon is already running (possibly installed
                // manually on RootHide); schedules were just rewritten and
                // the daemon picks them up on its next poll.
                installed = true
                if message.isEmpty {
                    message = String(localized: "Daemon running")
                }
            } else if schedulable.isEmpty {
                let code = RootHelper.uninstallScheduleDaemon(label: Self.daemonLabel)
                installed = false
                cleanupSucceeded = (code == 0)
                if code == 0 {
                    if message.isEmpty {
                        message = String(localized: "No enabled tasks; daemon removed")
                    }
                } else {
                    message = String(
                        format: String(localized: "Failed to remove daemon (code %d)"),
                        code
                    )
                }
            } else {
                let plist = Self.daemonPlist()
                let plistURL = tempDir.appendingPathComponent("andromeda_scheduler.plist")
                do {
                    try plist.write(to: plistURL, atomically: true, encoding: .utf8)
                    let code = RootHelper.installScheduleDaemon(
                        helperPath: helperPath,
                        plistPath: plistURL.path,
                        label: Self.daemonLabel
                    )
                    installed = (code == 0)
                    message = installed
                        ? String(localized: "Daemon installed")
                        : String(
                            format: String(localized: "Daemon install failed (code %d)"),
                            code
                        )
                } catch {
                    message = String(localized: "Failed to write daemon plist")
                }
            }

            let fingerprint = self.currentFingerprint(snapshot)

            DispatchQueue.main.async {
                self.daemonInstalled = installed
                self.lastSyncMessage = message
                self.isSyncing = false
                self.loadDaemonState()
                self.refreshDaemonHeartbeat()
                self.refreshDiagnostics()
                if !installed && !schedulable.isEmpty {
                    // Surface the last helper log line right in the status row.
                    if let lastLine = self.diagnosticTail
                        .split(separator: "\n", omittingEmptySubsequences: true)
                        .last
                        .map(String.init) {
                        let trimmed = lastLine.count > 180 ? String(lastLine.suffix(180)) : lastLine
                        self.lastSyncMessage = "\(message) · \(trimmed)"
                    }
                }
                if installed || cleanupSucceeded {
                    let defaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName)
                    defaults?.set(fingerprint, forKey: self.fingerprintDefaultsKey)
                    defaults?.set(installed, forKey: self.installedDefaultsKey)
                }
                completion?()
            }
        }
    }

    /// Resident polling daemon. It reads `schedules.json` from the shared
    /// App Group container every few seconds, so task edits never require
    /// regenerating or reloading this plist.
    static func daemonPlist() -> String {
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.daemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>__ANDROMEDA_HELPER_PATH__</string>
                <string>schedulerloop</string>
                <string>\(Self.daemonLabel)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>ThrottleInterval</key>
            <integer>5</integer>
            <key>ProcessType</key>
            <string>Background</string>
            <key>StandardOutPath</key>
            <string>\(Self.daemonDirectory)/daemon-stdout.log</string>
            <key>StandardErrorPath</key>
            <string>\(Self.daemonDirectory)/daemon-stderr.log</string>
        </dict>
        </plist>
        """
    }

    // MARK: Daemon state

    func loadDaemonState() {
        refreshDaemonHeartbeat()
        guard let data = FileManager.default.contents(atPath: Self.statePath),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            return
        }

        var fired: [String: Date] = [:]
        if let raw = dictionary["lastFiredByID"] as? [String: String] {
            for (key, value) in raw {
                if let date = Self.parseISO(value) {
                    fired[key] = date
                }
            }
        }

        let status = DaemonStatus(
            lastRunAt: (dictionary["lastRunAt"] as? String).flatMap(Self.parseISO),
            lastAction: dictionary["lastAction"] as? String,
            lastTaskName: dictionary["lastTaskName"] as? String,
            lastResult: dictionary["lastResult"] as? String,
            lastFiredByID: fired
        )
        daemonStatus = status
    }

    // MARK: Diagnostics

    /// Refreshes the in-app log tail and copies daemon-side diagnostics into
    /// the app's Documents folder, where they can be pulled over USB (AFC)
    /// without an SSH server on the device.
    func refreshDiagnostics() {
        exportDiagnosticsFiles()
        diagnosticTail = Self.readLogTail(maxLines: 60)
    }

    private func exportDiagnosticsFiles() {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let directory = documents.appendingPathComponent("AndromedaDiagnostics", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)

        let sources = [
            Self.daemonLogPath,
            Self.statePath,
            Self.schedulesPath,
            "/var/jb/Library/LaunchDaemons/\(Self.daemonLabel).plist",
            "/Library/LaunchDaemons/\(Self.daemonLabel).plist"
        ]

        for source in sources where manager.fileExists(atPath: source) {
            let destination = directory.appendingPathComponent((source as NSString).lastPathComponent)
            try? manager.removeItem(at: destination)
            try? manager.copyItem(atPath: source, toPath: destination.path)
        }
    }

    private static func readLogTail(maxLines: Int) -> String {
        guard let data = FileManager.default.contents(atPath: daemonLogPath) else {
            return String(localized: "No daemon log yet.")
        }
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    // MARK: Catch-up

    /// A task whose most recent occurrence was missed (device rebooted,
    /// jailbreak inactive, daemon not installed) within the catch-up window.
    func pendingCatchUp(now: Date = Date()) -> CatchUp? {
        loadDaemonState()
        let calendar = Calendar.current
        let caughtUp = loadCaughtUpMap()
        var best: CatchUp? = nil

        for task in tasks where task.isEnabled {
            guard let candidate = task.mostRecentCandidate(now: now, calendar: calendar) else { continue }
            guard now.timeIntervalSince(candidate) <= ScheduledLocation.catchUpWindow else { continue }
            // Never "catch up" an occurrence that predates the task itself
            // (creation or the last edit/toggle).
            guard candidate >= max(task.createdAt, task.updatedAt) else { continue }
            let lastDaemon = daemonStatus?.lastFiredByID[task.id.uuidString] ?? .distantPast
            let lastLocal = caughtUp[task.id.uuidString].flatMap(Self.parseISO) ?? .distantPast
            if max(lastDaemon, lastLocal) >= candidate { continue }
            if let current = best, current.candidate >= candidate { continue }
            best = CatchUp(task: task, candidate: candidate)
        }
        return best
    }

    /// Records a catch-up so it isn't applied again on the next app launch,
    /// and asks the daemon to remember the same timestamp when possible.
    func markCaughtUp(task: ScheduledLocation, at candidate: Date) {
        var caughtUp = loadCaughtUpMap()
        caughtUp[task.id.uuidString] = Self.isoString(candidate)
        UserDefaults(suiteName: sharedUserDefaultsSuiteName)?.set(caughtUp, forKey: catchUpDefaultsKey)

        let timestamp = Self.isoString(candidate)
        DispatchQueue.global(qos: .utility).async {
            _ = RootHelper.seedScheduledTask(id: task.id.uuidString, timestamp: timestamp)
        }
    }

    private func loadCaughtUpMap() -> [String: String] {
        return UserDefaults(suiteName: sharedUserDefaultsSuiteName)?
            .dictionary(forKey: catchUpDefaultsKey) as? [String: String] ?? [:]
    }

    // MARK: Route-simulation heartbeat

    /// While the app is in the foreground replaying a route, its 1 Hz timer
    /// owns the simulated position. The daemon reads this heartbeat and
    /// yields instead of fighting it.
    func setRouteSimulationActive(_ active: Bool) {
        if active {
            startHeartbeat()
        } else {
            stopHeartbeat()
        }
    }

    private func startHeartbeat() {
        guard heartbeatTimer == nil else {
            writeHeartbeat()
            return
        }
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        writeHeartbeat()
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.writeHeartbeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        try? FileManager.default.removeItem(atPath: Self.heartbeatPath)
    }

    private func writeHeartbeat() {
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        let data = Data("route-simulation-active".utf8)
        try? data.write(to: URL(fileURLWithPath: Self.heartbeatPath))
    }

    // MARK: ISO helpers

    static func isoString(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    static func parseISO(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string)
    }
}
