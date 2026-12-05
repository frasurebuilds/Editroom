import Foundation

/// The caption track: one per sequence, above the video tracks. Its captions aren't stored; they're read
/// from what's said in each captioned clip (its file's transcript), so they follow every trim, cut and
/// move of the clip they come from.
struct CaptionTrack: Codable, Hashable {
    var hidden = false
    var style = CaptionStyle()
}

/// How every caption looks. One style for the whole track.
struct CaptionStyle: Codable, Hashable {
    /// Point size relative to a 1080px frame's shorter side.
    var size: Double = 64
    /// Where the captions sit, as a fraction down the frame (their middle).
    var y: Double = 0.78
    /// The word being said lights up.
    var highlight = true
    var textColor = RGBA.white
    var highlightColor = RGBA(r: 1, g: 0.84, b: 0.25, a: 1)
    /// A dark edge around the letters, so they read over anything.
    var outline = true
    var outlineColor = RGBA.black

    // Everything below is nil until it's set, so a project that doesn't use it reads, draws and saves as before.
    /// Font family; nil is the heavy system font.
    var fontName: String?
    /// With a font: its bold face (nil is bold).
    var bold: Bool?
    /// Space added between letters, as a percentage of the size, like a title's.
    var tracking: Double?
    /// A soft shadow under the letters, like a title's, in points of a frame 1080 pixels on its shorter side.
    var shadow: TextShadow?
    /// Which edge of the caption sits at `x`; nil is its middle.
    var align: CaptionAlign?
    /// Where the captions sit across the frame, as a fraction; nil is the middle.
    var x: Double?
    /// The longest line, in characters. Lines then break by their words alone, the same on every frame shape;
    /// nil wraps at the frame's width.
    var lineChars: Int?
    /// The distance from one line to the next, as a multiple of the size; nil is the font's own.
    var lineHeight: Double?
    /// Words appear as they're said, the caption filling in.
    var reveal: Bool?
    /// The longest caption, in characters and seconds; nil is 26 and 2.6.
    var phraseChars: Int?
    var phraseSeconds: Double?
    /// How long a caption may stay up waiting for the next one, in seconds; nil is not at all.
    var linger: Double?
    /// The text colour of captions set to the other look.
    var altColor: RGBA?

    static let sizeRange = 28.0...400.0
    static let trackingRange = -50.0...100.0

    var isBold: Bool { bold ?? true }
    var alignment: CaptionAlign { align ?? .center }
    var across: Double { x ?? 0.5 }
    var reveals: Bool { reveal == true }
    var maxChars: Int { max(4, phraseChars ?? CaptionLayout.maxChars) }
    var maxSeconds: Double { max(0.3, phraseSeconds ?? CaptionLayout.maxSeconds) }
    var stays: Double { max(0, linger ?? 0) }
    var otherColor: RGBA { altColor ?? RGBA(r: 0.086, g: 0.086, b: 0.086, a: 1) }
    var showsShadow: Bool { shadow?.on == true }
    /// Nothing set that changes how a caption is drawn: the look captions have always had.
    var isPlain: Bool {
        (fontName ?? "").isEmpty && bold == nil && tracking == nil && !showsShadow && alignment == .center && x == nil
            && lineChars == nil && lineHeight == nil && !reveals
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CaptionStyle()
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? d.size
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? d.y
        highlight = try c.decodeIfPresent(Bool.self, forKey: .highlight) ?? d.highlight
        textColor = try c.decodeIfPresent(RGBA.self, forKey: .textColor) ?? d.textColor
        highlightColor = try c.decodeIfPresent(RGBA.self, forKey: .highlightColor) ?? d.highlightColor
        outline = try c.decodeIfPresent(Bool.self, forKey: .outline) ?? d.outline
        outlineColor = try c.decodeIfPresent(RGBA.self, forKey: .outlineColor) ?? d.outlineColor
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName)
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold)
        tracking = try c.decodeIfPresent(Double.self, forKey: .tracking)
        shadow = try c.decodeIfPresent(TextShadow.self, forKey: .shadow)
        align = try c.decodeIfPresent(CaptionAlign.self, forKey: .align)
        x = try c.decodeIfPresent(Double.self, forKey: .x)
        lineChars = try c.decodeIfPresent(Int.self, forKey: .lineChars)
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight)
        reveal = try c.decodeIfPresent(Bool.self, forKey: .reveal)
        phraseChars = try c.decodeIfPresent(Int.self, forKey: .phraseChars)
        phraseSeconds = try c.decodeIfPresent(Double.self, forKey: .phraseSeconds)
        linger = try c.decodeIfPresent(Double.self, forKey: .linger)
        altColor = try c.decodeIfPresent(RGBA.self, forKey: .altColor)
    }
}

