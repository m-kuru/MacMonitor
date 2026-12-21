import Darwin

// SMC keys for the CPU core sensors of each Apple silicon generation.
// The same key can mean a different sensor on another chip, so keys are only read
// for the chip they belong to. Lists come from iSMC (base M3) and Stats (the rest):
// https://github.com/dkorunic/iSMC/blob/master/src/temp.txt
// https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift
enum CPUSensorKeys {
    static func forChip(_ brand: String) -> [String] {
        guard let chip = Chip(brand: brand) else { return [] }
        switch chip.generation {
        case 1: return m1
        case 2: return m2
        case 3: return chip.isBase ? m3 : m3ProMax
        case 4: return m4
        case 5: return m5
        case 6: return m6
        default: return []
        }
    }

    static var currentChip: String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    private struct Chip {
        let generation: Int
        let isBase: Bool

        // "Apple M2 Pro" -> generation 2, not base.
        init?(brand: String) {
            let words = brand.lowercased().split(separator: " ")
            guard let index = words.firstIndex(where: { $0.hasPrefix("m") && Int($0.dropFirst()) != nil }),
                  let generation = Int(words[index].dropFirst()) else { return nil }
            self.generation = generation
            isBase = index == words.count - 1
        }
    }

    private static let m1 = [
        "Tp09", "Tp0T",
        "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"
    ]

    private static let m2 = [
        "Tp1h", "Tp1t", "Tp1p", "Tp1l",
        "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"
    ]

    private static let m3 = [
        "Te05", "Te0L",
        "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0T",
        "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tp0n", "Tp0r", "Tp0v", "Tp0z"
    ]

    private static let m3ProMax = [
        "Te05", "Te0L", "Te0P", "Te0S",
        "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E",
        "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"
    ]

    private static let m4 = [
        "Te05", "Te0S", "Te09", "Te0H",
        "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"
    ]

    private static let m5 = [
        "Tp00", "Tp04", "Tp08", "Tp0C", "Tp0G", "Tp0K",
        "Tp0O", "Tp0R", "Tp0U", "Tp0X", "Tp0a", "Tp0d",
        "Tp0g", "Tp0j", "Tp0m", "Tp0p", "Tp0u", "Tp0y"
    ]

    private static let m6 = [
        "Tp0j", "Tp0g", "Tp09", "Tp07",
        "Tp0m", "Tp0L", "Tp0I", "Tp0d", "Tp0E", "Tp0G", "Tp0b", "Tp05",
        "Te07", "Te08", "Te09", "Te0c", "Te0h", "Te0i"
    ]
}
