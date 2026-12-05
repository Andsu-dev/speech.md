import AppKit
import SwiftUI

struct DynamicIslandView: View {
    var isListening: Bool = true
    var elapsed: TimeInterval = 0
    var notchWidth: CGFloat = 0
    var warning: String?
    var countdownDuration: TimeInterval = 3
    var result: String?
    var isProcessing = false
    var isClosing = false
    var placement: IslandPlacement = .notch
    var isVertical = false
    var onCopy: (() -> Void)?
    var onActivate: (() -> Void)?
    var onDragChange: (() -> Void)?
    var onDragEnd: ((Bool) -> Void)?
    var meetingPrompt: DetectedCall?
    var onRecordMeeting: (() -> Void)?
    var onDismissMeeting: (() -> Void)?

    static let earWidth: CGFloat = 46
    static let warningEarWidth: CGFloat = 150
    static let height: CGFloat = 34
    static let verticalHeight: CGFloat = 140
    static let meetingPromptHeight: CGFloat = 82
    private static let resultFontSize: CGFloat = 12.5
    private static let resultInset: CGFloat = 13

    static func resultWidth(notchWidth: CGFloat) -> CGFloat {
        max(288, notchWidth + earWidth * 2 + 24)
    }

    static func resultHeight(for text: String, notchWidth: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: resultFontSize)
        let bounds = (text as NSString).boundingRect(
            with: NSSize(
                width: resultWidth(notchWidth: notchWidth) - resultInset * 2,
                height: .greatestFiniteMagnitude
            ),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        let line = ceil(font.boundingRectForFont.height)
        return resultInset * 2 + min(ceil(bounds.height), line * 4) + 10 + 26
    }

    private static let dragSlop: CGFloat = 4

    @State private var isDraggingSelf = false
    @State private var isOverButton = false
    @State private var isOpen = false
    @State private var didCopy = false

    var body: some View {
        VStack(spacing: 0) {
            if placement == .bottom { bubble }
            pill
            if placement != .bottom { bubble }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edgeAlignment)
    }

    private func updateCursor(_ phase: HoverPhase) {
        guard case .active = phase else { return NSCursor.arrow.set() }
        (isOverButton ? NSCursor.pointingHand : isDraggingSelf ? .closedHand : .openHand).set()
    }

