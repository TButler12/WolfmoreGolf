import Foundation

// MARK: - Score input types

/// A member's score on one hole. Must be explicit about the difference between
/// "nothing entered yet" and "player picked up".
enum MemberHoleScore: Equatable {
    case pending    // card not submitted — excluded from round total (roundTotal returns nil)
    case pickup     // explicit pickup — contributes 0 points to the round
    case gross(Int)
}

/// A pro's score on one hole. The caller is responsible for converting DB data:
/// holes after withdrew_after_hole become .withdrawn; unentered holes are .pending.
/// Use proScore(gross:holeNumber:withdrawnAfterHole:) as a convenience builder.
enum ProHoleScore: Equatable {
    case pending    // organizer has not entered this hole yet — excluded from round total
    case withdrawn  // pro withdrew before this hole — counts as par (included in round)
    case gross(Int)
}

// MARK: - Points scale

struct PickAProPointsScale: Equatable {
    var bogeyOrWorse: Int = 0
    var par:          Int = 1
    var birdie:       Int = 2
    var eagle:        Int = 3
    var albatross:    Int = 4

    static let standard = PickAProPointsScale()
}

// MARK: - Counting rounds

enum PickAProCountingRounds: String {
    case sat, sun, both
}

// MARK: - Engine

enum PickAProScoringEngine {

    // MARK: Member (NET at home course)

    /// Strokes received by a member on one hole.
    /// Plus handicaps (stored as negative) give strokes back on the easiest holes.
    /// Delegates to BestBallEngine.rawStrokes — one stroke-allocation implementation.
    static func memberStrokes(memberHC: Int, holeHCRank: Int) -> Int {
        BestBallEngine.rawStrokes(effectiveHC: memberHC, holeRank: holeHCRank)
    }

    /// Pick-a-Pro Stableford points for a member on one hole.
    /// Formula: max(0, par + 1 − net) capped at 4.
    ///   .pending → nil  (card not submitted; excluded from round total)
    ///   .pickup  → 0    (explicit pickup; included in round total)
    ///   .gross   → computed net points
    static func memberHolePoints(
        _ score: MemberHoleScore,
        par: Int,
        memberHC: Int,
        holeHCRank: Int,
        scale: PickAProPointsScale = .standard
    ) -> Int? {
        switch score {
        case .pending:      return nil
        case .pickup:       return 0
        case .gross(let g):
            let net = g - memberStrokes(memberHC: memberHC, holeHCRank: holeHCRank)
            return points(net: net, par: par, scale: scale)
        }
    }

    // MARK: Pro (GROSS at tour course)

    /// Convenience builder: converts raw DB values to ProHoleScore.
    /// Holes past withdrawnAfterHole become .withdrawn; nil gross without
    /// a withdrawal reason becomes .pending (not yet entered by organizer).
    static func proScore(
        gross: Int?,
        holeNumber: Int,
        withdrawnAfterHole: Int?
    ) -> ProHoleScore {
        if let w = withdrawnAfterHole, holeNumber > w { return .withdrawn }
        guard let g = gross else { return .pending }
        return .gross(g)
    }

    /// Pick-a-Pro Stableford points for a pro on one hole.
    ///   .pending   → nil         (not yet entered; excluded from round total)
    ///   .withdrawn → par points  (included in round total)
    ///   .gross     → computed gross points
    static func proHolePoints(
        _ score: ProHoleScore,
        par: Int,
        scale: PickAProPointsScale = .standard
    ) -> Int? {
        switch score {
        case .pending:      return nil
        case .withdrawn:    return points(net: par, par: par, scale: scale)
        case .gross(let g): return points(net: g,   par: par, scale: scale)
        }
    }

    // MARK: Team

    /// Element-wise sum. nil when either component is nil (either side pending).
    static func teamHolePoints(memberPoints: [Int?], proPoints: [Int?]) -> [Int?] {
        precondition(memberPoints.count == 18 && proPoints.count == 18,
                     "Both arrays must have exactly 18 elements")
        return zip(memberPoints, proPoints).map { m, p in
            guard let m, let p else { return nil }
            return m + p
        }
    }

    // MARK: Round total

    /// Sum of all 18 hole points. Returns nil if any hole is pending (card incomplete).
    /// Pickup holes (0 points) are included; pending holes are excluded from the total.
    static func roundTotal(_ holePoints: [Int?]) -> Int? {
        guard !holePoints.contains(where: { $0 == nil }) else { return nil }
        return holePoints.reduce(0) { $0 + $1! }
    }

    /// Returns the complete [Int] array when all 18 holes are entered, nil if any are pending.
    /// Call this before tieBreakResult to verify the round is complete.
    static func completedHolePoints(_ holePoints: [Int?]) -> [Int]? {
        guard !holePoints.contains(where: { $0 == nil }) else { return nil }
        return holePoints.map { $0! }
    }

    // MARK: Event total

    /// Combined score depending on which rounds count.
    /// Returns nil if any counting round is incomplete (any hole pending).
    static func eventTotal(
        satHolePoints: [Int?],
        sunHolePoints: [Int?],
        countingRounds: PickAProCountingRounds
    ) -> Int? {
        switch countingRounds {
        case .sat:
            return roundTotal(satHolePoints)
        case .sun:
            return roundTotal(sunHolePoints)
        case .both:
            guard let sat = roundTotal(satHolePoints),
                  let sun = roundTotal(sunHolePoints) else { return nil }
            return sat + sun
        }
    }

    // MARK: Tie-break

    /// The hole-point array for the final counting round (used as the tie-break source).
    /// For 'both', Sunday is the final round played.
    static func tieBreakRound(
        satHolePoints: [Int?],
        sunHolePoints: [Int?],
        countingRounds: PickAProCountingRounds
    ) -> [Int?] {
        switch countingRounds {
        case .sat:        return satHolePoints
        case .sun, .both: return sunHolePoints
        }
    }

    /// Compares two players on the final counting round's hole-by-hole points.
    /// Tie-break sequence: back 9 → last 6 → last 3 → last hole (holes 1–18 at indices 0–17).
    /// Returns positive if a wins, negative if b wins, 0 if still tied.
    /// Takes complete (non-nil) arrays. Use completedHolePoints(_:) to verify first.
    static func tieBreakResult(aHolePoints: [Int], bHolePoints: [Int]) -> Int {
        precondition(aHolePoints.count == 18 && bHolePoints.count == 18)
        for range: Range<Int> in [9..<18, 12..<18, 15..<18, 17..<18] {
            let diff = aHolePoints[range].reduce(0, +) - bHolePoints[range].reduce(0, +)
            if diff != 0 { return diff }
        }
        return 0
    }

    // MARK: Private

    private static func points(net: Int, par: Int, scale: PickAProPointsScale) -> Int {
        switch net - par {
        case ...(-3): return scale.albatross
        case    -2:   return scale.eagle
        case    -1:   return scale.birdie
        case     0:   return scale.par
        default:      return scale.bogeyOrWorse
        }
    }
}