enum CaptionAlign: String, Codable, CaseIterable { case left, center, right }

/// How one caption differs from the track's style. Every part is nil until set.
struct CaptionLook: Codable, Hashable {
    var x: Double?
    var y: Double?
    var align: CaptionAlign?
    var size: Double?
    /// The other look: the style's second colour, without a shadow.
    var variant: Bool?
    /// Seconds this caption stays after its last word, in place of the style's.
    var hold: Double?

    var isEmpty: Bool { x == nil && y == nil && align == nil && size == nil && variant != true && hold == nil }
}

/// Something set on one word of a file's transcript: where captions and lines break, when the word appears, how
/// big it's drawn, and how the caption starting at it looks. Kept by file, like fixes, but apart from them, so
/// retyping a word leaves these alone.
struct CaptionMark: Codable, Hashable {
    enum Cut: String, Codable { case caption, line, join }

    /// The word's start in the file, which identifies it.
    var at: Double
    /// The word as it was heard, to find it again if the file is heard afresh and its times move.
    var text: String?
    /// A new caption or a new line starts at this word, or no caption ever starts at it.
    var cut: Cut?
    /// Seconds added to when the word appears.
    var shift: Double?
    /// The word drawn this many times the caption's size.
    var scale: Double?
    /// The word in the style's second colour (true) or its main one (false), whatever its caption has.
    var other: Bool?
    /// The look of the caption starting here, up to the next word a caption is cut at.
    var look: CaptionLook?

    var isEmpty: Bool { cut == nil && (shift ?? 0) == 0 && (scale ?? 1) == 1 && other == nil && (look?.isEmpty ?? true) }

    static let scaleRange = 0.5...3.0
    static let shiftRange = -1.0...1.0
}

/// A change to one word of a file's transcript, made on a caption: new text, or "" to leave it out.
/// Kept by file, so a fix shows wherever that file is used.
struct CaptionFix: Codable, Hashable {
    /// The word's start in the file, which identifies it.
    var start: Double
    var text: String
    /// Joined to the word before: its time goes to that word, whose text says them both.
    var merged: Bool?
}

/// One caption: a few words shown together.
struct CaptionBlock: Hashable, Identifiable {
    struct Word: Hashable {
        /// Timeline times.
        var start: Double
        var end: Double
        var text: String
        /// The word's start in its file, for fixes.
        var source: Double
        /// The words in the file it stands for (more than one when a retyped caption has new words).
        var covers: [Double]
        /// Drawn this many times the caption's size.
        var scale: Double? = nil
        /// In the style's second colour (true) or its main one (false); nil is as its caption.
        var other: Bool? = nil
        /// A new line starts at this word.
        var newLine = false
        /// No caption starts at this word on its own (it's joined to the one before, or starts a line).
        var glued = false
    }

    /// The clip it comes from and its first word's time in the file: steady through trims and moves.
    var id: String { "\(clipID.uuidString)@\(Int((words.first?.source ?? 0) * 1000))" }
    var clipID: UUID
    var assetID: UUID
    var start: Double
    var end: Double
    var words: [Word]
    /// How this caption differs from the track's style.
    var look: CaptionLook? = nil
    /// When speech left out of the captions starts after this one's last word, before the clip's next caption.
    var until: Double? = nil

    var text: String { words.map(\.text).joined(separator: " ") }

