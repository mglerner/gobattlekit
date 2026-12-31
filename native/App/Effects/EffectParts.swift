import BattleUI
import Metal
import SwiftUI

// What the effects have in common. Each has a form without a shader, which is used with Reduce Motion, for pictures (`-noAnimations`)
// and where there is no Metal. None of them says anything that the plain form does not say too.

/// Which form the effects take. Only the gallery sets another than `.automatic`.
enum EffectForm {
    /// By Reduce Motion, `-noAnimations` and whether there is Metal.
    case automatic
    case moving
    case plain

    @MainActor func isMoving(reduceMotion: Bool) -> Bool {
        switch self {
        case .automatic: hasMotion && !reduceMotion && EffectShaders.areAvailable
        case .moving: EffectShaders.areAvailable
        case .plain: false
        }
    }
}

extension EnvironmentValues {
    @Entry var effectForm = EffectForm.automatic
    /// Holds an effect that runs by the clock at this share of its course, 0 to 1.
    @Entry var effectProgress: Double?
}

enum EffectShaders {
    static let areAvailable = MTLCreateSystemDefaultDevice() != nil && Bundle.main.url(forResource: "default", withExtension: "metallib") != nil

    /// Compiles them ahead of time, or the first frame of each comes late. For `.task` on a screen that leads to a quiz.
    static func prepare() async {
        guard areAvailable else { return }
        let one = Shader.Argument.float(1), pair = Shader.Argument.float2(1, 1), color = Shader.Argument.color(.white)
        let shaders: [(String, [Shader.Argument], Shader.UsageType)] = [
            ("flood", [pair, pair, one, color, color, one, one, one], .layerEffect),
            ("floodReveal", [pair, pair, one], .colorEffect),
            ("tapRipple", [pair, pair, one, color, one], .layerEffect),
            ("liquid", [pair, one, one, one, one, color, color], .colorEffect),
            ("sheen", [pair, one, color, one], .colorEffect),
        ]
        for (name, arguments, usage) in shaders {
            do {
                try await Shader(function: ShaderFunction(library: .default, name: name), arguments: arguments).compile(as: usage)
            } catch {
                // It is then compiled when it is first drawn. In a debug build, the arguments here and in Effects.metal have come apart.
                assertionFailure("\(name): \(error)")
            }
        }
    }
}
