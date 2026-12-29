import SwiftUI

struct LaunchPosterView: View {
    let isPreview: Bool
    let onDismiss: () -> Void

    @AppStorage("overtime_launch_poster_name") private var posterNickname: String = "大帅"
    @State private var bgSettled: Bool = false
    @State private var textVisible: Bool = false
    @State private var footerVisible: Bool = false
    @State private var didDismiss: Bool = false

    private var autoDismissSeconds: Double {
        isPreview ? 3.2 : 2.0
    }

    private var heroTitle: String {
        let trimmed = posterNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "今天也辛苦了" : "\(trimmed)，辛苦了"
    }

    var body: some View {
        let greeting = Self.warmGreeting(for: Date())

        VStack(spacing: 0) {
            Spacer()
                .frame(minHeight: 96, idealHeight: 170, maxHeight: 230)

            // Hero message floating cleanly in serene upper-middle starry sky
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [.clear, Color(red: 1.0, green: 0.90, blue: 0.70).opacity(0.75)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 28, height: 1)

                    Image(systemName: "sparkle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(red: 1.0, green: 0.91, blue: 0.72))

                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.90, blue: 0.70).opacity(0.75), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 28, height: 1)
                }
                .opacity(textVisible ? 0.92 : 0)

                Text(heroTitle)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color.white,
                                Color(red: 1.0, green: 0.96, blue: 0.86)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 10, x: 0, y: 4)
                    .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.52).opacity(0.32), radius: 18, x: 0, y: 0)

                Text(greeting)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(Color.white.opacity(0.86))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .shadow(color: Color.black.opacity(0.42), radius: 6, x: 0, y: 2)
            }
            .opacity(textVisible ? 1 : 0)
            .offset(y: textVisible ? 0 : 14)

            Spacer(minLength: 80)

            // Quiet footer anchored neatly above Home Indicator over deep night shore
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.88, blue: 0.64).opacity(0.88))
                    Text("安心记加班")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .tracking(2.5)
                        .foregroundStyle(Color.white.opacity(0.82))
                }

                Text(isPreview ? "轻点屏幕返回设置" : "轻点屏幕跳过")
                    .font(.system(size: 11, weight: .regular))
                    .tracking(1)
                    .foregroundStyle(Color.white.opacity(0.48))
            }
            .opacity(footerVisible ? 1 : 0)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { bgProxy in
                ZStack {
                    Color(red: 7.0 / 255.0, green: 11.0 / 255.0, blue: 28.0 / 255.0)

                    Image("LaunchPosterBg")
                        .resizable()
                        .scaledToFill()
                        .frame(width: bgProxy.size.width, height: bgProxy.size.height)
                        .scaleEffect(bgSettled ? 1.0 : 1.055)
                        .clipped()

                    RadialGradient(
                        colors: [
                            Color(red: 9.0 / 255.0, green: 14.0 / 255.0, blue: 34.0 / 255.0).opacity(0.30),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.35),
                        startRadius: 16,
                        endRadius: min(bgProxy.size.width, 320) * 0.85
                    )
                }
            }
            .ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .onTapGesture {
            triggerDismiss()
        }
        .statusBarHidden(true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(heroTitle)，\(greeting)")
        .accessibilityHint("轻点任意位置跳过开屏海报")
        .onAppear {
            withAnimation(.easeOut(duration: 2.1)) {
                bgSettled = true
            }
            withAnimation(.easeOut(duration: 0.68).delay(0.08)) {
                textVisible = true
            }
            withAnimation(.easeOut(duration: 0.55).delay(0.30)) {
                footerVisible = true
            }
        }
        .task {
            let durationNs = UInt64(autoDismissSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            triggerDismiss()
        }
    }

    private func triggerDismiss() {
        guard !didDismiss else { return }
        didDismiss = true
        onDismiss()
    }

    static func warmGreeting(for date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 0...4:
            return "夜深了，早点歇一歇，星光替你守候"
        case 5...8:
            return "早安，新的一天愿你顺心自在"
        case 9...11:
            return "上午好，忙里偷闲记得喝口水"
        case 12...13:
            return "午安，吃顿热乎饭，小憩片刻吧"
        case 14...17:
            return "下午加油，每一份付出都有回响"
        case 18...20:
            return "暮色温柔，万家灯火等你归"
        default:
            return "夜色渐浓，每一分辛苦都值得被记住"
        }
    }
}
