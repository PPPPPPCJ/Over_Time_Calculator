import Foundation

public struct ImportResult: Equatable, Sendable {
    public let addedCount: Int
    public let updatedCount: Int
    public let totalCount: Int
}

public final class OvertimeStore: @unchecked Sendable {
    public let fileURL: URL
    public private(set) var snapshot: StoreSnapshot

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("OvertimeBar", isDirectory: true).appendingPathComponent("store.json")
    }

    public init(fileURL: URL = OvertimeStore.defaultStorageURL()) {
        self.fileURL = fileURL
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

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
            let decoded = try decoder.decode(StoreSnapshot.self, from: data)
            self.snapshot = decoded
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

    public func upsertEntry(_ entry: DailyEntry) {
        var copy = entry
        copy.updatedAt = Date()
        if copy.isEffectivelyEmpty {
            snapshot.entries.removeValue(forKey: copy.dateKey)
        } else {
            snapshot.entries[copy.dateKey] = copy
        }
        saveToDisk()
    }

    public func deleteEntry(for dateKey: String) {
        snapshot.entries.removeValue(forKey: dateKey)
        saveToDisk()
    }

    public func batchApply(
        dateKeys: [String],
        overtimeMinutes: Int,
        shiftTag: ShiftTag,
        overrideRateType: OvertimeRateType?,
        note: String
    ) {
        for key in dateKeys {
            guard DateKeyHelper.date(fromKey: key) != nil else { continue }
            var current = snapshot.entries[key] ?? DailyEntry(
                dateKey: key,
                rateType: DateKeyHelper.defaultRateType(forDateKey: key)
            )
            current.overtimeMinutes = max(0, overtimeMinutes)
            current.shiftTag = shiftTag
            current.rateType = overrideRateType ?? DateKeyHelper.defaultRateType(forDateKey: key)
            if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                current.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            current.updatedAt = Date()
            if current.isEffectivelyEmpty {
                snapshot.entries.removeValue(forKey: key)
            } else {
                snapshot.entries[key] = current
            }
        }
        saveToDisk()
    }

    public func updateSettings(_ settings: AppSettings) {
        snapshot.settings = settings
        saveToDisk()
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
        saveToDisk()
    }

    public func cancelTimer() {
        snapshot.activeTimer = nil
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
        snapshot.activeTimer = nil
        saveToDisk()
        return existing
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

        var added = 0
        var updated = 0

        if merge {
            for (key, entry) in incoming.entries {
                guard DateKeyHelper.date(fromKey: key) != nil else { continue }
                if snapshot.entries[key] != nil {
                    updated += 1
                } else {
                    added += 1
                }
                snapshot.entries[key] = entry
            }
            snapshot.settings = incoming.settings
        } else {
            let valid = incoming.entries.filter { DateKeyHelper.date(fromKey: $0.key) != nil }
            added = valid.count
            snapshot.entries = valid
            snapshot.settings = incoming.settings
        }

        saveToDisk()
        return ImportResult(addedCount: added, updatedCount: updated, totalCount: snapshot.entries.count)
    }
}
