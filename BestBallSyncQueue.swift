import Foundation
import Network
import UIKit

extension NSNotification.Name {
    static let bestBallSyncQueueDidChange = NSNotification.Name("bestBallSyncQueueDidChange")
}

struct PendingBestBallOp: Codable {
    enum OpKind: String, Codable { case upsert, delete }
    var kind:         OpKind
    var matchId:      String
    var side:         String
    var team:         String
    var hole:         Int      // 1-based
    var grossScore:   Int?
    var pickUp:       Bool
    var handicap:     Int
    var playerHc:     Int?
    var playerName:   String?
    var attempts:     Int = 0
    var lastFailedAt: Date? = nil
}

final class BestBallSyncQueue {
    static let shared: BestBallSyncQueue = {
        let q = BestBallSyncQueue()
        q.startMonitoring()
        return q
    }()

    private let key: String
    private(set) var pending: [PendingBestBallOp] = []
    private var networkMonitor: NWPathMonitor?

    init(key: String = "bestBallSyncQueue_v1") {
        self.key = key
        load()
    }

    func enqueue(_ op: PendingBestBallOp) {
        pending.removeAll {
            $0.matchId == op.matchId && $0.side == op.side &&
            $0.team == op.team && $0.hole == op.hole
        }
        pending.append(op)
        save()
    }

    /// Enqueues an upsert for every already-scored hole for every linked player.
    /// Safe to call multiple times — enqueue() deduplicates by (matchId, side, team, hole).
    func enqueueBackfill(for game: GameData) {
        guard !game.remoteBestBallTeamMap.isEmpty else { return }
        for matchId in game.remoteMatchIds {
            guard let teamMap = game.remoteBestBallTeamMap[matchId],
                  let side = game.remoteNassauSideMap?[matchId] else { continue }
            for hole in 0..<game.totalHoles {
                // Only send holes the scorer explicitly committed via Update Scores.
                // seedScoresWithParsForActivePlayers fills g.scores with par for every hole
                // at app launch; holeCommitted remains false until Update Scores is tapped.
                guard game.holeCommitted[safe: hole] == true else { continue }
                let courseIdx = game.courseHoleIndex(for: hole)
                let hc = game.courseHCToPass[safe: courseIdx] ?? (courseIdx + 1)
                for (slot, uuid) in game.playerUUIDs.enumerated() {
                    guard game.playerActivated[safe: slot] == true else { continue }
                    guard let team = teamMap[uuid.uuidString] else { continue }
                    guard let gross = game.scores[safe: slot]?[safe: hole] ?? nil,
                          gross > 0 else { continue }
                    let playerHc = game.hcPlayers[safe: slot] ?? 0
                    let name = game.playerNames[safe: slot]
                    enqueue(PendingBestBallOp(
                        kind: .upsert,
                        matchId: matchId, side: side, team: team,
                        hole: hole + 1,
                        grossScore: gross, pickUp: false,
                        handicap: hc, playerHc: playerHc, playerName: name))
                }
            }
        }
    }

    // Clears per-op backoff then flushes immediately.
    // Call when connectivity is restored or the app comes to foreground —
    // events that make the previous failure reason irrelevant.
    func clearBackoffAndFlush() async {
        for i in pending.indices { pending[i].lastFailedAt = nil }
        await flush()
    }

    func flush() async {
        guard !pending.isEmpty else { return }
        var remaining: [PendingBestBallOp] = []
        for var op in pending {
            // Exponential backoff: 30s, 60s, 120s … capped at 1 hr.
            // Only active while connectivity is unchanged — callers that know
            // connectivity has changed should use clearBackoffAndFlush() instead.
            if let lastFailed = op.lastFailedAt {
                let backoff = min(30.0 * pow(2.0, Double(max(0, op.attempts - 1))), 3600.0)
                if -lastFailed.timeIntervalSinceNow < backoff {
                    remaining.append(op)
                    continue
                }
            }
            do {
                switch op.kind {
                case .upsert:
                    let sub = BestBallHoleSubmission(
                        team:       op.team,
                        grossScore: op.grossScore,
                        pickUp:     op.pickUp,
                        handicap:   op.handicap,
                        playerHc:   op.playerHc,
                        playerName: op.playerName)
                    try await SupabaseService.shared.submitBestBallHole(
                        matchId: op.matchId, side: op.side, hole: op.hole, submission: sub)
                case .delete:
                    try await SupabaseService.shared.clearBestBallHole(
                        matchId: op.matchId, side: op.side, team: op.team, hole: op.hole)
                }
            } catch {
                op.attempts += 1
                op.lastFailedAt = Date()
                remaining.append(op)   // never dropped — retried until it succeeds
            }
        }
        pending = remaining
        save()
    }

    // MARK: - App / network triggers

    private func startMonitoring() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)

        let monitor = NWPathMonitor()
        networkMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { await self?.clearBackoffAndFlush() }
        }
        monitor.start(queue: DispatchQueue(label: "com.wolfmore.bestball.netmon", qos: .utility))
    }

    @objc private func appDidBecomeActive() {
        Task { await clearBackoffAndFlush() }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let ops  = try? JSONDecoder().decode([PendingBestBallOp].self, from: data) else { return }
        pending = ops
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(pending) else { return }
        UserDefaults.standard.set(data, forKey: key)
        NotificationCenter.default.post(name: .bestBallSyncQueueDidChange, object: nil)
    }

    #if DEBUG
    func reset() {
        pending = []
        UserDefaults.standard.removeObject(forKey: key)
    }
    #endif
}
