import MetalVideoEngine
import XCTest

final class SubtitleTests: XCTestCase {
    func testKaraokeFillAndCueTiming() throws {
        let renderer = try LibassRenderer(canvasWidth: 320, canvasHeight: 180)
        try renderer.loadTrack(content: #"""
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 320
        PlayResY: 180

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Helvetica,40,&H000000FF,&H00FF0000,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,5,0,0,0,1

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\pos(160,90)\kf100}Metal
        """#)

        XCTAssertNil(try renderer.render(timeMs: 999))
        let early = try XCTUnwrap(renderer.render(timeMs: 1000))
        let middle = try XCTUnwrap(renderer.render(timeMs: 1500))
        let late = try XCTUnwrap(renderer.render(timeMs: 2100))
        // The karaoke sweep changes the glyph fill from blue to red in BGRA.
        let pixels = stride(from: 0, to: early.bytes.count, by: 4)
        XCTAssertTrue(pixels.contains { early.bytes[$0] == 255 && late.bytes[$0 + 2] == 255 })
        XCTAssertTrue(pixels.contains { middle.bytes[$0] == 255 })
        XCTAssertTrue(pixels.contains { middle.bytes[$0 + 2] == 255 })
        XCTAssertFalse(pixels.contains { late.bytes[$0] > 0 })
        XCTAssertNil(try renderer.render(timeMs: 3000))
    }
}
