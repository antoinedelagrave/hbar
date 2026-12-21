import SwiftUI

/// A font chooser you type into: the button opens a search field over a filtered list.
/// ↑↓ move, Return picks, Esc (or the button again) closes. "" = "From the preamble".
struct FontPicker: View {
    let title: String
    let choices: [String]
    /// Offer the query itself when nothing matches it exactly (text fonts; math fonts must be known).
    var allowTyped = false
    @Binding var open: String?
    let id: String
    let choose: (String) -> Void

    @ViewState private var query = ""
    @ViewState private var highlighted = 0
    @FocusState private var focused: Bool

    private static let preamble = "From the preamble"

    /// Case, spaces and hyphens ignored ("stixtwo" finds "STIX Two Text"). Ranked: names that
    /// start with the query, then contain it, then contain its letters in order, tightest
    /// first ("libser" finds Libertinus Serif before Libertinus Keyboard).
    var matches: [String] {
        let key = { (s: String) in s.lowercased().filter { $0 != " " && $0 != "-" } }
        let q = key(query)
        guard !q.isEmpty else { return [Self.preamble] + choices }
        /// Length of the stretch the query's letters span, greedily, or nil.
        func span(_ s: String) -> Int? {
            var rest = q[...], first: Int?
            for (i, c) in s.enumerated() where c == rest.first {
                first = first ?? i
                rest = rest.dropFirst()
                if rest.isEmpty { return i - first! + 1 }
            }
            return nil
        }
        var prefix: [String] = [], contains: [String] = [], scattered: [(String, Int)] = []
        for name in choices {
            let k = key(name)
            if k.hasPrefix(q) { prefix.append(name) } else if k.contains(q) { contains.append(name) } else if let n = span(k) { scattered.append((name, n)) }
        }
        let ordered = scattered.sorted { ($0.1, $0.0.count) < ($1.1, $1.0.count) }.map(\.0)
        // the system lists no font catalog in full (Times, Iowan Old Style resolve but are not
        // enumerated), so a typed name is a last resort; TeX reports it if it is not a font
        let typed = query.trimmingCharacters(in: .whitespaces)
        let exact = choices.contains { $0.caseInsensitiveCompare(typed) == .orderedSame }
        return prefix + contains + ordered + (allowTyped && !exact ? [typed] : [])
    }

    private func display(_ name: String) -> String {
        name == Self.preamble || choices.contains(name) ? name : "Use \"\(name)\", as typed"
    }

    var body: some View {
        // unrolls from the top on the window's curve (SettingsView animates `open`)
        if open == id { search.transition(.modifier(active: Unroll(shown: 0), identity: Unroll(shown: 1))) } else {
            Button { query = ""; highlighted = 0; open = id } label: {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "magnifyingglass").imageScale(.small).foregroundStyle(Theme.textMuted)
                }
            }
            .buttonStyle(Chip(selected: true))
        }
    }

    private var search: some View {
        let list = matches
        return VStack(alignment: .leading, spacing: 4) {
            TextField("Type to search \(choices.count) fonts", text: $query)
                .modifier(Input())
                .focused($focused)
                // onAppear is too early: the field is not in the window yet, focus stayed elsewhere
                .task { try? await Task.sleep(for: .milliseconds(50)); focused = true }
                .onChange(of: query) { highlighted = 0 }
                .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(list.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                .onKeyPress(.escape) { open = nil; return .handled }
                .onSubmit { if list.indices.contains(highlighted) { pick(list[highlighted]) } }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element) { i, name in
                            Text(display(name))
                                .foregroundStyle(name == Self.preamble || !choices.contains(name) ? Theme.textMuted : Theme.text)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                // the keyboard's highlight stays where ↑↓ left it
                                .hoverFill(radius: 0)
                                .background(i == highlighted ? Theme.selection : .clear)
                                .contentShape(Rectangle())
                                .onTapGesture { pick(name) }
                                .id(name)
                        }
                    }
                }
                .onChange(of: highlighted) { if list.indices.contains(highlighted) { proxy.scrollTo(list[highlighted]) } }
            }
            .frame(height: 160)
            .cardBackground(radius: 5)
            if list.isEmpty {
                Text("No font matches \"\(query)\".").font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func pick(_ name: String) {
        choose(name == Self.preamble ? "" : name)
        open = nil
    }
}
