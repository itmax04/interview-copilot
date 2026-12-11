import Foundation

/// Что и где распознаётся, что может уйти в облако и что сохраняется — COPILOT-37 R-02, R-03.
/// Один источник формулировок для домашнего экрана, первого запуска, мастера сессии и описания микрофона:
/// тексты не должны обещать больше, чем делает маршрут звука.
public enum SpeechPrivacyNotice {
    /// Облачное распознавание вопроса возможно: включено в настройках и есть ключ Deepgram / Speechmatics / Groq
    /// (Groq Whisper использует LLM-ключ Groq — `ListeningController.refreshActiveSTTBadge`).
    public static func cloudPossible(cloudSTTEnabled: Bool, hasSTTKey: Bool, hasGroqKey: Bool) -> Bool {
        cloudSTTEnabled && (hasSTTKey || hasGroqKey)
    }

    public static var googleAudioNotice: String {
        L10n.t("Gemini отправляет звук вопросов в Google. На бесплатном тарифе Google использует его для улучшения своих продуктов. Для интервью нужен ключ платного тарифа.")
    }

    /// Строка на домашнем экране.
    public static func homeLine(cloudPossible: Bool) -> String {
        cloudPossible
            ? L10n.t("Речь собеседника распознаётся в облаке (Gemini, Deepgram, Speechmatics или Groq), ваша речь — на этом Mac. В модели уходит текст вопроса и нужный контекст. Облако выключается в настройках «Звук».")
            : L10n.t("Распознавание речи — на этом Mac: облачное распознавание выключено или для него нет ключа. В модели уходит текст вопроса и нужный контекст.")
    }

    /// Подзаголовок шага разрешений при первом запуске (ключи ещё не введены — описывается правило).
    public static var onboardingLine: String {
        L10n.t("Ваша речь на созвоне распознаётся на этом Mac. Речь собеседника — в облаке (Gemini, Deepgram, Speechmatics или Groq), если облачное распознавание включено и есть ключ; без облака — тоже на Mac.")
    }

    /// Описание разрешения «Микрофон» в мастере первого запуска. Совпадает по смыслу с `NSMicrophoneUsageDescription`.
    public static var microphoneDetail: String {
        L10n.t("Нужен, чтобы понять, что вы говорите сами (тогда подсказка не мешает). Если включено «Учитывать мои ответы в подсказках» (по умолчанию), ваша речь расшифровывается на этом Mac, текст уходит модели как контекст и сохраняется в истории сессии, когда включено «Сохранять расшифровку». В режиме «Микрофон» он становится каналом вопросов и может распознаваться в облаке.")
    }

    /// Строки мастера сессии перед стартом: маршрут каждого канала и хранение.
    public static func sessionLines(source: QuickAudioMode, cloudPossible: Bool, ownerSpeechContext: Bool,
                                    saveTranscript: Bool, saveQuestionAudio: Bool) -> [String] {
        var out: [String] = []
        switch source {
        case .microphone:
            out.append(cloudPossible
                ? L10n.t("Микрофон — канал вопросов: звук комнаты, включая ваш голос, распознаётся в облаке.")
                : L10n.t("Микрофон — канал вопросов: звук комнаты, включая ваш голос, распознаётся на этом Mac."))
        case .call, .allSystem:
            out.append(cloudPossible
                ? L10n.t("Звук собеседника распознаётся в облаке (Gemini, Deepgram, Speechmatics или Groq).")
                : L10n.t("Звук собеседника распознаётся на этом Mac."))
            out.append(ownerSpeechContext
                ? L10n.t("Ваша речь распознаётся на этом Mac и уходит модели как контекст.")
                : L10n.t("Ваша речь не расшифровывается: микрофон только определяет, что вы говорите."))
        }
        if cloudPossible { out.append(googleAudioNotice) }
        out.append(saveTranscript
            ? L10n.t("Расшифровка сохраняется в истории сессий на этом Mac.")
            : L10n.t("Расшифровка не сохраняется."))
        if saveQuestionAudio {
            out.append(L10n.t("Аудио вопросов сохраняется на этом Mac."))
        }
        return out
    }
}
