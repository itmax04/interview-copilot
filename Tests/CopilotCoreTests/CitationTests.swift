import Testing
@testable import CopilotCore

/// COPILOT-35 R-02 / AC-02: детектор номеров статей, стандартов, RFC, CVE. Строки синтетические (uk/ru/en).
@Suite struct CitationTests {
    private func keys(_ s: String) -> [String] { Citation.references(in: s).map(\.key) }

    // MARK: Detection — legal

    @Test func articleAbbreviatedRu() { #expect(keys("Это регулирует ст. 257 кодекса.") == ["article:257"]) }
    @Test func articleWordRu() { #expect(keys("По статье 257 срок равен году.") == ["article:257"]) }
    @Test func articleWordUk() { #expect(keys("Відповідно до статті 257 строк становить рік.") == ["article:257"]) }
    @Test func articleNominativeUk() { #expect(keys("Стаття 257 встановлює позовну давність.") == ["article:257"]) }
    @Test func articleWithSuffix() { #expect(keys("див. ст. 257-1 цього закону") == ["article:257-1"]) }
    @Test func articleEnglish() { #expect(keys("Article 12 of the regulation applies.") == ["article:12"]) }
    @Test func articleEnglishAbbr() { #expect(keys("See Art. 12 for details.") == ["article:12"]) }
    @Test func partAndArticle() { #expect(keys("згідно з ч. 2 ст. 3 Кодексу") == ["part:2", "article:3"]) }
    @Test func partWordUk() { #expect(keys("частина 3 цієї норми") == ["part:3"]) }
    @Test func pointAbbreviated() { #expect(keys("зверніть увагу на п. 4 договору") == ["point:4"]) }
    @Test func pointWordRu() { #expect(keys("в пункте 7 сказано иначе") == ["point:7"]) }
    @Test func paragraphSign() { #expect(keys("Правило описано в § 5 підручника") == ["paragraph:5"]) }
    @Test func lawNumberUk() { #expect(keys("Закон № 2464 про збір") == ["law:2464"]) }
    @Test func lawNumberRu() { #expect(keys("Закон № 2464-VI устанавливает ставку") == ["law:2464-vi"]) }

    // MARK: Detection — standards and specs

    @Test func iso() { #expect(keys("Сертифікація за ISO 27001 обов'язкова") == ["iso:27001"]) }
    @Test func isoIec() { #expect(keys("ISO/IEC 27001:2022 описує СУІБ") == ["iso:27001"]) }
    @Test func dstu() { #expect(keys("відповідає ДСТУ 3008 щодо документів") == ["dstu:3008"]) }
    @Test func gost() { #expect(keys("оформляется по ГОСТ 34 для систем") == ["gost:34"]) }
    @Test func rfc() { #expect(keys("OAuth 2.0 описан в RFC 6749") == ["rfc:6749"]) }
    @Test func pep() { #expect(keys("Стиль кода — PEP 8") == ["pep:8"]) }
    @Test func cve() { #expect(keys("Log4Shell — CVE-2021-44228") == ["cve:2021-44228"]) }
    @Test func ieee() { #expect(keys("Wi-Fi определён в IEEE 802.11") == ["ieee:802.11"]) }
    @Test func sectionOfRfc() { #expect(keys("see section 4.2 of RFC 9110") == ["section:4.2@rfc:9110", "rfc:9110"]) }
    @Test func severalInOneAnswer() {
        #expect(keys("RFC 6749 и RFC 7519; ISO 27001") == ["rfc:6749", "rfc:7519", "iso:27001"])
    }
    @Test func duplicatesCollapse() { #expect(keys("ст. 257, а потом снова статья 257") == ["article:257"]) }
    @Test func caseInsensitive() { #expect(keys("rfc 6749 and cve-2021-44228") == ["rfc:6749", "cve:2021-44228"]) }

    // MARK: Normalisation

    @Test func articleFormsEqual() {
        #expect(keys("ст.257") == keys("статті 257"))
        #expect(keys("ст. 257") == keys("статья 257"))
    }
    @Test func rfcSpacingEqual() { #expect(keys("RFC6749") == keys("RFC 6749")) }
    @Test func isoYearIgnored() { #expect(keys("ISO 27001") == keys("ISO/IEC 27001:2022")) }
    @Test func cveDashVariants() { #expect(keys("CVE-2021-44228") == keys("CVE 2021 44228")) }

    // MARK: Supported vs unsupported

    @Test func supportedBySource() {
        let u = Citation.unsupported(answer: "Це ст. 257 ЦК.", sources: ["Позовна давність — стаття 257 Цивільного кодексу."])
        #expect(u.isEmpty)
    }
    @Test func unsupportedWhenAbsent() {
        let u = Citation.unsupported(answer: "Це ст. 233 КЗпП.", sources: ["Позовна давність — стаття 257."])
        #expect(u.map(\.key) == ["article:233"])
    }
    @Test func mixedSupportedAndNot() {
        let u = Citation.unsupported(answer: "RFC 6749 і RFC 9999", sources: ["OAuth: RFC6749"])
        #expect(u.map(\.key) == ["rfc:9999"])
    }
    @Test func noSourcesMeansAllUnsupported() {
        #expect(Citation.unsupported(answer: "ISO 27001", sources: []).map(\.key) == ["iso:27001"])
    }
    @Test func answerWithoutCitations() {
        #expect(Citation.unsupported(answer: "Потрібен договір у письмовій формі.", sources: ["ст. 1"]).isEmpty)
    }
    @Test func differentKindNotSupporting() {
        // «п. 257» в источнике не подтверждает «ст. 257».
        #expect(Citation.unsupported(answer: "ст. 257", sources: ["п. 257"]).map(\.key) == ["article:257"])
    }
    @Test func sectionNeedsSameDocument() {
        let u = Citation.unsupported(answer: "section 4.2 of RFC 9110", sources: ["RFC 9110 defines HTTP semantics"])
        #expect(u.map(\.key) == ["section:4.2@rfc:9110"])
    }

    // MARK: No false hits

    @Test(arguments: [
        "Swift 6 вводит строгую конкурентность",
        "У проєкті Java 21 та Kotlin 2",
        "Python 3.12 швидший",
        "Сервер повернув HTTP 404, потім 503",
        "Статус 200 OK",
        "З 2021 року і до 2024",
        "Зарплата $5000 або 120 грн",
        "Підвищення на 15% та 7,5 відсотка",
        "1. Перший крок\n2. Другий крок\n3) Третій",
        "Зустріч о 10:30, дзвінок о 14.00",
        "В 5 ч 30 мин вышли",
        "Порт 8080 і 5 потоків",
        "Part 2 of the series, step 4, item 7",
        "iOS 17 and macOS 14",
    ])
    func noFalseHits(_ s: String) { #expect(keys(s).isEmpty, "unexpected: \(keys(s)) in \(s)") }
}
