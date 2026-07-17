import Foundation

/// Market session state as reported by Yahoo Finance.
enum MarketSession: String, Codable {
    case pre      = "PRE"
    case regular  = "REGULAR"
    case post     = "POST"
    case closed   = "CLOSED"
    case prePre   = "PREPRE"
    case postPost = "POSTPOST"

    /// Display label used for the extended-hours price tag on a row.
    var label: String? {
        switch self {
        case .pre, .prePre:     return "Vor"
        case .post, .postPost:  return "Nach"
        case .regular, .closed: return nil
        }
    }
}

/// Regular + pre/post-market prices from Yahoo's /v7/finance/quote batch.
struct ExtendedQuote: Codable, Equatable {
    let symbol: String
    let marketState: MarketSession
    let regularPrice: Double?
    let regularChangePercent: Double?
    let preMarketPrice: Double?
    let preMarketChangePercent: Double?
    let postMarketPrice: Double?
    let postMarketChangePercent: Double?

    /// Extended-hours price + % for the current session, or nil during regular/closed hours.
    var extendedPrice: (price: Double, changePercent: Double)? {
        switch marketState {
        case .pre, .prePre:
            if let p = preMarketPrice, let c = preMarketChangePercent { return (p, c) }
        case .post, .postPost:
            if let p = postMarketPrice, let c = postMarketChangePercent { return (p, c) }
        case .regular, .closed:
            return nil
        }
        return nil
    }
}
