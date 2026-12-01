// Shared guard functions for Best Ball score-commit and Nassau-submit routing.
// Extracted for testability; used by GameViewController at submit time.

/// Returns the score value to actually write to g.scores when Update Scores is tapped.
///
/// When the scorecard shows par as a display default for an unscored hole
/// (GameViewController line 3150: `scoreFields[s].text = v.map(String.init) ?? String(par)`),
/// the user may tap Update Scores without having typed anything. This guard returns nil in
/// that case so the par hint is not committed as a real score, preventing spurious
/// Best Ball submissions for holes the scorer hasn't played yet.
func bestBallResolveCommitScore(
    displayedText: String?,
    existingScore: Int?,
    fieldIsDirty: Bool
) -> Int? {
    guard let text = displayedText, !text.isEmpty else { return existingScore }
    // No prior score and user didn't type → the field is showing a display default; leave nil.
    guard fieldIsDirty || existingScore != nil else { return nil }
    return Int(text)
}

/// Returns true when the given matchId should receive a Remote Nassau submission.
/// Returns false for Best Ball matches — they use a separate submission path and must
/// never receive Nassau-path (team = '') rows in remote_nassau_hole_scores.
func shouldUseNassauSubmit(
    matchId: String,
    bestBallTeamMap: [String: [String: String]]
) -> Bool {
    return bestBallTeamMap[matchId] == nil
}
