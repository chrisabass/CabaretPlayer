import SwiftUI

/// Animated karaoke background using Metal shaders
struct AnimatedKaraokeBackground: View {
    @State private var startTime = Date.now

    /// Background style options
    enum Style {
        case aurora          // Flowing aurora waves
        case auroraWithStars // Aurora + twinkling stars
        case auroraWithOrbs  // Aurora + floating orbs
        case full            // All effects combined
    }

    var style: Style = .auroraWithOrbs
    var intensity: Double = 1.0

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startTime)

            GeometryReader { geometry in
                let size = geometry.size

                backgroundForStyle(elapsed: elapsed, size: size)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func backgroundForStyle(elapsed: TimeInterval, size: CGSize) -> some View {
        switch style {
        case .aurora:
            auroraBackground(elapsed: elapsed, size: size)

        case .auroraWithStars:
            auroraBackground(elapsed: elapsed, size: size)
                .colorEffect(
                    ShaderLibrary.starField(
                        .float2(size.width, size.height),
                        .float(elapsed),
                        .float(0.5)
                    )
                )

        case .auroraWithOrbs:
            auroraBackground(elapsed: elapsed, size: size)
                .colorEffect(
                    ShaderLibrary.floatingOrbs(
                        .float2(size.width, size.height),
                        .float(elapsed),
                        .float(6)
                    )
                )

        case .full:
            auroraBackground(elapsed: elapsed, size: size)
                .colorEffect(
                    ShaderLibrary.starField(
                        .float2(size.width, size.height),
                        .float(elapsed),
                        .float(0.3)
                    )
                )
                .colorEffect(
                    ShaderLibrary.floatingOrbs(
                        .float2(size.width, size.height),
                        .float(elapsed),
                        .float(4)
                    )
                )
        }
    }

    @ViewBuilder
    private func auroraBackground(elapsed: TimeInterval, size: CGSize) -> some View {
        Rectangle()
            .fill(.black)
            .colorEffect(
                ShaderLibrary.auroraBackground(
                    .float2(size.width, size.height),
                    .float(elapsed),
                    .float(intensity)
                )
            )
    }
}

// MARK: - Preview

#Preview("Aurora Background") {
    AnimatedKaraokeBackground(style: .aurora)
}

#Preview("Aurora + Stars") {
    AnimatedKaraokeBackground(style: .auroraWithStars)
}

#Preview("Aurora + Orbs") {
    AnimatedKaraokeBackground(style: .auroraWithOrbs)
}

#Preview("Full Effects") {
    AnimatedKaraokeBackground(style: .full)
}
