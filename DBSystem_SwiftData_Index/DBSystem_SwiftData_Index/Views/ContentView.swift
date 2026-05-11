import SwiftUI
import SwiftData

struct ContentView: View {
    @State private var store = MatrixResultsStore()

    var body: some View {
        TabView {
            NavigationStack { BenchmarkView(store: store) }
                .tabItem { Label("쿼리 × 인덱스", systemImage: "speedometer") }

            NavigationStack { ChartsView(store: store) }
                .tabItem { Label("그래프", systemImage: "chart.bar.xaxis") }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Customer.self, Order.self, Product.self, OrderDetail.self], inMemory: true)
}
