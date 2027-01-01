//
//  GroceryStore.swift
//  GrocerySync
//

import Combine
import Foundation
import Supabase

/// Every group the signed-in person belongs to, kept in step with the server.
///
/// Changes show up right away and go into a queue that is saved on the phone and sent
/// when there is a connection, so the list keeps working in a store with bad signal.
@MainActor
final class GroceryStore: ObservableObject {
    @Published private(set) var groups: [GroceryGroup] = []
    @Published private(set) var hasLoaded = false
    /// Why the list may be out of date, if it may be.
    @Published private(set) var syncProblem: String?
    /// The last delete, for as long as it can be undone.
    @Published private(set) var waitingDelete: WaitingDelete?

    let userId: UUID

    private struct SavedState: Codable {
        var serverGroups: [GroceryGroup] = []
        var pending: [PendingChange] = []
        /// Kept out of `pending`, so it doesn't hold up later changes and undoing it
        /// can't remove a change that is being sent.
        var waitingDelete: WaitingDelete?
    }

    private var state = SavedState()
    private var isDeleted = false
    private var isSyncing = false
    private var needsAnotherSync = false
    private var listeners: [UUID: Task<Void, Never>] = [:]
    private let fileURL: URL
    private let undoWindow: Duration
    private var undoTimer: Task<Void, Never>?
    /// Never contacts the server, for previews and tests.
    private let staysOffline: Bool

    init(
        userId: UUID, directory: URL = .applicationSupportDirectory,
        undoWindow: Duration = .seconds(6), staysOffline: Bool = false
    ) {
        self.userId = userId
        self.undoWindow = undoWindow
        self.staysOffline = staysOffline
        fileURL = directory.appending(path: "groceries-\(userId.uuidString).json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            state = saved
            // The app closed before this was sent. It's too late to undo now.
            queueWaitingDelete()
            hasLoaded = !saved.serverGroups.isEmpty
            refreshGroups()
        }
    }

    #if DEBUG
    /// A store with made-up groups, for previews, screenshots and tests.
    init(
        previewing groups: [GroceryGroup], as userId: UUID,
        directory: URL = .temporaryDirectory.appending(path: "preview-\(UUID().uuidString)"),
        undoWindow: Duration = .seconds(6)
    ) {
        self.userId = userId
        self.undoWindow = undoWindow
        staysOffline = true
        fileURL = directory.appending(path: "groceries-\(userId.uuidString).json")
        state.serverGroups = groups
        hasLoaded = true
        refreshGroups()
    }

    /// What is queued for the server, in order.
    var queuedActions: [PendingChange.Action] { state.pending.map(\.action) }
    #endif

    // MARK: - Changes to the list

    func addItem(named name: String, to groupId: UUID) {
        addItems(named: [name], to: groupId)
    }

    /// Adds them in this order.
    func addItems(named names: [String], to groupId: UUID) {
        let now = Date()
        let actions = names.enumerated().map { index, name in
            PendingChange.Action.add(GroceryItem(
                id: UUID(), groupId: groupId, name: name, isChecked: false, createdBy: userId,
                // The list is sorted by time, and the server is sent whole milliseconds.
                createdAt: now.addingTimeInterval(Double(index) * 0.002)
            ))
        }
        enqueue(actions, in: groupId)
    }

    func toggle(_ item: GroceryItem) {
        enqueue(.setChecked(itemId: item.id, isChecked: !item.isChecked), in: item.groupId)
    }

    /// Takes the items off the list now, but tells the server only once it's too late to
    /// undo: the server counts checked items as bought when they are deleted.
    func delete(_ items: [GroceryItem], from groupId: UUID) {
        guard let first = items.first else { return }
        // Only the latest delete can be undone.
        sendWaitingDelete()

        let isSwapped = groups.first { $0.id == groupId }?.outStatus(of: first) == .swap
        let name = isSwapped ? first.swap ?? first.name : first.name
        state.waitingDelete = WaitingDelete(
            groupId: groupId, itemIds: items.map(\.id),
            message: items.count == 1 ? "\(name) deleted" : "\(items.count) items cleared"
        )
        stateChanged()
        undoTimer = Task { [weak self, undoWindow] in
            try? await Task.sleep(for: undoWindow)
            if !Task.isCancelled { self?.sendWaitingDelete() }
        }
    }

    func undoDelete() {
        guard state.waitingDelete != nil else { return }
        undoTimer?.cancel()
        state.waitingDelete = nil
        stateChanged()
    }

    /// Stops waiting for an undo.
    func sendWaitingDelete() {
        guard queueWaitingDelete() else { return }
        stateChanged()
        Task { await sync() }
    }

    /// Returns false if there wasn't one.
    @discardableResult private func queueWaitingDelete() -> Bool {
        guard let delete = state.waitingDelete else { return false }
        undoTimer?.cancel()
        state.waitingDelete = nil
        state.pending.append(delete.change)
        return true
    }

    /// An empty note removes it.
    func setNote(_ note: String, on item: GroceryItem) {
        enqueue(.setNote(itemId: item.id, note: note.isEmpty ? nil : note), in: item.groupId)
    }

