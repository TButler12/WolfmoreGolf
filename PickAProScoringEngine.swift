import Foundation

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

    /// Strokes received by member on one hole.
    /// Plus handicaps (stored as negative) give strokes back on the easiest holes.
    /// Delegates entirely to BestBallEngine.rawStrokes so there is one stroke-
    /// allocation implementation in the codebase.
    static func memberStrokes(memberHC: Int, holeHCRank: Int) -> Int {
        BestBallEngine.rawStrokes(effectiveHC: memberHC, holeRank: holeHCRank)
    }

    /// Pick-a-Pro Stableford points for a member on one hole.
    /// Formula: max(0, par + 1 − net) capped at 4.
    /// gross == nil (pickup / no return) → 0 points.
    static func memberHolePoints(
        gross: Int?,
        par: Int,
        memberHC: Int,
        holeHCRank: Int,
        scale: PickAProPointsScale = .standard
    ) -> Int {
        guard let gross = gross else { return 0 }
        let net = gross - memberStrokes(memberHC: memberHC, holeHCRank: holeHCRank)
        return points(net: net, par: par, scale: scale)
    }

    // MARK: Pro (GROSS at tour course)

    /// Pick-a-Pro Stableford points for a pro on one hole.
    /// gross == nil (not played — pro withdrew before this hole) → par points.
    static func proHolePoints(
        gross: Int?,
        par: Int,
        scale: PickAProPointsScale = .standard
    ) -> Int {
        points(net: gross ?? par, par: par, scale: scale)
    }

    // MARK: Team

    /// Element-wise sum of member and pro hole-point arrays.
    static func teamHolePoints(memberPoints: [Int], proPoints: [Int]) -> [Int] {
        precondition(memberPoints.count == 18 && proPoints.count == 18,
                     "Both arrays must have exactly 18 elements")
        return zip(memberPoints, proPoints).map(+)
    }

    /// Sum of all 18 hole points for a single round.
    static func roundTotal(_ holePoints: [Int]) -> Int {
        holePoints.reduce(0, +)
    }

    // MARK: Event total

    /// Combined score depending on which rounds count.
    static func eventTotal(
        satHolePoints: [Int],
        sunHolePoints: [Int],
        countingRounds: PickAProCountingRounds
    ) -> Int {
        switch countingRounds {
        case .sat:  return roundTotal(satHolePoints)
        case .sun:  return roundTotal(sunHolePoints)
        case .both: return roundTotal(satHolePoints) + roundTotal(sunHolePoints)
        }
    }

    // MARK: Tie-break

    /// Compares two players' hole-point arrays using the standard Pick-a-Pro
    /// tie-break sequence: back 9 → last 6 → last 3 → last hole.
    ///
    /// Returns positive if `a` wins, negative if `b` wins, 0 if still tied.
    /// Both arrays must have exactly 18 elements (holes 1–18 at indices 0–17).
    static func tieBreakResult(aHolePoints: [Int], bHolePoints: [Int]) -> Int {
        precondition(aHolePoints.count == 18 && bHolePoints.count == 18,
                     "Both arrays must have exactly 18 elements")
        // Ranges cover holes 10-18, 13-18, 16-18, 18 (0-based indices 9…17).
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
