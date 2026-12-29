import Foundation

public struct ImportResult: Equatable, Sendable {
    public let addedCount: Int
    public let updatedCount: Int
    public let totalCount: Int
}

public struct SnapshotMergeResult: Equatable, Sendable {
    public let merged: StoreSnapshot
    public let localChanged: Bool
    public let remoteChanged: Bool
}

public final class OvertimeStore: @unchecked Sendable {
    public let fileURL: URL
    public private(set) var snapshot: StoreSnapshot

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("OvertimeBar", isDirectory: true).appendingPathComponent("store.json")
    }

    public static func makeJSONEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    public static func makeJSONDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public init(fileURL: URL = OvertimeStore.defaultStorageURL()) {
        self.fileURL = fileURL
        self.encoder = Self.makeJSONEncoder()
        self.decoder = Self.makeJSONDecoder()
        self.snapshot = StoreSnapshot()
        loadFromDisk()
    }

    private func loadFromDisk() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var decoded = try decoder.decode(StoreSnapshot.self, from: data)
            // 兼容 v1.0~v1.2 旧版存档：若用户曾自定义过薪资/倍率设置但缺少 settingsUpdatedAt，自动补齐时间戳以便同步到新设备
            if decoded.settingsUpdatedAt <= .distantPast && decoded.settings.hasCustomSharedSettings {
                decoded.settingsUpdatedAt = decoded.exportedAt > .distantPast ? decoded.exportedAt : Date()
                self.snapshot = decoded
                saveToDisk()
            } else {
                self.snapshot = decoded
            }
        } catch {
            // 损坏数据抢救备份，确保应用不白屏崩溃
            let backupName = "store.corrupted.\(Int(Date().timeIntervalSince1970)).json"
            let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent(backupName)
            try? fm.copyItem(at: fileURL, to: backupURL)
            self.snapshot = StoreSnapshot()
        }
    }

    public func saveToDisk() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        snapshot.exportedAt = Date()
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    public func entry(for dateKey: String) -> DailyEntry? {
        snapshot.entries[dateKey]
    }

    public func upsertEntry(_ entry: DailyEntry, now: Date = Date()) {
        var copy = entry
        copy.updatedAt = now
        if copy.isEffectivelyEmpty {
            snapshot.entries.removeValue(forKey: copy.dateKey)
            snapshot.deletedEntryDates[copy.dateKey] = now
        } else {
            snapshot.entries[copy.dateKey] = copy
            snapshot.deletedEntryDates.removeValue(forKey: copy.dateKey)
        }
        saveToDisk()
    }

    public func deleteEntry(for dateKey: String, now: Date = Date()) {
        snapshot.entries.removeValue(forKey: dateKey)
        snapshot.deletedEntryDates[dateKey] = now
        saveToDisk()
    }

    public func batchApply(
        dateKeys: [String],
        overtimeMinutes: Int,
        shiftTag: ShiftTag,
        overrideRateType: OvertimeRateType?,
        note: String,
        now: Date = Date()
    ) {
        for key in dateKeys {
            guard DateKeyHelper.date(fromKey: key) != nil else { continue }
            var current = snapshot.entries[key] ?? DailyEntry(
                dateKey: key,
                rateType: DateKeyHelper.defaultRateType(forDateKey: key)
            )
            current.overtimeMinutes = max(0, overtimeMinutes)
            if current.shiftTag == .compOffUsed && shiftTag != .compOffUsed && current.compOffUsedIsAutoFilled {
                current.compOffUsedMinutes = 0
                current.compOffUsedIsAutoFilled = false
            }
            current.shiftTag = shiftTag
            current.rateType = overrideRateType ?? DateKeyHelper.defaultRateType(forDateKey: key)
            if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                current.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            current.updatedAt = now
            if current.isEffectivelyEmpty {
                snapshot.entries.removeValue(forKey: key)
                snapshot.deletedEntryDates[key] = now
            } else {
                snapshot.entries[key] = current
                snapshot.deletedEntryDates.removeValue(forKey: key)
            }
        }
        saveToDisk()
    }

    public func updateSettings(_ settings: AppSettings, touchSyncTimestamp: Bool = true, now: Date = Date()) {
        // 当用户修改底薪/倍率等算薪参数时，自动为所有已有记录的「历史考勤周期」冻结旧费率快照，防止涨薪篡改旧账单
        if touchSyncTimestamp && !snapshot.settings.hasSameRateParameters(as: settings) {
            freezePastRecordedCyclesIfNeeded(using: snapshot.settings, now: now)
        }
        snapshot.settings = settings
        if touchSyncTimestamp {
            snapshot.settingsUpdatedAt = now
        }
        saveToDisk()
    }

    /// 解除某个历史周期的费率快照锁定，使其改按当前最新全局费率重新计算
    public func refreshCycleRateToCurrent(cycleKey: String, now: Date = Date()) {
        snapshot.cycleRateSnapshots.removeValue(forKey: cycleKey)
        snapshot.settingsUpdatedAt = now
        saveToDisk()
    }

    private func freezePastRecordedCyclesIfNeeded(using oldSettings: AppSettings, now: Date) {
        let currentAnchor = DateKeyHelper.anchorYearMonth(for: now, cycleStartDay: oldSettings.cycleStartDay)
        let currentCycleKey = String(format: "%04d-%02d", currentAnchor.year, currentAnchor.month)
        let oldSnap = oldSettings.toRateSnapshot(lockedAt: now)

        for entry in snapshot.entries.values where !entry.isEffectivelyEmpty {
            guard let dt = DateKeyHelper.date(fromKey: entry.dateKey) else { continue }
            let anchor = DateKeyHelper.anchorYearMonth(for: dt, cycleStartDay: oldSettings.cycleStartDay)
            let key = String(format: "%04d-%02d", anchor.year, anchor.month)
            if key < currentCycleKey && snapshot.cycleRateSnapshots[key] == nil {
                snapshot.cycleRateSnapshots[key] = oldSnap
            }
        }
    }

    // MARK: - Live Timer

    public func startTimer(
        now: Date = Date(),
        rateType: OvertimeRateType? = nil,
        shiftTag: ShiftTag = .normal,
        note: String = ""
    ) {
        let resolvedRate = rateType ?? DateKeyHelper.defaultRateType(for: now)
        snapshot.activeTimer = ActiveTimer(
            startedAt: now,
            rateType: resolvedRate,
            shiftTag: shiftTag,
            note: note
        )
        snapshot.activeTimerUpdatedAt = now
        saveToDisk()
    }

    public func cancelTimer(now: Date = Date()) {
        snapshot.activeTimer = nil
        snapshot.activeTimerUpdatedAt = now
        saveToDisk()
    }

    @discardableResult
    public func stopAndCommitTimer(now: Date = Date(), breakMinutes: Int = 0) throws -> DailyEntry {
        guard let timer = snapshot.activeTimer else {
            throw DomainError.timerTooShort
        }
        let elapsedSeconds = now.timeIntervalSince(timer.startedAt)
        let elapsedMinutes = Int(floor(elapsedSeconds / 60.0))
        guard elapsedMinutes >= 1 else {
            throw DomainError.timerTooShort
        }
        guard elapsedMinutes < 24 * 60 else {
            throw DomainError.timerTooLong
        }

        let dateKey = DateKeyHelper.dateKey(from: timer.startedAt)
        let alignedEnd = timer.startedAt.addingTimeInterval(Double(elapsedMinutes) * 60.0)
        let startStr = OvertimeCalculator.formatClockTime(from: timer.startedAt)
        let endStr = OvertimeCalculator.formatClockTime(from: alignedEnd)
        let range = try OvertimeCalculator.calculateTimeRange(
            startTime: startStr,
            endTime: endStr,
            breakMinutes: breakMinutes
        )

        var existing = snapshot.entries[dateKey] ?? DailyEntry(
            dateKey: dateKey,
            rateType: timer.rateType,
            shiftTag: timer.shiftTag
        )
        existing.overtimeMinutes += range.durationMinutes
        existing.rateType = timer.rateType
        if timer.shiftTag != .normal {
            existing.shiftTag = timer.shiftTag
        }
        existing.startTime = startStr
        existing.endTime = endStr
        existing.crossesMidnight = range.crossesMidnight
        existing.breakMinutes = breakMinutes
        if !timer.note.isEmpty {
            existing.note = existing.note.isEmpty ? timer.note : "\(existing.note)；\(timer.note)"
        }
        existing.updatedAt = now

        snapshot.entries[dateKey] = existing
        snapshot.deletedEntryDates.removeValue(forKey: dateKey)
        snapshot.activeTimer = nil
        snapshot.activeTimerUpdatedAt = now
        saveToDisk()
        return existing
    }

    // MARK: - Cross-Device LWW Merge (Mac <-> iPhone)

    public func applyMergedSnapshot(_ merged: StoreSnapshot) {
        self.snapshot = merged
        saveToDisk()
    }

    /// 按天级时间戳（LWW-Element-Set）双向合并本地与远端快照：
    /// - 每天记录与删除墓碑独立比较时间，后修改者胜出，绝不丢失另一天的数据，也不会复活已删除记录；
    /// - 设置字段按 settingsUpdatedAt 合并，Mac 端可选保留本机桌面小组件外观；
    /// - 实时计时器按 activeTimerUpdatedAt 合并。
    public static func mergeSnapshots(
        local: StoreSnapshot,
        remote: StoreSnapshot,
        preserveLocalDesktopLayout: Bool = true
    ) -> SnapshotMergeResult {
        var mergedEntries: [String: DailyEntry] = [:]
        var mergedDeletes: [String: Date] = [:]
        var localChanged = false
        var remoteChanged = false

        var allKeys = Set<String>()
        allKeys.formUnion(local.entries.keys)
        allKeys.formUnion(remote.entries.keys)
        allKeys.formUnion(local.deletedEntryDates.keys)
        allKeys.formUnion(remote.deletedEntryDates.keys)

        for key in allKeys {
            guard DateKeyHelper.date(fromKey: key) != nil else { continue }

            let localState = resolveDayState(entry: local.entries[key], deletedAt: local.deletedEntryDates[key])
            let remoteState = resolveDayState(entry: remote.entries[key], deletedAt: remote.deletedEntryDates[key])

            switch (localState, remoteState) {
            case (nil, nil):
                break
            case (let l?, nil):
                applyDayState(l, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                remoteChanged = true
            case (nil, let r?):
                applyDayState(r, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                localChanged = true
            case (let l?, let r?):
                if r.timestamp > l.timestamp {
                    applyDayState(r, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                    if l != r { localChanged = true }
                } else if l.timestamp > r.timestamp {
                    applyDayState(l, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                    if l != r { remoteChanged = true }
                } else {
                    // 相同时间戳时优先保留记录实体（若均相等则无变更）
                    if l == r {
                        applyDayState(l, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                    } else if case .entry = l {
                        applyDayState(l, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                        remoteChanged = true
                    } else {
                        applyDayState(r, forKey: key, entries: &mergedEntries, deletes: &mergedDeletes)
                        localChanged = true
                    }
                }
            }
        }

        // 设置合并（含旧版无时间戳存档与全新默认设备的智能兜底）
        let mergedSettings: AppSettings
        let mergedSettingsUpdatedAt: Date
        if remote.settingsUpdatedAt > local.settingsUpdatedAt {
            mergedSettings = preserveLocalDesktopLayout
                ? local.settings.mergingSharedFields(from: remote.settings)
                : remote.settings
            mergedSettingsUpdatedAt = remote.settingsUpdatedAt
            if mergedSettings != local.settings {
                localChanged = true
            }
        } else if local.settingsUpdatedAt > remote.settingsUpdatedAt {
            mergedSettings = local.settings
            mergedSettingsUpdatedAt = local.settingsUpdatedAt
            remoteChanged = true
        } else {
            let localCustomized = local.settings.hasCustomSharedSettings
            let remoteCustomized = remote.settings.hasCustomSharedSettings
            if !localCustomized && remoteCustomized {
                mergedSettings = preserveLocalDesktopLayout
                    ? local.settings.mergingSharedFields(from: remote.settings)
                    : remote.settings
                mergedSettingsUpdatedAt = remote.exportedAt > .distantPast ? remote.exportedAt : Date()
                localChanged = true
                if remote.settingsUpdatedAt <= .distantPast {
                    remoteChanged = true
                }
            } else if localCustomized && !remoteCustomized {
                mergedSettings = local.settings
                mergedSettingsUpdatedAt = local.exportedAt > .distantPast ? local.exportedAt : Date()
                remoteChanged = true
            } else if localCustomized && remoteCustomized
                        && AppSettings.default.mergingSharedFields(from: local.settings) != AppSettings.default.mergingSharedFields(from: remote.settings)
                        && remote.exportedAt > local.exportedAt {
                mergedSettings = preserveLocalDesktopLayout
                    ? local.settings.mergingSharedFields(from: remote.settings)
                    : remote.settings
                mergedSettingsUpdatedAt = remote.exportedAt
                localChanged = true
            } else {
                mergedSettings = local.settings
                mergedSettingsUpdatedAt = local.settingsUpdatedAt
            }
        }

        // 历史周期费率快照合并（按 lockedAt 最新者保留，并集保留所有已锁定历史月份）
        var mergedCycleSnaps = local.cycleRateSnapshots
        for (cKey, rSnap) in remote.cycleRateSnapshots {
            if let lSnap = mergedCycleSnaps[cKey] {
                if rSnap.lockedAt > lSnap.lockedAt && rSnap != lSnap {
                    mergedCycleSnaps[cKey] = rSnap
                    localChanged = true
                } else if lSnap.lockedAt > rSnap.lockedAt && rSnap != lSnap {
                    remoteChanged = true
                }
            } else {
                mergedCycleSnaps[cKey] = rSnap
                localChanged = true
            }
        }
        for cKey in local.cycleRateSnapshots.keys where remote.cycleRateSnapshots[cKey] == nil {
            remoteChanged = true
        }

        // 实时打卡计时器合并
        let mergedTimer: ActiveTimer?
        let mergedTimerUpdatedAt: Date
        if remote.activeTimerUpdatedAt > local.activeTimerUpdatedAt {
            mergedTimer = remote.activeTimer
            mergedTimerUpdatedAt = remote.activeTimerUpdatedAt
            if mergedTimer != local.activeTimer {
                localChanged = true
            }
        } else if local.activeTimerUpdatedAt > remote.activeTimerUpdatedAt {
            mergedTimer = local.activeTimer
            mergedTimerUpdatedAt = local.activeTimerUpdatedAt
            if mergedTimer != remote.activeTimer {
                remoteChanged = true
            }
        } else {
            mergedTimer = local.activeTimer
            mergedTimerUpdatedAt = local.activeTimerUpdatedAt
        }

        let merged = StoreSnapshot(
            schemaVersion: max(local.schemaVersion, remote.schemaVersion),
            exportedAt: Date(),
            settings: mergedSettings,
            settingsUpdatedAt: mergedSettingsUpdatedAt,
            entries: mergedEntries,
            deletedEntryDates: mergedDeletes,
            cycleRateSnapshots: mergedCycleSnaps,
            activeTimer: mergedTimer,
            activeTimerUpdatedAt: mergedTimerUpdatedAt
        )

        return SnapshotMergeResult(
            merged: merged,
            localChanged: localChanged,
            remoteChanged: remoteChanged
        )
    }

    private enum DayState: Equatable {
        case entry(DailyEntry)
        case deleted(Date)

        var timestamp: Date {
            switch self {
            case .entry(let e): return e.updatedAt
            case .deleted(let d): return d
            }
        }
    }

    private static func resolveDayState(entry: DailyEntry?, deletedAt: Date?) -> DayState? {
        switch (entry, deletedAt) {
        case (nil, nil):
            return nil
        case (let e?, nil):
            return .entry(e)
        case (nil, let d?):
            return .deleted(d)
        case (let e?, let d?):
            return d > e.updatedAt ? .deleted(d) : .entry(e)
        }
    }

    private static func applyDayState(
        _ state: DayState,
        forKey key: String,
        entries: inout [String: DailyEntry],
        deletes: inout [String: Date]
    ) {
        switch state {
        case .entry(let e):
            entries[key] = e
        case .deleted(let d):
            deletes[key] = d
        }
    }

    // MARK: - Backup JSON

    public func exportBackupData() throws -> Data {
        var copy = snapshot
        copy.exportedAt = Date()
        return try encoder.encode(copy)
    }

    @discardableResult
    public func importBackupData(_ data: Data, merge: Bool = true) throws -> ImportResult {
        let incoming: StoreSnapshot
        do {
            incoming = try decoder.decode(StoreSnapshot.self, from: data)
        } catch {
            throw DomainError.invalidBackupData(error.localizedDescription)
        }

        // 导入前自动留存一份本机安全快照，防止误导入后悔
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            let preBackup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("store.pre-import.\(Int(Date().timeIntervalSince1970)).json")
            try? fm.copyItem(at: fileURL, to: preBackup)
        }

        var added = 0
        var updated = 0

        if merge {
            for (key, entry) in incoming.entries {
                guard DateKeyHelper.date(fromKey: key) != nil else { continue }
                if let existing = snapshot.entries[key] {
                    // 仅当导入条目更新时间不早于本地条目时才更新，避免旧备份覆盖本地新记录
                    if entry.updatedAt >= existing.updatedAt && entry != existing {
                        snapshot.entries[key] = entry
                        snapshot.deletedEntryDates.removeValue(forKey: key)
                        updated += 1
                    }
                } else {
                    snapshot.entries[key] = entry
                    snapshot.deletedEntryDates.removeValue(forKey: key)
                    added += 1
                }
            }
            for (cKey, snap) in incoming.cycleRateSnapshots where snapshot.cycleRateSnapshots[cKey] == nil {
                snapshot.cycleRateSnapshots[cKey] = snap
            }
            // 仅当本机仍是默认设置或导入的设置明确更新时才更新当前设置，不意外篡改现有费率
            if !snapshot.settings.hasCustomSharedSettings || incoming.settingsUpdatedAt > snapshot.settingsUpdatedAt {
                snapshot.settings = snapshot.settings.mergingSharedFields(from: incoming.settings)
                snapshot.settingsUpdatedAt = max(snapshot.settingsUpdatedAt, incoming.settingsUpdatedAt)
            }
        } else {
            let valid = incoming.entries.filter { DateKeyHelper.date(fromKey: $0.key) != nil }
            added = valid.count
            snapshot.entries = valid
            snapshot.deletedEntryDates = incoming.deletedEntryDates
            snapshot.cycleRateSnapshots = incoming.cycleRateSnapshots
            snapshot.settings = incoming.settings
            snapshot.settingsUpdatedAt = incoming.settingsUpdatedAt
        }

        saveToDisk()
        return ImportResult(addedCount: added, updatedCount: updated, totalCount: snapshot.entries.count)
    }
}
