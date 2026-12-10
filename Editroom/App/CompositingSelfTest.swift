import AppKit
import AVFoundation
import CoreImage
import Foundation

/// Compositing (blend modes, opacity, bypass) checks, run at the end of the self-test.
extension SelfTest {
    @MainActor
    static func compositingTests() async -> Bool {
        let a = compositingModelTest()
        let b = compositingPropertiesTest()
        let c = compositingSDRTest()
        let d = compositingHDRTest()
        let e = compositingTitleAndCaptionTest()
        let f = await compositingMCPTest()
        let g = compositingFCPXMLTest()
        return a && b && c && d && e && f && g
    }

    private static func compositingModelTest() -> Bool {
        do {
            let legacyClip = Clip(trackID: UUID(), kind: .solid, start: 0, duration: 4)
            let data = try JSONEncoder().encode(legacyClip)
            var dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            dict.removeValue(forKey: "compositing")
            let decoded = try JSONDecoder().decode(Clip.self, from: JSONSerialization.data(withJSONObject: dict))
            let legacyClipOK = decoded.compositing == nil && decoded.effectiveBlendMode == .normal && decoded.effectiveOpacity == 1

            let legacyCapData = try JSONEncoder().encode(CaptionStyle())
            var capDict = try JSONSerialization.jsonObject(with: legacyCapData) as! [String: Any]
            capDict.removeValue(forKey: "compositing")
            let decodedCap = try JSONDecoder().decode(CaptionStyle.self, from: JSONSerialization.data(withJSONObject: capDict))
            let legacyCapOK = decodedCap.compositing == nil && decodedCap.effectiveBlendMode == .normal && decodedCap.effectiveOpacity == 1

            let custom = Compositing(on: false, blendMode: .softLight, opacity: 0.42)
            let rt = try JSONDecoder().decode(Compositing.self, from: JSONEncoder().encode(custom))
            let rtOK = rt == custom && !rt.isActive && rt.effectiveBlendMode == .normal && rt.effectiveOpacity == 1

            let state1 = Compositing(on: false, blendMode: .normal, opacity: 1).isNeutral && !Compositing(on: false, blendMode: .normal, opacity: 1).isActive
            let state2 = Compositing(on: true, blendMode: .normal, opacity: 1).isNeutral && !Compositing(on: true, blendMode: .normal, opacity: 1).isActive
            let state3 = !Compositing(on: false, blendMode: .multiply, opacity: 1).isNeutral && !Compositing(on: false, blendMode: .multiply, opacity: 1).isActive
            let state4 = !Compositing(on: true, blendMode: .normal, opacity: 0.5).isNeutral && Compositing(on: true, blendMode: .normal, opacity: 0.5).isActive
            let stateOK = state1 && state2 && state3 && state4

            let parse1 = BlendMode.parse("soft_light") == .softLight && BlendMode.parse("softLight") == .softLight
            let parse2 = BlendMode.parse("Soft Light") == .softLight && BlendMode.parse("HARD-LIGHT") == .hardLight
            let parse3 = BlendMode.parse("bogus") == nil && BlendMode.allCases.count == 12
            let parse4 = BlendMode.menuGroups.flatMap { $0 } == BlendMode.allCases
            let parseOK = parse1 && parse2 && parse3 && parse4

            var p = Project()
            var c = Clip(trackID: p.videoTracks[0].id, kind: .solid, start: 0, duration: 4)
            c.compositing = Compositing(on: true, blendMode: .exclusion, opacity: 0.7)
            p.clips = [c]
            _ = p.split(ids: [c.id], at: 2)
            let splitOK = p.clips.count == 2 && p.clips.allSatisfy { $0.compositing == c.compositing }

            let good = legacyClipOK && legacyCapOK && rtOK && stateOK && parseOK && splitOK
            log("COMPOSITING MODEL \(good ? "OK" : "FAIL") legacy=\(legacyClipOK)/\(legacyCapOK) rt=\(rtOK) state=\(stateOK) parse=\(parseOK) split=\(splitOK)")
            return good
        } catch {
            log("COMPOSITING MODEL FAIL \(error)")
            return false
        }
    }

