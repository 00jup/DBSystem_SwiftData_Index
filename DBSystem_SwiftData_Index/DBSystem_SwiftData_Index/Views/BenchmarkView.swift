import SwiftUI
import SwiftData
import SQLite3
import Charts

@MainActor
@Observable
final class MatrixResultsStore {
    var resultsByQuery: [String: [VariantResult]] = [:]
    var runningKey: String? = nil
    var errorMessage: String?
    private var dbHandle: SQLiteHandle? = nil

    var isRunning: Bool { runningKey != nil }
    var hasDB: Bool { dbHandle != nil }

    func runOne(_ exp: QueryExperiment) {
        runningKey = exp.id
        errorMessage = nil

        Task {
            do {
                let handle = try await ensureHandle()
                let rows = try await Task.detached(priority: .userInitiated) {
                    try IndexMatrixRunner.measureOne(exp, on: handle)
                }.value
                resultsByQuery[exp.id] = rows
                runningKey = nil
            } catch {
                errorMessage = error.localizedDescription
                runningKey = nil
            }
        }
    }

    func runAll() {
        runningKey = "ALL"
        errorMessage = nil

        Task {
            do {
                let handle = try await ensureHandle()
                for exp in IndexMatrixRunner.experiments {
                    let rows = try await Task.detached(priority: .userInitiated) {
                        try IndexMatrixRunner.measureOne(exp, on: handle)
                    }.value
                    resultsByQuery[exp.id] = rows
                }
                runningKey = nil
            } catch {
                errorMessage = error.localizedDescription
                runningKey = nil
            }
        }
    }

    func resetDB() {
        dbHandle = nil
        resultsByQuery.removeAll()
    }

    private func ensureHandle() async throws -> SQLiteHandle {
        if let h = dbHandle { return h }
        let h = try await Task.detached(priority: .userInitiated) { () throws -> SQLiteHandle in
            let handle = try SQLiteHandle()
            try IndexMatrixRunner.setupDatabase(handle.db)
            try IndexMatrixRunner.seedDatabase(handle.db)
            return handle
        }.value
        dbHandle = h
        return h
    }
}

struct BenchmarkView: View {
    let store: MatrixResultsStore

