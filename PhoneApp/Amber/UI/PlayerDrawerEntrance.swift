import SwiftUI


struct PlayerDrawerEntrance: ViewModifier {
  @Environment(AppModel.self) private var app
  var dismissing = false
  var onDismissed: () -> Void = {}
  @State private var progress = 1.0
  func body(content: Content) -> some View {
    content.modifier(DrawerSlide(progress: progress))
      .onAppear {
        withAnimation(
          app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.26)
        ) {
          progress = 0
        }
      }
      .onChange(of: dismissing) { _, closing in
        guard closing else { return }
        withAnimation(
          app.settings.reduceAnimation ? nil : .easeInOut(duration: 0.18),
          completionCriteria: .removed
        ) {
          progress = 1
        } completion: {
          onDismissed()
        }
      }
  }
}
private struct DrawerSlide: GeometryEffect {
  var progress: Double
  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }
  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: 0, y: size.height * progress))
  }
}
