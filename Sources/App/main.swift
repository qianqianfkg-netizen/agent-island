import Foundation
import Shared

let store = Store()
let server = try Server { event in
    store.apply(event)
    print(store.ordered.map { $0.id + "=" + $0.status.rawValue })
    fflush(stdout)
}
dispatchMain()
