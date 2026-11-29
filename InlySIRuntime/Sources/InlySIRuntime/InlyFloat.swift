import Foundation

enum InlyFloat16 {
    /// IEEE binary16 → binary32. Used for scales and norm weights.
    static func toFloat(_ bits: UInt16) -> Float {
        let sign = UInt32(bits & 0x8000) << 16
        let exp = Int((bits >> 10) & 0x1F)
        let frac = UInt32(bits & 0x03FF)
        let out: UInt32
        if exp == 0 {
            if frac == 0 {
                out = sign
            } else {
                var mant = frac
                var shift = 0
                while mant & 0x0400 == 0 {
                    mant <<= 1
                    shift += 1
                }
                mant &= 0x03FF
                let biased = UInt32(127 - 15 - shift)
                out = sign | (biased << 23) | (mant << 13)
            }
        } else if exp == 31 {
            out = sign | 0x7F80_0000 | (frac << 13)
        } else {
            out = sign | (UInt32(exp + (127 - 15)) << 23) | (frac << 13)
        }
        return Float(bitPattern: out)
    }
}

enum InlyF32 {
    static func hex(_ values: [Float]) -> String {
        var data = Data()
        data.reserveCapacity(values.count * 4)
        for value in values {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        return InlySHA256.hex(data)
    }
}