    /// The words as typed: a line to each line a word is marked to start (not where the caption wraps by itself).
    var lines: String {
        words.enumerated().map { i, w in (i == 0 ? "" : w.newLine ? "\n" : " ") + w.text }.joined()
    }

    /// The words in the file the caption stands for, in order.
    var covered: [Double] {
        var out: [Double] = []
        for w in words { for c in w.covers where out.last != c && !out.contains(c) { out.append(c) } }
        return out
    }
}

extension Project {
    /// Clips whose speech is captioned: sound clips (a video's sound is its linked audio clip).
    var captionedClips: [Clip] {
        guard captions != nil else { return [] }
        return clips.filter { $0.captioned == true && $0.kind == .audio && $0.playsSource && !$0.playsBackwards }
    }

    /// The sound clips that captioning these clips means: each one's own sound, or its linked sound.
    func captionTargets(_ ids: Set<UUID>) -> Set<UUID> {
        let group = linked(ids)
        return Set(clips.filter { group.contains($0.id) && $0.kind == .audio && $0.playsSource }.map(\.id))
    }

    /// With nothing picked: the sound of clips from video files (people on camera), and of any track
    /// something ducks under (a voiceover). Music on its own track is left alone.
    var defaultCaptionTargets: Set<UUID> {
        let voices = Set(audioTracks.compactMap(\.duckUnder))
        return Set(clips.filter { c in
            guard c.kind == .audio, c.playsSource, let a = asset(c.assetID) else { return false }
            return a.kind == .video || voices.contains(c.trackID)
        }.map(\.id))
    }

    /// Turns captions on for these sound clips, making the caption track if there isn't one.
    mutating func addCaptions(_ ids: Set<UUID>) {
        if captions == nil { captions = CaptionTrack() }
        for i in clips.indices where ids.contains(clips[i].id) { clips[i].captioned = true }
    }

    /// Turns captions off for these clips; the track goes when nothing's captioned any more. Words fixed or
    /// left out in a file no captioned clip uses any more go too, so captioning it again starts afresh.
    mutating func removeCaptions(_ ids: Set<UUID>) {
        for i in clips.indices where ids.contains(clips[i].id) { clips[i].captioned = nil }
        if !clips.contains(where: { $0.captioned == true }) { return removeCaptionTrack() }
        let still = Set(clips.filter { $0.captioned == true }.compactMap(\.assetID))
        captionFixes = captionFixes?.filter { still.contains($0.key) }
        if captionFixes?.isEmpty == true { captionFixes = nil }
        captionMarks = captionMarks?.filter { still.contains($0.key) }
        if captionMarks?.isEmpty == true { captionMarks = nil }
    }

    /// Removes the caption track, every clip's captions, and every word fixed or left out.
    mutating func removeCaptionTrack() {
        captions = nil
        captionFixes = nil
        captionMarks = nil
        for i in clips.indices { clips[i].captioned = nil }
    }

    /// The mark on a word of a file (the word's start in the file, and what it says), if it has one.
    func captionMark(_ asset: UUID, at source: Double, text: String? = nil) -> CaptionMark? {
        captionMarkIndex(asset, at: source, text: text).flatMap { captionMarks?[asset]?[$0] }
    }

    private func captionMarkIndex(_ asset: UUID, at source: Double, text: String?) -> Int? {
        guard let marks = captionMarks?[asset] else { return nil }
        if let i = marks.firstIndex(where: { abs($0.at - source) < CaptionLayout.markNear }) { return i }
        guard let text else { return nil }
        // Heard afresh, its time moved: the same word close by.
        return marks.indices.filter { marks[$0].text?.lowercased() == text.lowercased() && abs(marks[$0].at - source) < CaptionLayout.markFar }
            .min { abs(marks[$0].at - source) < abs(marks[$1].at - source) }
    }

