import Foundation

/// Shows the word "fee" struck out and followed by "tax", except in names used by official government sources.
public enum FeeWording {
    /// The state's names, then the City of Loveland's.
    static let officialNames = ["Retail Delivery Fee", "Prearranged Ride Fee", "Road Usage Fee", "Bridge and Tunnel Impact Fee", "Fuels Impact Reduction Fee",
                                "Perfluoroalkyl and Polyfluoroalkyl Substances (PFAS) Fee", "Public Improvement Fee", "Retail Sales Fee",
                                "Daily Vehicle Rental Fee", "Congestion Impact Fee", "Waste Tire Fee", "Plug-In Electric Motor Vehicle Fee",
                                "Electric Motor Vehicle Road Usage Equalization Fee", "Keep Colorado Wild Pass Fee", "Other Vehicle Registration Fees"]

    public struct Part: Sendable, Equatable {
        public let text: String
        public let isStruck: Bool
    }

    public static func parts(of text: String) -> [Part] {
        var parts: [Part] = [], rest = text[...]
        func add(_ s: Substring, struck: Bool = false) { if !s.isEmpty { parts.append(Part(text: String(s), isStruck: struck)) } }
        let official = officialNames.flatMap { name in text.ranges(of: name) }
        for match in text.matches(of: /\b[Ff]ees?\b/) where !official.contains(where: { $0.overlaps(match.range) }) {
            add(rest[..<match.range.lowerBound])
            add(match.output, struck: true)
            let tax = match.output.hasSuffix("s") ? "axes" : "ax"
            add(" \(match.output.hasPrefix("F") ? "T" : "t")\(tax)"[...])
            rest = text[match.range.upperBound...]
        }
        add(rest)
        return parts
    }
}
