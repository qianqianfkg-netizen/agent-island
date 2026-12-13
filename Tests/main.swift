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
print("Store tests passed")
