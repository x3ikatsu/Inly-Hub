import Foundation

struct InlyTensor {
    var dtype: String
    var shape: [Int]
    var bytes: Data
}

enum InlySafetensors {
    static func read(_ url: URL) throws -> (tensors: [String: InlyTensor], metadata: [String: String]) {
        let raw = try Data(contentsOf: url)
        guard raw.count >= 8 else { throw InlyLoadError.tensorInvalid }
        let prefix = [UInt8](raw.prefix(8))
        var n: UInt64 = 0
        for (index, byte) in prefix.enumerated() { n |= UInt64(byte) << (8 * index) }
        let headerEnd = 8 + Int(n)
        guard headerEnd <= raw.count else { throw InlyLoadError.tensorInvalid }
        let header = try JSONSerialization.jsonObject(with: raw.subdata(in: 8..<headerEnd)) as? [String: Any]
        guard var header else { throw InlyLoadError.tensorInvalid }
        var metadata: [String: String] = [:]
        if let meta = header.removeValue(forKey: "__metadata__") as? [String: String] {
            metadata = meta
        } else if let meta = header.removeValue(forKey: "__metadata__") as? [String: Any] {
            for (key, value) in meta { metadata[key] = String(describing: value) }
        }
        let base = headerEnd
        var tensors: [String: InlyTensor] = [:]
        for (name, value) in header {
            guard let entry = value as? [String: Any],
                  let dtype = entry["dtype"] as? String,
                  let shapeAny = entry["shape"] as? [Any],
                  let offsets = entry["data_offsets"] as? [Any], offsets.count == 2,
                  let begin = intOf(offsets[0]), let end = intOf(offsets[1]) else {
                throw InlyLoadError.tensorInvalid
            }
            let shape = try shapeAny.map { value -> Int in
                guard let n = intOf(value) else { throw InlyLoadError.tensorInvalid }
                return n
            }
            let start = base + begin
            let stop = base + end
            guard start >= base, stop <= raw.count, stop >= start else { throw InlyLoadError.tensorInvalid }
            tensors[name] = InlyTensor(dtype: dtype, shape: shape, bytes: raw.subdata(in: start..<stop))
        }
        return (tensors, metadata)
    }

    static func f32(_ tensor: InlyTensor) throws -> [Float] {
        switch tensor.dtype {
        case "F32":
            let count = tensor.bytes.count / 4
            var values = [Float](repeating: 0, count: count)
            for index in 0..<count {
                let o = index * 4
                let bits = UInt32(tensor.bytes[o]) | UInt32(tensor.bytes[o + 1]) << 8 | UInt32(tensor.bytes[o + 2]) << 16 | UInt32(tensor.bytes[o + 3]) << 24
                values[index] = Float(bitPattern: bits)
            }
            return values
        case "F16":
            let count = tensor.bytes.count / 2
            var values = [Float](repeating: 0, count: count)
            for index in 0..<count {
                let o = index * 2
                let bits = UInt16(tensor.bytes[o]) | UInt16(tensor.bytes[o + 1]) << 8
                values[index] = InlyFloat16.toFloat(bits)
            }
            return values
        default:
            throw InlyLoadError.tensorInvalid
        }
    }

    static func u8(_ tensor: InlyTensor) throws -> [UInt8] {
        guard tensor.dtype == "U8" else { throw InlyLoadError.tensorInvalid }
        return [UInt8](tensor.bytes)
    }

    private static func intOf(_ value: Any) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }
}

public enum InlyLoadError: Error, Equatable {
    case bundleMissing
    case missingHash
    case checksumMismatch
    case configInvalid
    case tensorInvalid
    case loadFailed
}
