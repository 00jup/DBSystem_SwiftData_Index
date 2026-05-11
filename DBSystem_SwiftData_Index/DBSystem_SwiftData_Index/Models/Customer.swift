import Foundation
import SwiftData

@Model
final class Customer {
    #Index<Customer>(
        [\.city, \.age]
    )

    @Attribute(.unique) var custID: Int
    var cname: String
    var age: Int
    var city: String
    var joinDate: Date

    @Relationship(deleteRule: .cascade, inverse: \Order.customer)
    var orders: [Order] = []

    init(custID: Int, cname: String, age: Int, city: String, joinDate: Date) {
        self.custID = custID
        self.cname = cname
        self.age = age
        self.city = city
        self.joinDate = joinDate
    }
}
