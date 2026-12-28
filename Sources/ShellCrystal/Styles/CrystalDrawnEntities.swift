//
//  CrystalDrawnEntities.swift
//  Role: a CrystalDrawing as RealityKit entities: one mesh per surface, lit by the studio's picture of the surroundings and one
//        lamp that casts the shadow. Each vertex carries where it reads the shade table (how open, how far back), in a buffer of its
//        own that is written again for every turn, so depth and contact shade need no shader of ours. Scene units: 1 Å = 1 cm, as
//        `CrystalEntities`. Lights hang on the root, not on the pivot: they stay with the camera while the crystal turns.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CoreGraphics
import Foundation
import Metal
import RealityKit
import simd

/// Why a crystal could not be drawn.
nonisolated enum CrystalDrawingError: Error {
    case noLight
}

/// The studio's two pictures as RealityKit holds them, made once and shared by every crystal view.
final class CrystalStudioResources {
    let surroundings: EnvironmentResource
    let shade: TextureResource

    private static var loading: Task<CrystalStudioResources, any Error>?

    static func shared() async throws -> CrystalStudioResources {
        if let loading { return try await loading.value }
        let task = Task { try await CrystalStudioResources() }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil   // the next view tries again
            throw error
        }
    }

    private init() async throws {
        let bytes = await Self.pictures()
        guard let room = Self.image(bytes.room, width: Self.roomWidth, height: Self.roomWidth / 2),
              let table = Self.image(bytes.table, width: CrystalStudio.shadeSize, height: CrystalStudio.shadeSize)
        else { throw CrystalDrawingError.noLight }
        surroundings = try await EnvironmentResource(equirectangular: room, withName: "crystal-studio")
        // No smaller copies of the table: a far ball would otherwise read an average of open and closed.
        shade = try await TextureResource(image: table, withName: "crystal-shade",
                                          options: .init(semantic: .color, compression: .none, mipmapsMode: .none))
    }

    nonisolated private static let roomWidth = 512

    @concurrent nonisolated private static func pictures() async -> (room: [UInt8], table: [UInt8]) {
        (CrystalStudio.surroundings(width: roomWidth, height: roomWidth / 2), CrystalStudio.shadeTable())
    }

    /// sRGB bytes (red, green, blue, unused), the top row first, as a picture.
    private static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The entity tree of one drawing. `root` goes into the content; `turn` turns the crystal in it.
final class CrystalDrawnEntities {
    let root = Entity()
    private let pivot = Entity()
    private let radius: Double
    private var drawn: [(mesh: LowLevelMesh, surface: CrystalSurface)] = []

    /// Metres per Å in the scene.
    private static let unit = CrystalEntities.unit

    init(_ drawing: CrystalDrawing, studio: CrystalStudioResources) throws {
        radius = drawing.radius
        root.addChild(pivot)

        let light = Entity()
        light.name = "studio"
        // The picture is stored divided by its peak (bytes end at 1); the exponent, a power of two, gives the strength back.
        light.components.set(ImageBasedLightComponent(source: .single(studio.surroundings), intensityExponent: Float(log2(CrystalStudio.peak))))
        root.addChild(light)
        root.addChild(Self.lamp(radius: Float(radius) * Self.unit))

        for surface in drawing.surfaces {
            // Glass is sorted back to front by where each entity stands, so each stands in its own middle.
            var middle = SIMD3<Float>.zero
            if case .glass = surface.finish { middle = surface.positions.reduce(.zero, +) / Float(max(surface.positions.count, 1)) }
            let mesh = try Self.mesh(surface, around: middle)
            let entity = ModelEntity(mesh: try MeshResource(from: mesh), materials: [Self.material(surface, studio: studio)])
            entity.name = surface.name
            entity.position = middle * Self.unit
            entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
            if surface.finish != .solid { entity.components.set(DynamicLightShadowComponent(castsShadow: false)) }
            pivot.addChild(entity)
            drawn.append((mesh, surface))
        }
    }

    /// Turns the crystal to `orientation` and shades it by the new depths.
    func turn(to orientation: simd_double3x3) {
        let r = CrystalTurn.viewRotation(orientation)
        let m = simd_float3x3(columns: (SIMD3<Float>(r.columns.0), SIMD3<Float>(r.columns.1), SIMD3<Float>(r.columns.2)))
        pivot.orientation = simd_normalize(simd_quatf(m))
        for (mesh, surface) in drawn {
            mesh.replaceUnsafeMutableBytes(bufferIndex: 1) { bytes in
                CrystalDrawing.writeShade(of: surface, radius: radius, orientation: orientation, into: bytes.bindMemory(to: SIMD2<Float>.self))
            }
        }
    }

