import Foundation
import SwiftData

enum SQLiteInspector {
    static var defaultStoreURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appending(path: "default.store")
    }

    static func sqlite3CommandHint() -> String {
        """
        # 1) 시뮬레이터 컨테이너에서 .store 파일 경로 확인
        xcrun simctl get_app_container booted <BUNDLE_ID> data
        # 2) sqlite3로 직접 열기
        sqlite3 "<위 경로>/Library/Application Support/default.store"
        # 3) 인덱스 목록 확인
        sqlite> .indexes
        sqlite> .schema
        # 4) EXPLAIN QUERY PLAN으로 인덱스 사용 여부 확인
        sqlite> EXPLAIN QUERY PLAN
                SELECT * FROM ZORDER
                WHERE ZCUSTOMER = ?
                ORDER BY ZORDERDATE DESC LIMIT 10;
        """
    }
}
