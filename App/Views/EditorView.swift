import SwiftUI

/// Editor window content (UX spec section 4): toolbar add button, active list,
/// collapsed completed disclosure, empty state, focus management for new rows,
/// and a non-modal notice when the goals file could not be read.
struct EditorView: View {
    /// Editor state.
    let model: EditorModel

    @FocusState private var focusedRow: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if case .corrupt? = model.storeNotice {
                corruptStoreBanner
                Divider()
            }
            content
        }
        .task { model.loadIfNeeded() }
        // A focus request issued before this view existed (goals://add while the
        // window was closed) is already set on appear; onChange alone never sees it.
        .onAppear { applyPendingFocus() }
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
                        Text(completedSectionTitle)
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    /// «Выполненные · N» (spec 5.2). The catalog value carries the %lld itself, so the
    /// dotted key is resolved as-is and formatted: Text("editor.section.done \(n)") would
    /// look the format string up under "editor.section.done %lld", which is not a
    /// catalog key, and render that raw key in the window.
    private var completedSectionTitle: String {
        String(format: String(localized: "editor.section.done"), locale: .current, arguments: [model.completedRows.count])
    }

    /// Non-modal notice: the goals file was undecodable, so the list starts empty;
    /// GoalsCore keeps a copy of the damaged file before the next write. Editing stays
    /// available (system colours only, no custom background, spec 1.3).
    private var corruptStoreBanner: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(Color.secondary)
            Text("editor.store.corrupt")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                model.dismissStoreNotice()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("action.dismiss"))
            .help(Text("action.dismiss"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
