import Foundation
import Shared

func check<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    precondition(a == b, "line \(line): \(a) != \(b)")
}

    func testStates() {
        let s = Store()
        for (event, status) in [(Event.Kind.session_start, Status.running), (.pending, .pending), (.tool_end, .running), (.error, .error), (.done, .done)] {
            s.apply(Event(agent: .dsh, id: "a", event: event))
            check(s.ordered.first?.status, status)
        }
        s.apply(Event(agent: .dsh, id: "a", event: .session_end))
        precondition(s.ordered[0].unread)
        s.apply(Event(agent: .codex, id: "a", event: .working))
        check(s.ordered.count, 2)
        s.apply(Event(agent: .codex, id: "a", event: .session_end))
        check(s.ordered.count, 1)
        s.archive(s.ordered[0].id)
        precondition(s.ordered.isEmpty)
    }
testStates()
func testCleanup() {
    let store = Store()
    let start = Date()
    for (i, event) in [Event.Kind.done, .pending, .working, .error, .tool_start].enumerated() {
        var e = Event(agent: .dsh, id: String(i), event: event)
        e.pid = i == 2 ? 2147483647 : getpid()
        store.apply(e, now: start.addingTimeInterval(Double(i)))
    }
    check(store.counts, [2,2,1])
    check(store.ordered.map(\.status), [.pending, .error, .running, .running, .done])
    store.pruneDead()
    check(store.counts, [1,2,1])
    store.expire(now: start.addingTimeInterval(1900))
    check(store.counts, [0,1,1])
    for id in store.sessions.keys { store.archive(id) }
    check(store.counts, [0,0,0])
}
testCleanup()
print("Store tests passed")