    // MARK: - Parts

    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    /// The surface as a mesh around `middle`: positions and normals in one buffer, the places in the shade table in a second.
    private static func mesh(_ surface: CrystalSurface, around middle: SIMD3<Float>) throws -> LowLevelMesh {
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: surface.positions.count,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
                .init(semantic: .normal, format: .float3, layoutIndex: 0, offset: MemoryLayout<SIMD3<Float>>.stride),
                .init(semantic: .uv0, format: .float2, layoutIndex: 1, offset: 0),
            ],
            vertexLayouts: [
                .init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride),
                .init(bufferIndex: 1, bufferStride: MemoryLayout<SIMD2<Float>>.stride),
            ],
            indexCapacity: surface.triangles.count, indexType: .uint32)
        let mesh = try LowLevelMesh(descriptor: descriptor)
        var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude), high = -low
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { bytes in
            let vertices = bytes.bindMemory(to: Vertex.self)
            for i in surface.positions.indices {
                let p = (surface.positions[i] - middle) * unit
                vertices[i] = Vertex(position: p, normal: surface.normals[i])
                low = simd_min(low, p); high = simd_max(high, p)
            }
        }
        mesh.withUnsafeMutableIndices { bytes in
            surface.triangles.withUnsafeBytes { bytes.copyMemory(from: $0) }
        }
        // In parts RealityKit surely draws: it was seen to drop more than 2 to 4 million triangles in one instanced draw (#192).
        let most = CrystalMesh.maxTrianglesPerBatch * 3
        mesh.parts.replaceAll(stride(from: 0, to: surface.triangles.count, by: most).map { start in
            LowLevelMesh.Part(indexOffset: start * MemoryLayout<UInt32>.stride, indexCount: min(most, surface.triangles.count - start),
                              topology: .triangle, materialIndex: 0, bounds: BoundingBox(min: low, max: high))
        })
        return mesh
    }

    private static func material(_ surface: CrystalSurface, studio: CrystalStudioResources) -> any RealityKit.Material {
        let tint = color(surface.color)
        switch surface.finish {
        case .solid, .glass:
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: tint, texture: .init(studio.shade))
            m.roughness = .init(floatLiteral: 0.36)
            m.metallic = .init(floatLiteral: 0)
            m.clearcoat = .init(floatLiteral: 0.45)
            m.clearcoatRoughness = .init(floatLiteral: 0.16)
            if case .glass(let opacity) = surface.finish { m.blending = .transparent(opacity: .init(floatLiteral: Float(opacity))) }
            return m
        case .line(let opacity):
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: tint, texture: .init(studio.shade))
            if opacity < 1 { m.blending = .transparent(opacity: .init(floatLiteral: Float(opacity))) }
            return m
        }
    }

    private static func color(_ c: SIMD3<Double>) -> RealityKit.Material.Color {
        #if os(macOS)
        NSColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: 1)
        #else
        UIColor(red: c.x, green: c.y, blue: c.z, alpha: 1)
        #endif
    }

    /// The lamp that casts the shadow, from the side of the studio's key but nearer to the reader, so a shadow falls on the next ball and
    /// not on the whole crystal. Its shadow map spans the crystal's sphere, whatever its size.
    private static func lamp(radius: Float) -> Entity {
        let lamp = DirectionalLight()
        lamp.name = "lamp"
        lamp.light.intensity = 900
        let distance = 3 * radius
        lamp.shadow = DirectionalLightComponent.Shadow(
            shadowProjection: .fixed(zNear: distance - 1.2 * radius, zFar: distance + 1.2 * radius, orthographicScale: 1.1 * radius),
            depthBias: 2)
        lamp.look(at: .zero, from: simd_normalize([-0.55, 0.66, 0.75]) * distance, relativeTo: nil)
        return lamp
    }

    /// The camera of `viewpoint`: fixed in front of the crystal, parallel or in perspective.
    static func camera(_ viewpoint: CrystalViewpoint) -> Entity {
        let camera = Entity()
        camera.name = "camera"
        let radius = Float(viewpoint.layout.radius) * unit
        if let away = viewpoint.distance, let angle = viewpoint.verticalFieldOfView {
            let distance = Float(away) * unit
            camera.components.set(PerspectiveCameraComponent(near: (distance - radius) / 2, far: distance + 2 * radius,
                                                             fieldOfViewInDegrees: Float(angle * 180 / .pi)))
            camera.look(at: .zero, from: [0, 0, distance], relativeTo: nil)
        } else {
            let depth = CrystalEntities.depth(radius: radius)
            var parallel = OrthographicCameraComponent()
            // RealityKit's scale is half the height of what the camera sees.
            parallel.scale = Float(max(Double(viewpoint.size.height), 1) / 2 / viewpoint.scale) * unit
            parallel.near = 0.001
            parallel.far = depth.far
            camera.components.set(parallel)
            camera.look(at: .zero, from: [0, 0, depth.distance], relativeTo: nil)
        }
        return camera
    }
}
