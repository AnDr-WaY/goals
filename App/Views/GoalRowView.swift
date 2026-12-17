import SwiftUI
import GoalsCore

/// One editor line (UX spec section 4.3-4.4): circular done toggle, growing text field,
/// compact date picker with clear button, hover-only delete (space always reserved).
struct GoalRowView: View {
    /// Draft row being edited.
    let row: EditorModel.Row
    /// Editor model (edits go through its methods).
    let model: EditorModel
    /// Shared focus state (equals row.id while this field is focused).
    let focusedRow: FocusState<UUID?>.Binding

    @State private var isHovered = false

    /// True while this row's text field has focus.
    private var isFocused: Bool {
        focusedRow.wrappedValue == row.id
    }

    /// Current binding for the text field (writes go to the model).
    private var textBinding: Binding<String> {
        Binding(get: { row.text }, set: { model.setText($0, for: row.id) })
    }

    /// Row background tint: accent while focused, faint primary on hover, clear otherwise.
    private var rowBackground: Color {
        if isFocused { return Color.accentColor.opacity(0.07) }
        if isHovered { return Color.primary.opacity(0.04) }
        return .clear
    }

    /// Toggle accessibility label depends on state (localized literals, spec section 5.2).
    private var toggleAccessibilityLabel: String {
        row.isDone ? String(localized: "row.undone.toggle") : String(localized: "row.done.toggle")
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.toggleDone(id: row.id)
            } label: {
                Image(systemName: row.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(row.isDone ? Color.accentColor : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(toggleAccessibilityLabel)
            .help(toggleAccessibilityLabel)

            TextField("editor.row.placeholder", text: textBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...3)
                .focused(focusedRow, equals: row.id)
                .foregroundStyle(row.isDone ? Color.secondary : Color.primary)
                .strikethrough(row.isDone)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isFocused ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: isFocused ? 1.5 : 1)
                }
                .onKeyPress { press in
                    handleKey(press)
                }

            dateControl

            if row.dueDate != nil {
                Button {
                    model.setDate(nil, for: row.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("date.clear"))
                .help(Text("date.clear"))
            }

            // Delete button: hover-only visibility, but its space is always reserved
            // so rows never jump when the pointer enters/leaves. A trash glyph, not the
            // xmark of the date-clear button right next to it (spec 4.3: trash/xmark).
            Button {
                model.deleteRow(id: row.id)
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 22, height: 22)
            .opacity(isHovered ? 1 : 0)
            .accessibilityLabel(Text("action.delete"))
            .help(Text("action.delete"))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(rowBackground)
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                model.setEditingRowID(row.id)
            } else {
                if model.editingRowID == row.id { model.setEditingRowID(nil) }
                model.removeIfEmpty(id: row.id)
                model.commitNow()
            }
        }
    }

    /// Date control: compact picker when a date is set; a "no date" placeholder button
    /// when nil (an optional-binding DatePicker is unavailable at the macOS 14 target,
    /// verified by the compiler). Tapping the placeholder sets today so the real
    /// picker appears and can be adjusted or cleared; nil never renders as today.
    @ViewBuilder
    private var dateControl: some View {
        if let dueDate = row.dueDate {
            DatePicker(
                "",
                selection: Binding<Date>(
                    get: { dueDate },
                    set: { model.setDate($0, for: row.id) }
                ),
                displayedComponents: [.date]
            )
            .datePickerStyle(.compact)
            .labelsHidden()
            .accessibilityLabel(Text("date.label"))
            .fixedSize(horizontal: true, vertical: false)
        } else {
            Button {
                model.setDate(Calendar.current.startOfDay(for: Date()), for: row.id)
            } label: {
                Label("date.none", systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("date.label"))
            .accessibilityValue(Text("date.none"))
            .help(Text("date.label"))
        }
    }
    /// Keyboard flow on the focused text field (spec section 4.4).
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard isFocused else { return .ignored }
        switch press.key {
        case KeyEquivalent.return:
            model.commitNow()
            _ = model.addRow(after: row.id)
            return .handled
        case KeyEquivalent.escape:
            if row.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && row.dueDate == nil {
                model.removeIfEmpty(id: row.id)
            } else {
                model.commitNow()
            }
            focusedRow.wrappedValue = nil
            return .handled
        case KeyEquivalent.delete:
            // Backspace on an empty, undated field deletes the row (spec 4.4).
            if row.text.isEmpty && row.dueDate == nil {
                model.deleteRow(id: row.id)
                return .handled
            }
            return .ignored
        default:
            return .ignored
        }
    }
}