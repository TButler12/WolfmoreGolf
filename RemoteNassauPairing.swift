import Foundation

// Shared pairing engine for Remote Nassau.
//
// Same course  → slot index == physical hole index (index 0 = hole 1, etc.).
// Different    → each nine is sorted by HC rank; hardest vs hardest.
//                All 9 front + 9 back slots are always returned.
//                Unplayed holes have nil grossA/grossB and winner == .noResult.
//
// Use this in both the live view and the final scorer so mid-round pairings
// never shift as holes are added, and live / final results always agree.

enum RemoteNassauPairing {

    struct Slot {
        let hcRank: Int         // 1-based within the nine (1 = hardest)
        let indexA: Int         // 0-based hole array index in round A
        let indexB: Int         // 0-based hole array index in round B
        let grossA: Int?
        let grossB: Int?
        let netA: Int?
        let netB: Int?
        let parA: Int?
        let parB: Int?
        let strokesA: Int       // HC strokes A receives on this hole
        let strokesB: Int       // HC strokes B receives on this hole
        let winner: RemoteHoleWinner
    }

    /// Build all 18 fixed slots for a pair of rounds.
    /// `sameCourse` true  → slots are in physical hole order.
    /// `sameCourse` false → slots are in HC-rank order within each nine.
    static func buildSlots(a: SharedRound, b: SharedRound, sameCourse: Bool) -> [Slot] {
        let lowerCH  = min(a.courseHandicap, b.courseHandicap)
        let aStrokes = max(0, a.courseHandicap - lowerCH)
        let bStrokes = max(0, b.courseHandicap - lowerCH)
        return buildNineSlots(a: a, b: b, range: 0..<9,  aStrokes: aStrokes, bStrokes: bStrokes, sameCourse: sameCourse)
             + buildNineSlots(a: a, b: b, range: 9..<18, aStrokes: aStrokes, bStrokes: bStrokes, sameCourse: sameCourse)
    }

    /// Par-first pairing for different-course matches (v2).
    /// Groups holes by par, pairs hardest-to-hardest within each par group,
    /// pairs leftovers by closest par (never 3↔5 if avoidable), then sorts
    /// the 9 resulting pairs by HC-sum ascending (tiebreak: lower min-HC first).
    /// Returns exactly 9 (indexA, indexB) pairs for the given nine.
    static func parFirstPairedIndices(
        parsA: [Int], hcsA: [Int],
        parsB: [Int], hcsB: [Int],
        range: Range<Int>
    ) -> [(indexA: Int, indexB: Int)] {
        struct H { let index: Int; let par: Int; let hc: Int }

        var byParA = [Int: [H]]()
        var byParB = [Int: [H]]()
        for i in range {
            let h = H(index: i, par: parsA[safe: i] ?? 4, hc: hcsA[safe: i] ?? 99)
            byParA[h.par, default: []].append(h)
        }
        for i in range {
            let h = H(index: i, par: parsB[safe: i] ?? 4, hc: hcsB[safe: i] ?? 99)
            byParB[h.par, default: []].append(h)
        }
        for k in byParA.keys { byParA[k]!.sort { $0.hc < $1.hc } }
        for k in byParB.keys { byParB[k]!.sort { $0.hc < $1.hc } }

        var pairs  = [(indexA: Int, indexB: Int)]()
        var leftA  = [H]()
        var leftB  = [H]()

        for par in [3, 4, 5] {
            let ga = byParA[par] ?? []
            let gb = byParB[par] ?? []
            let n  = min(ga.count, gb.count)
            for i in 0..<n { pairs.append((ga[i].index, gb[i].index)) }
            leftA += Array(ga.dropFirst(n))
            leftB += Array(gb.dropFirst(n))
        }

        // Pair leftovers: minimize |parA - parB|, then HC-sum (avoids 3↔5 if a 3↔4 or 4↔5 exists)
        while !leftA.isEmpty && !leftB.isEmpty {
            var bi = 0, bj = 0, bPD = Int.max, bSum = Int.max
            for i in leftA.indices {
                for j in leftB.indices {
                    let pd  = abs(leftA[i].par - leftB[j].par)
                    let sum = leftA[i].hc + leftB[j].hc
                    if pd < bPD || (pd == bPD && sum < bSum) { bi = i; bj = j; bPD = pd; bSum = sum }
                }
            }
            pairs.append((leftA.remove(at: bi).index, leftB.remove(at: bj).index))
        }

        // Sort hardest pair first: ascending HC-sum, tiebreak ascending min-HC
        pairs.sort { a, b in
            let sA = (hcsA[safe: a.indexA] ?? 99) + (hcsB[safe: a.indexB] ?? 99)
            let sB = (hcsA[safe: b.indexA] ?? 99) + (hcsB[safe: b.indexB] ?? 99)
            if sA != sB { return sA < sB }
            return min(hcsA[safe: a.indexA] ?? 99, hcsB[safe: a.indexB] ?? 99)
                 < min(hcsA[safe: b.indexA] ?? 99, hcsB[safe: b.indexB] ?? 99)
        }
        return pairs
    }

    // Converts a raw HC value to its 1-based rank (1 = hardest) within the full hcs array.
    // For standard 1…n sets rank == value; for extended 9-hole sets (odd/even) it's sorted position.
    private static func hcRank(of raw: Int, in hcs: [Int]) -> Int {
        let sorted = hcs.filter { $0 > 0 }.sorted()
        return sorted.firstIndex(of: raw).map { $0 + 1 } ?? STANDARD_HOLES
    }

