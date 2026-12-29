import BattleCore
import Foundation

/// Loads a golden file. A missing or unreadable file fails the test that asked for it.
func golden<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
    try JSONDecoder().decode(T.self, from: goldenData(name))
}

func goldenData(_ name: String) throws -> Data {
    let url = Bundle.module.resourceURL!.appending(path: "Goldens/\(name).json")
    return try Data(contentsOf: url)
}

extension BaseStats {
    init(_ values: [Int]) { self.init(attack: values[0], defense: values[1], stamina: values[2])! }
}

extension IVs {
    init(_ values: [Int]) { self.init(values[0], values[1], values[2])! }
}

extension StatTriple {
    init(_ values: [Double]) { self.init(attack: values[0], defense: values[1], stamina: Int(values[2])) }
}