    /// Changes the mark on a word of a file, making it if need be; a mark left with nothing set goes.
    mutating func setCaptionMark(_ asset: UUID, at source: Double, text: String? = nil, _ change: (inout CaptionMark) -> Void) {
        var marks = captionMarks?[asset] ?? []
        var mark: CaptionMark
        if let i = captionMarkIndex(asset, at: source, text: text) {
            mark = marks.remove(at: i)
            mark.at = source
        } else {
            mark = CaptionMark(at: source)
        }
        if let text { mark.text = text }
        change(&mark)
        if let s = mark.scale { mark.scale = s.clamped(to: CaptionMark.scaleRange) }
        if let s = mark.shift { mark.shift = s.clamped(to: CaptionMark.shiftRange) }
        if mark.scale == 1 { mark.scale = nil }
        if mark.shift == 0 { mark.shift = nil }
        if mark.look?.isEmpty == true { mark.look = nil }
        if !mark.isEmpty { marks.append(mark) }
        marks.sort { $0.at < $1.at }
        if captionMarks == nil { captionMarks = [:] }
        captionMarks?[asset] = marks.isEmpty ? nil : marks
        if captionMarks?.isEmpty == true { captionMarks = nil }
    }

    /// Changes how one caption looks. A caption is cut at its first word and at the word after its last
    /// (`next`, the first word of the caption that follows in the same clip), so the look covers just it.
    mutating func setCaptionLook(_ block: CaptionBlock, next: CaptionBlock.Word?, _ change: (inout CaptionLook) -> Void) {
        guard let first = block.words.first else { return }
        var look = block.look ?? CaptionLook()
        change(&look)
        if let x = look.x { look.x = x.clamped(to: 0...1) }
        if let y = look.y { look.y = y.clamped(to: 0.02...0.98) }
        if let s = look.size { look.size = s.clamped(to: CaptionStyle.sizeRange) }
        if look.variant == false { look.variant = nil }
        if let h = look.hold { look.hold = h.clamped(to: 0...5) }
        if let next, captionMark(block.assetID, at: next.source)?.cut != .caption {
            // Whatever look ran on past this caption stays on what follows.
            setCaptionMark(block.assetID, at: next.source) { m in
                m.cut = .caption
                if m.look == nil { m.look = block.look }
            }
        }
        setCaptionMark(block.assetID, at: first.source) { m in
            m.cut = .caption
            m.look = look.isEmpty ? nil : look
        }
    }

    /// Sets what a caption says. As many words as were said replace them one for one; otherwise the first
    /// word takes the whole text and the rest join it, so the caption keeps its time and the new words share
    /// it out. Empty text leaves them all out. Each line typed after the first starts a line of the caption.
    mutating func setCaptionText(_ block: CaptionBlock, to text: String) {
        let typed = text.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
        let new = typed.flatMap { $0 }
        // The words that start a line, by their place in the text.
        var starts: Set<Int> = []
        var count = 0
        for line in typed.dropLast() {
            count += line.count
            starts.insert(count)
        }
        let said = block.covered
        var fixes = captionFixes?[block.assetID] ?? []
        func set(_ source: Double, _ t: String, merged: Bool = false) {
            fixes.removeAll { abs($0.start - source) < 0.0005 }
            fixes.append(CaptionFix(start: source, text: t, merged: merged ? true : nil))
        }
        if new.isEmpty {
            for source in said { set(source, "") }
        } else if new.count == said.count {
            // Every word set, so words an earlier edit left out or joined come back.
            for (source, t) in zip(said, new) { set(source, t) }
        } else {
            // The lines stay in the first word's text, which is where its new words are read from.
            let whole = typed.map { $0.joined(separator: " ") }.joined(separator: "\n")
            for (i, source) in said.enumerated() { set(source, i == 0 ? whole : "", merged: i > 0) }
        }
        if captionFixes == nil { captionFixes = [:] }
        captionFixes?[block.assetID] = fixes.sorted { $0.start < $1.start }
        // Lines are marked on the words themselves when each word said has one typed for it.
        let lined = new.count == said.count ? starts : []
        for (i, source) in said.enumerated().dropFirst() {
            let cut = captionMark(block.assetID, at: source)?.cut
            if lined.contains(i), cut != .line {
                setCaptionMark(block.assetID, at: source) { $0.cut = .line }
            } else if !lined.contains(i), cut == .line {
                setCaptionMark(block.assetID, at: source) { $0.cut = nil }
            }
        }
    }
}

