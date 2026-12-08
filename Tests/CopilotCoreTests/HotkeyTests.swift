import Carbon.HIToolbox
import CopilotCore
import Testing

@Suite struct HotkeyTests {
    @Test func answerKeyIsLastAndHasNoDefaultBinding() {
        #expect(HotkeyAction.allCases.last == .answerKey)
        #expect(HotkeyBinding.defaults[.answerKey] == nil)
        #expect(HotkeyAction.answerKey.title == "Клавиша ответа")
    }

    @Test func existingActionNumbersAreUnchanged() {
        // Номер действия в Carbon — индекс в allCases: новые действия только в конец.
        #expect(HotkeyAction.allCases.firstIndex(of: .answerNow) == 0)
        #expect(HotkeyAction.allCases.firstIndex(of: .voiceQuestion) == HotkeyAction.allCases.count - 2)
    }

    @Test func bareFunctionKeyIsValidOnlyForAnswerKey() {
        let f18 = HotkeyBinding(keyCode: UInt32(kVK_F18), modifiers: 0)
        #expect(!f18.isValidGlobal)
        #expect(f18.isValid(for: .answerKey))
        #expect(!f18.isValid(for: .answerNow))
        #expect(!f18.isValid(for: .toggleMic))
    }

    @Test func bareLetterIsNeverValidEvenForAnswerKey() {
        let a = HotkeyBinding(keyCode: UInt32(kVK_ANSI_A), modifiers: 0)
        #expect(!a.isValid(for: .answerKey))
        #expect(!a.isValid(for: .answerNow))
    }

    @Test func functionKeyWithModifierUsesGeneralRule() {
        let ctrlF18 = HotkeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(controlKey))
        #expect(ctrlF18.isValid(for: .answerKey))
        #expect(ctrlF18.isValid(for: .answerNow))
    }

    @Test func everyFunctionKeyF1ToF20IsAccepted() {
        let codes = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                     kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for code in codes {
            #expect(HotkeyBinding(keyCode: UInt32(code), modifiers: 0).isValid(for: .answerKey))
        }
    }

    @Test func settingsFallbackForAnswerKeyIsEmptyNotACrash() {
        let settings = AppSettings()
        #expect(settings.hotkey(.answerKey).modifiers == 0)
        #expect(settings.hotkey(.answerNow).displayString == "⌃⌥↩")
    }
}

@Suite struct AnswerKeyNameTests {
    @Test func functionKeysHaveNames() {
        #expect(HotkeyBinding(keyCode: UInt32(kVK_F5), modifiers: 0).displayString == "F5")
        #expect(HotkeyBinding(keyCode: UInt32(kVK_F19), modifiers: 0).displayString == "F19")
        #expect(HotkeyBinding.answerFunctionKeyOptions.count == 15)
        #expect(HotkeyBinding.answerFunctionKeyOptions.allSatisfy { HotkeyBinding(keyCode: $0, modifiers: 0).isValid(for: .answerKey) })
    }

    @Test func answerKeyNameFollowsChoice() {
        var s = AppSettings()
        #expect(s.answerKeyName == "⌥ справа")
        s.answerKeyChoice = .functionKey
        #expect(s.answerKeyName == "F5")
        s.answerFunctionKeyCode = UInt32(kVK_F12)
        #expect(s.answerKeyName == "F12")
        s.answerKeyChoice = .off
        #expect(s.answerKeyName == nil)
    }
}
