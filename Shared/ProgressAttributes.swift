import Foundation
import ActivityKit

@available(iOS 16.1, *)
struct ProgressAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var done: Int
        var total: Int
        var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    }
    var name: String
}