/// Lays out the captions: each captioned clip's words, where they're said on the timeline, in short
/// phrases that read at a glance.
enum CaptionLayout {
    /// Longest phrase, in characters, and longest time on screen.
    static let maxChars = 26
    static let maxSeconds = 2.6
    /// A pause this long starts a new caption.
    static let pause = 0.5
    /// A mark is on the word starting this near it; failing that, on the same word this near.
    static let markNear = 0.02
    static let markFar = 0.5

    static func blocks(_ project: Project, transcript: (MediaAsset) -> Transcript?) -> [CaptionBlock] {
        var out: [CaptionBlock] = []
        let style = project.captions?.style ?? CaptionStyle()
        for clip in project.captionedClips {
            guard let asset = project.asset(clip.assetID), let script = transcript(asset), !script.isEmpty else { continue }
            out += blocks(for: clip, asset: asset, words: script.words, fixes: project.captionFixes?[asset.id] ?? [],
                          marks: project.captionMarks?[asset.id] ?? [], style: style)
        }
        out.sort { $0.start < $1.start }
        // Overlapping speech (two people at once): each caption gives way to the next.
        for i in out.indices.dropLast() where out[i].end > out[i + 1].start {
            out[i].end = max(out[i].start + 0.05, out[i + 1].start)
        }
        // Staying up for the next caption, across a gap between clips too, never past the end.
        if style.stays > 0 || out.contains(where: { $0.look?.hold != nil }) {
            let last = project.duration
            for i in out.indices {
                let stay = out[i].look?.hold ?? style.stays
                let next = i + 1 < out.count ? out[i + 1].start : last
                var end = max(out[i].end, min(next, out[i].end + stay))
                // One that can't stay until the next leaves when speech that isn't captioned starts, not part-way into it.
                if end < next, let until = out[i].until { end = min(end, max(until, out[i].words.last?.end ?? until)) }
                out[i].end = max(end, out[i].start + 0.05)
            }
        }
        return out
    }

    /// The mark on each word of a file, by the word's place in it.
    /// The first word of the caption after this one in the same clip, where this caption's look ends.
    static func following(_ block: CaptionBlock, in blocks: [CaptionBlock]) -> CaptionBlock.Word? {
        blocks.filter { $0.clipID == block.clipID && $0.start > block.start }.min { $0.start < $1.start }?.words.first
    }

    /// The caption that now has the word a caption's id names: where a pick goes when its caption is cut differently.
    static func holding(_ id: String, in blocks: [CaptionBlock]) -> CaptionBlock? {
        let parts = id.split(separator: "@")
        guard parts.count == 2, let clip = UUID(uuidString: String(parts[0])), let ms = Int(parts[1]) else { return nil }
        let source = Double(ms) / 1000
        return blocks.first { b in
            b.clipID == clip && b.words.contains { w in ([w.source] + w.covers).contains { abs($0 - source) < 0.0011 } }
        }
    }

    static func marked(_ words: [Transcript.Word], _ marks: [CaptionMark]) -> [Int: CaptionMark] {
        guard !marks.isEmpty else { return [:] }
        var out: [Int: CaptionMark] = [:]
        var loose: [CaptionMark] = []
        for m in marks {
            if let i = words.indices.min(by: { abs(words[$0].start - m.at) < abs(words[$1].start - m.at) }),
               abs(words[i].start - m.at) < markNear, out[i] == nil {
                out[i] = m
            } else {
                loose.append(m)
            }
        }
        for m in loose {
            guard let text = m.text?.lowercased() else { continue }
            let near = words.indices.filter { out[$0] == nil && abs(words[$0].start - m.at) < markFar && words[$0].text.lowercased() == text }
            if let i = near.min(by: { abs(words[$0].start - m.at) < abs(words[$1].start - m.at) }) { out[i] = m }
        }
        return out
    }

