//
//  CrystalPicture.swift
//  Role: a crystal in one of the styles as a picture, with no window: Copy Image, an exported figure, the agent door and the tests.
//        RealityRenderer draws the entity tree that the pane draws. Any width and height; nil where there is no Metal device.
//

import CoreGraphics
import Foundation
import Metal
import RealityKit
import simd

public enum CrystalPicture {
    /// The picture of `coordination` seen with `orientation`, `width` by `height` pixels, on the stage colour.
    public static func image(_ coordination: CrystalCoordination, appearance: CrystalAppearance, orientation: simd_double3x3,
                             showsUnitCell: Bool = true, width: Int = 1024, height: Int = 1024) async -> CGImage? {
        guard let device = MTLCreateSystemDefaultDevice(), width > 0, height > 0 else { return nil }
        do {
            let (layout, drawing) = await CrystalDrawing.make(coordination, appearance: appearance, showsUnitCell: showsUnitCell,
                                                              increasedContrast: false)
            let studio = try await CrystalStudioResources.shared()
            let entities = try CrystalDrawnEntities(drawing, studio: studio)
            entities.turn(to: orientation)

            let renderer = try RealityRenderer()
            renderer.entities.append(entities.root)
            let camera = CrystalDrawnEntities.camera(CrystalViewpoint(layout, orientation: orientation, size: CGSize(width: width, height: height)))
            renderer.entities.append(camera)
            renderer.activeCamera = camera
            renderer.lighting.resource = studio.surroundings
            renderer.lighting.intensityExponent = Float(log2(CrystalStudio.peak))
            renderer.cameraSettings.antialiasing = .multisample4X
            let s = CrystalPalette.stage
            renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: s.x, green: s.y, blue: s.z, alpha: 1))

            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: d) else { return nil }
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
            // A few frames, so meshes and materials are resident before the one that is kept.
            for _ in 0..<4 {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    do { try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in c.resume() }) }
                    catch { c.resume(throwing: error) }
                }
            }
            return picture(of: texture)
        } catch {
            return nil
        }
    }

    private static func picture(of texture: any MTLTexture) -> CGImage? {
        let width = texture.width, height = texture.height, rowBytes = width * 4
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        texture.getBytes(&bytes, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: space,
                       bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
