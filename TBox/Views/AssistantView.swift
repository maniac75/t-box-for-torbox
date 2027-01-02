import SwiftUI

/// Chat con el asistente de TorBox (rutas assistant/, TorBox v9.4). El asistente es de TorBox: revisa la cuenta
/// y hace cambios en ella. T-Box solo muestra la conversación; TorBox la guarda 30 días.
struct AssistantView: View {
    @EnvironmentObject private var state: AppState
    /// Conversación en curso: se retoma al volver a abrir la app.
    @AppStorage(AssistantView.sessionKey) private var sessionId = ""
    @State private var messages: [AssistantMessage] = []
    @State private var draft = ""
    @State private var streaming = false
    @State private var toolNote: String?
    @State private var failure: String?
    @State private var lastPrompt: String?
    @State private var usage: AssistantUsage?
    @State private var unavailable: String?
    @State private var inSupport = false
    @State private var showHistory = false
    @State private var sendTask: Task<Void, Never>?
    @State private var restored = false
    /// No se pudo traer la conversación en curso: sigue guardada y se puede reintentar.
    @State private var restoreFailed = false
    /// La cuenta de lo que se ve: al cambiarla se parte de cero.
    @State private var shownFor: String?
    @FocusState private var focused: Bool

    static let sessionKey = "assistant.session"

