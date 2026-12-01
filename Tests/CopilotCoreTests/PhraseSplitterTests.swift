import CopilotCore
import Testing

@Suite("COPILOT-23 R-13 — деление строки на предложения")
struct PhraseSplitterTests {
    @Test("Границы . ? ! …; кириллица и латиница")
    func boundaries() {
        #expect(PhraseSplitter.sentences("Расскажите о себе. Как вы тестируете релизы? Спасибо за ответ!")
                == ["Расскажите о себе.", "Как вы тестируете релизы?", "Спасибо за ответ!"])
        #expect(PhraseSplitter.sentences("Tell me about yourself. How do you test releases?")
                == ["Tell me about yourself.", "How do you test releases?"])
    }

    @Test("Короткий обрывок присоединяется к соседу")
    func shortFragmentsMerged() {
        #expect(PhraseSplitter.sentences("Ну. Как вы тестируете релизы?") == ["Ну. Как вы тестируете релизы?"])
        #expect(PhraseSplitter.sentences("Как вы тестируете релизы? Почему?") == ["Как вы тестируете релизы? Почему?"])
    }

    @Test("Без границы — одна строка; числа и сокращения без пробела не делятся")
    func noBoundary() {
        #expect(PhraseSplitter.sentences("Как вы тестируете релизы") == ["Как вы тестируете релизы"])
        #expect(PhraseSplitter.sentences("Версия 3.5 вышла, т.е. нужно обновить сервис.") == ["Версия 3.5 вышла, т.е. нужно обновить сервис."])
        #expect(PhraseSplitter.sentences("   ") == [])
    }

    @Test("Текст не меняется")
    func textUnchanged() {
        let t = "Мы растём. Нужен кэш для каталога, где цены меняются каждую минуту? Как спроектируете?"
        #expect(PhraseSplitter.sentences(t).joined(separator: " ") == t)
    }
}