    /// Indices within `range` sorted by ascending HC value (hardest first).
    /// Used by the live view to look up which physical hole occupies each fixed slot.
    static func hcSortedIndices(hcs: [Int], range: Range<Int>) -> [Int] {
        range.sorted { i, j in
            let hi = hcs[safe: i] ?? 99
            let hj = hcs[safe: j] ?? 99
            return hi == hj ? i < j : hi < hj
        }
    }

    // MARK: - Stored pairing helpers

    /// Computes the canonical 18-pair pairing for two different courses and returns it as
    /// [[courseA_idx, courseB_idx] × 18] (front 9 first).  Returns nil when either course
    /// is not in the library or both courses are the same (physical-order match: no storage needed).
    static func computeStoredPairing(courseAName: String, courseBName: String) -> [[Int]]? {
        let norm = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard let profA = CourseLibrary.shared.courses.first(where: { norm($0.name) == norm(courseAName) }),
              let profB = CourseLibrary.shared.courses.first(where: { norm($0.name) == norm(courseBName) })
        else { return nil }
        guard profA.id != profB.id else { return nil }
        let front = parFirstPairedIndices(parsA: profA.pars, hcsA: profA.hcs,
                                          parsB: profB.pars, hcsB: profB.hcs, range: 0..<9)
        let back  = parFirstPairedIndices(parsA: profA.pars, hcsA: profA.hcs,
                                          parsB: profB.pars, hcsB: profB.hcs, range: 9..<18)
        return (front + back).map { [$0.indexA, $0.indexB] }
    }

    /// Computes the canonical 18-pair pairing directly from HC/par arrays (no CourseLibrary lookup).
    /// Used when stored arrays are present but course names don't match the library.
    static func computePairingFromArrays(parsA: [Int], hcsA: [Int], parsB: [Int], hcsB: [Int]) -> [[Int]] {
        let front = parFirstPairedIndices(parsA: parsA, hcsA: hcsA, parsB: parsB, hcsB: hcsB, range: 0..<9)
        let back  = parFirstPairedIndices(parsA: parsA, hcsA: hcsA, parsB: parsB, hcsB: hcsB, range: 9..<18)
        return (front + back).map { [$0.indexA, $0.indexB] }
    }

    /// Returns true when `pairing` looks like a complete, well-formed stored pairing.
    static func isValidStoredPairing(_ pairing: [[Int]]?) -> Bool {
        guard let p = pairing, p.count == 18 else { return false }
        return p.allSatisfy { $0.count == 2 }
    }

    // MARK: - Private

    private static func buildNineSlots(
        a: SharedRound, b: SharedRound,
        range: Range<Int>,
        aStrokes: Int, bStrokes: Int,
        sameCourse: Bool
    ) -> [Slot] {
        if sameCourse {
            return range.map { i in
                makeSlot(a: a, b: b, aIdx: i, bIdx: i,
                         rank: i - range.lowerBound + 1,
                         aStrokes: aStrokes, bStrokes: bStrokes)
            }
        } else {
            let aOrder = hcSortedIndices(hcs: a.hcs, range: range)
            let bOrder = hcSortedIndices(hcs: b.hcs, range: range)
            return (0..<9).map { r in
                makeSlot(a: a, b: b, aIdx: aOrder[r], bIdx: bOrder[r],
                         rank: r + 1,
                         aStrokes: aStrokes, bStrokes: bStrokes)
            }
        }
    }

    private static func makeSlot(
        a: SharedRound, b: SharedRound,
        aIdx: Int, bIdx: Int, rank: Int,
        aStrokes: Int, bStrokes: Int
    ) -> Slot {
        let grossA: Int? = aIdx < a.scores.count ? a.scores[aIdx] : nil
        let grossB: Int? = bIdx < b.scores.count ? b.scores[bIdx] : nil
        let hcA   = a.hcs[safe: aIdx] ?? STANDARD_HOLES
        let hcB   = b.hcs[safe: bIdx] ?? STANDARD_HOLES
        let popsA = NassauEngine.pops(for: aStrokes, strokeIndex: hcRank(of: hcA == 0 ? STANDARD_HOLES : hcA, in: a.hcs))
        let popsB = NassauEngine.pops(for: bStrokes, strokeIndex: hcRank(of: hcB == 0 ? STANDARD_HOLES : hcB, in: b.hcs))
        let netA  = grossA.map { $0 - popsA }
        let netB  = grossB.map { $0 - popsB }
        let parA  = a.pars[safe: aIdx]
        let parB  = b.pars[safe: bIdx]
        let winner: RemoteHoleWinner
        if let na = netA, let nb = netB {
            if let pa = parA, let pb = parB {
                let relA = na - pa, relB = nb - pb
                if relA < relB      { winner = .playerA }
                else if relB < relA { winner = .playerB }
                else                { winner = .tie }
            } else {
                if na < nb      { winner = .playerA }
                else if nb < na { winner = .playerB }
                else            { winner = .tie }
            }
        } else {
            winner = .noResult
        }
        return Slot(hcRank: rank, indexA: aIdx, indexB: bIdx,
                    grossA: grossA, grossB: grossB,
                    netA: netA, netB: netB,
                    parA: parA, parB: parB,
                    strokesA: popsA, strokesB: popsB,
                    winner: winner)
    }
}

