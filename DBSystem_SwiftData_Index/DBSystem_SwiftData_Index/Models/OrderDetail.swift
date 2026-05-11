import Foundation
import SwiftData

@Model
final class OrderDetail {
    var order: Order?
    var product: Product?
    var quantity: Int
    var unitprice: Int

    init(order: Order?, product: Product?, quantity: Int, unitprice: Int) {
        self.order = order
        self.product = product
        self.quantity = quantity
        self.unitprice = unitprice
    }
}
