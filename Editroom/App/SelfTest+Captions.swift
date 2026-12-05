import AppKit
import AVFoundation
import CoreImage

/// Captions' look: the settings on the caption track, and what's set on single captions and words.
extension SelfTest {
    /// An image on a clear frame of this size: RGBA bytes, the top row first.
    static func pixels(_ image: CIImage?, _ size: CGSize) -> [UInt8] {
        let w = Int(size.width), h = Int(size.height)
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let image, let cg = TimelineCompositor.context.createCGImage(image, from: CGRect(origin: .zero, size: size)) else { return data }
        data.withUnsafeMutableBytes { buf in
            if let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        return data
    }

    /// Where the pixels at least this opaque are: left, right, top and bottom (rows from the top).
    static func inked(_ data: [UInt8], _ size: CGSize, alpha: UInt8 = 200) -> (x0: Int, x1: Int, y0: Int, y1: Int)? {
        let w = Int(size.width), h = Int(size.height)
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h {
            for x in 0..<w where data[(y * w + x) * 4 + 3] >= alpha {
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
        }
        return x1 < 0 ? nil : (x0, x1, y0, y1)
    }

    /// Captions as they were drawn before they had a font, spacing or shadow of their own, kept here to check that
    /// a caption track with none of those set still draws the same, pixel for pixel.
    private static func firstCaption(words: [String], lit: Int?, style: CaptionStyle, output: CGSize) -> CIImage? {
        let pt = CGFloat(style.size) * min(output.width, output.height) / 1080
        let ns = { (c: RGBA) in NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }
        let font = NSFont.systemFont(ofSize: pt, weight: .heavy)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        func text(fill: Bool) -> NSAttributedString {
            let s = NSMutableAttributedString()
            for (i, w) in words.enumerated() {
                if i > 0 { s.append(NSAttributedString(string: " ", attributes: [.font: font, .kern: pt * 0.06])) }
                var attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: para]
                if fill {
                    attrs[.foregroundColor] = ns(i == lit ? style.highlightColor : style.textColor)
                } else {
                    attrs[.foregroundColor] = ns(style.outlineColor)
                    attrs[.strokeColor] = ns(style.outlineColor)
                    attrs[.strokeWidth] = 22.0
                }
                s.append(NSAttributedString(string: w, attributes: attrs))
            }
            s.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: s.length))
            return s
        }
        let fill = text(fill: true), outline = text(fill: false)
        let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let bounds = fill.boundingRect(with: CGSize(width: output.width * 0.86, height: .greatestFiniteMagnitude), options: opts)
        let pad = ceil(pt * 0.3)
        let tw = ceil(bounds.width), th = ceil(bounds.height)
        let w = Int(tw + pad * 2), h = Int(th + pad * 2)
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.setLineJoin(.round)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let r = CGRect(x: pad, y: pad, width: tw, height: th)
        if style.outline { outline.draw(with: r, options: opts) }
        fill.draw(with: r, options: opts)
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = ctx.makeImage() else { return nil }
        let drawn = CIImage(cgImage: cg)
        let e = drawn.extent
        let cy = (1 - style.y) * output.height
        let y = min(max(cy - e.height / 2, 0), output.height - e.height)
        return drawn.transformed(by: CGAffineTransform(translationX: ((output.width - e.width) / 2).rounded(), y: y.rounded()))
    }

    private static func said(_ words: [(String, Double)], end: Double) -> CaptionBlock {
        var out: [CaptionBlock.Word] = []
        for (i, w) in words.enumerated() {
            out.append(CaptionBlock.Word(start: w.1, end: i + 1 < words.count ? words[i + 1].1 - 0.05 : end - 0.3, text: w.0,
                                         source: w.1, covers: [w.1]))
        }
        return CaptionBlock(clipID: UUID(), assetID: UUID(), start: words[0].1, end: end, words: out)
    }

    /// The caption track's own look: font, spacing, shadow, place, lines, words appearing, and how long captions run.
    static func captionStyle(_ video: MediaAsset) -> Bool {
        let size = CGSize(width: 1280, height: 720)
        // Nothing new set: the same picture as ever, and the same file.
        let plain = CaptionStyle()
        let phrase = ["so", "here's", "the", "thing."]
        let now = pixels(CaptionRenderer.image(words: phrase, lit: 1, style: plain, output: size), size)
        let then = pixels(firstCaption(words: phrase, lit: 1, style: plain, output: size), size)
        var noOutline = plain
        noOutline.outline = false
        noOutline.size = 96
        let same = now == then && inked(now, size) != nil
            && pixels(CaptionRenderer.image(words: phrase, lit: nil, style: noOutline, output: size), size)
                == pixels(firstCaption(words: phrase, lit: nil, style: noOutline, output: size), size)
        let old = try? JSONDecoder().decode(CaptionStyle.self, from: Data(#"{"size":64,"y":0.78,"highlight":true}"#.utf8))
        let keys = ((try? JSONSerialization.jsonObject(with: JSONEncoder().encode(plain))) as? [String: Any]).map { Set($0.keys) }
        var withTrack = Project()
        withTrack.captions = CaptionTrack()
        let projectKeys = ((try? JSONSerialization.jsonObject(with: JSONEncoder().encode(withTrack))) as? [String: Any]).map { Set($0.keys) }
        var set = plain
        set.fontName = "Helvetica"; set.tracking = 4; set.shadow = TextShadow(); set.align = .left; set.x = 0.2
        set.lineChars = 18; set.lineHeight = 0.9; set.reveal = true; set.linger = 2; set.phraseChars = 60; set.altColor = .black
        let kept = (try? JSONDecoder().decode(CaptionStyle.self, from: JSONEncoder().encode(set))) == set
        let files = old == plain && keys == ["size", "y", "highlight", "textColor", "highlightColor", "outline", "outlineColor"]
            && projectKeys?.contains("captionMarks") == false && kept && plain.isPlain && !set.isPlain

        // Words appearing as they're said: one layer a word, each to the next word, none past the caption.
        var reveal = plain
        reveal.reveal = true
        reveal.highlight = false
        reveal.shadow = TextShadow()
        let two = said([("hello", 1), ("world", 1.5)], end: 3)
        let steps = CaptionRenderer.layers([two], style: reveal)
        let timed = steps.count == 2 && steps[0].shown == 1 && steps[0].lit == nil && steps[0].start == 1 && steps[0].end == 1.5
            && steps[1].shown == nil && steps[1].start == 1.5 && steps[1].end == 3
        var both = reveal
        both.highlight = true
        let lit = CaptionRenderer.layers([two], style: both).map(\.lit) == [0, 1]
        // A caption cut short by the next: no word's layer outlasts it.
        let short = said([("one", 1), ("two", 1.5), ("three", 2.5)], end: 2)
        let cut = CaptionRenderer.layers([short], style: plain)
        let clamped = cut.count == 2 && cut.allSatisfy { $0.end <= 2 && $0.start < $0.end }
        // The word to come leaves nothing behind (no outline, no shadow), and the one showing doesn't move.
        var unmoved = false, clear = false
        if steps.count == 2 {
            let first = pixels(steps[0].image(output: size), size), second = pixels(steps[1].image(output: size), size)
            let w = Int(size.width), h = Int(size.height)
            // Where the second word is: opaque with both showing, not with one.
            var from = w
            for y in 0..<h {
                for x in 0..<w where second[(y * w + x) * 4 + 3] >= 200 && first[(y * w + x) * 4 + 3] < 200 { from = min(from, x) }
            }
            if from < w, let all = inked(second, size), let one = inked(first, size), one.x1 < from {
                clear = true
                unmoved = one.x0 == all.x0
                for y in 0..<h {
                    for x in 0..<w {
                        let i = (y * w + x) * 4
                        if x >= from + 24, first[i + 3] != 0 { clear = false }
                        if x < from - 24, first[i..<i + 4] != second[i..<i + 4] { unmoved = false }
                    }
                }
            }
        }

        // Left, right: that edge of the words sits at the place across, and stays inside the frame.
        var edge = plain
        edge.outline = false
        edge.highlight = false
        edge.lineChars = 40
        edge.align = .left
        edge.x = 0.25
        let leftBox = inked(pixels(CaptionRenderer.layers([said([("left", 1), ("edge", 2)], end: 3)], style: edge).first?.image(output: size), size), size)
        edge.align = .right
        edge.x = 0.75
        let rightBox = inked(pixels(CaptionRenderer.layers([said([("right", 1), ("edge", 2)], end: 3)], style: edge).first?.image(output: size), size), size)
        edge.x = 0.99
        edge.align = .left
        let insideBox = inked(pixels(CaptionRenderer.layers([said([("kept", 1), ("inside", 2)], end: 3)], style: edge).first?.image(output: size), size), size)
        // With no place set, they rest at the margin on their side rather than starting from the middle.
        edge.x = nil
        let restBox = inked(pixels(CaptionRenderer.layers([said([("rests", 1), ("here", 2)], end: 3)], style: edge).first?.image(output: size), size), size)
        let aligned = abs((leftBox?.x0 ?? -99) - 320) <= 8 && abs((rightBox?.x1 ?? -99) - 960) <= 8
            && (insideBox?.x1 ?? 9999) < 1280 && (insideBox?.x0 ?? 0) > 900
            && abs((restBox?.x0 ?? -99) - 90) <= 8

        // A font that isn't there falls back to the system's; one that is draws in it.
        var fonted = plain
        fonted.fontName = "No Such Font 4821"
        let missing = CaptionRenderer.layers([two], style: fonted).first
        fonted.fontName = "Helvetica"
        let found = CaptionRenderer.layers([two], style: fonted).first
        let fallback = missing?.font == nil && inked(pixels(missing?.image(output: size), size), size) != nil
            && found?.font != nil && pixels(found?.image(output: size), size) != pixels(missing?.image(output: size), size)

        // Lines broken by their words alone: the same on a wide frame and a tall one, and never wider than the frame.
        var lines = plain
        lines.lineChars = 12
        let six = said([("how", 1), ("do", 1.2), ("farmers", 1.4), ("grow", 1.8), ("their", 2), ("carrots", 2.3)], end: 4)
        let broken = CaptionRenderer.layers([six], style: lines).first
        let wide = broken?.image(output: CGSize(width: 1920, height: 1080))?.extent.height
        let tall = broken?.image(output: CGSize(width: 1080, height: 1920))?.extent.height
        lines.lineChars = 200
        lines.size = 220
        let long = inked(pixels(CaptionRenderer.layers([six], style: lines).first?.image(output: size), size), size, alpha: 1)
        let breaks = broken?.breaks == [2, 4, 5] && wide != nil && wide == tall
            && long.map { $0.x1 - $0.x0 < Int(size.width * 0.96) && $0.x0 > 0 && $0.x1 < Int(size.width) - 1 } == true

        // A set line height is the whole step from one line to the next, and a line with a bigger word has that much more.
        let portrait = CGSize(width: 1080, height: 1920)
        func high(_ lh: Double, big: Double? = nil) -> CGFloat? {
            var st = plain
            st.lineChars = 12; st.lineHeight = lh; st.outline = false
            var b = six
            if let big { b.words[0].scale = big }
            return CaptionRenderer.layers([b], style: st).first?.image(output: portrait)?.extent.height
        }
        var spaced = false
        if let a = high(1), let b = high(1.2), let c = high(1, big: 1.5) {
            let pt = CGFloat(plain.size)
            // Four lines; the bigger word's line is half as tall again, and the picture has more room around it.
            let room = 2 * (ceil(pt * (0.45 + 0.5)) - ceil(pt * 0.3))
            spaced = abs((b - a) - 4 * 0.2 * pt) <= 2 && abs((c - a) - 0.5 * pt - room) <= 2
            if !spaced { log("CAPTION SPACED \(a) \(b) \(c) pt=\(pt)") }
        }

        // How long captions run, and how long one waits for the next.
        var p = Project()
        p.width = 1280; p.height = 720; p.fps = 30
        p.assets = [video]
        let clip = Clip(trackID: p.audioTracks[0].id, kind: .audio, assetID: video.id, start: 5, duration: 3, sourceStart: 1)
        p.clips = [clip]
        p.addCaptions([clip.id])
        let heard: [(String, Double, Double)] = [("so", 1.1, 1.3), ("here's", 1.35, 1.6), ("the", 1.62, 1.7), ("thing.", 1.72, 2.0),
                                                 ("we", 2.8, 2.95), ("made", 3.0, 3.3), ("it", 3.35, 3.5)]
        let script = Transcript(words: heard.map { Transcript.Word(start: $0.1, end: $0.2, text: $0.0) }, language: "en")
        let asIs = CaptionLayout.blocks(p) { _ in script }
        p.captions?.style.linger = 10
        let waits = CaptionLayout.blocks(p) { _ in script }
        p.captions?.style.linger = 0.1
        let briefly = CaptionLayout.blocks(p) { _ in script }
        p.captions?.style.linger = nil
        // One that can't stay until the next leaves as speech left out of the captions starts; one that can, stays.
        var quiet = p
        quiet.captionFixes = [video.id: [CaptionFix(start: 2.8, text: ""), CaptionFix(start: 3.0, text: "")]]
        quiet.captions?.style.linger = 1
        let gap = CaptionLayout.blocks(quiet) { _ in script }
        quiet.captions?.style.linger = 5
        let across = CaptionLayout.blocks(quiet) { _ in script }
        let leaves = gap.count == 2 && abs(gap[0].end - 6.8) < 0.001 && gap[0].until != nil && asIs.first?.until == nil
            && across.count == 2 && across[0].end == across[1].start
        p.captions?.style.phraseChars = 8
        let shorter = CaptionLayout.blocks(p) { _ in script }
        var stays = false
        if asIs.count == 2, waits.count == 2, briefly.count == 2 {
            stays = asIs[0].end < asIs[1].start - 0.2 && waits[0].end == waits[1].start && waits[1].end == p.duration
                && abs(briefly[0].end - (asIs[0].end + 0.1)) < 1e-9 && waits.map(\.text) == asIs.map(\.text)
        }
        let lengths = shorter.count > asIs.count && shorter.map(\.text).joined(separator: " ") == asIs.map(\.text).joined(separator: " ")

        // What a full caption costs to draw (five lines, a shadow), once: it's kept after.
        var heavy = plain
        heavy.fontName = "Helvetica"; heavy.tracking = 4; heavy.shadow = TextShadow(); heavy.lineChars = 14; heavy.size = 120; heavy.outline = false
        let many = said((0..<14).map { ("word\($0)", 1 + Double($0) * 0.2) }, end: 5)
        var cost: [String] = []
        for side in [1080.0, 2160.0] {
            let t = CACurrentMediaTime()
            let made = CaptionRenderer.layers([many], style: heavy).first?.image(output: CGSize(width: side, height: side * 16 / 9))
            cost.append(String(format: "%.0f:%.1fms", side, (CACurrentMediaTime() - t) * 1000) + (made == nil ? "!" : ""))
        }

        let good = same && files && timed && lit && clamped && clear && unmoved && aligned && fallback && breaks && spaced && stays && leaves && lengths
        log("CAPTION STYLE \(good ? "OK" : "FAIL") same=\(same) files=\(files) timed=\(timed) lit=\(lit) clamped=\(clamped) clear=\(clear) unmoved=\(unmoved) aligned=\(aligned) \(leftBox.map { "\($0.x0)" } ?? "-")/\(rightBox.map { "\($0.x1)" } ?? "-") fallback=\(fallback) breaks=\(breaks) \(broken?.breaks ?? []) spaced=\(spaced) stays=\(stays) leaves=\(leaves) lengths=\(lengths) draw=\(cost)")
        return good
    }

    /// What's set on single words and captions: a word's size, colour and timing, a caption's own place, and the
    /// lines typed into one; all of it through trims, moves, splits, copies, speed changes, retyping and a file
    /// heard afresh.
    static func captionMarks(_ video: MediaAsset) -> Bool {
        var p = Project()
        p.width = 1280; p.height = 720; p.fps = 30
        p.assets = [video]
        let clip = Clip(trackID: p.audioTracks[0].id, kind: .audio, assetID: video.id, start: 5, duration: 6, sourceStart: 1)
        p.clips = [clip]
        p.addCaptions([clip.id])
        let heard: [(String, Double, Double)] = [
            ("how", 1.0, 1.2), ("do", 1.25, 1.4), ("farmers", 1.45, 1.8), ("grow", 1.85, 2.1), ("their", 2.15, 2.35), ("carrots", 2.4, 2.8),
            ("it's", 2.85, 3.0), ("never", 3.05, 3.3), ("the", 3.35, 3.45), ("frost", 3.5, 3.8), ("they", 3.85, 4.0), ("see", 4.05, 4.4)]
        func script(_ late: Double = 0) -> Transcript {
            Transcript(words: heard.map { Transcript.Word(start: $0.1 + late, end: $0.2 + late, text: $0.0) }, language: "en")
        }
        func blocks(_ q: Project, late: Double = 0) -> [CaptionBlock] { CaptionLayout.blocks(q) { _ in script(late) } }
        func starts(_ q: Project, at source: Double, late: Double = 0) -> CaptionBlock? {
            blocks(q, late: late).first { abs(($0.words.first?.source ?? -9) - source) < 0.001 }
        }
        func all(_ q: Project) -> String { blocks(q).map(\.text).joined(separator: " ") }
        let base = blocks(p)
        guard base.count >= 3, base[0].words.count >= 2, base[1].words.count >= 3 else {
            log("CAPTION MARKS FAIL setup \(base.map(\.text))")
            return false
        }
        let said = all(p)
        let asset = video.id

        // Cuts, which a caption's look and typed lines rest on: a caption starts where it's cut, and a line starts mid-caption.
        var q = p
        let inside = base[0].words[1].source, opens = base[1].words[0].source
        q.setCaptionMark(asset, at: inside) { $0.cut = .caption }
        let cutOK = starts(q, at: inside) != nil && all(q) == said
        q = p
        q.setCaptionMark(asset, at: opens) { $0.cut = .line }
        let lined = blocks(q).first { $0.words.contains { abs($0.source - opens) < 0.001 } }
        let lineAt = lined?.words.firstIndex { abs($0.source - opens) < 0.001 }
        let lineOK = starts(q, at: opens) == nil && lineAt.map { $0 > 0 && lined?.words[$0].newLine == true } == true
            && lineAt.map { CaptionRenderer.layers([lined!], style: CaptionStyle()).first?.breaks?.contains($0) == true } == true
        // Cut at both ends, a caption is as cut however long it runs.
        q = p
        q.setCaptionMark(asset, at: 1.0) { $0.cut = .caption }
        q.setCaptionMark(asset, at: 3.85) { $0.cut = .caption }
        let wholeOK = starts(q, at: 1.0)?.words.count == 10 && starts(q, at: 3.85)?.words.count == 2
        let cuts = cutOK && lineOK && wholeOK

        // A caption's own look: on that caption alone, the same words in it as before.
        let b = base[1]
        let look = CaptionLook(x: 0.3, y: 0.4)
        var styled = p
        styled.setCaptionLook(b, next: CaptionLayout.following(b, in: base)) { $0 = look }
        let after = blocks(styled)
        let own = starts(styled, at: opens)
        let lookOK = own?.look == look && own?.id == b.id && own?.text == b.text
            && after.filter { $0.look != nil }.count == 1 && all(styled) == said
        // …through a move, a copy, a speed change, a split in the middle of it, and a trim that takes its first word.
        var moved = styled
        moved.clips[0].start += 10
        var copied = styled
        let copy = Clip(trackID: clip.trackID, kind: .audio, assetID: video.id, start: 20, duration: 6, sourceStart: 1)
        copied.clips.append(copy)
        copied.addCaptions([copy.id])
        let twice = blocks(copied).filter { abs(($0.words.first?.source ?? -9) - opens) < 0.001 }
        var fast = styled
        fast.setSpeed(ids: [clip.id], speed: 1.15)
        var halved = styled
        _ = halved.split(ids: [clip.id], at: b.words[1].start)
        let second = b.words[1].source
        var trimmed = styled
        trimmed.clips[0].sourceStart = second - 0.01
        trimmed.clips[0].duration = 7 - (second - 0.01)
        let survives = starts(moved, at: opens)?.look == look
            && twice.count == 2 && twice.allSatisfy { $0.look == look }
            && starts(fast, at: opens)?.look == look
            && halved.clips.count == 2 && starts(halved, at: opens)?.look == look && starts(halved, at: second)?.look == look
            && starts(trimmed, at: opens) == nil && starts(trimmed, at: second)?.look == look

        // A word shown a little sooner or later: by that much on the timeline at any speed, never out of order.
        let w = b.words[1]
        func word(_ q: Project) -> CaptionBlock.Word? { blocks(q).flatMap(\.words).first { abs($0.source - w.source) < 0.001 } }
        func ordered(_ q: Project) -> Bool {
            let flat = blocks(q).flatMap(\.words)
            return zip(flat, flat.dropFirst()).allSatisfy { $0.start <= $1.start } && flat.allSatisfy { $0.start <= $0.end }
        }
        var nudged = p
        nudged.setCaptionMark(asset, at: w.source) { $0.shift = 0.05 }
        let later = abs((word(nudged)?.start ?? 0) - (w.start + 0.05)) < 1e-6
        var quick = nudged
        quick.setSpeed(ids: [clip.id], speed: 1.15)
        var quickPlain = p
        quickPlain.setSpeed(ids: [clip.id], speed: 1.15)
        let atSpeed = abs((word(quick)?.start ?? 0) - ((word(quickPlain)?.start ?? -9) + 0.05)) < 1e-3
        var far = p
        far.setCaptionMark(asset, at: w.source) { $0.shift = 5 }
        let capped = far.captionMark(asset, at: w.source)?.shift == 1
        let held = ordered(far) && (word(far)?.start ?? 99) <= b.words[2].start
        far.setCaptionMark(asset, at: w.source) { $0.shift = -5 }
        let heldBack = far.captionMark(asset, at: w.source)?.shift == -1 && ordered(far) && (word(far)?.start ?? 0) >= b.words[0].start
        let shifts = later && atSpeed && capped && held && heldBack && all(far) == said

        // Retyping a word leaves marks be; a file heard afresh, its times a little off, keeps them by the words.
        var retyped = styled
        retyped.setCaptionMark(asset, at: w.source, text: w.text) { $0.scale = 1.5 }
        let marksBefore = retyped.captionMarks
        if let block = starts(retyped, at: opens) { retyped.setCaptionText(block, to: block.words.map { $0.text.uppercased() }.joined(separator: " ")) }
        let typed = retyped.captionMarks == marksBefore && starts(retyped, at: opens)?.look == look
            && starts(retyped, at: opens)?.words[1].scale == 1.5 && retyped.captionFixes != nil
        var named = p
        for word in b.words.prefix(1) { named.setCaptionMark(asset, at: word.source, text: word.text) { $0.cut = .caption; $0.look = look } }
        named.setCaptionMark(asset, at: w.source, text: w.text) { $0.scale = 2 }
        let again = starts(named, at: opens + 0.03, late: 0.03)
        let anchored = again?.look == look && again?.words[1].scale == 2
        // Taking the captions off takes the marks with them.
        var gone = styled
        gone.removeCaptions([clip.id])
        var off = styled
        off.removeCaptionTrack()
        let cleared = styled.captionMarks != nil && gone.captionMarks == nil && off.captionMarks == nil

        // In the editor: one undo step each, a drag one step in all, and a reset that takes all of it off in one.
        let m = EditorModel()
        m.media.transcriptOverride = { _ in script() }
        m.load(p, url: nil)
        let before = m.project
        let shown = m.captionBlocks
        var undo = false, reset = false
        if let c = shown.first(where: { $0.id == b.id }) {
            m.setCaptionLook(c.id) { $0 = look }
            let set = m.captionBlocks.first { $0.id == c.id }?.look == look
            m.undo()
            let back = m.project == before
            m.setCaptionLook(c.id, live: true) { $0.x = 0.2 }
            m.setCaptionLook(c.id, live: true) { $0.x = 0.25; $0.y = 0.3 }
            m.commitLive()
            let dragged = m.captionBlocks.first { $0.id == c.id }?.look == CaptionLook(x: 0.25, y: 0.3)
            m.undo()
            undo = set && back && dragged && m.project == before
            m.setCaptionWords(c, Array(c.words.prefix(2))) { $0.scale = 1.5; $0.other = true }
            m.setCaptionLook(c.id) { $0 = look }
            let dressed = m.captionBlocks.first { $0.id == c.id }
            let was = m.project
            m.resetCaption(c.id)
            let bare = m.captionBlocks.first { $0.id == c.id }
            reset = dressed?.look == look && dressed?.words.prefix(2).allSatisfy { $0.scale == 1.5 && $0.other } == true
                && dressed?.words.dropFirst(2).allSatisfy { $0.scale == nil && !$0.other } == true
                && m.project.captionMark(asset, at: opens)?.text == c.words[0].text
                && bare?.look == nil && bare?.words.allSatisfy { $0.scale == nil && !$0.other } == true && bare?.text == c.text
            m.undo()
            reset = reset && m.project == was
        }

        // A caption placed at the very edge, big, on a frame of another shape: still all inside it.
        var edge = CaptionStyle()
        edge.outline = false
        edge.size = 300
        var cornered = b
        cornered.look = CaptionLook(x: 0.99, y: 0.98)
        var inside2 = true
        for size in [CGSize(width: 1080, height: 1080), CGSize(width: 1080, height: 1920), CGSize(width: 1280, height: 720)] {
            let box = inked(pixels(CaptionRenderer.layers([cornered], style: edge).first?.image(output: size), size), size, alpha: 1)
            inside2 = inside2 && box.map { $0.x0 > 0 && $0.x1 < Int(size.width) - 1 && $0.y0 > 0 && $0.y1 < Int(size.height) - 1 } == true
        }

        // Staying up for the next caption: one that can't reach it leaves as left-out speech starts; one that can, stays.
        var quiet = p
        for w in heard[6...9] { quiet.captionFixes = (quiet.captionFixes ?? [:]).merging([video.id: [CaptionFix(start: w.1, text: "")]]) { $0 + $1 } }
        func lastBefore(_ q: Project) -> CaptionBlock? { blocks(q).last { ($0.words.last?.source ?? 9) < 2.85 } }
        let plainEnd = lastBefore(quiet)?.end ?? 0
        quiet.captions?.style.linger = 0.4
        let leaves = abs((lastBefore(quiet)?.end ?? 0) - 6.85) < 0.001 && lastBefore(quiet)?.until != nil
        quiet.captions?.style.linger = 5
        let bridges = lastBefore(quiet)?.end == blocks(quiet).last?.start
        let heldNow = blocks(p)
        // A word in the second colour: only it, until every word is, and then the whole caption is drawn in it.
        var tinted = p
        var colours = false
        if let b = heldNow.first, b.words.count > 1 {
            tinted.setCaptionMark(b.assetID, at: b.words[1].source) { $0.other = true }
            let one = CaptionRenderer.layers(blocks(tinted), style: CaptionStyle()).first
            for w in b.words { tinted.setCaptionMark(b.assetID, at: w.source) { $0.other = true } }
            let every = CaptionRenderer.layers(blocks(tinted), style: CaptionStyle()).first
            let some: [Bool] = b.words.indices.map { $0 == 1 }
            colours = one?.others == some && one?.style.textColor == CaptionStyle().textColor
            colours = colours && every?.others == nil && every?.style.textColor == CaptionStyle().otherColor
            colours = colours && blocks(tinted).count == heldNow.count
        }
        let gives = leaves && bridges && colours && plainEnd > 6.85 && lastBefore(p)?.until == nil

        // Lines typed into a caption: marked on its words when each has one typed, kept in the text when the words change.
        let two = base[1]
        let same = two.words[0].text + "\n" + two.words.dropFirst().map(\.text).joined(separator: " ")
        var broken = p
        broken.setCaptionText(two, to: same)
        let brokenOK = starts(broken, at: opens)?.lines == same && broken.captionMark(asset, at: two.words[1].source)?.cut == .line
        broken.setCaptionText(two, to: two.text)
        let mendedOK = starts(broken, at: opens)?.lines == two.text && broken.captionMarks == nil
        var retold = p
        retold.setCaptionText(two, to: "one two\nthree four five six seven eight nine")
        let told = starts(retold, at: opens)
        let retoldOK = told?.words.prefix(3).map(\.text) == ["one", "two", "three"] && told?.words[2].newLine == true
            && told?.words[1].newLine == false && retold.captionMarks == nil
            && told.map { CaptionRenderer.layers([$0], style: CaptionStyle()).first?.breaks?.contains(2) == true } == true
        let linesOK = brokenOK && mendedOK && retoldOK

        let good = cuts && lookOK && survives && shifts && typed && anchored && cleared && undo && reset && inside2 && gives && linesOK
        log("CAPTION MARKS \(good ? "OK" : "FAIL") lines=\(linesOK) [\(brokenOK) \(mendedOK) \(retoldOK)] cuts=\(cuts) [\(cutOK) \(lineOK) \(wholeOK)] look=\(lookOK) survives=\(survives) shifts=\(shifts) [\(later) \(atSpeed) \(capped) \(held) \(heldBack)] retyped=\(typed) anchored=\(anchored) cleared=\(cleared) undo=\(undo) reset=\(reset) reframed=\(inside2) gives=\(gives) [\(leaves) \(bridges) \(plainEnd)] \(base.map(\.text))")
        return good
    }
}
