import Foundation

struct PendingBestBallOp: Codable {
    enum OpKind: String, Codable { case upsert, delete }
    var kind:       OpKind
    var matchId:    String
    var side:       String
    var team:       String
    var hole:       Int      // 1-based
    var grossScore: Int?
    var pickUp:     Bool
    var handicap:   Int
    var playerHc:   Int?
    var playerName: String?
    var attempts:   Int = 0
}

final class BestBallSyncQueue {
    static let shared = BestBallSyncQueue()

    private let key: String
    private(set) var pending: [PendingBestBallOp] = []

    init(key: String = "bestBallSyncQueue_v1") {
        self.key = key
        load()
    }

    func enqueue(_ op: PendingBestBallOp) {
        // Deduplicate: replace any existing pending op for the same (matchId,side,team,hole)
        pending.removeAll {
            $0.matchId == op.matchId && $0.side == op.side &&
            $0.team == op.team && $0.hole == op.hole
        }
        pending.append(op)
        save()
    }

    func flush() async {
        guard !pending.isEmpty else { return }
        var remaining: [PendingBestBallOp] = []
        for var op in pending {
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
                if op.attempts < 10 { remaining.append(op) }
            }
        }
        pending = remaining
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let ops  = try? JSONDecoder().decode([PendingBestBallOp].self, from: data) else { return }
        pending = ops
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(pending) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    #if DEBUG
    func reset() {
        pending = []
        UserDefaults.standard.removeObject(forKey: key)
    }
    #endif
}