    private var edgeAlignment: Alignment {
        switch placement {
        case .notch: .top
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }

    private var pill: some View {
        pillContent
            .opacity(isShown ? 1 : 0)
            .background(.black, in: shape)
            .clipShape(shape)
            .onContinuousHover(perform: updateCursor)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard hypot(value.translation.width, value.translation.height)
                            > Self.dragSlop else { return }
                        isDraggingSelf = true
                        onDragChange?()
                    }
                    .onEnded { _ in
                        let moved = isDraggingSelf
                        isDraggingSelf = false
                        onDragEnd?(moved)
                        if !moved, isListening { onActivate?() }
                    }
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.84), value: isClosing)
            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: placement)
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: isVertical)
            .onAppear {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                    isOpen = true
                }
            }
    }

    @ViewBuilder
    private var pillContent: some View {
        if isVertical {
            VStack(spacing: 0) {
                leftEar
                    .frame(height: 24)
                Spacer(minLength: 16)
                rightEar
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 5)
            .frame(width: Self.height, height: isShown ? Self.verticalHeight : 0)
        } else {
            HStack(spacing: 0) {
                leftEar
                    .frame(width: Self.earWidth, height: 16, alignment: .leading)

                Color.clear
                    .frame(width: notchWidth)

                rightEar
                    .frame(width: rightEarWidth, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(
                width: isShown ? nil : notchWidth,
                height: isShown ? Self.height : 0
            )
        }
    }

    @ViewBuilder
    private var leftEar: some View {
        if isProcessing {
            CountdownRing(duration: nil, tint: .white)
                .frame(width: 14, height: 14)
        } else if warning != nil {
            CountdownRing(duration: countdownDuration)
                .frame(width: 15, height: 15)
        } else {
            WaveformBars(isAnimating: isListening)
                .frame(height: 14)
        }
    }

    private var rightEarWidth: CGFloat {
        warning == nil ? Self.earWidth : Self.warningEarWidth
    }

    private func resultBubble(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.system(size: Self.resultFontSize))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                guard !didCopy else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.7)) { didCopy = true }
                onCopy?()
            } label: {
                HStack(spacing: 6) {
                    if didCopy {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        CountdownRing(duration: countdownDuration, tint: .black, track: .black.opacity(0.16))
                            .frame(width: 11, height: 11)
                    }
                    Text(didCopy ? t("Copiado", "Copied") : t("Copiar", "Copy"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .scaleEffect(didCopy ? 0.94 : 1)
            }
            .buttonStyle(.plain)
            .onHover { isOverButton = $0 }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(Self.resultInset)
        .frame(width: Self.resultWidth(notchWidth: notchWidth), alignment: .topLeading)
        .background(.black, in: bubbleShape)
        .onContinuousHover(perform: updateCursor)
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown ? 1 : 0.94, anchor: .top)
        .blur(radius: isShown ? 0 : 6)
        .animation(.spring(response: 0.3, dampingFraction: 0.84), value: isClosing)
    }

    @ViewBuilder
    private var bubble: some View {
        if let result {
            resultBubble(result)
        } else if let meetingPrompt {
            meetingPromptBubble(meetingPrompt)
        }
    }

    private func meetingPromptBubble(_ call: DetectedCall) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "video.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(t("Reunião detectada", "Meeting detected"))
                    .font(.system(size: Self.resultFontSize, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                if let appName = call.appName {
                    Text("· \(appName)")
                        .font(.system(size: Self.resultFontSize))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .lineLimit(1)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { onDismissMeeting?() } label: {
                    Text(t("Ignorar", "Dismiss"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isOverButton = $0 }

                Button { onRecordMeeting?() } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        Text(t("Gravar", "Record"))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isOverButton = $0 }
            }
        }
        .padding(Self.resultInset)
        .frame(width: Self.resultWidth(notchWidth: notchWidth), height: Self.meetingPromptHeight, alignment: .topLeading)
        .background(.black, in: bubbleShape)
        .onContinuousHover(perform: updateCursor)
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown ? 1 : 0.94, anchor: .top)
        .blur(radius: isShown ? 0 : 6)
        .animation(.spring(response: 0.3, dampingFraction: 0.84), value: isClosing)
    }

    private var isShown: Bool { isOpen && !isClosing }

    @ViewBuilder
    private var rightEar: some View {
        if result != nil {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
        } else if let warning {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.yellow)
                Text(warning)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            .transition(.opacity.combined(with: .move(edge: .trailing)))
        } else if !isListening {
            Button { onActivate?() } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isOverButton = $0 }
            .help(t("Começar a gravar", "Start recording"))
        } else {
            Text(formattedElapsed)
                .font(.system(size: isVertical ? 10 : 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .minimumScaleFactor(0.8)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.28), value: elapsed)
        }
    }
    private var shape: some Shape {
        let radius: CGFloat = 10
        var corners = (top: radius, bottom: radius, leading: radius, trailing: radius)
        switch placement {
        case .notch: corners.top = 0
        case .bottom: corners.bottom = 0
        case .left: corners.leading = 0
        case .right: corners.trailing = 0
        }
        if result != nil || meetingPrompt != nil {
            if placement == .bottom { corners.top = 0 } else { corners.bottom = 0 }
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: min(corners.top, corners.leading),
            bottomLeadingRadius: min(corners.bottom, corners.leading),
            bottomTrailingRadius: min(corners.bottom, corners.trailing),
            topTrailingRadius: min(corners.top, corners.trailing),
            style: .continuous
        )
    }

    private var bubbleShape: some Shape {
        let top: CGFloat = placement == .bottom ? 10 : 0
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 10 - top, bottomTrailingRadius: 10 - top, topTrailingRadius: top, style: .continuous)
    }

    private var formattedElapsed: String {
        String(format: "%d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
    }
}

private struct CountdownRing: View {
    let duration: TimeInterval?
    var tint: Color = .yellow
    var track: Color = .white.opacity(0.18)

    @State private var progress: CGFloat = 1
    @State private var turn = false

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: 2)
            Circle()
                .trim(from: 0, to: duration == nil ? 0.3 : progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(turn ? 270 : -90))
        }
        .onAppear {
            if let duration {
                withAnimation(.linear(duration: duration)) { progress = 0 }
            } else {
                withAnimation(.linear(duration: 0.75).repeatForever(autoreverses: false)) { turn = true }
            }
        }
    }
}

private struct WaveformBars: View {
    let isAnimating: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isAnimating)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(0.9))
                        .frame(width: 2.5, height: barHeight(index: index, time: time))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func barHeight(index: Int, time: TimeInterval) -> CGFloat {
        guard isAnimating else { return 14 * 0.16 }
        let phase = Double(index) * 0.55
        let wave = sin(time * 5.2 - phase) * 0.5 + sin(time * 2.7 - phase * 0.7) * 0.32
        return max(2.5, 14 * (0.18 + 0.82 * (wave + 0.82) / 1.64))
    }
}
