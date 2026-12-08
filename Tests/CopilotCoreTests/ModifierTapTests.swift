import CopilotCore
import Testing

@Suite struct ModifierTapTests {
    private static let rightOption: UInt16 = 61
    private static let leftOption: UInt16 = 58

    private static func detector() -> ModifierTapDetector {
        ModifierTapDetector(keyCode: rightOption, maxTapMs: 300)
    }

    @Test func quickDownUpFiresOnceOnRelease() {
        var d = Self.detector()
        let r1 = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 10.0)
        #expect(!r1)
        #expect(d.isPending)
        let r2 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 10.12)
        #expect(r2)
        #expect(!d.isPending)
    }

    @Test func holdLongerThanMaxDoesNotFire() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r3 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.5)
        #expect(!r3)
    }

    @Test func boundaryAtMaxTapFires() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r4 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.3)
        #expect(r4)
    }

    @Test func otherKeyWhileHeldCancels() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        d.otherInput() // ⌥+буква
        let r5 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.1)
        #expect(!r5)
    }

    @Test func mouseClickWhileHeldCancels() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        d.otherInput() // ⌥+щелчок
        let r6 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.1)
        #expect(!r6)
    }

    @Test func leftOptionPressedDuringRightCancels() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r7 = d.modifierChanged(keyCode: Self.leftOption, isDown: true, at: 0.05)
        #expect(!r7)
        let r8 = d.modifierChanged(keyCode: Self.leftOption, isDown: false, at: 0.06)
        #expect(!r8)
        let r9 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.1)
        #expect(!r9)
    }

    @Test func leftOptionAloneNeverFires() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.leftOption, isDown: true, at: 0)
        let r10 = d.modifierChanged(keyCode: Self.leftOption, isDown: false, at: 0.1)
        #expect(!r10)
    }

    @Test func repeatedDownWithoutUpKeepsOriginalStart() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0.25)
        // Отсчёт от первого нажатия: отпускание на 0.4 с — уже не тап.
        let r11 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.4)
        #expect(!r11)
    }

    @Test func releaseWithoutPressDoesNotFire() {
        var d = Self.detector()
        let r12 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 1)
        #expect(!r12)
    }

    @Test func secondTapFiresAgainAfterFirst() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r13 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.1)
        #expect(r13)
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 2)
        let r14 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 2.15)
        #expect(r14)
    }

    @Test func twoTapsCloserThanDebounceCountOnce() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let first = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.05)
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0.15)
        let bounce = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.2)   // 150 ms после первого тапа
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0.5)
        let later = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.55)   // 500 ms — уже новый тап
        #expect(first)
        #expect(!bounce)
        #expect(later)
    }

    @Test func otherInputAfterReleaseDoesNotAffectNextTap() {
        var d = Self.detector()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r15 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.1)
        #expect(r15)
        d.otherInput()
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 1)
        let r16 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 1.1)
        #expect(r16)
    }

    @Test func defaultMaxTapIsThreeHundredMilliseconds() {
        #expect(ModifierTapDetector.defaultMaxTapMs == 300)
        var d = ModifierTapDetector(keyCode: Self.rightOption)
        _ = d.modifierChanged(keyCode: Self.rightOption, isDown: true, at: 0)
        let r17 = d.modifierChanged(keyCode: Self.rightOption, isDown: false, at: 0.3)
        #expect(r17)
    }
}
