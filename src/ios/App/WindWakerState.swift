// Reads what the player owns and has equipped out of the running Wind Waker HD (USA).
//
// The layout comes from the open source libwwhd project (Ori-Jakob/libwwhd): the live save sits at
// *(0x101F84DC) + 0x20, with the equipped sword and shield at +0x0E, the X/Y/R assignments at +0x09
// and the 21 item slots at +0x3C. Only the USA build is read; any other build, or a read that does
// not look right, gives nil and the controls fall back to their normal look.

import Foundation

struct WindWakerState: Equatable {
    var sword: UInt8
    var shield: UInt8
    var assigned: [UInt8]   // X, Y, R
    var items: [UInt8]      // 21 slots

    var hasSword: Bool { sword != 0xFF }
    var hasShield: Bool { shield != 0xFF }

    private static let heapPointerAddress: UInt32 = 0x101F_84DC
    private static let slotNames = [
        "Telescope", "Sail", "Wind Waker", "Grapple", "Spoils", "Boomerang", "Deku Leaf",
        "Tingle", "Picto Box", "Iron Boots", "Armor", "Bait", "Bow", "Bombs",
        "Bottle", "Bottle", "Bottle", "Bottle", "Delivery", "Hookshot", "Hammer",
    ]
    /// Item ids for the case where an assignment holds an id instead of a slot number.
    private static let idToSlot: [UInt8: Int] = [
        0x20: 0, 0x78: 1, 0x77: 1, 0x22: 2, 0x25: 3, 0x24: 4, 0x2D: 5, 0x34: 6, 0x21: 7, 0x23: 8, 0x26: 8,
        0x29: 9, 0x2A: 10, 0x2C: 11, 0x27: 12, 0x35: 12, 0x36: 12, 0x31: 13, 0x30: 18, 0x2F: 19, 0x33: 20,
    ]

    /// Short name of what X, Y or R (index 0, 1, 2) holds, or nil when empty or unknown.
    func label(forButton index: Int) -> String? {
        guard assigned.indices.contains(index) else { return nil }
        let value = assigned[index]
        guard value != 0xFF else { return nil }
        var slot: Int?
        if value < 21 { slot = Int(value) } else { slot = Self.idToSlot[value] }
        guard let slot, Self.slotNames.indices.contains(slot), items[slot] != 0xFF else { return nil }
        return Self.slotNames[slot]
    }

    private static func read(_ address: UInt32, _ count: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: count)
        guard cemu_bridge_read_guest_memory(address, &buffer, UInt32(count)) else { return nil }
        return buffer
    }

    /// The current state, or nil when the game is not Wind Waker HD (USA) or is not ready yet.
    static func read() -> WindWakerState? {
        guard let pointer = read(heapPointerAddress, 4) else { return nil }
        let heap = pointer.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard heap >= 0x1000_0000, heap < 0x5000_0000 else { return nil }
        let player = heap + 0x20
        guard let status = read(player, 0x18), let items = read(player + 0x3C, 21) else { return nil }
        // A save that is not loaded yet reads as all zeros; every real one has some life.
        let maxLife = (UInt16(status[0]) << 8) | UInt16(status[1])
        guard maxLife >= 12, maxLife <= 80 else { return nil }
        return WindWakerState(sword: status[0x0E], shield: status[0x0F],
                              assigned: Array(status[0x09...0x0B]), items: items)
    }
}
