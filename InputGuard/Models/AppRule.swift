import Foundation

struct AppRule: Identifiable, Codable, Hashable {
    var id: UUID
    var appBundleID: String
    var appName: String
    var inputSourceID: String
    var inputSourceName: String

    enum CodingKeys: String, CodingKey {
        case id, appBundleID, appName, inputSourceID, inputSourceName
    }

    /// 允许外部导入文件中 id 缺失或非法，自动生成新 UUID，避免整份规则解码失败。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        appBundleID = try container.decode(String.self, forKey: .appBundleID)
        appName = try container.decode(String.self, forKey: .appName)
        inputSourceID = try container.decode(String.self, forKey: .inputSourceID)
        inputSourceName = try container.decode(String.self, forKey: .inputSourceName)
    }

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