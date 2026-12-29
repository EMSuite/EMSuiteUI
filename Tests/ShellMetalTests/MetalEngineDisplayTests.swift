//
//  MetalEngineDisplayTests.swift
//  Pins `MetalEngine.shared`: it builds both display pipelines from the package's own default.metallib, and each pipeline draws what MetalImageView relies on. Off screen,
//  one pixel per image pixel: the scalar pipeline maps 0 and 1 to the gray LUT's ends and the masked sentinel to its
//  neutral gray, and draws the image's row 0 at the TOP (as GMS, ncempy and RosettaSciIO show it); the RGBA
//  pipeline draws its texture's bytes unchanged.
//

import XCTest
import Metal
@testable import ShellMetal

nonisolated final class MetalEngineDisplayTests: XCTestCase {

    /// A runner without a usable GPU skips these tests: `MetalEngine.shared` stops the process without a device.
    override func setUpWithError() throws {
        try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "no Metal device on this machine")
    }

    func testTheEngineBuildsFromThePackagesDefaultLibrary() throws {
        let engine = MetalEngine.shared
        let names = Set(engine.library.functionNames)
        XCTAssertTrue(names.isSuperset(of: ["displayVertex", "colormapFragment", "rgbaFragment"]), "\(names.sorted())")
        XCTAssertEqual(engine.displayPSO.device.registryID, engine.device.registryID)
        XCTAssertEqual(engine.displayRGBAPSO.device.registryID, engine.device.registryID)
        XCTAssertFalse(engine.device.name.isEmpty)
    }

    @MainActor func testTheScalarPipelineDrawsTheGrayLUTEndsAndTheMaskedGray() throws {
        let engine = MetalEngine.shared
        let data = try XCTUnwrap(engine.device.makeImageBuffer(
            pixels: [0, 1, -1 /* FloatImage.invalidDisplayValue */], width: 3, height: 1))
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        let bgra = try Self.render(engine.displayPSO, width: 3, height: 1) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)                     // lo, hi, gamma: the full range, linear
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(data, width: 3, height: 1, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        XCTAssertEqual(Array(bgra[0..<4]), [0, 0, 0, 255], "0 is the LUT's first entry")
        XCTAssertEqual(Array(bgra[4..<8]), [255, 255, 255, 255], "1 is the LUT's last entry")
        // The masked colour (0.32, 0.32, 0.34): B 86.7, G 81.6, R 81.6 before the unorm conversion rounds.
        for (channel, want) in zip(bgra[8..<11], [87, 82, 82] as [Int]) {
            XCTAssertLessThanOrEqual(abs(Int(channel) - want), 1, "masked pixel \(Array(bgra[8..<12]))")
        }
        XCTAssertEqual(bgra[11], 255)
    }

    /// The gray for no data belongs to the map (Cividis has a lighter one): the shader takes it with the transfer, and the colour bar's key
    /// shows the same.
    @MainActor func testTheShaderDrawsEachMapsOwnNoDataGray() throws {
        let engine = MetalEngine.shared
        let data = try XCTUnwrap(engine.device.makeImageBuffer(pixels: [-1, 0.3], width: 2, height: 1))
        for kind in ColormapKind.allCases {
            let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(kind, count: 256)))
            let bgra = try Self.render(engine.displayPSO, width: 2, height: 1) { encoder in
                var display = SIMD4<Float>(0, 1, 1, 0)
                encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                Self.bind(DisplayImage(buffer: data, width: 2, height: 1, encoding: .normalizedFloat, low: 0, span: 1), encoder,
                          transfer: MetalImageView.Coordinator.transferParameters(.linear, scale: .normalized, colormap: kind))
                encoder.setFragmentTexture(lut, index: 1)
            }
            let none = kind.noDataRGB * 255
            for (channel, want) in zip(bgra[0..<3], [none.z, none.y, none.x]) {
                XCTAssertLessThanOrEqual(abs(Float(channel) - want), 1, "\(kind): \(Array(bgra[0..<4]))")
            }
        }
    }

    /// A 1 × 2 image, row 0 black and row 1 white: the target's first row (Metal's texture origin is the top-left)
    /// must be black. The shader's flipped v is what puts it there; unflipped, the image is drawn upside down.
    @MainActor func testRowZeroOfTheImageIsDrawnAtTheTop() throws {
        let engine = MetalEngine.shared
        let data = try XCTUnwrap(engine.device.makeImageBuffer(pixels: [0, 1], width: 1, height: 2))
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        let bgra = try Self.render(engine.displayPSO, width: 1, height: 2) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(data, width: 1, height: 2, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        XCTAssertEqual(Array(bgra[0..<4]), [0, 0, 0, 255], "the top row is the image's row 0")
        XCTAssertEqual(Array(bgra[4..<8]), [255, 255, 255, 255], "the bottom row is its last row")
    }

    /// An image wider than the 16384 pixels a 2D texture may have draws, at the right columns: 20000 × 1, black up to
    /// column 15000 and white from there, drawn into 4 pixels of 5000 columns each (macTEM#562). The last pixel averages
    /// columns 15000 to 19999 only, past the texture limit; before the footprint average (MacEMUI#158) the boundary sat at
    /// 16384, which a single nearest read at column 17500 did not see.
    @MainActor func testAnImageWiderThanATextureMayBeDrawsAtTheRightColumns() throws {
        let engine = MetalEngine.shared
        let width = 20_000
        let pixels = (0..<width).map { $0 < 15_000 ? Float(0) : 1 }
        let data = try XCTUnwrap(engine.device.makeImageBuffer(pixels: pixels, width: width, height: 1))
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        let bgra = try Self.render(engine.displayPSO, width: 4, height: 1) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(data, width: width, height: 1, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        XCTAssertEqual(bgra, [0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255, 255])
    }

    /// Zoomed out, a pane pixel averages its footprint instead of reading one image pixel (MacEMUI#158): a 64 × 64
    /// one-pixel checkerboard drawn into 8 × 8 pixels is an even gray everywhere. One nearest read per pixel drew it all
    /// black or all white, the moiré a fitted 375-megapixel image showed.
    @MainActor func testAZoomedOutCheckerboardAveragesToGray() throws {
        let engine = MetalEngine.shared
        let side = 64
        let pixels = (0..<side * side).map { Float(($0 % side + $0 / side) % 2) }
        let data = try XCTUnwrap(engine.device.makeImageBuffer(pixels: pixels, width: side, height: side))
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        let bgra = try Self.render(engine.displayPSO, width: 8, height: 8) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(data, width: side, height: side, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        Self.assertEvenGray(bgra, "scalar")
    }

    /// The RGBA pipeline averages the same way zoomed out: a black and white one-pixel checkerboard of 64 × 64 drawn
    /// into 8 × 8 pixels is gray.
    @MainActor func testAZoomedOutRGBACheckerboardAveragesToGray() throws {
        let engine = MetalEngine.shared
        let side = 64
        let rgba: [UInt8] = (0..<side * side).flatMap { index -> [UInt8] in
            let v: UInt8 = (index % side + index / side) % 2 == 0 ? 0 : 255
            return [v, v, v, 255]
        }
        let texture = try XCTUnwrap(engine.device.makeRGBATexture(rgba: rgba, width: side, height: side))
        let bgra = try Self.render(engine.displayRGBAPSO, width: 8, height: 8) { encoder in
            encoder.setFragmentTexture(texture, index: 0)
        }
        Self.assertEvenGray(bgra, "RGBA")
    }

    /// Every pixel of `bgra` is opaque and within one step of mid gray (half of black and white, 127.5).
    private static func assertEvenGray(_ bgra: [UInt8], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        for pixel in stride(from: 0, to: bgra.count, by: 4) {
            for channel in 0..<3 {
                let value = Int(bgra[pixel + channel])
                XCTAssertTrue((127...128).contains(value), "\(what) pixel \(pixel / 4): \(Array(bgra[pixel..<pixel + 4]))",
                              file: file, line: line)
            }
            XCTAssertEqual(bgra[pixel + 3], 255, file: file, line: line)
        }
    }

    /// Whole-number pixels stored one byte each are normalised by the shader over their range: 0, 255 and 51 of 0…255
    /// draw exactly as the Float32 display values 0, 1 and 0.2 do: black, white and the same gray.
    @MainActor func testOneBytePixelsDrawAsTheirNormalisedValues() throws {
        let engine = MetalEngine.shared
        let image = try XCTUnwrap(engine.device.makeDisplayImage(raw: [0, 255, 51], width: 3, height: 1, range: 0...255))
        XCTAssertEqual(image.encoding, .uint8)
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        let bgra = try Self.render(engine.displayPSO, width: 3, height: 1) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(image, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        let float = try XCTUnwrap(engine.device.makeImageBuffer(pixels: [0, 1, 0.2], width: 3, height: 1))
        let reference = try Self.render(engine.displayPSO, width: 3, height: 1) { encoder in
            var display = SIMD4<Float>(0, 1, 1, 0)
            encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            Self.bind(float, width: 3, height: 1, encoder)
            encoder.setFragmentTexture(lut, index: 1)
        }
        XCTAssertEqual(bgra, reference)
    }

    /// The scalar pipeline's image: the buffer at index 1, its size at index 2 and its parameters at index 3, as
    /// MetalImageView binds them; a bare buffer is Float32 display values.
    private static func bind(_ data: MTLBuffer, width: Int, height: Int, _ encoder: MTLRenderCommandEncoder) {
        bind(DisplayImage(buffer: data, width: width, height: height, encoding: .normalizedFloat, low: 0, span: 1), encoder)
    }

    private static func bind(_ image: DisplayImage, _ encoder: MTLRenderCommandEncoder,
                             transfer: SIMD4<Float> = SIMD4<Float>(0, 0, 1, 0)) {
        encoder.setFragmentBuffer(image.buffer, offset: 0, index: 1)
        var size = SIMD2<UInt32>(UInt32(image.width), UInt32(image.height))
        encoder.setFragmentBytes(&size, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 2)
        var parameters = image.parameters
        encoder.setFragmentBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
        var transfer = transfer
        encoder.setFragmentBytes(&transfer, length: MemoryLayout<SIMD4<Float>>.stride, index: 4)
    }

    /// The log transfer draws raw pixels as their log display values (macEM#580): 0, 9 and 99 of 0…99 are log10(1 + v) = 0, 1
    /// and 2 over 0…2, so black, mid gray and white, as the Float32 values 0, 0.5 and 1 draw. One byte, two bytes and
    /// Float32 (a fraction keeps it Float32) all draw it, and a linear transfer on the same image draws it linear.
    @MainActor func testTheLogTransferDrawsRawPixelsAsTheirLogDisplayValues() throws {
        let engine = MetalEngine.shared
        let lut = try XCTUnwrap(engine.device.makeLUTTexture(rgba: Colormaps.lutRGBA(.gray, count: 256)))
        func draw(_ image: DisplayImage, transfer: SIMD4<Float>) throws -> [UInt8] {
            try Self.render(engine.displayPSO, width: image.width, height: 1) { encoder in
                var display = SIMD4<Float>(0, 1, 1, 0)
                encoder.setFragmentBytes(&display, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                Self.bind(image, encoder, transfer: transfer)
                encoder.setFragmentTexture(lut, index: 1)
            }
        }
        func reference(_ values: [Float]) throws -> [UInt8] {
            let float = try XCTUnwrap(engine.device.makeImageBuffer(pixels: values, width: values.count, height: 1))
            return try draw(DisplayImage(buffer: float, width: values.count, height: 1, encoding: .normalizedFloat, low: 0, span: 1),
                            transfer: SIMD4<Float>(0, 0, 1, 0))
        }
        let log = MetalImageView.Coordinator.transferParameters(.log, scale: .raw(range: 0...99), colormap: .gray)
        XCTAssertEqual(log, SIMD4<Float>(1, 0, 99, 0.32))
        let bytes = try XCTUnwrap(engine.device.makeDisplayImage(raw: [0, 9, 99], width: 3, height: 1, range: 0...99))
        XCTAssertEqual(bytes.encoding, .uint8)
        let want = try reference([0, 0.5, 1])
        func close(_ a: [UInt8], _ b: [UInt8], _ what: String) {
            XCTAssertEqual(a.count, b.count, what)
            for (x, y) in zip(a, b) { XCTAssertLessThanOrEqual(abs(Int(x) - Int(y)), 1, "\(what): \(a) against \(b)") }
        }
        close(try draw(bytes, transfer: log), want, "one byte")
        let wide = try XCTUnwrap(engine.device.makeDisplayImage(native: .uint16([0, 9, 99]), width: 3, height: 1, range: 0...99))
        XCTAssertEqual(wide.encoding, .uint16)
        close(try draw(wide, transfer: log), want, "two bytes")
        let float = try XCTUnwrap(engine.device.makeDisplayImage(raw: [0, 9, 99, 0.5], width: 4, height: 1, range: 0...99))
        XCTAssertEqual(float.encoding, .normalizedFloat)
        close(try draw(float, transfer: log), try reference([0, 0.5, 1, Float(log10(1.5) / 2)]), "Float32")
        close(try draw(bytes, transfer: SIMD4<Float>(0, 0, 1, 0)), try reference([0, 9.0 / 99, 1]), "linear")
    }

    /// The log transfer needs a finite raw range; normalised pixels and a range of none draw linear.
    func testTheLogTransferAppliesToRawPixelsWithARangeOnly() {
        typealias C = MetalImageView.Coordinator
        XCTAssertEqual(C.transferParameters(.linear, scale: .raw(range: 0...99), colormap: .gray), SIMD4<Float>(0, 0, 1, 0.32))
        XCTAssertEqual(C.transferParameters(.log, scale: .normalized, colormap: .gray), SIMD4<Float>(0, 0, 1, 0.32))
        XCTAssertEqual(C.transferParameters(.log, scale: .raw(range: nil), colormap: .gray), SIMD4<Float>(0, 0, 1, 0.32))
        XCTAssertEqual(C.transferParameters(.log, scale: .raw(range: -2...6), colormap: .gray), SIMD4<Float>(1, -2, 8, 0.32))
    }

    /// The last number is the map's gray for a point without data, linear or logarithmic: left at 0 the shader draws every map's dark one, and on
    /// Cividis the picture would differ from the colour bar's key.
    func testThePictureTakesItsMapsNoDataGray() {
        for kind in ColormapKind.allCases {
            for transfer in [MetalImageView.DisplayTransfer.linear, .log] {
                let parameters = MetalImageView.Coordinator.transferParameters(transfer, scale: .raw(range: 0...99), colormap: kind)
                XCTAssertEqual(parameters.w, kind == .cividis ? 0.78 : 0.32, "\(kind)")
            }
        }
    }

    func testTheRGBAPipelineDrawsItsTextureUnchanged() throws {
        let engine = MetalEngine.shared
        let rgba: [UInt8] = [10, 20, 30, 255, 200, 150, 100, 255]
        let texture = try XCTUnwrap(engine.device.makeRGBATexture(rgba: rgba, width: 2, height: 1))
        let bgra = try Self.render(engine.displayRGBAPSO, width: 2, height: 1) { encoder in
            encoder.setFragmentTexture(texture, index: 0)
        }
        XCTAssertEqual(bgra, [30, 20, 10, 255, 100, 150, 200, 255], "BGRA of the RGBA given, column for column")
    }

    /// One frame of `pso` into a `width` × `height` BGRA8 target, the identity transform MetalImageView passes, read
    /// back. The clear colour is magenta, so a pixel the draw missed cannot pass for black or white.
    private static func render(_ pso: MTLRenderPipelineState, width: Int, height: Int,
                               bind: (MTLRenderCommandEncoder) -> Void) throws -> [UInt8] {
        let engine = MetalEngine.shared
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(engine.device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        let buffer = try XCTUnwrap(engine.queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(buffer.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(pso)
        // The two rows MetalImageView passes for the identity (whole image over the view), from the same type.
        let identity = MetalDisplayTransform.identity(CGSize(width: width, height: height)).shaderRows()
        var rows = [identity.0, identity.1]
        encoder.setVertexBytes(&rows, length: 2 * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        bind(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertEqual(buffer.status, .completed, "\(String(describing: buffer.error))")
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes { raw in
            target.getBytes(raw.baseAddress!, bytesPerRow: width * 4,
                            from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return out
    }
}
