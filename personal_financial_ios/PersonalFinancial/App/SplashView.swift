import SwiftUI

/// Branded launch screen shown while restoring the session on startup.
/// Matches the system `UILaunchScreen` (`LaunchLogo` centered in the safe area)
/// so there is no blank gap or layout jump when SwiftUI takes over.
struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detailsVisible = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.background)
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color.brand.opacity(0.14),
                    Color.brandSky.opacity(0.06),
                    .clear
                ],
                center: .center,
                startRadius: 12,
                endRadius: 240
            )
            .ignoresSafeArea()
            .opacity(detailsVisible || reduceMotion ? 1 : 0)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                appBadge

                VStack(spacing: 6) {
                    Text("Personal Financial")
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)

                    Text("Expenses, net worth & goals")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.top, 20)
                .opacity(detailsVisible || reduceMotion ? 1 : 0)
                .offset(y: detailsVisible || reduceMotion ? 0 : 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(.brand)
                        Text("Loading your finances…")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .opacity(detailsVisible || reduceMotion ? 1 : 0)
                    .padding(.bottom, 32)
                }
            }
            .padding(.horizontal, 24)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Personal Financial, loading your finances")
        }
        .onAppear {
            if reduceMotion {
                detailsVisible = true
            } else {
                withAnimation(.easeOut(duration: 0.35)) {
                    detailsVisible = true
                }
            }
        }
    }

    private var appBadge: some View {
        Image(systemName: "chart.line.uptrend.xyaxis")
            .font(.system(size: 38, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 88, height: 88)
            .background(.brandGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .brand.opacity(0.32), radius: 18, y: 8)
            .accessibilityHidden(true)
    }
}

#Preview("Light") {
    SplashView()
}

#Preview("Dark") {
    SplashView()
        .preferredColorScheme(.dark)
}
