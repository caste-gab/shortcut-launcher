import SwiftUI

/// A shortcut that the user drags to another place of the list. The others move to leave it room.
struct ShortcutDrag: Equatable {
    /// From a row to the next one.
    static let step = CapsuleStyle.rowHeight + CapsuleStyle.spacing

    let id: UUID
    /// The place where it is in the list.
    let start: Int
    let count: Int
    /// How far it is from there on the screen.
    private(set) var distance: CGFloat = 0

    init(id: UUID, start: Int, count: Int) {
        self.id = id
        self.start = start
        self.count = count
    }

    /// The place where it would go now.
    var target: Int { min(max(start + Int((distance / Self.step).rounded()), 0), count - 1) }

    mutating func move(by length: CGFloat) { move(to: distance + length) }

    /// It never leaves the list.
    mutating func move(to distance: CGFloat) {
        self.distance = min(max(distance, -CGFloat(start) * Self.step), CGFloat(count - 1 - start) * Self.step)
    }

    /// How far a row is drawn from its place.
    func offset(of index: Int) -> CGFloat {
        if index == start { return distance }
        if start < index, index <= target { return -Self.step }
        if target <= index, index < start { return Self.step }
        return 0
    }

    /// The same picture, once the list has the new order.
    func dropped() -> ShortcutDrag {
        var dropped = ShortcutDrag(id: id, start: target, count: count)
        dropped.distance = distance - CGFloat(target - start) * Self.step
        return dropped
    }
}

/// The shortcut that is dragged now, and the list that scrolls under it.
@MainActor
final class ShortcutDragState: ObservableObject {
    /// The coordinates of the part of the list in sight.
    nonisolated static let space = "shortcuts"
    /// Near the ends of that part the list scrolls, a row at a time.
    private static let edge: CGFloat = 36
    private static let pause = Duration.milliseconds(180)

    @Published private(set) var drag: ShortcutDrag?
    /// False while the shortcut goes to its place by itself.
    @Published private(set) var isHeld = false
    /// How tall the part in sight is, and where the list starts in it: before it, when the user has scrolled.
    var height: CGFloat = 0
    var top: CGFloat = 0 {
        // The pointer does not move with the list.
        didSet { if isHeld, top != oldValue { follow() } }
    }

    private var pointer: CGFloat = 0
    /// Where the pointer took the shortcut, on the screen and in the list.
    private var start: CGFloat = 0
    private var place: CGFloat = 0
    private var scrolling: Task<Void, Never>?

    deinit { scrolling?.cancel() }

    func hold(at index: Int, of ids: [UUID], from start: CGFloat, to pointer: CGFloat, scrollTo: @escaping (UUID) -> Void) {
        self.pointer = pointer
        if !isHeld {
            drag = ShortcutDrag(id: ids[index], start: index, count: ids.count)
            isHeld = true
            self.start = start
            place = start - top
            scrolling = Task { [weak self] in
                while !Task.isCancelled, let self, isHeld {
                    if let row = hiddenRow, ids.indices.contains(row) { scrollTo(ids[row]) }
                    try? await Task.sleep(for: Self.pause)
                }
            }
        }
        follow()
    }

    private func follow() {
        guard var next = drag else { return }
        let target = next.target
        next.move(to: pointer - top - place)
        withAnimation(Motion.isOn && next.target != target ? .easeOut(duration: 0.16) : nil) { drag = next }
    }

    /// The next row to show, when the pointer goes towards the end where it is. Nil in the middle of the list.
    var hiddenRow: Int? {
        if pointer > max(start, height - Self.edge) {
            return Int(((height - top - CapsuleStyle.rowHeight) / ShortcutDrag.step).rounded(.down)) + 1
        }
        if pointer < min(start, Self.edge) { return Int((-top / ShortcutDrag.step).rounded(.up)) - 1 }
        return nil
    }

    /// Something took the pointer away before the user let go: everything goes back.
    func cancel() {
        guard isHeld else { return }
        scrolling?.cancel()
        withAnimation(Motion.isOn ? .easeOut(duration: 0.16) : nil) {
            drag?.move(to: 0)
            isHeld = false
        }
    }

    /// The list and the picture change together, so nothing moves on the screen. Then the shortcut goes to its place.
    func drop(_ move: (UUID, Int) -> Void) {
        guard isHeld, let held = drag else { return }
        scrolling?.cancel()
        move(held.id, held.target)
        drag = held.dropped()
        withAnimation(Motion.isOn ? .easeOut(duration: 0.16) : nil) {
            drag?.move(to: 0)
            isHeld = false
        }
    }
}

/// Lets the user drag a row of the list to another place, unless the order cannot change now.
struct DraggableRow: ViewModifier {
    @ObservedObject var state: ShortcutDragState
    let ids: [UUID]
    let index: Int
    let isEnabled: Bool
    let scrollTo: (UUID) -> Void
    let move: (UUID, Int) -> Void
    /// Becomes false by itself, also when the gesture does not end as it should.
    @GestureState private var isPressed = false

    private var isHeld: Bool { state.isHeld && state.drag?.id == ids[index] }

    func body(content: Content) -> some View {
        content
            .background {
                // What is under it must not be read through it.
                if isHeld { Capsule().fill(Color(white: 0.17)).shadow(color: .black.opacity(0.4), radius: 8, y: 3) }
            }
            .scaleEffect(isHeld && Motion.isOn ? 1.02 : 1)
            .offset(y: state.drag?.offset(of: index) ?? 0)
            .zIndex(state.drag?.id == ids[index] ? 1 : 0)
            // Before the buttons of the row: a click is still theirs, because it does not move.
            .highPriorityGesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named(ShortcutDragState.space))
                    .updating($isPressed) { _, isPressed, _ in isPressed = true }
                    .onChanged { state.hold(at: index, of: ids, from: $0.startLocation.y, to: $0.location.y, scrollTo: scrollTo) }
                    .onEnded { _ in state.drop(move) },
                including: isEnabled ? .all : .subviews
            )
            .onChange(of: isPressed) { _, isPressed in if !isPressed { state.cancel() } }
    }
}