    /// A run of talking cut into even phrases: as many as keep each within `maxChars` and `maxSeconds`,
    /// each cut at the word nearest an even share (a little nearer after a comma).
    private static func phrases(_ run: [CaptionBlock.Word], maxChars: Int, maxSeconds: Double) -> [[CaptionBlock.Word]] {
        guard let first = run.first, let last = run.last else { return [] }
        // Characters up to the end of each word.
        var ends: [Int] = []
        var total = 0
        for (i, w) in run.enumerated() {
            total += w.text.count + (i > 0 ? 1 : 0)
            ends.append(total)
        }
        let byChars = Int((Double(total) / Double(maxChars)).rounded(.up))
        let byTime = Int(((last.end - first.start) / maxSeconds).rounded(.up))
        let n = min(run.count, max(1, byChars, byTime))
        guard n > 1 else { return [run] }
        var cuts: [Int] = []
        var from = 0
        for k in 1..<n {
            let target = Double(total) * Double(k) / Double(n)
            // Cut after word i (from ... run.count - (n - k) - 1, leaving a word for each phrase to come).
            // Never inside a retyped word's new words: they're one edit.
            var best: Int?, bestScore = Double.infinity
            for i in from...(run.count - (n - k) - 1) where run[i].source != run[i + 1].source && !run[i + 1].glued {
                var score = abs(Double(ends[i]) - target)
                if run[i].text.hasSuffix(",") { score -= 6 }
                if score < bestScore { bestScore = score; best = i }
            }
            guard let best else { break }
            cuts.append(best)
            from = best + 1
            if from > run.count - 1 { break }
        }
        var out: [[CaptionBlock.Word]] = []
        var start = 0
        for c in cuts + [run.count - 1] {
            out.append(Array(run[start...c]))
            start = c + 1
        }
        return out
    }

