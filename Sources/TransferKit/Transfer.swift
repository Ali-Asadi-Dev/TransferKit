import Foundation

/// One confirmed user intent. Persist this before the first request.
/// A different recipient or amount needs a new intent and key.
public struct Transfer: Sendable, Equatable {
    public enum ValidationError: Error { case invalidAmount, emptyRecipient }

    public let key: UUID
    public let recipient: String
    public let cents: Int64

    public init(key: UUID = UUID(), recipient: String, cents: Int64) throws {
        guard cents > 0 else { throw ValidationError.invalidAmount }
        let name = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ValidationError.emptyRecipient }
        self.key = key
        self.recipient = name
        self.cents = cents
    }
}

public enum Outcome: Equatable, Sendable {
    case settled(receipt: String)
    case declined
    case pending
}

public protocol TransferGateway: Sendable {
    /// The server must atomically deduplicate by account and key, binding the key to its payload.
    func send(_ transfer: Transfer) async throws -> Outcome
    /// Return nil only for an authoritative absence within the server's deduplication window.
    func lookup(key: UUID) async throws -> Outcome?
}

/// A coordinator is scoped to one immutable transfer, so a second tap cannot change the payload.
public actor TransferCoordinator {
    public enum State: Sendable, Equatable {
        case ready, submitting, checking, unresolved
        case completed(receipt: String)
        case declined
    }

    private let transfer: Transfer
    private let gateway: any TransferGateway
    public private(set) var state: State

    public init(_ transfer: Transfer, gateway: any TransferGateway, restoring: Bool = false) {
        self.transfer = transfer
        self.gateway = gateway
        state = restoring ? .unresolved : .ready
    }

    /// Reentrant calls observe the in-flight state immediately. Only the first sends.
    @discardableResult
    public func submit() async -> State {
        guard state == .ready else { return state }
        state = .submitting
        do {
            transition(try await gateway.send(transfer))
        } catch {
            // The server might have committed the transfer before our response was lost.
            state = .unresolved
        }
        return state
    }

    /// Polling never sends money. Even after an authoritative miss, retry is explicit.
    @discardableResult
    public func reconcile() async -> State {
        guard state == .unresolved else { return state }
        state = .checking
        do {
            if let outcome = try await gateway.lookup(key: transfer.key) {
                transition(outcome)
            } else {
                state = .ready
            }
        } catch {
            state = .unresolved
        }
        return state
    }

    private func transition(_ outcome: Outcome) {
        switch outcome {
        case .settled(let receipt): state = .completed(receipt: receipt)
        case .declined: state = .declined
        case .pending: state = .unresolved
        }
    }
}
