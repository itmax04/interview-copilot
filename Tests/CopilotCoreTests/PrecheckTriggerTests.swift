import Testing
@testable import CopilotCore

/// COPILOT-33 R-10: when the app hands the streaming partial to the question check. Pure logic, no clocks.
@Suite struct PrecheckTriggerTests {
    @Test func firesOnceSilenceReachesTheMinimumAndAPartialExists() {
        var t = PrecheckTrigger(minSilenceMs: 600)
        #expect(t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 300) == nil)
        #expect(t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 650) == "что такое индекс в базе")
    }

    @Test func sameTextIsOfferedOnlyOnce() {
        var t = PrecheckTrigger(minSilenceMs: 600)
        _ = t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 700)
        #expect(t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 800) == nil)
        #expect(t.next(pending: "", partial: "что такое индекс в базе данных", silenceMs: 900) == "что такое индекс в базе данных")
    }

    @Test func pendingFinalsArePrependedToThePartial() {
        var t = PrecheckTrigger(minSilenceMs: 600)
        #expect(t.next(pending: "Расскажите про проект.", partial: "какой стек использовали", silenceMs: 700)
                == "Расскажите про проект. какой стек использовали")
    }

    @Test func noPartialOrNoSilenceMeansNothing() {
        var t = PrecheckTrigger(minSilenceMs: 600)
        #expect(t.next(pending: "Что такое индекс?", partial: "", silenceMs: 2000) == nil)
        #expect(t.next(pending: "", partial: "что такое индекс в базе", silenceMs: nil) == nil)
    }

    @Test func resetAllowsTheSameTextAgain() {
        var t = PrecheckTrigger(minSilenceMs: 600)
        _ = t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 700)
        t.reset()
        #expect(t.next(pending: "", partial: "что такое индекс в базе", silenceMs: 700) == "что такое индекс в базе")
    }
}
