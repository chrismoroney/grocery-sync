//
//  Backend.swift
//  GrocerySync
//

import Foundation
import Supabase

/// The Supabase project the app talks to. The key is meant to ship in the app; the
/// database's own access rules (see supabase/migrations) decide who can see what.
enum Backend {
    private static let url = URL(string: "https://igdtvnadlqvxbvflmbuw.supabase.co")!
    private static let key = "sb_publishable_aLOnoUFo4_JS6tEIcwUN3g_bZo-x6fn"

    static let client = SupabaseClient(
        supabaseURL: url,
        supabaseKey: key,
        options: SupabaseClientOptions(
            // Open straight to the saved list, even with no connection.
            auth: .init(emitLocalSessionAsInitialSession: true)
        )
    )

    /// A connection whose sign-in is never saved and doesn't sign in the app.
    static func temporaryClient() -> SupabaseClient {
        SupabaseClient(supabaseURL: url, supabaseKey: key, options: SupabaseClientOptions(
            auth: .init(storage: MemoryStorage(), flowType: .implicit, autoRefreshToken: false)
        ))
    }
}

nonisolated private final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func store(key: String, value: Data) { lock.withLock { values[key] = value } }
    func retrieve(key: String) -> Data? { lock.withLock { values[key] } }
    func remove(key: String) { lock.withLock { values[key] = nil } }
}
