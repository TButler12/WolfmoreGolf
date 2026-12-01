// Shared guard functions for Best Ball Nassau-submit routing.
// Extracted for testability; used by GameViewController at submit time.

/// Returns true when the given matchId should receive a Remote Nassau submission.
/// Returns false for Best Ball matches — they use a separate submission path and must
/// never receive Nassau-path (team = '') rows in remote_nassau_hole_scores.
func shouldUseNassauSubmit(
    matchId: String,
    bestBallTeamMap: [String: [String: String]]
) -> Bool {
    return bestBallTeamMap[matchId] == nil
}
