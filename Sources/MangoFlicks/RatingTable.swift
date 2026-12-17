import Foundation

// iTunes rating codes (the iTunEXTC atom: "scheme|label|value|"), per country, for films and TV.
// Values follow the table Subler ships (github.com/SublerApp/Subler, Resources/Ratings.json).
enum RatingTable {
    struct Entry { let scheme: String; let label: String; let value: String; let movie: Bool; let tv: Bool }

    static let byCountry: [String: [Entry]] = [
        "US": [
            Entry(scheme: "mpaa", label: "NR", value: "000", movie: true, tv: false),
            Entry(scheme: "mpaa", label: "G", value: "100", movie: true, tv: false),
            Entry(scheme: "mpaa", label: "PG", value: "200", movie: true, tv: false),
            Entry(scheme: "mpaa", label: "PG-13", value: "300", movie: true, tv: false),
            Entry(scheme: "mpaa", label: "R", value: "400", movie: true, tv: false),
            Entry(scheme: "mpaa", label: "NC-17", value: "500", movie: true, tv: false),
            Entry(scheme: "us-tv", label: "TV-Y", value: "100", movie: false, tv: true),
            Entry(scheme: "us-tv", label: "TV-Y7", value: "200", movie: false, tv: true),
            Entry(scheme: "us-tv", label: "TV-G", value: "300", movie: false, tv: true),
            Entry(scheme: "us-tv", label: "TV-PG", value: "400", movie: false, tv: true),
            Entry(scheme: "us-tv", label: "TV-14", value: "500", movie: false, tv: true),
            Entry(scheme: "us-tv", label: "TV-MA", value: "600", movie: false, tv: true),
        ],
        "AU": [
            Entry(scheme: "au-movie", label: "G", value: "100", movie: true, tv: false),
            Entry(scheme: "au-movie", label: "PG", value: "200", movie: true, tv: false),
            Entry(scheme: "au-movie", label: "M", value: "350", movie: true, tv: false),
            Entry(scheme: "au-movie", label: "MA15+", value: "375", movie: true, tv: false),
            Entry(scheme: "au-movie", label: "R18+", value: "400", movie: true, tv: false),
            Entry(scheme: "au-tv", label: "P", value: "100", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "C", value: "200", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "G", value: "300", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "PG", value: "400", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "M", value: "500", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "MA15+", value: "550", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "AV15+", value: "575", movie: false, tv: true),
            Entry(scheme: "au-tv", label: "R18+", value: "160", movie: false, tv: true),
        ],
        "BR": [
            Entry(scheme: "br-movie", label: "L", value: "000", movie: true, tv: false),
            Entry(scheme: "br-movie", label: "12", value: "100", movie: true, tv: false),
            Entry(scheme: "br-movie", label: "14", value: "300", movie: true, tv: false),
            Entry(scheme: "br-movie", label: "16", value: "350", movie: true, tv: false),
            Entry(scheme: "br-movie", label: "18", value: "400", movie: true, tv: false),
        ],
        "CA": [
            Entry(scheme: "ca-movie", label: "G", value: "100", movie: true, tv: false),
            Entry(scheme: "ca-movie", label: "PG", value: "200", movie: true, tv: false),
            Entry(scheme: "ca-movie", label: "14A", value: "300", movie: true, tv: false),
            Entry(scheme: "ca-movie", label: "18A", value: "350", movie: true, tv: false),
            Entry(scheme: "ca-movie", label: "R", value: "400", movie: true, tv: false),
            Entry(scheme: "ca-movie", label: "A", value: "500", movie: true, tv: false),
            Entry(scheme: "ca-tv", label: "E", value: "000", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "C", value: "050", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "C8", value: "075", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "G", value: "100", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "PG", value: "200", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "14+", value: "300", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "18+", value: "350", movie: false, tv: true),
            Entry(scheme: "ca-tv", label: "21+", value: "500", movie: false, tv: true),
        ],
        "DE": [
            Entry(scheme: "de-movie", label: "Ab 0 Jahren", value: "075", movie: true, tv: false),
            Entry(scheme: "de-movie", label: "Ab 6 Jahren", value: "100", movie: true, tv: false),
            Entry(scheme: "de-movie", label: "Ab 12 Jahren", value: "200", movie: true, tv: false),
            Entry(scheme: "de-movie", label: "Ab 16 Jahren", value: "500", movie: true, tv: false),
            Entry(scheme: "de-movie", label: "Ab 18 Jahren", value: "600", movie: true, tv: false),
            Entry(scheme: "de-tv", label: "Ab 0 Jahren", value: "075", movie: false, tv: true),
            Entry(scheme: "de-tv", label: "Ab 6 Jahren", value: "100", movie: false, tv: true),
            Entry(scheme: "de-tv", label: "Ab 12 Jahren", value: "200", movie: false, tv: true),
            Entry(scheme: "de-tv", label: "Ab 16 Jahren", value: "500", movie: false, tv: true),
            Entry(scheme: "de-tv", label: "Ab 18 Jahren", value: "600", movie: false, tv: true),
        ],
        "FR": [
            Entry(scheme: "fr-movie", label: "Tout public", value: "000", movie: true, tv: true),
            Entry(scheme: "fr-movie", label: "-10", value: "100", movie: true, tv: true),
            Entry(scheme: "fr-movie", label: "-12", value: "300", movie: true, tv: true),
            Entry(scheme: "fr-movie", label: "-16", value: "375", movie: true, tv: true),
            Entry(scheme: "fr-movie", label: "-18", value: "400", movie: true, tv: true),
        ],
        "IT": [
            Entry(scheme: "it-movie", label: "T", value: "100", movie: true, tv: false),
            Entry(scheme: "it-movie", label: "VPA", value: "125", movie: true, tv: false),
            Entry(scheme: "it-movie", label: "VM10", value: "150", movie: true, tv: false),
            Entry(scheme: "it-movie", label: "VM12", value: "200", movie: true, tv: false),
            Entry(scheme: "it-movie", label: "VM14", value: "325", movie: true, tv: false),
            Entry(scheme: "it-movie", label: "VM18", value: "400", movie: true, tv: false),
        ],
        "IE": [
            Entry(scheme: "ie-movie", label: "Not Rated", value: "000", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "G", value: "100", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "PG", value: "200", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "12", value: "300", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "15", value: "350", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "16", value: "375", movie: true, tv: false),
            Entry(scheme: "ie-movie", label: "18", value: "400", movie: true, tv: false),
            Entry(scheme: "ie-tv", label: "G", value: "100", movie: false, tv: true),
            Entry(scheme: "ie-tv", label: "PG", value: "350", movie: false, tv: true),
            Entry(scheme: "ie-tv", label: "12", value: "400", movie: false, tv: true),
            Entry(scheme: "ie-tv", label: "15", value: "500", movie: false, tv: true),
            Entry(scheme: "ie-tv", label: "18", value: "600", movie: false, tv: true),
        ],
        "JP": [
            Entry(scheme: "jp-movie", label: "G", value: "100", movie: true, tv: false),
            Entry(scheme: "jp-movie", label: "PG12", value: "200", movie: true, tv: false),
            Entry(scheme: "jp-movie", label: "R15+", value: "300", movie: true, tv: false),
            Entry(scheme: "jp-movie", label: "R18+", value: "400", movie: true, tv: false),
        ],
        "MX": [
            Entry(scheme: "mx-movie", label: "AA", value: "000", movie: true, tv: false),
            Entry(scheme: "mx-movie", label: "A", value: "100", movie: true, tv: false),
            Entry(scheme: "mx-movie", label: "B", value: "300", movie: true, tv: false),
            Entry(scheme: "mx-movie", label: "B-15", value: "500", movie: true, tv: false),
            Entry(scheme: "mx-movie", label: "C", value: "600", movie: true, tv: false),
        ],
        "NL": [
            Entry(scheme: "nl-movie", label: "AL/G", value: "000", movie: true, tv: true),
            Entry(scheme: "nl-movie", label: "6", value: "100", movie: true, tv: true),
            Entry(scheme: "nl-movie", label: "9", value: "200", movie: true, tv: true),
            Entry(scheme: "nl-movie", label: "12", value: "300", movie: true, tv: true),
            Entry(scheme: "nl-movie", label: "16", value: "500", movie: true, tv: true),
            Entry(scheme: "nl-movie", label: "18", value: "600", movie: true, tv: true),
        ],
        "NZ": [
            Entry(scheme: "nz-movie", label: "G", value: "100", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "PG", value: "200", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "M", value: "300", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "R13", value: "325", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "RP13", value: "325", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "R15", value: "350", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "R16", value: "375", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "RP16", value: "375", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "R18", value: "400", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "R", value: "500", movie: true, tv: true),
            Entry(scheme: "nz-movie", label: "U", value: "900", movie: true, tv: true),
        ],
        "SE": [
            Entry(scheme: "se-movie", label: "Barntillåten", value: "000", movie: true, tv: true),
            Entry(scheme: "se-movie", label: "Från 7 År", value: "125", movie: true, tv: true),
            Entry(scheme: "se-movie", label: "Från 11 År", value: "225", movie: true, tv: true),
            Entry(scheme: "se-movie", label: "Från 15 År", value: "400", movie: true, tv: true),
        ],
        "CH": [
            Entry(scheme: "ch-movie", label: "0", value: "050", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "6", value: "075", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "7", value: "125", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "10", value: "150", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "12", value: "200", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "14", value: "325", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "16", value: "375", movie: true, tv: false),
            Entry(scheme: "ch-movie", label: "18", value: "400", movie: true, tv: false),
        ],
        "GB": [
            Entry(scheme: "uk-movie", label: "NR", value: "000", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "U", value: "100", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "Uc", value: "150", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "PG", value: "200", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "12", value: "300", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "12A", value: "325", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "15", value: "350", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "18", value: "400", movie: true, tv: true),
            Entry(scheme: "uk-tv", label: "Caution", value: "500", movie: false, tv: true),
            Entry(scheme: "uk-movie", label: "R18", value: "600", movie: true, tv: true),
            Entry(scheme: "uk-movie", label: "E", value: "0", movie: true, tv: true),
        ],
        "RU": [
            Entry(scheme: "ru-movie", label: "0+", value: "000", movie: true, tv: true),
            Entry(scheme: "ru-movie", label: "6+", value: "150", movie: true, tv: true),
            Entry(scheme: "ru-movie", label: "12+", value: "200", movie: true, tv: true),
            Entry(scheme: "ru-movie", label: "16+", value: "375", movie: true, tv: true),
            Entry(scheme: "ru-movie", label: "18+", value: "400", movie: true, tv: true),
        ],
        "PH": [
            Entry(scheme: "ph-movie", label: "G", value: "100", movie: true, tv: true),
            Entry(scheme: "ph-movie", label: "PG", value: "300", movie: true, tv: true),
            Entry(scheme: "ph-movie", label: "R-13", value: "325", movie: true, tv: true),
            Entry(scheme: "ph-movie", label: "R-16", value: "375", movie: true, tv: true),
            Entry(scheme: "ph-movie", label: "R-18", value: "400", movie: true, tv: true),
        ],
        "HK": [
            Entry(scheme: "hk-movie", label: "第i類", value: "100", movie: true, tv: true),
            Entry(scheme: "hk-movie", label: "第ii類", value: "400", movie: true, tv: true),
        ],
        "CZ": [
            Entry(scheme: "cz-movies", label: "U", value: "100", movie: true, tv: true),
            Entry(scheme: "cz-movies", label: "12+", value: "200", movie: true, tv: true),
            Entry(scheme: "cz-movies", label: "15+", value: "350", movie: true, tv: true),
            Entry(scheme: "cz-movies", label: "18+", value: "400", movie: true, tv: true),
        ],
        "IN": [
            Entry(scheme: "in-movies", label: "U", value: "000", movie: true, tv: false),
            Entry(scheme: "in-movies", label: "UA", value: "200", movie: true, tv: false),
            Entry(scheme: "in-movies", label: "A", value: "500", movie: true, tv: false),
            Entry(scheme: "in-movies", label: "S", value: "600", movie: true, tv: false),
            Entry(scheme: "in-tv", label: "U", value: "100", movie: false, tv: true),
            Entry(scheme: "in-tv", label: "UA", value: "200", movie: false, tv: true),
            Entry(scheme: "in-tv", label: "A", value: "600", movie: false, tv: true),
            Entry(scheme: "in-tv", label: "S", value: "800", movie: false, tv: true),
        ],
    ]