    private var suggestions: [String] {
        [L("¿Qué descargas tengo en curso?"),
         L("¿Cuánto espacio estoy usando?"),
         L("¿Hay algún problema con mis descargas?")]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if messages.isEmpty && !streaming { intro }
                        ForEach(messages) { bubble($0).id($0.id) }
                        if streaming { working.id("working") }
                        if inSupport { supportNote }
                        if let failure { failureRow(failure) }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: streaming) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Asistente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                        .accessibilityLabel(Text("Conversaciones"))
                        .disabled(streaming)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { newConversation() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel(Text("Nueva conversación"))
                        .disabled(streaming || (messages.isEmpty && sessionId.isEmpty))
                }
            }
            .sheet(isPresented: $showHistory) {
                AssistantHistoryView(current: sessionId,
                                     onOpen: { id in Task { await open(id) } },
                                     onDeleted: { id in
                                         if id == nil || id == sessionId { newConversation() }
                                     })
            }
            .task(id: state.apiKey) {
                if let shownFor, shownFor != state.apiKey { forgetAccount() }
                shownFor = state.apiKey
                #if DEBUG
                if Demo.isOn {
                    if Demo.screen == "assistant" { messages = Demo.assistantMessages }
                    usage = Demo.assistantUsage
                    return
                }
                #endif
                await restore()
                await loadUsage()
            }
        }
    }

    // MARK: Partes

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles").font(.system(size: 40)).foregroundStyle(Brand.accent)
                .padding(.top, 24)
            Text("Pregúntale a TorBox").font(.title2.bold())
            Text("El asistente de TorBox revisa tu cuenta y hace cambios por ti: agregar, ordenar, etiquetar o borrar descargas. Solo responde sobre TorBox.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let unavailable {
                Label(unavailable, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
            } else {
                VStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { s in
                        Button { send(s) } label: {
                            Text(verbatim: s).font(.subheadline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            }
            Text("Lo que escribes va a TorBox, que lo responde con IA. T-Box no guarda tus conversaciones; TorBox las guarda 30 días.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
    }

    private func bubble(_ m: AssistantMessage) -> some View {
        let mine = m.role == .user
        return HStack {
            if mine { Spacer(minLength: 40) }
            Text(Self.markdown(m.text))
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? Brand.accent.opacity(0.2) : Color(.secondarySystemBackground),
                            in: RoundedRectangle(cornerRadius: 18))
            if !mine { Spacer(minLength: 40) }
        }
    }

    private var working: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(verbatim: toolNote ?? L("Escribiendo…")).font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var supportNote: some View {
        Label("La conversación pasó al equipo de soporte de TorBox. La respuesta llega en torbox.app.",
              systemImage: "person.crop.circle.badge.questionmark")
            .font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func failureRow(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
            if lastPrompt != nil && !streaming {
                Button("Reintentar") { retry() }.font(.footnote.weight(.semibold))
            } else if restoreFailed && !streaming {
                Button("Reintentar") { Task { await restore() } }.font(.footnote.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Escribe a TorBox…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                if streaming {
                    Button { sendTask?.cancel() } label: {
                        Image(systemName: "stop.circle.fill").font(.system(size: 30))
                    }
                    .accessibilityLabel(Text("Detener"))
                } else {
                    Button { send(draft) } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(Text("Enviar"))
                }
            }
            if let usage { usageLine(usage) }
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }

    private func usageLine(_ u: AssistantUsage) -> some View {
        HStack(spacing: 8) {
            ProgressView(value: u.used).frame(width: 60)
                .tint(u.used > 0.85 ? .orange : Brand.accent)
            Text(Self.usageText(u)).font(.caption2).foregroundStyle(.secondary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Acciones

    @MainActor private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !streaming else { return }
        draft = ""
        messages.append(AssistantMessage(role: .user, text: text))
        lastPrompt = text
        start(text)
    }

    @MainActor private func retry() {
        guard let text = lastPrompt, !streaming else { return }
        start(text)
    }

    @MainActor private func start(_ text: String) {
        failure = nil
        restoreFailed = false
        toolNote = nil
        streaming = true
        sendTask = Task { await run(text) }
    }

    @MainActor private func run(_ text: String) async {
        // Si se cambia de cuenta a mitad de la respuesta, lo que falte por llegar se descarta.
        let owner = state.apiKey
        defer { if state.apiKey == owner { streaming = false; toolNote = nil; sendTask = nil } }
        var reply: Int?
        var changedAccount = false
        do {
            let (newId, events) = try await state.api.assistantChat(text, sessionId: sessionId.isEmpty ? nil : sessionId)
            guard state.apiKey == owner else { return }
            if let newId, !newId.isEmpty { sessionId = newId }
            for try await event in events {
                guard state.apiKey == owner else { return }
                switch event {
                case .text(let piece):
                    if reply == nil {
                        messages.append(AssistantMessage(role: .assistant, text: ""))
                        reply = messages.count - 1
                    }
                    if let i = reply, messages.indices.contains(i) { messages[i].text += piece }
                    toolNote = nil
                case .tool(let name):
                    toolNote = Self.toolText(name)
                    if !name.hasPrefix("get_") && !name.hasPrefix("search") { changedAccount = true }
                case .support:
                    inSupport = true
                case .usage(let u):
                    usage = u
                case .failure(let message):
                    failure = message
                case .done:
                    break
                }
            }
            guard state.apiKey == owner else { return }
            if reply == nil && failure == nil && !inSupport {
                failure = L("El asistente no respondió. Intenta de nuevo.")
            }
            if failure == nil { lastPrompt = nil }
        } catch {
            guard state.apiKey == owner else { return }
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
        // Si el asistente cambió algo en la cuenta, la biblioteca lo muestra al tiro.
        if changedAccount { await state.refresh() }
        if usage == nil || changedAccount { await loadUsage() }
    }

    @MainActor private func newConversation() {
        sendTask?.cancel()
        sessionId = ""
        messages = []
        failure = nil
        lastPrompt = nil
        inSupport = false
        restoreFailed = false
    }

    /// Nada de la cuenta anterior queda a la vista de la nueva.
    @MainActor private func forgetAccount() {
        newConversation()
        streaming = false
        toolNote = nil
        draft = ""
        usage = nil
        unavailable = nil
        restored = false
        showHistory = false
    }

    @MainActor private func open(_ id: String) async {
        guard !streaming else { return }
        let owner = state.apiKey
        do {
            let found = try await state.api.assistantConversationIfExists(id)
            guard state.apiKey == owner else { return }
            guard let thread = found else {
                failure = L("TorBox ya no tiene esa conversación.")
                return
            }
            restoreFailed = false
            sessionId = id
            messages = thread.messages
            inSupport = thread.inSupport
            failure = nil
            lastPrompt = nil
        } catch {
            guard state.apiKey == owner else { return }
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
    }

    /// Al abrir la pestaña por primera vez, retoma la última conversación si TorBox todavía la tiene.
    @MainActor private func restore() async {
        guard !restored else { return }
        restored = true
        guard !sessionId.isEmpty, messages.isEmpty else { return }
        let id = sessionId, owner = state.apiKey
        do {
            let thread = try await state.api.assistantConversationIfExists(id)
            // Mientras llegaba, pudo escribir algo, abrir otra o cambiar de cuenta.
            guard state.apiKey == owner, sessionId == id, messages.isEmpty else { return }
            if restoreFailed { restoreFailed = false; failure = nil }
            if let thread {
                messages = thread.messages
                inSupport = thread.inSupport
            } else {
                sessionId = ""
            }
        } catch {
            guard state.apiKey == owner, sessionId == id, messages.isEmpty else { return }
            // Sin red la conversación puede seguir en TorBox: no se olvida y se vuelve a pedir.
            restored = false
            guard !TorBoxAPI.isCancellation(error) else { return }
            restoreFailed = true
            failure = String(format: L("No se pudo recuperar tu conversación: %@"), error.localizedDescription)
        }
    }

    @MainActor private func loadUsage() async {
        let owner = state.apiKey
        do {
            let fresh = try await state.api.assistantUsage()
            guard state.apiKey == owner else { return }
            usage = fresh
            unavailable = nil
        } catch {
            guard state.apiKey == owner else { return }
            if !TorBoxAPI.isCancellation(error) && !TorBoxAPI.isTransient(error) {
                unavailable = error.localizedDescription
            }
        }
    }

    // MARK: Textos

    static func markdown(_ s: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
    }

    /// Qué está haciendo el asistente, a partir del nombre de la herramienta que usa.
    static func toolText(_ name: String) -> String {
        let n = name.lowercased()
        if n.hasPrefix("get_") || n.hasPrefix("search") { return L("Revisando tu cuenta…") }
        if n.contains("create") || n.hasPrefix("add_") { return L("Agregando…") }
        if n.contains("control") || n.hasPrefix("edit_") || n.contains("delete") { return L("Haciendo cambios en tu cuenta…") }
        return L("Trabajando…")
    }

    static func usageText(_ u: AssistantUsage) -> String {
        let pct = Int((u.used * 100).rounded())
        guard let resets = u.resetsAt else { return String(format: L("Uso de hoy: %d %%"), pct) }
        let time = resets.formatted(date: .omitted, time: .shortened)
        return String(format: L("Uso de hoy: %d %% · se renueva a las %@"), pct, time)
    }
}

/// Conversaciones guardadas en TorBox: abrir una, o borrar una o todas.
struct AssistantHistoryView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let current: String
    let onOpen: (String) -> Void
    /// Avisa qué se borró: un id, o nil si se borraron todas.
    let onDeleted: (String?) -> Void

    @State private var conversations: [AssistantConversation] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var confirmAll = false

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
                }
                if !conversations.isEmpty {
                    Section {
                        ForEach(conversations) { c in
                            Button { onOpen(c.id); dismiss() } label: { row(c) }
                                .foregroundStyle(.primary)
                                .swipeActions {
                                    Button { Task { await delete(c.id) } } label: { Label("Borrar", systemImage: "trash") }
                                        .tint(.red)
                                }
                        }
                    } footer: {
                        Text("TorBox guarda cada conversación 30 días desde el último mensaje.")
                    }
                }
            }
            .overlay {
                if loading && conversations.isEmpty {
                    ProgressView()
                } else if conversations.isEmpty && failure == nil {
                    ContentUnavailableView(L("Sin conversaciones"), systemImage: "bubble.left.and.bubble.right")
                }
            }
            .navigationTitle("Conversaciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Borrar todas") { confirmAll = true }
                        .disabled(conversations.isEmpty)
                }
            }
            .confirmationDialog("¿Borrar todas las conversaciones?", isPresented: $confirmAll, titleVisibility: .visible) {
                Button("Borrar todas", role: .destructive) { Task { await deleteAll() } }
            } message: {
                Text("Se borran en TorBox y no se pueden recuperar. El uso de hoy no se devuelve.")
            }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func row(_ c: AssistantConversation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: c.title.isEmpty ? L("Sin título") : c.title).lineLimit(2)
                if c.id == current { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
            }
            HStack(spacing: 6) {
                if let d = c.updatedAt { Text(d, format: .relative(presentation: .named)) }
                Text(verbatim: String(format: L("%d mensajes"), c.messageCount))
                if c.supportState != nil { Label("Soporte", systemImage: "person.crop.circle.badge.questionmark") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func load() async {
        do {
            conversations = try await state.api.assistantConversations()
            failure = nil
        } catch {
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
        loading = false
    }

    @MainActor private func delete(_ id: String) async {
        do {
            try await state.api.deleteAssistantConversation(id)
            conversations.removeAll { $0.id == id }
            onDeleted(id)
        } catch {
            failure = error.localizedDescription
        }
    }

    @MainActor private func deleteAll() async {
        do {
            try await state.api.deleteAllAssistantConversations()
            conversations = []
            onDeleted(nil)
        } catch {
            failure = error.localizedDescription
        }
    }
}
