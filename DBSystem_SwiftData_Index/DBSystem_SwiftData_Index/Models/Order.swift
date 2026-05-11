import Foundation
import SwiftData

enum OrderStatus: String, Codable, CaseIterable {
    case preparing  = "배송준비"
    case shipping   = "배송중"
    case delivered  = "배송완료"
    case confirmed  = "구매확정"
}

@Model
final class Order {
    #Index<Order>(
        [\.customer, \.orderDate],
        [\.statusRaw]
    )

    @Attribute(.unique) var orderID: Int
    var customer: Customer?
    var statusRaw: String
    var orderDate: Date
    var totalPrice: Int

    @Relationship(deleteRule: .cascade, inverse: \OrderDetail.order)
    var items: [OrderDetail] = []

    var status: OrderStatus {
        get { OrderStatus(rawValue: statusRaw) ?? .preparing }
        set { statusRaw = newValue.rawValue }
    }

    init(orderID: Int, customer: Customer?, status: OrderStatus, orderDate: Date, totalPrice: Int) {
        self.orderID = orderID
        self.customer = customer
        self.statusRaw = status.rawValue
        self.orderDate = orderDate
        self.totalPrice = totalPrice
    }
}
