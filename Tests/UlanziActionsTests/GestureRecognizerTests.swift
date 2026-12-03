import Testing
import UlanziActions

private typealias Recognizer = GestureRecognizer<ContinuousClock.Instant>
private let start = ContinuousClock.now
private func time(_ milliseconds: Int) -> ContinuousClock.Instant {
    start.advanced(by: .milliseconds(milliseconds))
}

struct GestureRecognizerTests {
    @Test func plainPressFollowsTheKey() {
        var recognizer = Recognizer()
        #expect(recognizer.keyDown(.key2, at: time(0), hasCustomLongPress: false) == [.began(.key2Press)])
        #expect(recognizer.nextDeadline == nil)
        #expect(recognizer.advance(to: time(2000)).isEmpty)
        #expect(recognizer.keyUp(.key2, at: time(3700)) == [.ended(.key2Press)])
    }

    @Test func shortPressWithCustomLongPressTapsOnRelease() {
        var recognizer = Recognizer()
        #expect(recognizer.keyDown(.key1, at: time(0), hasCustomLongPress: true).isEmpty)
        #expect(recognizer.nextDeadline == time(1000))
        #expect(recognizer.advance(to: time(600)).isEmpty)
        #expect(recognizer.keyUp(.key1, at: time(999)) == [.tap(.key1Press)])
        #expect(recognizer.nextDeadline == nil)
    }

    @Test func longPressFiresOnceAtTheDelay() {
        var recognizer = Recognizer()
        _ = recognizer.keyDown(.knob, at: time(0), hasCustomLongPress: true)
        #expect(recognizer.advance(to: time(1000)) == [.tap(.knobLongPress)])
        #expect(recognizer.advance(to: time(2500)).isEmpty)
        #expect(recognizer.nextDeadline == nil)
        #expect(recognizer.keyUp(.knob, at: time(2800)).isEmpty)
    }

    @Test func lateTimerStillGivesLongPress() {
        var recognizer = Recognizer()
        _ = recognizer.keyDown(.key3, at: time(0), hasCustomLongPress: true)
        #expect(recognizer.keyUp(.key3, at: time(1100)) == [.tap(.key3LongPress)])
    }

    @Test func keysAreIndependent() {
        var recognizer = Recognizer()
        _ = recognizer.keyDown(.key1, at: time(0), hasCustomLongPress: true)
        #expect(recognizer.keyDown(.key2, at: time(100), hasCustomLongPress: false) == [.began(.key2Press)])
        _ = recognizer.keyDown(.key3, at: time(200), hasCustomLongPress: true)
        #expect(recognizer.nextDeadline == time(1000))
        #expect(recognizer.advance(to: time(1000)) == [.tap(.key1LongPress)])
        #expect(recognizer.nextDeadline == time(1200))
        #expect(recognizer.keyUp(.key2, at: time(600)) == [.ended(.key2Press)])
        #expect(recognizer.keyUp(.key3, at: time(650)) == [.tap(.key3Press)])
    }

    @Test func repeatedDownAndStrayUpAreIgnored() {
        var recognizer = Recognizer()
        #expect(recognizer.keyUp(.key1, at: time(0)).isEmpty)
        _ = recognizer.keyDown(.key1, at: time(0), hasCustomLongPress: false)
        #expect(recognizer.keyDown(.key1, at: time(10), hasCustomLongPress: true).isEmpty)
        #expect(recognizer.nextDeadline == nil)
    }
}
