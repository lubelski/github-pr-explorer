import AppKit
import GitHubPRExplorerCore
import SwiftUI
import UniformTypeIdentifiers

/// What the list draws around a row for Starred on Top and for dragging title rows: the faint
/// line between the starred rows and the rest, and the line where a dragged row would land.
/// The ordering itself is `ListTree` and `ListOrdering` in the core library; this only draws.
struct ListRowOrderMarks: ViewModifier {
    @Bindable var model: AppModel
    let row: ListRow
    /// Where the landing line is, worked out once for the whole list.
    let landing: (row: ListSelection, below: Bool)?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if row.startsAfterStarred {
                    StarredBandLine(depth: row.depth)
                        .offset(y: -1)
                }
            }
            .overlay(alignment: landing?.below == true ? .bottom : .top) {
                if let landing, landing.row == row.id, let depth = model.listDrag.flatMap({ model.listTree.group(id: $0.groupID)?.depth }) {
                    ListLandingLine(depth: depth)
                        .offset(y: landing.below ? 2 : -2)
                }
            }
    }
}

/// The faint line between starred rows and the rest, from the row's own level to the edge.
struct StarredBandLine: View {
    let depth: Int

    var body: some View {
        Rectangle()
            .fill(Style.treeGuide)
            .frame(height: 1)
            .padding(.leading, CGFloat(depth) * ListTreeMetrics.indentStep + ListTreeMetrics.triangleWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Where a dragged title row would land: an accent line with a ring at its leading end, at the
/// dragged row's level, as Finder draws it.
struct ListLandingLine: View {
    let depth: Int

    var body: some View {
        HStack(spacing: 0) {
            Circle()
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .frame(width: 7, height: 7)
            Rectangle()
                .fill(Color.accentColor)
                .frame(height: 2)
        }
        .frame(height: 7)
        .padding(.leading, CGFloat(depth) * ListTreeMetrics.indentStep + ListTreeMetrics.triangleWidth - 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A title row that can be dragged among its siblings and takes their drops. The dragged row
/// draws lifted while the pointer is over the list. A drop writes the new order to the chosen
/// filter at once.
struct ListGroupDragging: ViewModifier {
    @Bindable var model: AppModel
    let group: ListGroup
    @State private var height: CGFloat = 0

    private var isDragged: Bool {
        model.listDrag.map { $0.groupID == group.id && $0.isActive } ?? false
    }

    func body(content: Content) -> some View {
        if model.canReorderGroups {
            content
                .modifier(LiftedRow(isLifted: isDragged))
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                .onDrag {
                    model.listDrag = ListGroupDrag(groupID: group.id)
                    return NSItemProvider(object: group.id as NSString)
                } preview: {
                    ListGroupDragPreview(name: group.title, count: group.count)
                }
                .onDrop(of: [.plainText], delegate: ListGroupDropDelegate(model: model, target: group, height: height))
        } else {
            content
        }
    }
}

/// The dragged row in place: a raised card with a shadow.
struct LiftedRow: ViewModifier {
    let isLifted: Bool

    func body(content: Content) -> some View {
        content
            .background {
                if isLifted {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Style.surface)
                        .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                        .padding(.horizontal, -6)
                }
            }
            .scaleEffect(isLifted ? 1.02 : 1, anchor: .leading)
            .zIndex(isLifted ? 1 : 0)
    }
}

/// What follows the pointer during a drag: the row's name and count on a lifted card.
struct ListGroupDragPreview: View {
    let name: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Style.surface).shadow(color: .black.opacity(0.25), radius: 6, y: 3))
    }
}

/// Takes drops on a title row from a sibling being dragged. The top half lands before the
/// row, the bottom half after it. A drop the tree does not allow, such as across the line
/// between starred rows and the rest, is refused and shows no landing line.
struct ListGroupDropDelegate: DropDelegate {
    let model: AppModel
    let target: ListGroup
    let height: CGFloat

    /// Where the drop would land among the target's siblings, or nil when it cannot.
    private func destination(_ info: DropInfo) -> Int? {
        guard let drag = model.listDrag else { return nil }
        let siblings = model.listTree.siblings(of: target.id)
        guard siblings.contains(where: { $0.id == drag.groupID }),
              let index = siblings.firstIndex(where: { $0.id == target.id }) else { return nil }
        let destination = info.location.y > max(height, 1) / 2 ? index + 1 : index
        return model.listTree.canMove(drag.groupID, to: destination) ? destination : nil
    }

    func validateDrop(info: DropInfo) -> Bool {
        model.listDrag != nil
    }

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: model.listDrag?.destination == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        guard var drag = model.listDrag, drag.targetID == target.id else { return }
        drag.destination = nil
        drag.targetID = nil
        drag.isActive = false
        model.listDrag = drag
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let drag = model.listDrag, let destination = destination(info) else {
            model.listDrag = nil
            return false
        }
        model.listDrag = nil
        return withAnimation(.snappy(duration: 0.2)) { model.moveGroup(drag.groupID, to: destination) }
    }

    private func update(_ info: DropInfo) {
        guard var drag = model.listDrag else { return }
        let destination = destination(info)
        let changed = ListGroupDrag(groupID: drag.groupID, destination: destination,
                                    targetID: target.id, isActive: true)
        if changed != drag {
            drag = changed
            model.listDrag = drag
        }
    }
}
