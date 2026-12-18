import Foundation

enum HomeSection: String, CaseIterable, Identifiable {
    case wave, recipes, recent, recommendations, likes
    var id: String { rawValue }
}

struct HomeLayout: Codable, Equatable {
    private(set) var order: [HomeSection]
    private(set) var hidden: Set<HomeSection>

    init(order rawOrder: [HomeSection] = HomeSection.allCases, hidden rawHidden: Set<HomeSection> = []) {
        var seen = Set<HomeSection>()
        order = (rawOrder + HomeSection.allCases).filter { seen.insert($0).inserted }
        hidden = rawHidden
        if let first = order.first, hidden.count == order.count { hidden.remove(first) }
    }

    var visible: [HomeSection] { order.filter { !hidden.contains($0) } }

    mutating func setVisible(_ flag: Bool, for section: HomeSection) {
        if flag { hidden.remove(section) }
        else if visible.count > 1 { hidden.insert(section) }
    }

    // Same insertion-index semantics as SwiftUI's onMove, including multi-row selection.
    mutating func move(from offsets: IndexSet, to destination: Int) {
        guard !offsets.isEmpty, destination >= 0, destination <= order.count,
              offsets.allSatisfy({ order.indices.contains($0) }) else { return }
        let moved = offsets.map { order[$0] }
        let rest = order.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let insertion = destination - offsets.filter { $0 < destination }.count
        order = Array(rest.prefix(insertion)) + moved + Array(rest.dropFirst(insertion))
    }

    mutating func nudge(_ section: HomeSection, by difference: Int) {
        guard difference == -1 || difference == 1, let index = order.firstIndex(of: section),
              order.indices.contains(index + difference) else { return }
        order.swapAt(index, index + difference)
    }

    private enum CodingKeys: String, CodingKey { case order, hidden }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let order = (try? c.decode([String].self, forKey: .order)) ?? []
        let hidden = (try? c.decode([String].self, forKey: .hidden)) ?? []
        self.init(order: order.compactMap(HomeSection.init(rawValue:)), hidden: Set(hidden.compactMap(HomeSection.init(rawValue:))))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(order.map(\.rawValue), forKey: .order)
        try c.encode(hidden.map(\.rawValue).sorted(), forKey: .hidden)
    }

    private static let key = "volna.homeLayout.v1"
    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key), data.count < 8192,
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

struct AccentRGB: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }

    init?(hex: String) {
        guard let canonical = Self.canonical(hex), let rgb = UInt32(canonical.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    static func canonical(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        let chars = Array(digits.utf8)
        guard chars.count == 6, chars.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
        else { return nil }
        return "#" + digits.uppercased()
    }

    private var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrast(with other: AccentRGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    // UI uses the chosen RGB in the swatch; tint lightens it only as far as legibility requires.
    func legible(on background: AccentRGB, minimumContrast: Double = 4.5) -> Self {
        if contrast(with: background) >= minimumContrast { return self }
        var lower = 0.0, upper = 1.0
        func brightened(_ amount: Double) -> Self {
            Self(red: red + (1 - red) * amount, green: green + (1 - green) * amount, blue: blue + (1 - blue) * amount)
        }
        for _ in 0..<18 {
            let mid = (lower + upper) / 2
            if brightened(mid).contrast(with: background) < minimumContrast { lower = mid }
            else { upper = mid }
        }
        return brightened(upper)
    }
}

struct WavePreferences: Codable, Equatable {
    var genres: Set<String> = []
    var settings: [String: String] = [:]
    var seeds: [String] {
        let base = ["user:onyourwave"] + genres.sorted() + settings.keys.sorted().compactMap { settings[$0] }
        var seen = Set<String>()
        return base.filter { seen.insert($0).inserted }
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "wavePreferences"), data.count < 32_000,
              let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }
    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "wavePreferences") }
    }

    // Only revalidate groups whose provider catalogue was actually loaded. A network failure
    // must not erase a valid locally saved recipe or substitute imaginary station IDs.
    func restricted(availableGenres: Set<String>?, availableSettings: [String: Set<String>]?) -> Self {
        var result = self
        if let availableGenres { result.genres.formIntersection(availableGenres) }
        if let availableSettings {
            result.settings = settings.filter { availableSettings[$0.key]?.contains($0.value) == true }
        }
        return result
    }
}

struct WaveRecipe: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    let preferences: WavePreferences
}

struct WaveRecipeBook: Equatable {
    private(set) var recipes: [WaveRecipe]
    static let maxCount = 40
    static let maxNameLength = 42

    init(recipes: [WaveRecipe] = []) {
        var ids = Set<UUID>()
        self.recipes = recipes.prefix(Self.maxCount).compactMap {
            guard let name = Self.validName($0.name), ids.insert($0.id).inserted else { return nil }
            return WaveRecipe(id: $0.id, name: name, preferences: $0.preferences)
        }
    }

    static func validName(_ input: String) -> String? {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= maxNameLength,
              clean.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return clean
    }

    mutating func add(_ name: String, preferences: WavePreferences) -> Bool {
        guard recipes.count < Self.maxCount, let clean = Self.validName(name), !contains(clean, except: nil) else { return false }
        recipes.append(WaveRecipe(id: UUID(), name: clean, preferences: preferences))
        return true
    }

    mutating func rename(_ id: UUID, to name: String) -> Bool {
        guard let clean = Self.validName(name), let index = recipes.firstIndex(where: { $0.id == id }),
              !contains(clean, except: id) else { return false }
        recipes[index].name = clean
        return true
    }

    mutating func remove(_ id: UUID) { recipes.removeAll { $0.id == id } }

    private func contains(_ name: String, except: UUID?) -> Bool {
        recipes.contains { $0.id != except && $0.name.compare(name, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame }
    }

    private static let key = "volna.waveRecipes.v1"
    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key), data.count < 512_000,
              let recipes = try? JSONDecoder().decode([WaveRecipe].self, from: data) else { return Self() }
        return Self(recipes: recipes)
    }

    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(recipes) { defaults.set(data, forKey: Self.key) }
    }
}
