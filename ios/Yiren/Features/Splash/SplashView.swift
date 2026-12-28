import SwiftUI

/// 品牌启动页 —— 与 Android SplashScreen 完全对齐：
/// 暖色渐变 + 眨眼 logo 角色 + 离线说明 + 版本号；右上角显示倒计时并可随时跳过；
/// 远程配置了启动图（splash.json）则整屏显示远程图。
struct SplashView: View {
    let onFinished: () -> Void
    @StateObject private var remote = SplashRemoteStore.shared

    @State private var secondsLeft = 5
    @State private var finished = false

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }

    private var zh: Bool { PromptTemplates.isZhUi }
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.brandSecondary, .brandCoral, .brandTertiary],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if let img = remote.cachedImage {
                // 远程运营图：整屏展示，让图自己说话。
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 0) {
                    Spacer()
                    BlinkingLogo()
                        .frame(width: 170, height: 170)
                    Spacer().frame(height: 28)
                    Text(zh ? "译人" : "Yiren")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer().frame(height: 6)
                    Text(zh ? "离线 AI 翻译与问答" : "Offline AI translation & Q&A")
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Text(zh ? "离线处理，数据不出手机" : "Processed on your device")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.bottom, 88)
                }
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: finish) {
                        Text(zh ? "跳过 \(secondsLeft)s" : "Skip \(secondsLeft)s")
                            .monospacedDigit()
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .toolbarHitArea()
                    }
                    .padding(.top, 12)
                    .padding(.trailing, 16)
                }
                Spacer()
                Text("v\(version)")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.bottom, 40)
            }
        }
        .task {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(secondsLeft)
            while !finished {
                let nextTick = deadline - .seconds(secondsLeft - 1)
                do { try await clock.sleep(until: nextTick) } catch { return }
                guard !finished, !Task.isCancelled else { return }
                if secondsLeft == 1 {
                    finish()
                    return
                }
                secondsLeft -= 1
            }
        }
    }
}

/// 用 logo master SVG 的几何重绘的白色角色（1024 视口）：
/// 头=气泡圆 + 左下尾巴三角，身=肩部双三次曲线；
/// 眼睛 destinationOut 真镂空透出渐变，入场后连眨两下。
private struct BlinkingLogo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink: CGFloat = 1
    @State private var bounce: CGFloat = 0.84
    @State private var tapCount = 0

    var body: some View {
        LogoCanvas(blink: blink)
            .scaleEffect(reduceMotion ? 1 : bounce)
            .onTapGesture { tapCount += 1 }
            // 点击时取消自动动画，避免两段眨眼同时写入同一个状态。
            .task(id: tapCount) {
                guard !reduceMotion else { return }
                do {
                    if tapCount == 0 {
                        try await Task.sleep(for: .milliseconds(100))
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.65)) { bounce = 1 }
                        try await Task.sleep(for: .milliseconds(500))
                    } else {
                        withAnimation(.easeOut(duration: 0.12)) { bounce = 1.12 }
                        try await Task.sleep(for: .milliseconds(120))
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bounce = 1 }
                    }
                    try await doBlink()
                    try await Task.sleep(for: .milliseconds(150))
                    try await doBlink()
                } catch { return }
            }
    }

    private func doBlink() async throws {
        withAnimation(.easeIn(duration: 0.08)) { blink = 0.06 }
        try await Task.sleep(for: .milliseconds(110))
        withAnimation(.easeOut(duration: 0.13)) { blink = 1 }
        try await Task.sleep(for: .milliseconds(130))
    }
}

// 让 Canvas 在每一帧按眼睛开合程度重绘。
private struct LogoCanvas: View, Animatable {
    var blink: CGFloat
    var animatableData: CGFloat {
        get { blink }
        set { blink = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 1024
            ctx.scaleBy(x: s, y: s)
            ctx.drawLayer { layer in
                // 头：圆心(512,380) r150 + 尾巴三角（顶点都在圆周/原 SVG 点上）。
                var head = Path(ellipseIn: CGRect(x: 512 - 150, y: 380 - 150, width: 300, height: 300))
                head.move(to: CGPoint(x: 408, y: 487))
                head.addLine(to: CGPoint(x: 328, y: 533))
                head.addLine(to: CGPoint(x: 358, y: 451))
                head.closeSubpath()
                layer.fill(head, with: .color(.white))
                // 肩身（原 SVG cubic 原样）。
                var bodyPath = Path()
                bodyPath.move(to: CGPoint(x: 300, y: 858))
                bodyPath.addCurve(to: CGPoint(x: 512, y: 520),
                                  control1: CGPoint(x: 300, y: 622),
                                  control2: CGPoint(x: 392, y: 520))
                bodyPath.addCurve(to: CGPoint(x: 724, y: 858),
                                  control1: CGPoint(x: 632, y: 520),
                                  control2: CGPoint(x: 724, y: 622))
                bodyPath.closeSubpath()
                layer.fill(bodyPath, with: .color(.white))
                // 眼睛：destinationOut 镂空，以眼心为轴 scaleY 眨眼。
                layer.blendMode = .destinationOut
                for cx in [476.0, 548.0] {
                    let r = 26.0
                    let rect = CGRect(x: cx - r, y: 392 - r * blink, width: r * 2, height: r * 2 * blink)
                    layer.fill(Path(ellipseIn: rect), with: .color(.black))
                }
            }
        }
    }
}
