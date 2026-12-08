import Foundation

enum CourseValidationError: Error, Equatable {
    case noHoleData
    case wrongHoleCount(got: Int, expected: Int)
    case invalidPar(hole: Int, par: Int)
    case duplicateHandicap(value: Int)
    case handicapOutOfRange(hole: Int, value: Int, max: Int)
    case missingHandicaps
}

enum CourseValidationWarning: Equatable {
    // 9-hole course whose HC set isn't the standard 1–9.
    // Common for courses that publish odd (1,3,…,17) or even (2,4,…,18) numbers
    // from their 18-hole layout. The original values are kept for display;
    // relative rank is used for stroke allocation and remote-match pairing.
    case nonStandardNineHoleHandicaps
    // One or more holes have par 6 or 7 — unusual but valid (e.g. some par-7 holes exist).
    // Surfaces as a warning so accidental typos (8 → 7) get a second look.
    case highPar
}

extension CourseValidationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noHoleData:
            return "No hole data available for this course."
        case .wrongHoleCount(let got, let expected):
            return "Expected \(expected) holes, got \(got)"
        case .invalidPar(let hole, let par):
            return "Hole \(hole): par \(par) is invalid (must be 3–7)"
        case .duplicateHandicap(let value):
            return "Handicap \(value) appears more than once"
        case .handicapOutOfRange(let hole, let value, let max):
            return "Hole \(hole): handicap index \(value) is out of range (must be 1–\(max))"
        case .missingHandicaps:
            return "One or more holes are missing a handicap index"
        }
    }
}

struct CourseValidator {
    // Returns nil if valid, otherwise the first validation error found.
    static func validate(pars: [Int], handicaps: [Int]) -> CourseValidationError? {
        let n = pars.count
        guard n == handicaps.count else {
            return .wrongHoleCount(got: handicaps.count, expected: n)
        }
        for (i, par) in pars.enumerated() where !(3...7).contains(par) {
            return .invalidPar(hole: i + 1, par: par)
        }
        // 9-hole courses may publish HC values drawn from an 18-hole layout
        // (odd set 1,3,…,17 or even set 2,4,…,18).  Accept any unique positive
        // value up to 18; relative rank is what matters for stroke allocation.
        let maxAllowed = n == 9 ? 18 : n
        var seen = Set<Int>()
        for (i, hc) in handicaps.enumerated() {
            guard (1...maxAllowed).contains(hc) else {
                return .handicapOutOfRange(hole: i + 1, value: hc, max: maxAllowed)
            }
            guard seen.insert(hc).inserted else {
                return .duplicateHandicap(value: hc)
            }
        }
        return nil
    }

    // Returns informational warnings for valid data that looks unusual.
    // A warning never blocks import — the caller decides whether to surface it.
    static func warnings(pars: [Int], handicaps: [Int]) -> [CourseValidationWarning] {
        guard validate(pars: pars, handicaps: handicaps) == nil else { return [] }
        var ws: [CourseValidationWarning] = []
        if pars.contains(where: { $0 >= 6 }) { ws.append(.highPar) }
        if pars.count == 9, Set(handicaps) != Set(1...9) { ws.append(.nonStandardNineHoleHandicaps) }
        return ws
    }

    // Builds pars and handicaps arrays from the holes endpoint response.
    // Accepts 9- or 18-hole courses only; anything else (including 0) returns noHoleData.
    static func buildArrays(
        from holes: [OpenGolfHoleData]
    ) -> Result<(pars: [Int], handicaps: [Int]), CourseValidationError> {
        guard holes.count == 9 || holes.count == 18 else {
            return .failure(.noHoleData)
        }
        let pars = holes.map { $0.par }
        let rawHcs = holes.map { $0.handicapIndex }
        guard rawHcs.allSatisfy({ $0 != nil }) else {
            return .failure(.missingHandicaps)
        }
        let handicaps = rawHcs.map { $0! }
        if let err = validate(pars: pars, handicaps: handicaps) {
            return .failure(err)
        }
        return .success((pars: pars, handicaps: handicaps))
    }
}
