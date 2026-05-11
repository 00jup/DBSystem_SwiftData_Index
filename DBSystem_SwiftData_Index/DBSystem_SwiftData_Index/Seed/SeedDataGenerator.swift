import Foundation

enum SeedDataGenerator {
    static let customerCount = 5_000
    static let productCount  = 1_000
    static let orderCount    = 30_000
    static let detailPerOrderRange = 1...4

    static let cities = [
        "서울", "부산", "대구", "인천", "광주",
        "대전", "울산", "수원", "성남", "청주"
    ]
    static let categories = [
        "전자제품", "의류", "식품", "도서", "가구",
        "화장품", "스포츠", "완구", "주방", "펫용품"
    ]
}

struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 0xDEADBEEF : seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
