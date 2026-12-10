import Foundation

/// COPILOT-41: a dictionary of known words (lowercased Cyrillic).
public protocol WordLexicon: Sendable {
    func knows(_ word: String) -> Bool
}

public struct GluedWordsRepair: Sendable, Equatable {
    public var heard: String
    public var meant: String
    public init(heard: String, meant: String) { self.heard = heard; self.meant = meant }
}

public struct GluedWordsResult: Sendable, Equatable {
    public var text: String
    public var repairs: [GluedWordsRepair]
    public var suspects: [String]
}

public struct GluedWords: Sendable {
    public static let itStems: [String] = []
    let lexicon: WordLexicon
    public init(lexicon: WordLexicon, terms: [String] = []) { self.lexicon = lexicon }
    public func repair(_ text: String) -> GluedWordsResult { GluedWordsResult(text: text, repairs: [], suspects: []) }
    public static func mark(_ text: String, suspects: [String]) -> String { text }
    public static func logLine(turn: Int, result: GluedWordsResult, ms: Int) -> String { "" }
}

public struct GluedWordsCatalogCase: Sendable, Decodable {
    public var id: String
    public var lang: String
    public var kind: String
    public var text: String
    public var expected: String
    public var suspect: String?
    public var meant: String?
    public static func decode(_ line: String) throws -> GluedWordsCatalogCase {
        try JSONDecoder().decode(GluedWordsCatalogCase.self, from: Data(line.utf8))
    }
}

public final class SystemSpellLexicon: WordLexicon, @unchecked Sendable {
    public static func hasLanguages(_ languages: [String]) -> Bool { false }
    public init(languages: [String]) {}
    public func knows(_ word: String) -> Bool { false }
}