    /// The country used for ratings: the Mac's region if the table knows it, else the US.
    static var homeCountry: String {
        let chosen = AppSettings.ratingsCountry
        if !chosen.isEmpty, byCountry[chosen] != nil { return chosen }
        let region = Locale.current.region?.identifier ?? "US"
        return byCountry[region] != nil ? region : "US"
    }

    /// Ratings that apply to films or to TV in a country, in order.
    static func entries(_ country: String, tv: Bool) -> [Entry] {
        let all = byCountry[country] ?? []
        let fit = all.filter { tv ? $0.tv : $0.movie }
        return fit.isEmpty ? all : fit
    }

    /// Matches a certification as TMDb gives it ("15", "Btl", "PG-13", "TV-MA") to the table's label.
    static func match(_ cert: String, country: String, tv: Bool) -> Entry? {
        let list = entries(country, tv: tv)
        let c = cert.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty, !list.isEmpty else { return nil }
        if let e = list.first(where: { $0.label.caseInsensitiveCompare(c) == .orderedSame }) { return e }
        let digits = c.filter(\.isNumber)
        if !digits.isEmpty, let e = list.first(where: { $0.label.filter(\.isNumber) == digits }) { return e }
        // Ratings for all ages: "Btl", "AL", "U", "Tout public", "0".
        if ["btl", "al", "u", "tp", "tout public", "g", "0", "all"].contains(c.lowercased()) {
            return list.first(where: { $0.label != "NR" && $0.label != "Not Rated" && $0.label != "E" })
        }
        return nil
    }

    /// The iTunEXTC value the TV app reads, e.g. "uk-movie|15|350|".
    static func itunesValue(label: String, country: String, tv: Bool) -> String? {
        guard let e = entries(country, tv: tv).first(where: { $0.label == label }) else { return nil }
        return "\(e.scheme)|\(e.label)|\(e.value)|"
    }
}
