/// Swift's own shuffle, as it is on the Mac. The web's Int is half the size, with which it would take other numbers from a game's
/// generator and leave things in another order.
extension Array {
    public mutating func shuffle<G: RandomNumberGenerator>(using g: inout G) {
        for i in indices.dropLast() {
            let left = UInt64(count - i)
            var m = (g.next() as UInt64).multipliedFullWidth(by: left)
            if m.low < left {
                let least = (0 &- left) % left
                while m.low < least { m = (g.next() as UInt64).multipliedFullWidth(by: left) }
            }
            swapAt(i, i + Int(m.high))
        }
    }
}
