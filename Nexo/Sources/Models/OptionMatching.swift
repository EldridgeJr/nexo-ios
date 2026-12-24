import Foundation

/// Pairs the closings of one contract with its openings, first in, first out.
struct OptionMatching {
    struct Match: Equatable {
        /// Index into `openings`.
        let opening: Int
        /// Index into `closings`.
        let closing: Int
        let quantity: Double
    }

    /// Both chronological.
    let openings: [OptionOpening]
    let closings: [RealizedTrade]
    let matches: [Match]
    /// Closings that were opened, at least partly, before the imported period.
    let closingsWithoutOpening: Set<Int>

    init(closings: [RealizedTrade], openings: [OptionOpening]) {
        let openings = openings.sorted { ($0.day, $0.time) < ($1.day, $1.time) }
        let closings = closings.sorted { ($0.closeDay, $0.closeTime ?? "") < ($1.closeDay, $1.closeTime ?? "") }
        var remaining = openings.map(\.quantity)
        var next = 0
        var matches: [Match] = []
        var incomplete: Set<Int> = []

        for (index, closing) in closings.enumerated() {
            var open = closing.quantity
            // A later opening belongs to the next position, never to this closing.
            while open > 0, next < openings.count,
                  (openings[next].day, openings[next].time) <= (closing.closeDay, closing.closeTime ?? "") {
                let quantity = min(open, remaining[next])
                matches.append(Match(opening: next, closing: index, quantity: quantity))
                remaining[next] -= quantity
                open -= quantity
                if remaining[next] <= 0 { next += 1 }
            }
            if open > 0 { incomplete.insert(index) }
        }

        self.openings = openings
        self.closings = closings
        self.matches = matches
        self.closingsWithoutOpening = incomplete
    }
}
