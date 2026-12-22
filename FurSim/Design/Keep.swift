import SwiftUI

/// Creates a view model once and keeps it for as long as the view is on screen. (`@State` would
/// build a new one, side effects included, every time the parent redraws.)
struct Keep<Model, Content: View>: View {
    private final class Box: ObservableObject {
        let model: Model
        init(_ model: Model) { self.model = model }
    }

    @StateObject private var box: Box
    private let content: (Model) -> Content

    init(_ make: @autoclosure @escaping () -> Model, @ViewBuilder content: @escaping (Model) -> Content) {
        _box = StateObject(wrappedValue: Box(make()))
        self.content = content
    }

    var body: some View { content(box.model) }
}
