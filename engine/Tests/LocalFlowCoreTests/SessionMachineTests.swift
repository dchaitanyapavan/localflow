import Testing
@testable import LocalFlowCore

/// One test per row of the behaviour table in the plan (§4.2).
struct SessionMachineTests {
    var machine = SessionMachine()

    @Test mutating func pressStartsAtOnceAndReleaseFinishes() {
        #expect(machine.handle(.press(blocked: nil), at: 10) == [.record(id: 1)])
        #expect(machine.wantsEscape)
        #expect(machine.handle(.release, at: 10.3) == [.finish(id: 1)])
        #expect(machine.isProcessing)
        #expect(machine.handle(.done(id: 1), at: 11) == [])
        #expect(!machine.wantsEscape)
    }

    @Test(arguments: [SessionMachine.Block.secureInput, .modelsMissing, .modelsLoading, .noMicrophoneAccess])
    func blockedPressNeverRecords(block: SessionMachine.Block) {
        var machine = SessionMachine()
        #expect(machine.handle(.press(blocked: block), at: 0) == [.showBlocked(block)])
        #expect(machine.handle(.release, at: 1) == [])
        #expect(machine.mode == nil && !machine.wantsEscape)
    }

    @Test mutating func passwordFieldFoundLateDropsTheRecording() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.secureFieldFound(id: 1), at: 0.05) == [.discard(id: 1), .showBlocked(.secureInput)])
        #expect(machine.handle(.secureFieldFound(id: 1), at: 0.06) == [])
    }

    @Test mutating func quickTapIsIgnored() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.release, at: 0.1) == [])
        #expect(machine.nextDeadline == 0.5)
        #expect(machine.handle(.tick, at: 0.5) == [.discard(id: 1)])
        #expect(!machine.isProcessing)
    }

    @Test mutating func doubleTapIsHandsFreeUntilTheNextPress() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        _ = machine.handle(.release, at: 0.1)
        #expect(machine.handle(.press(blocked: nil), at: 0.3) == [])
        #expect(machine.mode == .handsFree)
        #expect(machine.handle(.release, at: 0.4) == [])
        // Typing and clicking are fine while hands-free.
        #expect(machine.handle(.otherKey, at: 0.5) == [])
        #expect(machine.handle(.pointer, at: 0.6) == [])
        #expect(machine.handle(.press(blocked: nil), at: 20) == [.finish(id: 1)])
        #expect(machine.handle(.release, at: 20.1) == [])
    }

    @Test mutating func handsFreeFinishesEvenIfABlockAppeared() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        _ = machine.handle(.release, at: 0.1)
        _ = machine.handle(.press(blocked: nil), at: 0.3)
        #expect(machine.handle(.press(blocked: .secureInput), at: 5) == [.finish(id: 1)])
    }

    @Test mutating func slowSecondTapStartsOver() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        _ = machine.handle(.release, at: 0.1)
        // The tick came late.
        #expect(machine.handle(.press(blocked: nil), at: 0.9) == [.discard(id: 1), .record(id: 2)])
    }

    @Test mutating func otherKeyMeansANormalShortcut() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.otherKey, at: 8) == [.discard(id: 1)])
        #expect(machine.handle(.release, at: 9) == [])
    }

    @Test mutating func clickOnlyCountsInTheFirstSecond() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.pointer, at: 1.5) == [])
        _ = machine.handle(.release, at: 2)
        _ = machine.handle(.press(blocked: nil), at: 3)
        #expect(machine.handle(.pointer, at: 3.5) == [.discard(id: 2)])
    }

    @Test mutating func escapeCancelsRecordingFirstThenProcessing() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        _ = machine.handle(.release, at: 1)
        _ = machine.handle(.press(blocked: nil), at: 1.1)
        #expect(machine.handle(.escape, at: 1.2) == [.discard(id: 2), .showCancelled])
        #expect(machine.handle(.escape, at: 1.3) == [.discard(id: 1), .showCancelled])
        #expect(machine.handle(.escape, at: 1.4) == [])
        #expect(!machine.wantsEscape)
    }

    @Test mutating func newRecordingStartsWhileTheLastOneIsProcessing() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        _ = machine.handle(.release, at: 1)
        #expect(machine.handle(.press(blocked: nil), at: 1.05) == [.record(id: 2)])
        #expect(machine.isProcessing)
    }

    @Test mutating func timeLimitWarnsThenFinishes() {
        _ = machine.handle(.press(blocked: nil), at: 100)
        #expect(machine.nextDeadline == 370)
        #expect(machine.handle(.tick, at: 370) == [.warnTimeLimit(secondsLeft: 30)])
        #expect(machine.nextDeadline == 400)
        #expect(machine.handle(.tick, at: 399) == [])
        #expect(machine.handle(.tick, at: 400) == [.finish(id: 1)])
        #expect(machine.handle(.release, at: 401) == [])
    }

    @Test func holdOnlyIgnoresTaps() {
        var machine = SessionMachine(style: .holdOnly)
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.release, at: 0.1) == [.discard(id: 1)])
        #expect(machine.handle(.press(blocked: nil), at: 0.2) == [.record(id: 2)])
    }

    @Test func oneTapTogglesHandsFree() {
        var machine = SessionMachine(style: .tapToToggle)
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.release, at: 0.1) == [])
        #expect(machine.mode == .handsFree && machine.nextDeadline == 270)
        #expect(machine.handle(.press(blocked: nil), at: 9) == [.finish(id: 1)])
        // Holding still works.
        _ = machine.handle(.press(blocked: nil), at: 10)
        #expect(machine.handle(.release, at: 11) == [.finish(id: 2)])
    }

    @Test mutating func lostMicrophoneKeepsWhatWasSaid() {
        _ = machine.handle(.press(blocked: nil), at: 0)
        #expect(machine.handle(.microphoneFailed(id: 1), at: 3) == [.finish(id: 1)])
    }
}
