import SwiftUI

extension View {
    /// Has `held` follow `value` a double click's interval late, so that the second click still finds
    /// the row it is meant for. The first value is taken at once.
    ///
    /// - Parameter onlyFrom: The one held value that a change away from waits. With nil, every change does.
    func followingAfterDoubleClick(_ value: Bool, into held: Binding<Bool?>, onlyFrom: Bool? = nil) -> some View {
        task(id: value) {
            if let current = held.wrappedValue, current == onlyFrom ?? current {
                try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            }
            if !Task.isCancelled {
                held.wrappedValue = value
            }
        }
    }
}