    var body: some View {
        Form {
            Section("전체 제어") {
                Button {
                    store.runAll()
                } label: {
                    HStack {
                        Text(store.runningKey == "ALL" ? "전체 측정 중..." : "Q1~Q4 모두 실행")
                        Spacer()
                        if store.runningKey == "ALL" { ProgressView() }
                    }
                }
                .disabled(store.isRunning)

                if store.hasDB {
                    Button(role: .destructive) {
                        store.resetDB()
                    } label: {
                        Text("DB 리셋 (다음 측정 시 재시딩)")
                    }
                    .disabled(store.isRunning)
                }

                if let errorMessage = store.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            ForEach(IndexMatrixRunner.experiments) { exp in
                Section(exp.name) {
                    Text(exp.displaySQL)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                        .textSelection(.enabled)

                    Button {
                        store.runOne(exp)
                    } label: {
                        HStack {
                            Text(store.runningKey == exp.id ? "측정 중..." : "이 쿼리만 측정")
                            Spacer()
                            if store.runningKey == exp.id { ProgressView() }
                        }
                    }
                    .disabled(store.isRunning)

                    if let rows = store.resultsByQuery[exp.id] {
                        ForEach(rows) { row in
                            VariantRow(result: row)
                        }
                    } else {
                        Text("아직 측정 안 함")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("쿼리 × 인덱스 매트릭스")
    }

}

struct ChartsView: View {
    let store: MatrixResultsStore

    var body: some View {
        Form {
            ForEach(IndexMatrixRunner.experiments) { exp in
                Section(exp.name) {
                    if let rows = store.resultsByQuery[exp.id], !rows.isEmpty {
                        VariantChart(rows: rows)
                    } else {
                        Text("『쿼리 × 인덱스』 탭에서 먼저 측정해 주세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
        .navigationTitle("측정 그래프")
    }
}

private struct VariantRow: View {
    let result: VariantResult

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(result.variant)
                .font(.headline)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(String(format: "%.3f", result.meanMS)) ms")
                    .font(.system(.body, design: .monospaced))
                Text("min \(String(format: "%.3f", result.minMS)) · max \(String(format: "%.3f", result.maxMS))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("rows \(result.rowCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct VariantChart: View {
    let rows: [VariantResult]

    var body: some View {
        Chart {
            ForEach(rows) { row in
                BarMark(
                    x: .value("평균 ms", row.meanMS),
                    y: .value("variant", row.variant)
                )
                .foregroundStyle(by: .value("variant", row.variant))
                .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                    Text(String(format: "%.3f", row.meanMS))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartLegend(.hidden)
        .chartXAxisLabel("평균 ms (100회 측정)")
        .frame(height: CGFloat(rows.count) * 36 + 40)
        .padding(.vertical, 8)
    }
}

struct VariantResult: Identifiable, Sendable {
    let id = UUID()
    let variant: String
    let samples: [Double]
    let rowCount: Int
    let plan: String

    var meanMS: Double {
        guard !samples.isEmpty else { return 0 }
        return samples.reduce(0, +) / Double(samples.count)
    }
    var minMS: Double { samples.min() ?? 0 }
    var maxMS: Double { samples.max() ?? 0 }
}

private enum SQLValue: Sendable {
    case int(Int)
    case text(String)
}

private struct IndexVariant: Sendable {
    let name: String
    let setupSQL: [String]
}

struct QueryExperiment: Identifiable, Sendable {
    let id: String
    let name: String
    let displaySQL: String
    fileprivate let sql: String
    fileprivate let bindings: [SQLValue]
    fileprivate let variants: [IndexVariant]
}

final class SQLiteHandle: @unchecked Sendable {
    let db: OpaquePointer
    let url: URL

    init() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "MarketIndexMatrix-\(UUID().uuidString).sqlite")
        var raw: OpaquePointer?
        guard sqlite3_open(url.path, &raw) == SQLITE_OK, let raw else {
            let message = raw.map {
                sqlite3_errmsg($0).map { String(cString: $0) } ?? "unknown"
            } ?? "open failed"
            if let raw { sqlite3_close(raw) }
            throw SQLiteMatrixError.openFailure(message: message)
        }
        self.db = raw
        self.url = url
    }

    deinit {
        sqlite3_close(db)
        try? FileManager.default.removeItem(at: url)
    }
}

enum IndexMatrixRunner {

    static let experiments: [QueryExperiment] = [
        QueryExperiment(
            id: "Q1",
            name: "Q1 특정 사용자의 최근 주문 조회",
            displaySQL: """
            SELECT *
            FROM order
            WHERE cust_id = "특정 사용자"
            ORDER BY order_date DESC
            LIMIT 10;
            """,
            sql: """
            SELECT *
            FROM market_order
            WHERE cust_id = ?
            ORDER BY order_date DESC
            LIMIT 10
            """,
            bindings: [.int(1001)],
            variants: [
                IndexVariant(name: "0. 채택안 (cust_id, order_date)", setupSQL: [
                    "CREATE INDEX idx_q1_v0 ON market_order(cust_id, order_date)"
                ]),
                IndexVariant(name: "1. 인덱스 없음", setupSQL: []),
                IndexVariant(name: "2. 단일 (cust_id)", setupSQL: [
                    "CREATE INDEX idx_q1_v2 ON market_order(cust_id)"
                ]),
                IndexVariant(name: "3. 단일 (order_date)", setupSQL: [
                    "CREATE INDEX idx_q1_v3 ON market_order(order_date)"
                ]),
                IndexVariant(name: "4. 커버링 (cust_id, order_date, total_price, order_id, status)", setupSQL: [
                    "CREATE INDEX idx_q1_v4 ON market_order(cust_id, order_date, total_price, order_id, status)"
                ]),
                IndexVariant(name: "5. 역순 (order_date, cust_id)", setupSQL: [
                    "CREATE INDEX idx_q1_v5 ON market_order(order_date, cust_id)"
                ])
            ]
        ),

        QueryExperiment(
            id: "Q2",
            name: "Q2 특정 도시 + 연령대 사용자 조회",
            displaySQL: """
            SELECT *
            FROM customer
            WHERE city = "특정 도시"
                AND age BETWEEN "나이1" AND "나이2";
            """,
            sql: """
            SELECT *
            FROM customer
            WHERE city = ? AND age BETWEEN ? AND ?
            """,
            bindings: [.text("서울"), .int(25), .int(34)],
            variants: [
                IndexVariant(name: "0. 채택안 (city, age)", setupSQL: [
                    "CREATE INDEX idx_q2_v0 ON customer(city, age)"
                ]),
                IndexVariant(name: "1. 인덱스 없음", setupSQL: []),
                IndexVariant(name: "2. 단일 (city)", setupSQL: [
                    "CREATE INDEX idx_q2_v2 ON customer(city)"
                ]),
                IndexVariant(name: "3. 단일 (age)", setupSQL: [
                    "CREATE INDEX idx_q2_v3 ON customer(age)"
                ]),
                IndexVariant(name: "4. 커버링 (city, age, cust_id, cname, join_date)", setupSQL: [
                    "CREATE INDEX idx_q2_v4 ON customer(city, age, cust_id, cname, join_date)"
                ]),
                IndexVariant(name: "5. 역순 (age, city)", setupSQL: [
                    "CREATE INDEX idx_q2_v5 ON customer(age, city)"
                ])
            ]
        ),

        QueryExperiment(
            id: "Q3",
            name: "Q3 특정 카테고리 상품 중 가격 범위 검색",
            displaySQL: """
            SELECT *
            FROM product
            WHERE category = "특정 카테고리"
                AND price BETWEEN "가격1" AND "가격2"
            ORDER BY price;
            """,
            sql: """
            SELECT *
            FROM product
            WHERE category = ? AND price BETWEEN ? AND ?
            ORDER BY price
            """,
            bindings: [.text("전자제품"), .int(50_000), .int(200_000)],
            variants: [
                IndexVariant(name: "0. 채택안 (category, price)", setupSQL: [
                    "CREATE INDEX idx_q3_v0 ON product(category, price)"
                ]),
                IndexVariant(name: "1. 인덱스 없음", setupSQL: []),
                IndexVariant(name: "2. 단일 (category)", setupSQL: [
                    "CREATE INDEX idx_q3_v2 ON product(category)"
                ]),
                IndexVariant(name: "3. 단일 (price)", setupSQL: [
                    "CREATE INDEX idx_q3_v3 ON product(price)"
                ]),
                IndexVariant(name: "4. 커버링 (category, price, product_id, pname, stock)", setupSQL: [
                    "CREATE INDEX idx_q3_v4 ON product(category, price, product_id, pname, stock)"
                ]),
                IndexVariant(name: "5. 역순 (price, category)", setupSQL: [
                    "CREATE INDEX idx_q3_v5 ON product(price, category)"
                ])
            ]
        ),

        QueryExperiment(
            id: "Q4",
            name: "Q4 주문 상태별 통계 조회",
            displaySQL: """
            SELECT status, COUNT(*), SUM(total_price)
            FROM order
            GROUP BY status;
            """,
            sql: """
            SELECT status, COUNT(*), SUM(total_price)
            FROM market_order
            GROUP BY status
            """,
            bindings: [],
            variants: [
                IndexVariant(name: "0. 채택안 (status)", setupSQL: [
                    "CREATE INDEX idx_q4_v0 ON market_order(status)"
                ]),
                IndexVariant(name: "1. 인덱스 없음", setupSQL: []),
                IndexVariant(name: "2. 커버링 (status, total_price)", setupSQL: [
                    "CREATE INDEX idx_q4_v2 ON market_order(status, total_price)"
                ]),
                IndexVariant(name: "3. 단일 (total_price)", setupSQL: [
                    "CREATE INDEX idx_q4_v3 ON market_order(total_price)"
                ]),
                IndexVariant(name: "4. 역순 (total_price, status)", setupSQL: [
                    "CREATE INDEX idx_q4_v4 ON market_order(total_price, status)"
                ])
            ]
        )
    ]

    fileprivate static func measureOne(_ exp: QueryExperiment, on handle: SQLiteHandle) throws -> [VariantResult] {
        let db = handle.db
        var output: [VariantResult] = []
        for variant in exp.variants {
            try resetIndexes(db)
            for sql in variant.setupSQL {
                try execute(db, sql)
            }
            try execute(db, "ANALYZE")

            let plan = try explain(db, sql: exp.sql, bindings: exp.bindings)
            let measured = try measure(db, sql: exp.sql, bindings: exp.bindings)
            output.append(
                VariantResult(
                    variant: variant.name,
                    samples: measured.samples,
                    rowCount: measured.rowCount,
                    plan: plan
                )
            )
        }
        return output
    }

    private static let allIndexNames: [String] = [
        "idx_q1_v0", "idx_q1_v2", "idx_q1_v3", "idx_q1_v4", "idx_q1_v5",
        "idx_q2_v0", "idx_q2_v2", "idx_q2_v3", "idx_q2_v4", "idx_q2_v5",
        "idx_q3_v0", "idx_q3_v2", "idx_q3_v3", "idx_q3_v4", "idx_q3_v5",
        "idx_q4_v0", "idx_q4_v2", "idx_q4_v3", "idx_q4_v4"
    ]

    private static func resetIndexes(_ db: OpaquePointer) throws {
        for name in allIndexNames {
            try execute(db, "DROP INDEX IF EXISTS \(name)")
        }
    }

    fileprivate static func setupDatabase(_ db: OpaquePointer) throws {
        try execute(db, "PRAGMA journal_mode = OFF")
        try execute(db, "PRAGMA synchronous = OFF")
        try execute(db, "PRAGMA temp_store = MEMORY")
        try execute(db, "DROP TABLE IF EXISTS customer")
        try execute(db, "DROP TABLE IF EXISTS market_order")
        try execute(db, "DROP TABLE IF EXISTS product")
        try execute(db, "DROP TABLE IF EXISTS order_detail")
        try execute(db, """
            CREATE TABLE customer (
                cust_id INTEGER,
                cname TEXT NOT NULL,
                age INTEGER NOT NULL,
                city TEXT NOT NULL,
                join_date INTEGER NOT NULL
            )
            """)
        try execute(db, """
            CREATE TABLE market_order (
                order_id INTEGER,
                cust_id INTEGER NOT NULL,
                status TEXT NOT NULL,
                order_date INTEGER NOT NULL,
                total_price INTEGER NOT NULL
            )
            """)
        try execute(db, """
            CREATE TABLE product (
                product_id INTEGER,
                pname TEXT NOT NULL,
                category TEXT NOT NULL,
                price INTEGER NOT NULL,
                stock INTEGER NOT NULL
            )
            """)
        try execute(db, """
            CREATE TABLE order_detail (
                order_id INTEGER NOT NULL,
                product_id INTEGER NOT NULL,
                quantity INTEGER NOT NULL,
                unitprice INTEGER NOT NULL
            )
            """)
    }

    fileprivate static func seedDatabase(_ db: OpaquePointer) throws {
        var rng = SeededRandomNumberGenerator(seed: 20260511)
        let surnames = ["김", "이", "박", "최", "정", "강", "조", "윤", "장", "임"]
        let givens = ["민준", "서연", "도윤", "지유", "하준", "서윤", "지호", "수아", "예준", "지안"]

        try execute(db, "BEGIN TRANSACTION")
        do {
            try withStatement(db, "INSERT INTO customer VALUES (?, ?, ?, ?, ?)") { stmt in
                for i in 0..<SeedDataGenerator.customerCount {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    let custID = 1000 + i
                    let name = "\(surnames.randomElement(using: &rng)!)\(givens.randomElement(using: &rng)!)"
                    let age = Int.random(in: 18...70, using: &rng)
                    let city = SeedDataGenerator.cities.randomElement(using: &rng)!
                    let joinDate = 1_000_000 - Int.random(in: 0...1500, using: &rng)
                    bind([.int(custID), .text(name), .int(age), .text(city), .int(joinDate)], to: stmt)
                    try stepDone(stmt, db)
                }
            }

            var productPrices: [Int] = []
            try withStatement(db, "INSERT INTO product VALUES (?, ?, ?, ?, ?)") { stmt in
                for i in 0..<SeedDataGenerator.productCount {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    let productID = 5000 + i
                    let category = SeedDataGenerator.categories.randomElement(using: &rng)!
                    let price = Int.random(in: 1_000...1_000_000, using: &rng)
                    productPrices.append(price)
                    let stock = Int.random(in: 0...500, using: &rng)
                    bind([.int(productID), .text("\(category)-\(i)"), .text(category), .int(price), .int(stock)], to: stmt)
                    try stepDone(stmt, db)
                }
            }

            let statuses = OrderStatus.allCases.map(\.rawValue)
            try withStatement(db, "INSERT INTO market_order VALUES (?, ?, ?, ?, ?)") { orderStmt in
                try withStatement(db, "INSERT INTO order_detail VALUES (?, ?, ?, ?)") { detailStmt in
                    for i in 0..<SeedDataGenerator.orderCount {
                        sqlite3_reset(orderStmt)
                        sqlite3_clear_bindings(orderStmt)
                        let orderID = 100_000 + i
                        let custID = 1000 + Int.random(in: 0..<SeedDataGenerator.customerCount, using: &rng)
                        let status = statuses.randomElement(using: &rng)!
                        let orderDate = 1_000_000 - Int.random(in: 0...365, using: &rng)
                        let detailCount = Int.random(in: SeedDataGenerator.detailPerOrderRange, using: &rng)
                        var totalPrice = 0

                        for _ in 0..<detailCount {
                            sqlite3_reset(detailStmt)
                            sqlite3_clear_bindings(detailStmt)
                            let productOffset = Int.random(in: 0..<SeedDataGenerator.productCount, using: &rng)
                            let productID = 5000 + productOffset
                            let qty = Int.random(in: 1...5, using: &rng)
                            let price = productPrices[productOffset]
                            totalPrice += qty * price
                            bind([.int(orderID), .int(productID), .int(qty), .int(price)], to: detailStmt)
                            try stepDone(detailStmt, db)
                        }

                        bind([.int(orderID), .int(custID), .text(status), .int(orderDate), .int(totalPrice)], to: orderStmt)
                        try stepDone(orderStmt, db)
                    }
                }
            }
            try execute(db, "COMMIT")
        } catch {
            try? execute(db, "ROLLBACK")
            throw error
        }

        try printDistribution(db)
    }

    private static func printDistribution(_ db: OpaquePointer) throws {
        let queries: [(label: String, table: String, group: String)] = [
            ("Order.statusRaw",   "market_order", "status"),
            ("Customer.city",     "customer",     "city"),
            ("Product.category",  "product",      "category"),
        ]
        for q in queries {
            var total = 0
            try withStatement(db, "SELECT COUNT(*) FROM \(q.table)") { stmt in
                if sqlite3_step(stmt) == SQLITE_ROW {
                    total = Int(sqlite3_column_int64(stmt, 0))
                }
            }

            var rows: [(String, Int)] = []
            try withStatement(db, "SELECT \(q.group), COUNT(*) FROM \(q.table) GROUP BY \(q.group)") { stmt in
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let k = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "?"
                    let n = Int(sqlite3_column_int64(stmt, 1))
                    rows.append((k, n))
                }
            }
            let groups = rows.count
            let expected = groups > 0 ? total / groups : 0
            print("[\(q.label)] 총 \(total) · 균등 기대 \(total)/\(groups) = \(expected)")
            for (k, n) in rows {
                print("  \(k): \(n)")
            }
        }
    }

    private static func explain(_ db: OpaquePointer, sql: String, bindings: [SQLValue]) throws -> String {
        return try withStatement(db, "EXPLAIN QUERY PLAN \(sql)") { stmt in
            bind(bindings, to: stmt)
            var lines: [String] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let text = sqlite3_column_text(stmt, 3) {
                    lines.append(String(cString: text))
                }
            }
            return lines.joined(separator: " | ")
        }
    }

    private static func measure(_ db: OpaquePointer, sql: String, bindings: [SQLValue]) throws -> (samples: [Double], rowCount: Int) {
        var lastCount = 0
        for _ in 0..<3 {
            lastCount = try fetchRowCount(db, sql: sql, bindings: bindings)
        }

        let iterations = 100
        var samples: [Double] = []
        samples.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let start = DispatchTime.now()
            lastCount = try fetchRowCount(db, sql: sql, bindings: bindings)
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0)
        }
        return (samples, lastCount)
    }

    private static func fetchRowCount(_ db: OpaquePointer, sql: String, bindings: [SQLValue]) throws -> Int {
        try withStatement(db, sql) { stmt in
            bind(bindings, to: stmt)
            var count = 0
            while sqlite3_step(stmt) == SQLITE_ROW {
                count += 1
            }
            return count
        }
    }

    private static func execute(_ db: OpaquePointer, _ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? lastError(db)
            sqlite3_free(error)
            throw SQLiteMatrixError.statementFailure(message: message, sql: sql)
        }
    }

    private static func withStatement<T>(_ db: OpaquePointer, _ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteMatrixError.statementFailure(message: lastError(db), sql: sql)
        }
        defer { sqlite3_finalize(stmt) }
        return try body(stmt)
    }

    private static func bind(_ values: [SQLValue], to stmt: OpaquePointer) {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .int(let int):
                sqlite3_bind_int64(stmt, index, sqlite3_int64(int))
            case .text(let text):
                sqlite3_bind_text(stmt, index, text, -1, sqliteTransient)
            }
        }
    }

    private static func stepDone(_ stmt: OpaquePointer, _ db: OpaquePointer) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw SQLiteMatrixError.statementFailure(message: lastError(db), sql: "prepared statement")
        }
    }

    private static func lastError(_ db: OpaquePointer?) -> String {
        guard let db, let message = sqlite3_errmsg(db) else { return "unknown SQLite error" }
        return String(cString: message)
    }
}

enum SQLiteMatrixError: LocalizedError {
    case openFailure(message: String)
    case statementFailure(message: String, sql: String)

    var errorDescription: String? {
        switch self {
        case .openFailure(let message):
            return "SQLite open 실패: \(message)"
        case .statementFailure(let message, let sql):
            return "SQLite 실행 실패: \(message) / SQL: \(sql)"
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
