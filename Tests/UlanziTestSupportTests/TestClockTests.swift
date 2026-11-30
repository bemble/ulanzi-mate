import Testing
import UlanziTestSupport

struct TestClockTests {
    @Test func sleeperWakesOnlyAfterDeadline() async {
        let clock = TestClock()
        let task = Task { try await clock.sleep(for: .seconds(5)) }
        await waitUntil { clock.sleeperCount == 1 }
        clock.advance(by: .seconds(4))
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .seconds(1))
        await waitUntil { clock.sleeperCount == 0 }
        await #expect(throws: Never.self) { try await task.value }
    }

    @Test func cancellationThrows() async {
        let clock = TestClock()
        let task = Task { try await clock.sleep(for: .seconds(5)) }
        await waitUntil { clock.sleeperCount == 1 }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(clock.sleeperCount == 0)
    }

    @Test func pastDeadlineReturnsImmediately() async throws {
        let clock = TestClock()
        clock.advance(by: .seconds(10))
        try await clock.sleep(until: clock.now)
    }
}