    /// The shopper says whether the store is out of something.
    func setOut(_ item: GroceryItem, _ isOut: Bool) {
        enqueue(.setOut(itemId: item.id, isOut: isOut), in: item.groupId)
    }

    /// Tells the shopper what to get instead, or to skip it this time.
    func answer(_ item: GroceryItem, swap: String?) {
        enqueue(.answerOut(itemId: item.id, swap: swap), in: item.groupId)
    }

    func forget(_ usual: Usual, in groupId: UUID) {
        // Emptying the basket teaches the server usuals, so that has to reach it first.
        queueWaitingDelete()
        enqueue(.forgetUsual(key: usual.key), in: groupId)
    }

    func startTrip(in groupId: UUID) {
        enqueue(.startTrip(userId: userId, at: Date()), in: groupId)
    }

    func ringLastCall(in groupId: UUID) {
        enqueue(.ringLastCall(at: Date()), in: groupId)
    }

    func endTrip(in groupId: UUID) {
        enqueue(.endTrip, in: groupId)
    }

    private func enqueue(_ action: PendingChange.Action, in groupId: UUID) {
        enqueue([action], in: groupId)
    }

    private func enqueue(_ actions: [PendingChange.Action], in groupId: UUID) {
        guard !actions.isEmpty else { return }
        state.pending += actions.map { PendingChange(groupId: groupId, action: $0) }
        stateChanged()
        Task { await sync() }
    }

    // MARK: - Groups (these need a connection)

    func createGroup(named name: String) async throws {
        try await Backend.client.rpc("create_group", params: ["group_name": name]).execute()
        await sync()
    }

    func joinGroup(code: String) async throws {
        try await Backend.client.rpc("join_group", params: ["code": code]).execute()
        await sync()
    }

    func renameGroup(_ groupId: UUID, to name: String) async throws {
        let params: [String: AnyJSON] = ["target_group": .string(groupId.uuidString), "new_name": .string(name)]
        try await Backend.client.rpc("rename_group", params: params).execute()
        await sync()
    }

    /// The server deletes the group if nobody is left in it.
    func leaveGroup(_ groupId: UUID) async throws {
        // Anything still waiting to be sent would be refused afterwards.
        await sendEverything()
        try await Backend.client.rpc("leave_group", params: ["target_group": groupId]).execute()
        state.serverGroups.removeAll { $0.id == groupId }
        stateChanged()
        await sync()
    }

    /// Only works for the group's owner. The invite code changes too.
    func removeMember(_ userId: UUID, from groupId: UUID) async throws {
        try await Backend.client.rpc("remove_member", params: ["target_group": groupId, "member": userId]).execute()
        await sync()
    }

