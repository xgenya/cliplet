import SwiftUI

extension View {
    func floatingPanelSurface(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return clipShape(shape).background { Color.clear.glassEffect(.regular, in: shape) }
    }
}
