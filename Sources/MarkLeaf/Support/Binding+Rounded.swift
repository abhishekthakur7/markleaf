import SwiftUI

extension Binding<Double> {
    /// Moves in steps without the tick marks a slider draws for a `step`.
    func rounded(to step: Double) -> Self {
        Binding(
            get: { wrappedValue },
            set: { newValue in
                // Dividing by a whole number keeps 1.55 from becoming 1.5500000000000003.
                let steps = (1 / step).rounded()
                let rounded = (newValue * steps).rounded() / steps
                if rounded != wrappedValue { wrappedValue = rounded }
            }
        )
    }
}