    @MainActor
    private static func compositingPropertiesTest() -> Bool {
        var p = Project()
        let v1 = p.videoTracks[0].id
        let a1 = p.audioTracks[0].id
        var src = Clip(trackID: v1, kind: .solid, start: 0, duration: 2)
        src.compositing = Compositing(on: true, blendMode: .screen, opacity: 0.65)
        let dstSolid = Clip(trackID: v1, kind: .solid, start: 2, duration: 2)
        var dstTitle = Clip(trackID: v1, kind: .text, start: 4, duration: 2)
        dstTitle.text.string = "Title"
        let dstAudio = Clip(trackID: a1, kind: .audio, start: 0, duration: 2)
        p.clips = [src, dstSolid, dstTitle, dstAudio]

        let m = EditorModel()
        m.load(p, url: nil)
        m.selection = [src.id]
        let canReset = m.canResetProperties
        m.copyProperties()
        m.selection = [dstSolid.id, dstTitle.id, dstAudio.id]
        m.pasteProperties()
        let pastedSolid = m.project.clip(dstSolid.id)?.compositing == src.compositing
        let pastedTitle = m.project.clip(dstTitle.id)?.compositing == src.compositing
        let audioUntouched = m.project.clip(dstAudio.id)?.compositing == nil

        m.undo()
        let undone = m.project.clip(dstSolid.id)?.compositing == nil && m.project.clip(dstTitle.id)?.compositing == nil

        // Reset Properties resets Compositing to Normal @ 100% (keeping the effect); Remove Effects clears it.
        m.selection = [src.id]
        m.resetProperties()
        let resetToNeutral = m.project.clip(src.id)?.compositing == Compositing() && !m.canResetProperties && m.canRemoveEffects
        m.removeEffects()
        let removedAfterClear = m.project.clip(src.id)?.compositing == nil && !m.canRemoveEffects

        // Caption Style Reset keeps Compositing (and doesn't activate when only Compositing changed).
        var capOnlyComp = CaptionStyle()
        capOnlyComp.compositing = Compositing(on: true, blendMode: .difference, opacity: 0.8)
        let capStyleUnchanged = capOnlyComp == capOnlyComp.resettingLook
        var capBoth = capOnlyComp
        capBoth.size = 96
        let capReset = capBoth.resettingLook
        let capKeepsComp = capReset.size == CaptionStyle().size && capReset.compositing == capOnlyComp.compositing

        let good = canReset && pastedSolid && pastedTitle && audioUntouched && undone && resetToNeutral && removedAfterClear && capStyleUnchanged && capKeepsComp
        log("COMPOSITING PROPS \(good ? "OK" : "FAIL") canReset=\(canReset) pasted=\(pastedSolid)/\(pastedTitle) audio=\(audioUntouched) undo=\(undone) reset=\(resetToNeutral) remove=\(removedAfterClear) capReset=\(capStyleUnchanged)/\(capKeepsComp)")
        return good
    }

