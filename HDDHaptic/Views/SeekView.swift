import SwiftUI

enum DriveStyle {
    static let blue = Color(red: 0.02, green: 0.47, blue: 1)
    static let green = Color(red: 0.25, green: 0.94, blue: 0.72)
    static let secondary = Color(red: 0.60, green: 0.62, blue: 0.70)
    static let card = Color(red: 0.065, green: 0.072, blue: 0.11)
}

struct SeekView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session: SeekSession

    init(session: SeekSession = SeekSession(playback: HDDHapticEngine())) {
        _session = State(initialValue: session)
    }

    var body: some View {
        GeometryReader { geometry in
            // GeometryReader proposes the safe-area size. Choose using the
            // content's measured height so larger text and errors also reflow.
            let isWide = geometry.size.width > geometry.size.height
            ViewThatFits(in: .vertical) {
                content(density: .regular, isWide: isWide)
                content(density: .compact, isWide: isWide)
                content(density: .minimal, isWide: isWide)
            }
            .padding(.horizontal, geometry.size.width < 360 ? 20 : 26)
            .padding(.vertical, 12)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .background(Color.black.ignoresSafeArea())
        .tint(DriveStyle.blue)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.stop() }
        }
        .onDisappear { session.stop() }
    }

    private func content(density: LayoutDensity, isWide: Bool) -> some View {
        Group {
            if isWide {
                HStack(alignment: .center, spacing: 32) {
                    VStack(alignment: .leading, spacing: density.spacing) {
                        header(density: density)
                        statusCard(density: density)
                        footer(showHelp: density == .regular)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: density.spacing) {
                        controls(density: density)
                        playbackButton
                    }
                    .frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                SeekPortraitLayout(
                    spacing: density.spacing,
                    maximumCardGrowth: density == .regular ? 80 : 40
                ) {
                    header(density: density)
                    statusCard(density: density, expandsVertically: true)
                    controls(density: density)
                    VStack(alignment: .leading, spacing: density.spacing) {
                        playbackButton
                        footer(showHelp: density != .minimal)
                    }
                }
            }
        }
        .frame(maxWidth: isWide ? 900 : 440)
    }

    private func statusCard(density: LayoutDensity, expandsVertically: Bool = false) -> some View {
        DriveStatusCard(
            playbackState: session.playbackState,
            reduceMotion: reduceMotion,
            isCompact: density != .regular,
            minimumHeight: density == .regular ? 144 : (density == .compact ? 84 : 44),
            expandsVertically: expandsVertically
        )
    }

    private func header(density: LayoutDensity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if density == .regular {
                Text("SUPERHAPTIC")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(2.8)
                    .foregroundStyle(DriveStyle.secondary)
                    .accessibilityHidden(true)
            }
            Text("HDD Seek")
                .font(.system(density == .regular ? .largeTitle : .title2, design: .rounded, weight: .bold))
                .tracking(-0.9)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if density != .minimal {
                Text("The feeling of a hard drive. Re-created.")
                    .font(.subheadline)
                    .foregroundStyle(DriveStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func controls(density: LayoutDensity) -> some View {
        VStack(alignment: .leading, spacing: density.controlSpacing) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Access frequency")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Toggle(isOn: Binding(
                    get: { session.isAutomatic }, set: { session.setAutomatic($0) }
                )) {
                    Text("Vary automatically")
                        .fixedSize(horizontal: false, vertical: true)
                }
                    .font(.subheadline)
                    .tint(DriveStyle.green)
                    .accessibilityHint("Moves between idle reads and bursts of heavy activity.")
                    .accessibilityIdentifier("automaticToggle")

                Slider(value: frequencyBinding, in: 0...1)
                    .accessibilityLabel("Access frequency")
                    .accessibilityValue(session.activityName)
                    .accessibilityHint("Adjusting this slider turns off automatic variation.")
                    .accessibilityIdentifier("frequencySlider")
                    .animation(reduceMotion ? nil : .linear(duration: 0.24), value: session.automaticFrequency)

                HStack {
                    Text("Idle")
                    Spacer()
                    Text("Normal")
                    Spacer()
                    Text("Busy")
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(DriveStyle.secondary)
                .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Vibration strength")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(session.strength, format: .percent.precision(.fractionLength(0)))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(DriveStyle.secondary)
                        .monospacedDigit()
                        .accessibilityHidden(true)
                }
                Slider(value: Binding(
                    get: { session.strength }, set: { session.setStrength($0) }
                ), in: 0...1)
                    .accessibilityLabel("Vibration strength")
                    .accessibilityValue(Text(session.strength, format: .percent.precision(.fractionLength(0))))
                    .accessibilityIdentifier("strengthSlider")
            }

            Toggle(isOn: Binding(
                get: { session.soundEnabled }, set: { session.setSoundEnabled($0) }
            )) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HDD seek sounds")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if density != .minimal {
                        Text("Recorded drive clicks, synced with the vibrations.")
                            .font(.caption)
                            .foregroundStyle(DriveStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(DriveStyle.green)
            .accessibilityLabel("HDD seek sounds")
            .accessibilityHint("Adds recorded hard drive sounds. Use your device volume to adjust the sound.")
            .accessibilityIdentifier("seekSoundsToggle")
        }
        .foregroundStyle(.white)
    }

    private var frequencyBinding: Binding<Double> {
        Binding(
            get: { session.accessFrequency },
            set: { session.setAccessFrequency($0) }
        )
    }

    private var playbackButton: some View {
        Button(action: session.togglePlayback) {
            HStack(spacing: 9) {
                Image(systemName: session.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                Text(session.isRunning ? "Stop" : "Start")
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .background(DriveStyle.blue, in: Capsule())
        }
        .buttonStyle(DriveButtonStyle())
        .accessibilityLabel(session.isRunning ? "Stop hard drive simulation" : "Start hard drive simulation")
        .accessibilityIdentifier("playbackButton")
    }

    private func footer(showHelp: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = session.errorMessage {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hapticError")
            }
            if showHelp {
                Text("Stops when you leave the app. Seek sounds are optional; use your device volume to adjust them.")
                    .font(.caption)
                    .foregroundStyle(DriveStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Measures the four portrait sections without compressing their text, then
/// shares spare height between the drive card and the gaps. The header and
/// playback section stay at the safe area's top and bottom edges.
private struct SeekPortraitLayout: Layout {
    let spacing: CGFloat
    let maximumCardGrowth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = measuredSizes(subviews, width: proposal.width)
        let minimumHeight = sizes.reduce(0) { $0 + $1.height } + totalSpacing(for: subviews.count)
        return CGSize(
            width: proposal.width ?? sizes.map(\.width).max() ?? 0,
            height: max(minimumHeight, proposal.height ?? minimumHeight)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = measuredSizes(subviews, width: bounds.width)
        let minimumHeight = sizes.reduce(0) { $0 + $1.height } + totalSpacing(for: subviews.count)
        let extraHeight = max(0, bounds.height - minimumHeight)
        let cardGrowth = min(maximumCardGrowth, extraHeight * 0.5)
        let gap = spacing + (extraHeight - cardGrowth) / CGFloat(max(1, subviews.count - 1))
        var y = bounds.minY

        for (index, subview) in subviews.enumerated() {
            let height = sizes[index].height + (index == 1 ? cardGrowth : 0)
            subview.place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: height)
            )
            y += height + gap
        }
    }

    private func measuredSizes(_ subviews: Subviews, width: CGFloat?) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
    }

    private func totalSpacing(for count: Int) -> CGFloat {
        spacing * CGFloat(max(0, count - 1))
    }
}

private enum LayoutDensity {
    case regular, compact, minimal

    var spacing: CGFloat {
        switch self {
        case .regular: 18
        case .compact: 12
        case .minimal: 8
        }
    }

    var controlSpacing: CGFloat {
        switch self {
        case .regular: 20
        case .compact: 14
        case .minimal: 10
        }
    }
}

struct DriveStatusCard: View {
    let playbackState: SeekSession.PlaybackState
    var reduceMotion = false
    var isCompact = false
    var minimumHeight: CGFloat = 144
    var expandsVertically = false

    private var isPlaying: Bool { playbackState == .playing }
    private var status: String {
        switch playbackState {
        case .stopped: "Ready to seek"
        case .starting: "Starting…"
        case .playing: "Seeking"
        }
    }

    var body: some View {
        let layout = isCompact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 14))
        layout {
            Image(systemName: "internaldrive.fill")
                .font(.system(size: isCompact ? 30 : 54, weight: .regular))
                .foregroundStyle(DriveStyle.blue)
                .symbolEffect(.pulse, options: .repeating, isActive: isPlaying && !reduceMotion)
                .accessibilityHidden(true)

            HStack(spacing: 7) {
                Circle()
                    .fill(isPlaying ? DriveStyle.green : DriveStyle.secondary.opacity(0.6))
                    .frame(width: 5, height: 5)
                Text(status)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isPlaying ? .white : DriveStyle.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCompact ? 7 : 18)
        .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: expandsVertically ? .infinity : nil)
        .background(DriveStyle.card, in: RoundedRectangle(cornerRadius: isCompact ? 16 : 24))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hard drive")
        .accessibilityValue(status)
        .accessibilityIdentifier("driveStatus")
    }
}

private struct DriveButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview("iPhone Air", traits: .fixedLayout(width: 420, height: 816)) {
    SeekView()
        .preferredColorScheme(.dark)
}

#Preview("Small iPhone", traits: .fixedLayout(width: 375, height: 647)) {
    SeekView()
        .preferredColorScheme(.dark)
}

#Preview("Large iPhone", traits: .fixedLayout(width: 440, height: 874)) {
    SeekView()
        .preferredColorScheme(.dark)
}

#Preview("Landscape", traits: .fixedLayout(width: 718, height: 354)) {
    SeekView()
        .preferredColorScheme(.dark)
}

#Preview("Larger text", traits: .fixedLayout(width: 420, height: 816)) {
    SeekView()
        .dynamicTypeSize(.accessibility1)
        .preferredColorScheme(.dark)
}

#Preview("Seeking") {
    DriveStatusCard(playbackState: .playing)
        .padding(26)
        .background(.black)
        .preferredColorScheme(.dark)
}
