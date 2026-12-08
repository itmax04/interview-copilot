import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-30 — нет расшифровок из шмыганья, кашля и «смеха» (AC-01, AC-02). Все тексты синтетические.
@Suite("COPILOT-30 — sound-tag filter (AC-01, AC-02)")
struct SoundTagFilterTests {
    @Test("R-01: clean strips *…* and ♪…♪ annotations")
    func cleanStripsAsteriskAndNoteAnnotations() {
        #expect(WhisperEngine.clean("*Сміх*") == "")
        #expect(WhisperEngine.clean("Яка друга стаття? *сміється*") == "Яка друга стаття?")
        #expect(WhisperEngine.clean("♪ музика ♪ Добрий день") == "Добрий день")
        // Обычный текст не трогается.
        #expect(WhisperEngine.clean("Що таке 2*3?") == "Що таке 2*3?")
        #expect(WhisperEngine.clean("2 * x + 3 * y") == "2 * x + 3 * y")
        #expect(WhisperEngine.clean("a*b and c*d") == "a*b and c*d")
        #expect(WhisperEngine.clean("Це **важливо** знати") == "Це **важливо** знати")
    }

    @Test("R-02: a short clip that is only a sound-event word or an interjection is dropped")
    func soundEventOnlyClipsAreDropped() {
        for text in ["Сміх", "Сміх.", "Смех!", "Laughter", "(laughs)", "*Сміх*", "Кашель", "Сміх. Сміх.",
                     "Шшшш!", "Кхм", "Хм!", "Ху!", "Тсс", "Апчхи!", "Гм", "Ммм", "Laughter.", "Оплески"] {
            #expect(HallucinationFilter.isLikely(text, audioSeconds: 1.1), "\(text)")
        }
    }

    @Test("R-02 / AC-02: real short questions and answers are kept")
    func realShortSpeechIsKept() {
        for text in ["Що таке сміх?", "А друга?", "Скільки років?", "Так", "Ага", "Хто?", "Ні", "Що?", "Хмара",
                     "Шість", "Музика якого періоду?", "Музика", "Тиша", "Music", "Silence?", "Шум?", "mm", "ts"] {
            #expect(!HallucinationFilter.isLikely(text, audioSeconds: 1.1), "\(text)")
        }
        // Длинный клип не считается выдумкой по одному слову.
        #expect(!HallucinationFilter.isLikely("Сміх", audioSeconds: 3.0))
    }

    @Test("COPILOT-31 retest 3: hyphenated interjections are dropped at any length, hyphenated words are kept")
    func hyphenatedInterjectionsAreDropped() {
        // utt 12 ретеста 3: кашель записан тремя «кхм» через дефис, 3,35 с, уверенная расшифровка.
        for text in ["Кхм-кхм-кхм.", "Кхе-кхе", "Хм-хм", "ахем", "Ахем!", "Кхм, кхм", "Хм… хм-хм."] {
            for seconds in [1.1, 3.35, 6.0] {
                #expect(HallucinationFilter.isLikely(text, audioSeconds: seconds), "\(text) \(seconds)")
            }
        }
        // Слово через дефис в вопросе — не междометие; пометка звука без низкой уверенности — только до 2,5 с.
        for text in ["Що таке договір купівлі-продажу?", "Будь-ласка, повторіть питання", "Хм, а що таке сервітут?",
                     "Кхм-кхм, наступне питання", "Хмара-хмара", "Що-небудь ще?"] {
            #expect(!HallucinationFilter.isLikely(text, audioSeconds: 3.35), "\(text)")
            #expect(!HallucinationFilter.isLikely(text, audioSeconds: 1.1), "\(text)")
        }
        #expect(!HallucinationFilter.isLikely("Сміх-сміх", audioSeconds: 3.35))
        #expect(HallucinationFilter.isLikely("Сміх-сміх", audioSeconds: 1.1))
        #expect(HallucinationFilter.isLikely("Сміх-сміх", audioSeconds: 3.35, lowConfidence: true))
    }

    @Test("R-03: subtitle credits are dropped up to 6 s, questions about subtitles are kept")
    func subtitleCreditsAreDropped() {
        #expect(HallucinationFilter.isLikely("Субтитрувальниця А. Петренко", audioSeconds: 2.8))
        #expect(HallucinationFilter.isLikely("Субтитры сделал DimaTorzok", audioSeconds: 3.0))
        #expect(HallucinationFilter.isLikely("Субтитри створено спільнотою Amara.org", audioSeconds: 4.0))
        #expect(HallucinationFilter.isLikely("Subtitles by the Amara.org community", audioSeconds: 2.0))
        #expect(!HallucinationFilter.isLikely("Як увімкнути субтитри у відео?", audioSeconds: 2.0))
        #expect(!HallucinationFilter.isLikely("Субтитрування у відео як зробити?", audioSeconds: 2.0))
        #expect(!HallucinationFilter.isLikely("Субтитрувальниця А. Петренко", audioSeconds: 7.0))
    }

    @Test("R-04: Groq no_speech_prob reaches the transcriber guard")
    func cloudNoSpeechProbabilityIsReported() throws {
        let json = #"{"text":"Сміх","segments":[{"start":0,"end":1.1,"avg_logprob":-0.85,"compression_ratio":0.5,"no_speech_prob":0.92}]}"#
        let noisy = try #require(GroqWhisperRecognizer.parseResponse(Data(json.utf8)))
        #expect(noisy.noSpeechForGuard >= 0.8)
        let plain = try #require(GroqWhisperRecognizer.parseResponse(Data(#"{"text":"ok"}"#.utf8)))
        #expect(plain.noSpeechForGuard == 0)
    }

    @Test("R-05: with cloud STT a ≥ 600 ms segment without any speech trace is dropped, quiet speech is kept")
    func cloudKeepNeedsSpeechTrace() {
        #expect(SileroSpeechGate.cloudKeepMinProbability == 0.10)
        // Шмыганье ~1,1 с, громкое, Silero почти ноль — отбрасывается.
        #expect(!SileroSpeechGate.accepts((max: 0.04, speechChunks: 0), durationMs: 1_100, energyDB: -42, cloudSTT: true))
        // Тихая невнятная речь (COPILOT-29 AC-02) — остаётся.
        #expect(SileroSpeechGate.accepts((max: 0.12, speechChunks: 0), durationMs: 1_600, energyDB: -50, cloudSTT: true))
        #expect(SileroSpeechGate.accepts((max: 0.2, speechChunks: 0), durationMs: 780, energyDB: -47, cloudSTT: true))
        // Локальное правило не меняется.
        #expect(!SileroSpeechGate.accepts((max: 0.3, speechChunks: 0), durationMs: 1_700, energyDB: -50, cloudSTT: false))
    }
}
