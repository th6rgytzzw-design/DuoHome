import AetherEngine
import Combine
import SwiftUI

/// The subtitle lines due right now. Separate from the player, so a new line only redraws the
/// subtitles and not the player's controls.
@MainActor
public final class TheaterSubtitles: ObservableObject {
    @Published private(set) var showing: [SubtitleCue] = []
    /// The picture's size in its own pixels, for placing picture subtitles (Blu-ray discs' PGS).
    @Published private(set) var coded: CGSize = .zero
    private(set) var pixelAspect: Double = 1
    @Published var fit: TheaterPlayer.Fit = .fit

    private var bag = Set<AnyCancellable>()

    func attach(to engine: AetherEngine) {
        clear()
        // Cues are stamped in the file's own time, which is what sourceTime follows.
        engine.clock.$sourceTime
            .combineLatest(engine.$subtitleCues)
            .map { now, cues in cues.filter { $0.startTime <= now && now < $0.endTime } }
            .removeDuplicates()
            .sink { [weak self] cues in self?.showing = cues }
            .store(in: &bag)
        engine.$sourceVideoWidth.combineLatest(engine.$sourceVideoHeight)
            .map { CGSize(width: Double($0), height: Double($1)) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] size in
                self?.pixelAspect = engine?.sourceVideoPixelAspectRatio ?? 1
                self?.coded = size
            }
            .store(in: &bag)
    }

    func clear() {
        bag.removeAll()
        showing = []
    }
}

/// Draws the subtitles over the picture: text at the bottom (or where the file asks for the top),
/// picture subtitles where the disc puts them.
public struct TheaterSubtitleView: View {
    @ObservedObject private var subtitles: TheaterSubtitles
    /// How much of the bottom the player's controls cover, so text moves up out of their way.
    private let bottomInset: CGFloat

    public init(_ subtitles: TheaterSubtitles, bottomInset: CGFloat = 0) {
        self.subtitles = subtitles
        self.bottomInset = bottomInset
    }

    public var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let picture = pictureRect(in: bounds)
            ZStack {
                ForEach(pictures) { item in
                    let frame = place(item.image, picture: picture, bounds: bounds)
                    Image(decorative: item.image.cgImage, scale: 1)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
                VStack(spacing: 0) {
                    lines(topCues, height: geo.size.height)
                        .padding(.top, geo.size.height * 0.05)
                    Spacer(minLength: 0)
                    lines(bottomCues, height: geo.size.height)
                        .padding(.bottom, max(geo.size.height * 0.05, bottomInset))
                        .animation(.easeInOut(duration: 0.2), value: bottomInset)
                }
                .padding(.horizontal, geo.size.width * 0.08)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Text

    private var topCues: [SubtitleCue] {
        subtitles.showing.filter { $0.text != nil && Self.wantsTop($0) }
    }

    private var bottomCues: [SubtitleCue] {
        subtitles.showing.filter { $0.text != nil && !Self.wantsTop($0) }
    }

    private static func wantsTop(_ cue: SubtitleCue) -> Bool {
        if let y = cue.placement?.position?.y { return y < 0.4 }
        return (cue.placement?.alignment ?? 2) >= 7
    }

    @ViewBuilder
    private func lines(_ cues: [SubtitleCue], height: CGFloat) -> some View {
        if !cues.isEmpty {
            VStack(spacing: 2) {
                ForEach(cues) { cue in
                    Self.styled(cue)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: min(max(height * 0.055, 17), 54), weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.95), radius: 1.5, x: 0, y: 1)
            .shadow(color: .black.opacity(0.7), radius: 5)
        }
    }

    private static func styled(_ cue: SubtitleCue) -> Text {
        guard case .richText(let runs) = cue.body else { return Text(verbatim: cue.text ?? "") }
        var line = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            var intent: InlinePresentationIntent = []
            if run.isBold { intent.insert(.stronglyEmphasized) }
            if run.isItalic { intent.insert(.emphasized) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if run.isUnderlined { piece.underlineStyle = .single }
            if let color = run.color {
                piece.foregroundColor = Color(red: Double(color.r) / 255, green: Double(color.g) / 255,
                                              blue: Double(color.b) / 255)
            }
            line.append(piece)
        }
        return Text(line)
    }

    // MARK: Pictures

    private struct Picture: Identifiable {
        let id: String
        let image: SubtitleImage
    }

    private var pictures: [Picture] {
        subtitles.showing.compactMap { cue in
            guard case .image(let image) = cue.body else { return nil }
            return Picture(id: "\(cue.id)-\(image.position.minX)-\(image.position.minY)", image: image)
        }
    }

    /// Where the picture sits on the screen for Fit, Fill or Stretch.
    private func pictureRect(in bounds: CGRect) -> CGRect {
        let size = CGSize(width: subtitles.coded.width * subtitles.pixelAspect, height: subtitles.coded.height)
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let across = bounds.width / size.width, down = bounds.height / size.height
        let scale: CGFloat
        switch subtitles.fit {
        case .stretch: return bounds
        case .fit: scale = min(across, down)
        case .fill: scale = max(across, down)
        }
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    /// The disc's canvas can be taller than a cropped rip: it lines up with the picture's width and
    /// centre. Anything that would then fall off the screen is moved back onto it.
    private func place(_ image: SubtitleImage, picture: CGRect, bounds: CGRect) -> CGRect {
        var canvas = picture
        let coded = subtitles.coded
        if image.canvasSize.width > 0, image.canvasSize.height > 0, coded.width > 0, coded.height > 0 {
            let tall = image.canvasSize.height * (coded.width / image.canvasSize.width) / coded.height
            canvas = CGRect(x: picture.minX, y: picture.midY - picture.height * tall / 2,
                            width: picture.width, height: picture.height * tall)
        }
        var frame = CGRect(x: canvas.minX + image.position.minX * canvas.width,
                           y: canvas.minY + image.position.minY * canvas.height,
                           width: image.position.width * canvas.width,
                           height: image.position.height * canvas.height)
        let lowest = bounds.maxY - max(8, bottomInset)
        if frame.midY > bounds.midY, frame.maxY > lowest { frame.origin.y = lowest - frame.height }
        if frame.minY < 8 { frame.origin.y = 8 }
        return frame
    }
}
