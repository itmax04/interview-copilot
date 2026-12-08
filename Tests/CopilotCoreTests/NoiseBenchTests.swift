import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-13: чистые части стенда. Данные синтетические.
@Suite struct NoiseBenchTests {
    @Test func scoreSeparatesLostDamagedAndClean() {
        #expect(NoiseBench.score(reference: "Как вас зовут?", hypothesis: "как вас зовут").damaged == false)
        #expect(NoiseBench.score(reference: "Как вас зовут?", hypothesis: "как вас зовут").lost == false)
        let glued = NoiseBench.score(reference: "Как вас зовут?", hypothesis: "Кхе. Как вас зовут?")
        #expect(glued.damaged && glued.extraWords == 1)
        #expect(NoiseBench.score(reference: "А чому?", hypothesis: "").lost)
        #expect(NoiseBench.score(reference: "Що таке сервітут у праві?", hypothesis: "сервітут").lost)
    }

    @Test func mixPlacesNoiseAroundOrUnderSpeech() {
        let s: [Float] = [1, 1], n: [Float] = [0.5, 0.5, 0.5]
        #expect(NoiseBench.mix(speech: s, noise: n, place: .before, gap: 1) == [0.5, 0.5, 0.5, 0, 1, 1])
        #expect(NoiseBench.mix(speech: s, noise: n, place: .after, gap: 1) == [1, 1, 0, 0.5, 0.5, 0.5])
        #expect(NoiseBench.mix(speech: s, noise: n, place: .under) == [1.5, 1.5, 0.5])
        #expect(NoiseBench.mix(speech: nil, noise: n, place: nil) == n)
    }

    @Test func levelsAndTrimming() {
        let tone = (0..<16_000).map { sinf(Float($0) * 0.1) * 0.5 }
        let quiet = NoiseBench.scaled(tone, toDBFS: -40)
        #expect(abs(EnergyVAD.rmsDB(quiet[...]) - -40) < 0.5)
        let padded = [Float](repeating: 0, count: 8_000) + tone + [Float](repeating: 0, count: 8_000)
        let active = NoiseBench.activeRegion(padded)
        #expect(active.count >= 16_000 && active.count <= 16_640)
        #expect(abs(EnergyVAD.rmsDB(NoiseBench.gained(tone, dB: -12)[...]) - (EnergyVAD.rmsDB(tone[...]) - 12)) < 0.1)
    }

    @Test func summaryCountsBothMetricsTogether() {
        let outcomes: [NoiseBench.Outcome] = [
            .init(caseID: "n1", kind: .noise, reference: nil, partials: 2, finals: ["Кхе"], cloudCalls: 1, discarded: 0),
            .init(caseID: "n2", kind: .noise, reference: nil, partials: 0, finals: [], cloudCalls: 0, discarded: 1),
            .init(caseID: "q1", kind: .question, reference: "А чому?", partials: 1, finals: [], cloudCalls: 0, discarded: 1),
            .init(caseID: "m1", kind: .mixed, reference: "Как вас зовут?", partials: 1, finals: ["Ха-ха.", "Как вас зовут?"], cloudCalls: 2, discarded: 0),
        ]
        let s = NoiseBench.summarize(outcomes)
        #expect(s.noiseCases == 2 && s.noiseWithPartial == 1 && s.noiseWithFinal == 1 && s.noisePartials == 2 && s.noiseCloudCalls == 1)
        #expect(s.questions == 2 && s.lost == 1 && s.lostIDs == ["q1"] && s.damaged == 1)
        #expect(s.mixedCases == 1 && s.gluedCases == 1 && s.gluedWords == 2)
        #expect(s.cloudCalls == 3)
        #expect(NoiseBench.report(s, policy: "current").contains("lost 1/2"))
    }

    @Test func manifestInTheRepositoryIsValidAndSynthetic() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("evals/noise-bench/cases.json")
        let m = try NoiseBench.Manifest.load(url)
        #expect(m.noise.count == 6 && m.noise.allSatisfy { $0.sha256.count == 64 })
        for c in m.cases {
            if c.kind != .noise { #expect(m.speechClip(c.speech) != nil, "\(c.id)") }
            if c.kind != .question { #expect(m.noise.contains { $0.id == c.noise }, "\(c.id)") }
            #expect(m.bank[c.language] != nil, "\(c.id)")
        }
        #expect(Set(m.cases.map(\.id)).count == m.cases.count)
        #expect(Set(m.speech.map(\.language)) == ["ru", "uk", "en"])
    }
}

/// COPILOT-32 R-20: термины владельца в prompt Whisper — только по явному параметру; без него prompt прежний.
@Suite struct OwnerTermPromptTests {
    private let cards = [BankCard(id: "c1", questions: ["Які принципи цивільного судочинства ви знаєте?"], answer: "")]

    @Test func ownerTermsEnterTheTermsSentenceWithinTheBudget() {
        let base = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Цивільне право України", language: "uk")
        let same = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Цивільне право України", ownerTerms: [], language: "uk")
        #expect(base == same)
        let terms = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Цивільне право України",
                                                 ownerTerms: ["емфітевзис", "суперфіцій"], language: "uk")
        #expect(terms.contains("емфітевзис") && terms.contains("суперфіцій"))
        #expect(terms.utf8.count <= RecognitionVocabulary.maxPromptUTF8Bytes)
        let many = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Цивільне право України",
                                                ownerTerms: (1...80).map { "термін\($0)" }, language: "uk")
        #expect(many.utf8.count <= RecognitionVocabulary.maxPromptUTF8Bytes)
    }

    @Test func compactBankAlsoTakesOwnerTerms() {
        let p = RecognitionVocabulary.prompt(cards: cards, ownerTerms: ["сервітут"], language: "uk")
        #expect(p.contains("сервітут"))
    }
}
