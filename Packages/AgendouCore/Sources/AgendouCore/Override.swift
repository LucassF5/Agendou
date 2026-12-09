import Foundation

/// Something marked by hand: an extra shift, or the cancellation of a generated one.
public struct Override: Hashable, Sendable, Identifiable {
    public enum Kind: Int, Hashable, Sendable {
        case extra = 0
        case cancellation = 1
    }

    public var id: UUID
    public var categoryID: UUID
    public var kind: Kind
    public var startsAt: Int64
    public var endsAt: Int64

    public init(id: UUID, categoryID: UUID, kind: Kind, startsAt: Int64, endsAt: Int64) {
        self.id = id
        self.categoryID = categoryID
        self.kind = kind
        self.startsAt = startsAt
        self.endsAt = endsAt
    }

    /// The id of the extra that replaces the shift cancelled by `cancellationID` ("Editar horário"). The
    /// stored data has no link between the two halves of an adjustment, so the extra's id is derived from
    /// the cancellation's: the pair is found again wherever the extra moves. A random id matches it by
    /// chance with probability 2⁻¹²².
    public static func adjustmentExtraID(for cancellationID: UUID) -> UUID {
        var bytes = cancellationID.uuid
        // The last byte carries no version or variant bits.
        bytes.15 ^= 0xA5
        return UUID(uuid: bytes)
    }
}
