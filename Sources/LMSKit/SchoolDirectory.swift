import Foundation

/// One school in the shared list (`schools.json` at the top of the public repo): its SEQTA Engage address and, if it
/// has one, its My Student Account (lunch orders) address. Addresses are public school websites, never personal data.
public struct SchoolListing: Codable, Hashable, Sendable, Identifiable {
    public let name: String
    /// Suburb and state, such as "Claremont WA", to tell apart schools with similar names.
    public let location: String?
    /// Other names people search by, such as an abbreviation.
    public let aliases: [String]?
    public let seqta: School
    /// The school's My Student Account address, as the lunch-order sign-in accepts it.
    public let msa: String?
    public var id: URL { seqta.url }
    public init(name: String, location: String? = nil, aliases: [String]? = nil, seqta: School, msa: String? = nil) {
        self.name = name; self.location = location; self.aliases = aliases; self.seqta = seqta; self.msa = msa
    }
}

/// The list of known schools, searched by name, place, abbreviation or address.
public struct SchoolDirectory: Sendable, Equatable {
    public let schools: [SchoolListing]
    public init(schools: [SchoolListing]) { self.schools = schools.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    /// Reads `{"schools": [...]}`. A listing with a bad address is skipped, so one mistake doesn't hide every school.
    public init(json data: Data) throws {
        struct Lenient: Decodable { let value: SchoolListing?; init(from d: Decoder) throws { value = try? SchoolListing(from: d) } }
        struct File: Decodable { let schools: [Lenient] }
        self.init(schools: try JSONDecoder().decode(File.self, from: data).schools.compactMap(\.value))
    }

    /// Schools matching every word typed, in name order. Punctuation, case and accents are ignored, so "ladies college"
    /// finds "Ladies' College"; a word matches the start of any word in the name, place, aliases or address.
    public func search(_ query: String) -> [SchoolListing] {
        let terms = Self.words(query)
        guard !terms.isEmpty else { return [] }
        return schools.filter { listing in
            let haystack = Self.words(([listing.name, listing.location ?? "", listing.seqta.url.host ?? ""] + (listing.aliases ?? [])).joined(separator: " "))
            return terms.allSatisfy { term in haystack.contains { $0.hasPrefix(term) } }
        }
    }

    /// The listing for a school address, to find its lunch-order site once signed in.
    public func listing(for school: School) -> SchoolListing? { schools.first { $0.seqta == school } }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_AU"))
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}

public extension School {
    /// An address as a person types it: "engage.school.edu.au" gets `https://` added. Otherwise as strict as `init(_:)`.
    init(typed input: String) throws {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        try self.init(text.contains("://") ? text : "https://" + text)
    }
}