    private static func blocks(for clip: Clip, asset: MediaAsset, words: [Transcript.Word], fixes: [CaptionFix],
                               marks: [CaptionMark], style: CaptionStyle) -> [CaptionBlock] {
        let s0 = clip.sourceStart, s1 = s0 + clip.sourceLength
        let at = { (s: Double) in min(clip.end, max(clip.start, clip.start + clip.timelineSpan(from: s0, to: s))) }
        // The words heard in the clip (most of the word inside it), on the timeline, with any fixes. A word
        // joined to the one before lends it its time.
        var entries: [CaptionBlock.Word] = []
        var previous: Double?
        // What's marked on each word. A caption's look runs from the word it's cut at to the next such word,
        // whether or not those words are in this clip, so a look outlasts a trim of its first word. A cut on a
        // word that isn't shown passes to the next one that is.
        let marked = marked(words, marks)
        var looks: [Double: CaptionLook] = [:], cuts: [Double: CaptionMark.Cut] = [:], shifts: [Double: Double] = [:]
        var look: CaptionLook?, pending = false
        // Where words left out of the captions start, on the timeline.
        var leftOut: [Double] = []
        for (n, w) in words.enumerated() {
            let mark = marked[n]
            if mark?.cut == .caption { look = mark?.look; pending = true }
            let mid = (w.start + w.end) / 2
            guard mid >= s0, mid < s1 else { continue }
            defer { previous = w.start }
            let fix = fixes.first { abs($0.start - w.start) < 0.0005 }
            let a = at(max(w.start, s0)), b = at(min(w.end, s1))
            if fix?.merged == true {
                if let p = previous, let last = entries.last, last.covers.last == p {
                    entries[entries.count - 1].end = max(last.end, b)
                    entries[entries.count - 1].covers.append(w.start)
                }
                continue
            }
            let text = fix?.text ?? w.text
            if fix != nil, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, b > a { leftOut.append(a) }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, b > a else { continue }
            var entry = CaptionBlock.Word(start: a, end: b, text: text, source: w.start, covers: [w.start])
            if !marks.isEmpty {
                entry.scale = mark?.scale
                entry.other = mark?.other
                entry.newLine = mark?.cut == .line
                entry.glued = mark?.cut == .line || mark?.cut == .join
                if pending { cuts[w.start] = .caption } else if let cut = mark?.cut { cuts[w.start] = cut }
                pending = false
                if let look { looks[w.start] = look }
                if let shift = mark?.shift, shift != 0 {
                    // The word said `shift` seconds later (or sooner) in the cut.
                    shifts[w.start] = at(max(s0, min(s1, w.start + shift * clip.speed))) - at(max(w.start, s0))
                }
            }
            entries.append(entry)
        }
        // A retyped word with several words in it: they share its time, by length.
        var heard: [CaptionBlock.Word] = []
        for e in entries {
            let typed = e.text.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
            let parts = typed.flatMap { $0 }
            guard parts.count > 1 else { heard.append(e); continue }
            let weights = parts.map { Double($0.count + 1) }
            let total = weights.reduce(0, +)
            var t = e.start
            // The first word of each line typed after the first starts a line.
            var lineStarts: Set<Int> = []
            var count = 0
            for line in typed.dropLast() {
                count += line.count
                if count > 0 { lineStarts.insert(count) }
            }
            for (n, (part, wt)) in zip(parts, weights).enumerated() {
                let d = (e.end - e.start) * wt / total
                var word = CaptionBlock.Word(start: t, end: t + d, text: part, source: e.source, covers: e.covers)
                if n == 0 {
                    word.newLine = e.newLine; word.glued = e.glued
                } else if lineStarts.contains(n) {
                    word.newLine = true; word.glued = true
                }
                heard.append(word)
                t += d
            }
        }

        // Runs of talking: broken by a pause or the end of a sentence. Each run is then cut into as few
        // even phrases as keep each one short, so no word is left on its own.
        var runs: [[CaptionBlock.Word]] = []
        // Runs that start at a caption cut: with another at their end they're a caption as cut, never cut again.
        var cutAt: Set<Int> = []
        var before: Double?
        for w in heard {
            // Only a word's first part can be cut at.
            let cut = before == w.source ? nil : cuts[w.source]
            before = w.source
            if cut == .caption {
                cutAt.insert(runs.count)
                runs.append([w])
            } else if let last = runs.last?.last, w.glued && cut != nil
                        || (w.start - last.end < pause && !(last.text.hasSuffix(".") || last.text.hasSuffix("?") || last.text.hasSuffix("!"))) {
                runs[runs.count - 1].append(w)
            } else {
                runs.append([w])
            }
        }
        var groups: [[CaptionBlock.Word]] = []
        for (i, run) in runs.enumerated() {
            if cutAt.contains(i), cutAt.contains(i + 1) {
                groups.append(run)
            } else {
                groups += phrases(run, maxChars: style.maxChars, maxSeconds: style.maxSeconds)
            }
        }
        // Words shown sooner or later than they're said, never out of order.
        if !shifts.isEmpty {
            let flat = groups.flatMap { $0 }
            var n = 0
            var floor = clip.start
            for g in groups.indices {
                for i in groups[g].indices {
                    defer { n += 1 }
                    var w = groups[g][i]
                    if let shift = shifts[w.source] {
                        let ceiling = n + 1 < flat.count ? max(flat[n + 1].start - 0.001, w.start) : clip.end
                        w.start = min(max(w.start + shift, floor), max(floor, min(ceiling, clip.end)))
                        w.end = max(w.end, w.start)
                        groups[g][i] = w
                    }
                    floor = max(floor, w.start)
                }
            }
        }

        var out: [CaptionBlock] = []
        for (i, g) in groups.enumerated() {
            guard let first = g.first, let last = g.last else { continue }
            // Held a moment after the last word, never into the next caption or past the clip.
            let next = i + 1 < groups.count ? groups[i + 1][0].start : clip.end
            let end = min(next, clip.end, max(last.end + 0.25, first.start + 0.6))
            out.append(CaptionBlock(clipID: clip.id, assetID: asset.id, start: first.start, end: max(end, last.end), words: g,
                                    look: looks[first.source], until: leftOut.first { $0 >= last.start && $0 < next }))
        }
        return out
    }
}