    private static func compositingSDRTest() -> Bool {
        let ctx = TimelineCompositor.context
        let size = CGSize(width: 64, height: 64)
        let range = CMTimeRange(start: .zero, duration: CMTime(value: 10, timescale: 1))
        func sampleSDR(_ img: CIImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: 4)
            ctx.render(img, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 32, y: 32, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            return px
        }
        func near(_ a: [UInt8], _ b: [UInt8], tol: Int = 2) -> Bool {
            abs(Int(a[0]) - Int(b[0])) <= tol && abs(Int(a[1]) - Int(b[1])) <= tol && abs(Int(a[2]) - Int(b[2])) <= tol
        }

        let v1 = UUID(), v2 = UUID()
        let baseClip = Clip(trackID: v1, kind: .solid, start: 0, duration: 4)
        let baseColor = CIColor(red: 0.4, green: 0.6, blue: 0.8, alpha: 1)
        let topColor = CIColor(red: 0.8, green: 0.3, blue: 0.5, alpha: 1)
        let expected: [(BlendMode, [UInt8])] = [
            (.normal, [204, 77, 128]),
            (.darken, [102, 77, 128]),
            (.multiply, [82, 46, 102]),
            (.lighten, [204, 153, 204]),
            (.screen, [224, 184, 229]),
            (.add, [255, 230, 255]),
            (.overlay, [163, 112, 204]),
            (.softLight, [138, 129, 204]),
            (.hardLight, [194, 92, 204]),
            (.difference, [102, 77, 77]),
            (.exclusion, [143, 138, 127]),
            (.luminosity, [79, 130, 181]),
        ]
        var modesOK = true
        for (mode, exp) in expected {
            var topClip = Clip(trackID: v2, kind: .solid, start: 0, duration: 4)
            topClip.compositing = Compositing(on: true, blendMode: mode, opacity: 1)
            let l1 = RenderLayer(clip: baseClip, source: .color(baseColor), fillsCanvas: true)
            let l2 = RenderLayer(clip: topClip, source: .color(topColor), fillsCanvas: true)
            let cullOK = mode == .normal ? l2.occludesCanvas(at: 1, opacity: 1) : !l2.occludesCanvas(at: 1, opacity: 1)
            let ins = TimelineInstruction(timeRange: range, layers: [l1, l2], trackIDs: [], canvas: size)
            let px = sampleSDR(TimelineCompositor.compose(ins, at: 1, output: size) { _, _ in nil })
            if !cullOK || !near(px, exp) {
                log("COMPOSITING MODE FAIL \(mode.rawValue) cull=\(cullOK) got=\(px) exp=\(exp)")
                modesOK = false
            }
        }

        // Bypassed eye restores occlusion culling and Normal @ 100%.
        var bypassed = Clip(trackID: v2, kind: .solid, start: 0, duration: 4)
        bypassed.compositing = Compositing(on: false, blendMode: .multiply, opacity: 0.4)
        let bl = RenderLayer(clip: bypassed, source: .color(topColor), fillsCanvas: true)
        let bIns = TimelineInstruction(timeRange: range, layers: [RenderLayer(clip: baseClip, source: .color(baseColor), fillsCanvas: true), bl], trackIDs: [], canvas: size)
        let bypassPx = sampleSDR(TimelineCompositor.compose(bIns, at: 1, output: size) { _, _ in nil })
        let bypassOK = bl.occludesCanvas(at: 1, opacity: bl.opacity(at: 1)) && near(bypassPx, [204, 77, 128])

        // Bottom-most layer with Multiply over empty canvas renders its own pixels (not black).
        var solo = Clip(trackID: v1, kind: .solid, start: 0, duration: 4)
        solo.compositing = Compositing(on: true, blendMode: .multiply, opacity: 1)
        let soloIns = TimelineInstruction(timeRange: range, layers: [RenderLayer(clip: solo, source: .color(topColor), fillsCanvas: true)], trackIDs: [], canvas: size)
        let soloOK = near(sampleSDR(TimelineCompositor.compose(soloIns, at: 1, output: size) { _, _ in nil }), [204, 77, 128])

        // Opacity composes multiplicatively with fades, blends at 50%, and skips at 0%.
        var faded = Clip(trackID: v2, kind: .solid, start: 0, duration: 4, fadeIn: 2)
        faded.compositing = Compositing(on: true, blendMode: .difference, opacity: 0.5)
        let fl = RenderLayer(clip: faded, source: .color(topColor), fillsCanvas: true)
        let fadeMathOK = abs(fl.opacity(at: 1) - 0.25) < 1e-6 && abs(fl.opacity(at: 3) - 0.5) < 1e-6
        let halfIns = TimelineInstruction(timeRange: range, layers: [RenderLayer(clip: baseClip, source: .color(baseColor), fillsCanvas: true), fl], trackIDs: [], canvas: size)
        let halfDiffOK = near(sampleSDR(TimelineCompositor.compose(halfIns, at: 3, output: size) { _, _ in nil }), [102, 115, 140])
        var zero = Clip(trackID: v2, kind: .solid, start: 0, duration: 4)
        zero.compositing = Compositing(on: true, blendMode: .difference, opacity: 0)
        let zeroIns = TimelineInstruction(timeRange: range, layers: [RenderLayer(clip: baseClip, source: .color(baseColor), fillsCanvas: true), RenderLayer(clip: zero, source: .color(topColor), fillsCanvas: true)], trackIDs: [], canvas: size)
        let zeroOK = near(sampleSDR(TimelineCompositor.compose(zeroIns, at: 1, output: size) { _, _ in nil }), [102, 153, 204])

        let good = modesOK && bypassOK && soloOK && fadeMathOK && halfDiffOK && zeroOK
        log("COMPOSITING SDR \(good ? "OK" : "FAIL") modes=\(modesOK) bypass=\(bypassOK) solo=\(soloOK) fade=\(fadeMathOK) halfDiff=\(halfDiffOK) zero=\(zeroOK)")
        return good
    }

