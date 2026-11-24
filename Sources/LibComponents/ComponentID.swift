public import LibTerminal

/// The identity a component, such as a ``List``, tags its rows with, so two components on screen
/// don't claim each other's mouse events.
///
/// Each new component gets a unique one; copies share it. Pass your own, such as an enum case,
/// when a component is recreated and should keep its identity.
public struct ComponentID: Hashable, Sendable, CustomStringConvertible {
    let region: RegionID

    public init(_ id: some Hashable & Sendable) {
        region = RegionID(id)
    }

    /// A new identity, unequal to every other.
    static func unique() -> ComponentID {
        ComponentID(Token())
    }

    public var description: String { region.description }

    /// Equal only to itself.
    private final class Token: Hashable, Sendable {
        static func == (lhs: Token, rhs: Token) -> Bool { lhs === rhs }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
    }
}

/// The tag of one row of a component.
struct ComponentRow: Hashable, Sendable {
    let component: ComponentID
    let index: Int
}

extension MouseEvent {
    /// The index of the row of `component` under the pointer, if any.
    func row(of component: ComponentID) -> Int? {
        regions.lazy.compactMap { $0.value as? ComponentRow }.first { $0.component == component }?.index
    }
}

func rowRegions(_ component: ComponentID, _ indices: some Sequence<Int>) -> [RegionID] {
    indices.map { RegionID(ComponentRow(component: component, index: $0)) }
}
