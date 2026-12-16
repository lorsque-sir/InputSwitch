import Foundation

struct AppRule: Identifiable, Codable, Hashable {
    var id: UUID
    var appBundleID: String
    var appName: String
    var inputSourceID: String
    var inputSourceName: String

    init(
        id: UUID = UUID(),
        appBundleID: String,
        appName: String,
        inputSourceID: String,
        inputSourceName: String
    ) {
        self.id = id
        self.appBundleID = appBundleID
        self.appName = appName
        self.inputSourceID = inputSourceID
        self.inputSourceName = inputSourceName
    }
}
