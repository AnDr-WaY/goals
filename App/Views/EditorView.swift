import SwiftUI

/// Editor window content (UX spec section 4): toolbar add button, active list,
/// collapsed completed disclosure, empty state, focus management for new rows.
struct EditorView: View {
    /// Editor state.
    let model: EditorModel

    @FocusState private var focusedRow: UUID?

    var body: some View {
        content
            .task { model.loadIfNeeded() }
            .onChange(of: focusedRow) { _, newValue in
                model.setEditingRowID(newValue)
            }
            .onChange(of: model.pendingFocusID) { _, _ in
                applyPendingFocus()
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        _ = model.addRow()
                    } label: {
                        Label("editor.add", systemImage: "plus")
                    }
                    .keyboardShortcut("n", modifiers: .command)
                }
            }
    }

    /// List or empty state. The empty state shows only when there are no rows at all
    /// (no active, no completed, no drafts); completed-only shows just the disclosure.
    @ViewBuilder
    private var content: some View {
        if model.rows.isEmpty {
            VStack(spacing: 6) {
                Text("editor.empty.title")
                    .font(.headline)
                Text("editor.empty.hint")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(model.activeRows) { row in
                    GoalRowView(row: row, model: model, focusedRow: $focusedRow)
                        .listRowSeparator(.hidden)
                }
                if !model.completedRows.isEmpty {
                    DisclosureGroup(isExpanded: Binding(get: { model.showCompleted }, set: { model.showCompleted = $0 })) {
                        ForEach(model.completedRows) { row in
                            GoalRowView(row: row, model: model, focusedRow: $focusedRow)
                                .listRowSeparator(.hidden)
                        }
                    } label: {
                        Text("editor.section.done \(model.completedRows.count)")
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    /// Moves focus to the row requested by addRow/goals://add on the next main-actor turn,
    /// so the field exists in the hierarchy and the caret lands in the new empty field.
    private func applyPendingFocus() {
        guard let id = model.consumeFocusRequest() else { return }
        Task { @MainActor in
            await Task.yield()
            focusedRow = id
        }
    }
}