import SwiftUI

extension View {
    /// Has `held` follow `value` a double click's interval late, so that the second click still finds
    /// the row it is meant for. The first value is taken at once.
    func followingAfterDoubleClick(_ value: Bool, into held: Binding<Bool?>) -> some View {
        task(id: value) {
            if held.wrappedValue != nil {
                try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            }
            if !Task.isCancelled {
                held.wrappedValue = value
            }
        }
    }
}
