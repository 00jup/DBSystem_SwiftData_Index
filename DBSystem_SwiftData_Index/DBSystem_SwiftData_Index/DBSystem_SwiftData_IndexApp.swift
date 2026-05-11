import SwiftUI
import SwiftData

@main
struct DBSystem_SwiftData_IndexApp: App {
    let container: ModelContainer = {
        let schema = Schema([
            Customer.self,
            Order.self,
            Product.self,
            OrderDetail.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            print("[Migration] 실패 → 기존 store 삭제 후 재시도: \(error)")
            try? FileManager.default.removeItem(at: SQLiteInspector.defaultStoreURL)
            try? FileManager.default.removeItem(at: SQLiteInspector.defaultStoreURL.appendingPathExtension("wal"))
            try? FileManager.default.removeItem(at: SQLiteInspector.defaultStoreURL.appendingPathExtension("shm"))
            return try! ModelContainer(for: schema, configurations: [config])
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(container)
                .task {
                    print("[SQLite store] \(SQLiteInspector.defaultStoreURL.path)")
                }
        }
    }
}