    /// Deletes the account on the server and this phone's copy of its lists. Sign out afterwards.
    func deleteAccount() async throws {
        // The rest of the group still wants anything waiting to be sent.
        await sendEverything()
        try await Backend.client.rpc("delete_account").execute()
        isDeleted = true
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: - Syncing

    /// Runs until cancelled. Live updates trigger a sync at once; the timer catches
    /// anything missed while the connection was down.
    func run() async {
        while !Task.isCancelled {
            await sync()
            try? await Task.sleep(for: .seconds(15))
        }
        listeners.values.forEach { $0.cancel() }
        listeners = [:]
    }

    /// Sends all changes, including a delete that could still be undone. Unlike `sync`, this
    /// waits for a sync that is already running.
    func sendEverything() async {
        if queueWaitingDelete() { stateChanged() }
        await sync()
        while isSyncing, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func sync() async {
        guard !staysOffline else { return }
        guard !isSyncing else {
            needsAnotherSync = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        repeat {
            needsAnotherSync = false
            do {
                // Fails here, rather than sending as a signed-out visitor, if sign-in can't be renewed.
                _ = try await Backend.client.auth.session
                let rejection = try await sendPending()
                state.serverGroups = try await Backend.client.from("groups")
                    .select(GroceryGroup.columns)
                    .order("created_at")
                    .order("times_bought", ascending: false, referencedTable: "usuals")
                    .limit(GroceryGroup.maximumUsuals, referencedTable: "usuals")
                    .execute()
                    .value
                hasLoaded = true
                stateChanged()
                listenForChanges()
                syncProblem = rejection
            } catch is CancellationError {
                return
            } catch let error as URLError {
                if error.code != .cancelled {
                    syncProblem = "You're offline. Changes are saved and will be sent when you reconnect."
                }
                return
            } catch {
                syncProblem = "Couldn't update the list: \(error.localizedDescription)"
                return
            }
        } while needsAnotherSync
    }

    /// Returns a message if the server refused a change. Refused changes are dropped, so
    /// one bad change can't hold up the rest; any other failure is thrown and retried.
    private func sendPending() async throws -> String? {
        var rejection: String?
        while let change = state.pending.first {
            do {
                try await send(change)
            } catch let error as PostgrestError where Self.isPermanent(error) {
                rejection = "A change wasn't saved: \(error.message)"
            }
            // Only this function removes changes, so the first one is still the one just sent.
            state.pending.removeFirst()
            // Keep showing it until the next fetch includes it.
            change.apply(to: &state.serverGroups)
            stateChanged()
        }
        return rejection
    }

    /// Bad data, broken constraints and missing permission won't get better by retrying.
    nonisolated static func isPermanent(_ error: PostgrestError) -> Bool {
        guard let code = error.code else { return false }
        return code.count == 5 && ["22", "23", "42"].contains(String(code.prefix(2)))
    }

    private func send(_ change: PendingChange) async throws {
        let client = Backend.client
        switch change.action {
        case .add(let item):
            // Ignoring duplicates makes it safe to resend when the reply got lost.
            let row: [String: AnyJSON] = [
                "id": .string(item.id.uuidString),
                "group_id": .string(item.groupId.uuidString),
                "name": .string(item.name),
                "created_by": .string(userId.uuidString),
                "created_at": .string(Self.timestamp(item.createdAt))
            ]
            try await client.from("items")
                .upsert(row, onConflict: "id", returning: .minimal, ignoreDuplicates: true)
                .execute()
        case .setChecked(let itemId, let isChecked):
            try await client.from("items")
                .update(["is_checked": isChecked], returning: .minimal)
                .eq("id", value: itemId)
                .execute()
        case .setNote(let itemId, let note):
            try await client.from("items")
                .update(["note": Self.json(note)], returning: .minimal)
                .eq("id", value: itemId)
                .execute()
        case .setOut(let itemId, let isOut):
            try await client.from("items")
                .update(["out_status": isOut ? .string("waiting") : .null, "swap": .null] as [String: AnyJSON],
                        returning: .minimal)
                .eq("id", value: itemId)
                .execute()
        case .answerOut(let itemId, let swap):
            try await client.from("items")
                .update(["out_status": .string(swap == nil ? "skip" : "swap"), "swap": Self.json(swap)],
                        returning: .minimal)
                .eq("id", value: itemId)
                // The shopper may have found it in the meantime.
                .not("out_status", operator: .is, value: "null")
                .execute()
        case .delete(let itemIds):
            try await client.from("items")
                .delete(returning: .minimal)
                .in("id", values: itemIds)
                .execute()
        case .forgetUsual(let key):
            try await client.from("usuals")
                .delete(returning: .minimal)
                .eq("group_id", value: change.groupId)
                .eq("name_key", value: key)
                .execute()
        case .startTrip(let shopperId, let date):
            try await updateTrip(change.groupId, [
                "shopper_id": .string(shopperId.uuidString),
                "shopping_started_at": .string(Self.timestamp(date))
            ])
            announce("trip_started", in: change.groupId)
        case .ringLastCall(let date):
            try await updateTrip(change.groupId, ["last_call_at": .string(Self.timestamp(date))])
            announce("last_call", in: change.groupId)
        case .endTrip:
            try await updateTrip(change.groupId, ["shopper_id": .null, "shopping_started_at": .null])
        }
    }

    private func updateTrip(_ groupId: UUID, _ values: [String: AnyJSON]) async throws {
        try await Backend.client.from("groups")
            .update(values, returning: .minimal)
            .eq("id", value: groupId)
            .execute()
    }

    /// Asks the server to notify the rest of the group. It's a nicety, so a failure is
    /// ignored rather than holding up the queue.
    private func announce(_ kind: String, in groupId: UUID) {
        Task {
            try? await Backend.client.functions.invoke(
                "announce",
                options: FunctionInvokeOptions(body: ["group_id": groupId.uuidString.lowercased(), "kind": kind])
            )
        }
    }

    private static func json(_ text: String?) -> AnyJSON {
        text.map(AnyJSON.string) ?? .null
    }

    private static func timestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private func listenForChanges() {
        let current = Set(state.serverGroups.map(\.id))
        for id in listeners.keys where !current.contains(id) {
            listeners.removeValue(forKey: id)?.cancel()
        }
        for id in state.serverGroups.map(\.id) where listeners[id] == nil {
            listeners[id] = Task { [weak self] in
                // Postgres writes ids in lowercase, and topic names are case-sensitive.
                let channel = Backend.client.channel("group:\(id.uuidString.lowercased())") {
                    $0.isPrivate = true
                }
                let changes = channel.broadcastStream(event: "changed")
                do {
                    try await channel.subscribeWithError()
                    for await _ in changes {
                        await self?.sync()
                    }
                } catch {
                    // The next successful sync tries again.
                }
                await Backend.client.removeChannel(channel)
                if !Task.isCancelled { self?.listeners[id] = nil }
            }
        }
    }

    // MARK: - Saving

    private func stateChanged() {
        // A sync that was already running mustn't save the lists again.
        guard !isDeleted else { return }
        refreshGroups()
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(state).write(to: fileURL, options: .atomic)
    }

    private func refreshGroups() {
        var groups = state.serverGroups
        for change in state.pending { change.apply(to: &groups) }
        state.waitingDelete?.change.apply(to: &groups)
        for index in groups.indices { groups[index].items.sort { $0.createdAt < $1.createdAt } }
        if groups != self.groups { self.groups = groups }
        if state.waitingDelete != waitingDelete { waitingDelete = state.waitingDelete }
    }
}
