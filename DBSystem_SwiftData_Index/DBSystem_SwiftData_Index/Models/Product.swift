import Foundation
import SwiftData

@Model
final class Product {
    #Index<Product>(
        [\.category, \.price]
    )

    @Attribute(.unique) var productID: Int
    var pname: String
    var category: String
    var price: Int
    var stock: Int

    init(productID: Int, pname: String, category: String, price: Int, stock: Int) {
        self.productID = productID
        self.pname = pname
        self.category = category
        self.price = price
        self.stock = stock
    }
}
