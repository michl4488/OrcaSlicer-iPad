// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-26. See ../AUTHORS.md.

/// A running engine read finishes before the next one starts. Keep at most
/// one waiting request, and publish only the newest result (including errors).
@MainActor
final class PreviewLoadQueue {
    private typealias Publish = @MainActor () -> Void
    private typealias Read = @MainActor () async -> Publish
    private var pending: Read?
    private var running = false

    func submit<Value: Sendable>(
        _ read: @escaping @MainActor () async -> Value,
        install: @escaping @MainActor (Value) -> Void
    ) async {
        pending = {
            let value = await read()
            return { install(value) }
        }
        guard !running else { return }
        running = true
        defer { running = false }
        while let next = pending {
            pending = nil
            let publish = await next()
            if pending == nil { publish() }
        }
    }
}