    private static func compositingHDRTest() -> Bool {
        let size = CGSize(width: 64, height: 64)
        let hlg = TimelineCompositor.hlg
        let baseHDR = CIImage(color: CIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1, colorSpace: hlg)!).cropped(to: CGRect(origin: .zero, size: size))
        let topHDR = CIImage(color: CIColor(red: 0.95, green: 0.90, blue: 0.85, alpha: 1, colorSpace: hlg)!).cropped(to: CGRect(origin: .zero, size: size))
        func sampleHLG(_ img: CIImage) -> [Float] {
            var px = [Float](repeating: 0, count: 4)
            TimelineCompositor.hdrContext.render(img, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 32, y: 32, width: 1, height: 1), format: .RGBAf, colorSpace: hlg)
            return px
        }
        let screenPx = sampleHLG(TimelineCompositor.composite(topHDR, over: baseHDR, mode: .screen, hdr: true))
        let overlayPx = sampleHLG(TimelineCompositor.composite(topHDR, over: baseHDR, mode: .overlay, hdr: true))
        let diffPx = sampleHLG(TimelineCompositor.composite(topHDR, over: baseHDR, mode: .difference, hdr: true))
        let multPx = sampleHLG(TimelineCompositor.composite(topHDR, over: baseHDR, mode: .multiply, hdr: true))
        let good = screenPx[0] > 0.98 && overlayPx[0] > 0.95 && diffPx[0] < 0.10 && diffPx[2] < 0.15 && multPx[0] > 0.90
        log("COMPOSITING HDR \(good ? "OK" : "FAIL") screen=\(screenPx[0]) overlay=\(overlayPx[0]) diff=\(diffPx[0]) mult=\(multPx[0])")
        return good
    }

    private static func compositingTitleAndCaptionTest() -> Bool {
        let ctx = TimelineCompositor.context
        let capSize = CGSize(width: 640, height: 360)
        let range = CMTimeRange(start: .zero, duration: CMTime(value: 10, timescale: 1))
        let v1 = UUID(), v2 = UUID()
        let whiteBg = RenderLayer(clip: Clip(trackID: v1, kind: .solid, start: 0, duration: 4), source: .color(.white), fillsCanvas: true)

        func countPixels(_ img: CIImage, match: (NSColor) -> Bool) -> Int {
            guard let cg = ctx.createCGImage(img, from: CGRect(origin: .zero, size: capSize)) else { return 0 }
            let rep = NSBitmapImageRep(cgImage: cg)
            var n = 0
            for y in stride(from: 0, to: Int(capSize.height), by: 4) {
                for x in stride(from: 0, to: Int(capSize.width), by: 4) {
                    if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), match(c) { n += 1 }
                }
            }
            return n
        }

        // Title: white bold text in Difference over white solid produces black text pixels.
        var titleClip = Clip(trackID: v2, kind: .text, start: 0, duration: 4)
        titleClip.text.string = "HELLO"
        titleClip.text.size = 180
        titleClip.text.color = .white
        titleClip.compositing = Compositing(on: true, blendMode: .difference, opacity: 1)
        let titleImg = TextRenderer.image(titleClip.text, renderSize: capSize)!
        let titleIns = TimelineInstruction(timeRange: range, layers: [whiteBg, RenderLayer(clip: titleClip, source: .image(titleImg))], trackIDs: [], canvas: capSize)
        let titleDark = countPixels(TimelineCompositor.compose(titleIns, at: 1, output: capSize) { _, _ in nil }) {
            $0.redComponent < 0.1 && $0.greenComponent < 0.1 && $0.blueComponent < 0.1
        }

        // Caption: white caption in Difference over white solid inverts to black; bypassed stays white;
        // opacity=0 skips; Multiply over empty canvas stays visible white.
        var capStyle = CaptionStyle()
        capStyle.outline = false
        capStyle.highlight = false
        capStyle.size = 140
        capStyle.y = 0.5
        capStyle.compositing = Compositing(on: true, blendMode: .difference, opacity: 1)
        let block = CaptionBlock(clipID: UUID(), assetID: UUID(), start: 0, end: 4,
                                 words: [CaptionBlock.Word(start: 0, end: 4, text: "TEST", source: 0, covers: [0])])
        let diffLayers = CaptionRenderer.layers([block], style: capStyle)
        let capIns = TimelineInstruction(timeRange: range, layers: [whiteBg], trackIDs: [], canvas: capSize, captions: diffLayers)
        let capDark = countPixels(TimelineCompositor.compose(capIns, at: 1, output: capSize) { _, _ in nil }) {
            $0.redComponent < 0.1 && $0.greenComponent < 0.1 && $0.blueComponent < 0.1
        }

        var bypassStyle = capStyle
        bypassStyle.compositing?.on = false
        let bypassIns = TimelineInstruction(timeRange: range, layers: [whiteBg], trackIDs: [], canvas: capSize, captions: CaptionRenderer.layers([block], style: bypassStyle))
        let bypassDark = countPixels(TimelineCompositor.compose(bypassIns, at: 1, output: capSize) { _, _ in nil }) { $0.redComponent < 0.1 }

        var zeroStyle = capStyle
        zeroStyle.compositing = Compositing(on: true, blendMode: .difference, opacity: 0)
        let zeroCapIns = TimelineInstruction(timeRange: range, layers: [whiteBg], trackIDs: [], canvas: capSize, captions: CaptionRenderer.layers([block], style: zeroStyle))
        let zeroDark = countPixels(TimelineCompositor.compose(zeroCapIns, at: 1, output: capSize) { _, _ in nil }) { $0.redComponent < 0.1 }

        var emptyMultStyle = capStyle
        emptyMultStyle.compositing = Compositing(on: true, blendMode: .multiply, opacity: 1)
        let emptyCapIns = TimelineInstruction(timeRange: range, layers: [], trackIDs: [], canvas: capSize, captions: CaptionRenderer.layers([block], style: emptyMultStyle))
        let emptyWhite = countPixels(TimelineCompositor.compose(emptyCapIns, at: 1, output: capSize) { _, _ in nil }) {
            $0.redComponent > 0.9 && $0.greenComponent > 0.9 && $0.blueComponent > 0.9
        }

        var normalStyle = capStyle
        normalStyle.compositing = nil
        let imgA = CaptionRenderer.layers([block], style: normalStyle).first?.image(output: capSize)
        let imgB = diffLayers.first?.image(output: capSize)
        let cacheOK = imgA != nil && imgB != nil && imgA?.extent == imgB?.extent

        let good = titleDark > 40 && capDark > 30 && bypassDark == 0 && zeroDark == 0 && emptyWhite > 30 && cacheOK
        log("COMPOSITING TITLE+CAPTION \(good ? "OK" : "FAIL") titleDark=\(titleDark) capDark=\(capDark) bypassDark=\(bypassDark) zeroDark=\(zeroDark) emptyWhite=\(emptyWhite) cache=\(cacheOK)")
        return good
    }

    @MainActor
    private static func compositingMCPTest() async -> Bool {
        func mcpText(_ blocks: [[String: Any]]) -> String {
            blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        do {
            let m = EditorModel()
            var p = Project()
            let v1 = p.videoTracks[0].id
            let solid = Clip(trackID: v1, kind: .solid, start: 0, duration: 4)
            var t1 = Clip(trackID: v1, kind: .text, start: 4, duration: 2)
            t1.text.string = "One"
            var t2 = Clip(trackID: v1, kind: .text, start: 6, duration: 2)
            t2.text.string = "Two"
            var snd = Clip(trackID: p.audioTracks[0].id, kind: .audio, start: 0, duration: 4)
            snd.captioned = true
            p.clips = [solid, t1, t2, snd]
            p.captions = CaptionTrack()
            m.load(p, url: nil)

            let solidArgs1: [String: Any] = ["clip_id": solid.id.uuidString, "compositing": ["blend_mode": "soft_light", "opacity": 0.65] as [String: Any]]
            _ = try await MCPTools.call("set_effects", solidArgs1, model: m, client: nil)
            let solidSet = m.project.clip(solid.id)?.compositing == Compositing(on: true, blendMode: .softLight, opacity: 0.65)

            let solidArgs2: [String: Any] = ["clip_id": solid.id.uuidString, "compositing": ["on": false] as [String: Any]]
            _ = try await MCPTools.call("set_effects", solidArgs2, model: m, client: nil)
            let solidOff = m.project.clip(solid.id)?.compositing == Compositing(on: false, blendMode: .softLight, opacity: 0.65)

            let solidArgs3: [String: Any] = ["clip_id": solid.id.uuidString, "compositing": ["remove": true] as [String: Any]]
            _ = try await MCPTools.call("set_effects", solidArgs3, model: m, client: nil)
            let solidRemoved = m.project.clip(solid.id)?.compositing == nil

            let titleFxArgs: [String: Any] = ["clip_id": t1.id.uuidString, "compositing": ["blend_mode": "exclusion", "opacity": 0.8] as [String: Any]]
            _ = try await MCPTools.call("set_effects", titleFxArgs, model: m, client: nil)
            let titleViaEffects = m.project.clip(t1.id)?.compositing == Compositing(on: true, blendMode: .exclusion, opacity: 0.8)

            var rejectedMaskOnTitle = false
            do {
                let badMask: [String: Any] = ["clip_id": t1.id.uuidString, "mask": ["width": 0.5] as [String: Any]]
                _ = try await MCPTools.call("set_effects", badMask, model: m, client: nil)
            } catch {
                rejectedMaskOnTitle = true
            }
            var rejectedInvalidMode = false
            do {
                let badMode: [String: Any] = ["clip_id": solid.id.uuidString, "compositing": ["blend_mode": "not_a_mode"] as [String: Any]]
                _ = try await MCPTools.call("set_effects", badMode, model: m, client: nil)
            } catch {
                rejectedInvalidMode = true
            }

            let batchArgs: [String: Any] = ["clip_ids": [t1.id.uuidString, t2.id.uuidString], "blend_mode": "difference", "opacity": 0.9]
            _ = try await MCPTools.call("set_title_style", batchArgs, model: m, client: nil)
            let batchTitles = m.project.clip(t1.id)?.compositing == Compositing(on: true, blendMode: .difference, opacity: 0.9)
                && m.project.clip(t2.id)?.compositing == Compositing(on: true, blendMode: .difference, opacity: 0.9)

            let bypassTitleArgs: [String: Any] = ["clip_id": t1.id.uuidString, "compositing": false]
            _ = try await MCPTools.call("set_title_style", bypassTitleArgs, model: m, client: nil)
            let titleBypassed = m.project.clip(t1.id)?.compositing == Compositing(on: false, blendMode: .difference, opacity: 0.9)

            let capArgs1: [String: Any] = ["blend_mode": "screen", "opacity": 0.75]
            let capOut = mcpText(try await MCPTools.call("set_captions", capArgs1, model: m, client: nil))
            let capSet = m.project.captions?.style.compositing == Compositing(on: true, blendMode: .screen, opacity: 0.75) && capOut.contains("\"screen\"")

            let capArgs2: [String: Any] = ["compositing": false]
            _ = try await MCPTools.call("set_captions", capArgs2, model: m, client: nil)
            let capBypassed = m.project.captions?.style.compositing == Compositing(on: false, blendMode: .screen, opacity: 0.75)

            let projJSON = mcpText(try await MCPTools.call("get_project", [:], model: m, client: nil))
            let projHasComp = projJSON.contains("\"compositing\"") && projJSON.contains("\"difference\"")

            let solidOK = solidSet && solidOff && solidRemoved
            let titleOK = titleViaEffects && rejectedMaskOnTitle && rejectedInvalidMode && batchTitles && titleBypassed
            let capOK = capSet && capBypassed && projHasComp
            let good = solidOK && titleOK && capOK
            log("COMPOSITING MCP \(good ? "OK" : "FAIL") solid=\(solidOK) title=\(titleOK) cap=\(capOK)")
            return good
        } catch {
            log("COMPOSITING MCP FAIL \(error)")
            return false
        }
    }

    private static func compositingFCPXMLTest() -> Bool {
        var p = Project()
        let v1 = p.videoTracks[0].id
        let v2 = p.videoTracks[1].id
        var s1 = Clip(trackID: v1, kind: .solid, start: 0, duration: 2)
        s1.transform = ClipTransform(scale: 0.5, x: 0.1, y: 0)
        s1.compositing = Compositing(on: true, blendMode: .multiply, opacity: 0.75)
        var t1 = Clip(trackID: v2, kind: .text, start: 0, duration: 2)
        t1.text.string = "Diff"
        t1.compositing = Compositing(on: true, blendMode: .difference, opacity: 1.0)
        var sLumFull = Clip(trackID: v1, kind: .solid, start: 2, duration: 2)
        sLumFull.compositing = Compositing(on: true, blendMode: .luminosity, opacity: 1.0)
        var sLumHalf = Clip(trackID: v1, kind: .solid, start: 4, duration: 2)
        sLumHalf.compositing = Compositing(on: true, blendMode: .luminosity, opacity: 0.5)
        var sBypass = Clip(trackID: v1, kind: .solid, start: 6, duration: 2)
        sBypass.compositing = Compositing(on: false, blendMode: .screen, opacity: 0.4)
        p.clips = [s1, t1, sLumFull, sLumHalf, sBypass]

        let xml = FCPXMLExporter.generate(project: p, title: "BlendTest")
        let hasMult = xml.contains("<adjust-blend amount=\"0.75\" mode=\"4 (Multiply)\"/>")
        let hasDiff = xml.contains("<adjust-blend amount=\"1\" mode=\"22 (Difference)\"/>")
        let hasLumHalf = xml.contains("<adjust-blend amount=\"0.5\"/>")
        let noScreenBypass = !xml.contains("10 (Screen)")
        let noLumMode = !xml.contains("Luminosity")
        let tfIdx = xml.range(of: "<adjust-transform")?.lowerBound
        let multIdx = xml.range(of: "mode=\"4 (Multiply)\"")?.lowerBound
        let tsdEndIdx = xml.range(of: "</text-style-def>")?.upperBound
        let diffIdx = xml.range(of: "mode=\"22 (Difference)\"")?.lowerBound
        let titleEndIdx = xml.range(of: "</title>")?.lowerBound
        let order1 = tfIdx != nil && multIdx != nil && tfIdx! < multIdx!
        let order2 = tsdEndIdx != nil && diffIdx != nil && titleEndIdx != nil && tsdEndIdx! < diffIdx! && diffIdx! < titleEndIdx!
        let good = hasMult && hasDiff && hasLumHalf && noScreenBypass && noLumMode && order1 && order2
        log("COMPOSITING FCPXML \(good ? "OK" : "FAIL") mult=\(hasMult) diff=\(hasDiff) lumHalf=\(hasLumHalf) bypass=\(noScreenBypass) noLum=\(noLumMode) order=\(order1)/\(order2)")
        return good
    }
}
