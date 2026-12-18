import Foundation
import Testing
import TransferKit

private actor Bank: TransferGateway {
    enum Failure: Error { case timeout }
    let response: Outcome?
    let status: Outcome?
    let offline: Bool
    var requests: [UUID] = []
    var lookups: [UUID] = []

    init(response: Outcome? = nil, status: Outcome? = nil, offline: Bool = false) {
        self.response = response
        self.status = status
        self.offline = offline
    }

    func send(_ transfer: Transfer) throws -> Outcome {
        requests.append(transfer.key)
        guard let response else { throw Failure.timeout }
        return response
    }

    func lookup(key: UUID) throws -> Outcome? {
        lookups.append(key)
        if offline { throw Failure.timeout }
        return status
    }
}

private func intent() throws -> Transfer {
    try Transfer(recipient: "merchant", cents: 500)
}

@Test func validatesBeforeSubmitting() {
    #expect(throws: Transfer.ValidationError.invalidAmount) {
        try Transfer(recipient: "merchant", cents: 0)
    }
    #expect(throws: Transfer.ValidationError.invalidAmount) {
        try Transfer(recipient: "merchant", cents: -100)
    }
    #expect(throws: Transfer.ValidationError.emptyRecipient) {
        try Transfer(recipient: "  \n", cents: 500)
    }
}

@Test func lostResponseNeedsLookupBeforeRetry() async throws {
    let payment = try intent()
    let bank = Bank(status: .settled(receipt: "R"))
    let flow = TransferCoordinator(payment, gateway: bank)
    #expect(await flow.submit() == .unresolved)
    #expect(await flow.submit() == .unresolved)
    #expect(await flow.reconcile() == .completed(receipt: "R"))
    #expect(await flow.submit() == .completed(receipt: "R"))
    #expect(await bank.requests == [payment.key])
    #expect(await bank.lookups == [payment.key])
}

@Test func authoritativeMissAllowsExplicitRetryWithSameKey() async throws {
    let payment = try intent()
    let bank = Bank()
    let flow = TransferCoordinator(payment, gateway: bank)
    await flow.submit()
    #expect(await flow.reconcile() == .ready)
    #expect(await bank.requests == [payment.key])
    await flow.submit()
    #expect(await bank.requests == [payment.key, payment.key])
}

@Test func restorationChecksStatusFirst() async throws {
    let bank = Bank(status: .settled(receipt: "R"))
    let flow = TransferCoordinator(try intent(), gateway: bank, restoring: true)
    #expect(await flow.submit() == .unresolved)
    #expect(await flow.reconcile() == .completed(receipt: "R"))
    #expect(await bank.requests.isEmpty)
}

@Test func unavailableLookupCannotAuthorizeRetry() async throws {
    let bank = Bank(offline: true)
    let flow = TransferCoordinator(try intent(), gateway: bank)
    await flow.submit()
    #expect(await flow.reconcile() == .unresolved)
    #expect(await flow.submit() == .unresolved)
    #expect(await bank.requests.count == 1)
}

@Test func pendingStaysUnresolved() async throws {
    let bank = Bank(response: .pending, status: .pending)
    let flow = TransferCoordinator(try intent(), gateway: bank)
    await flow.submit()
    #expect(await flow.reconcile() == .unresolved)
    #expect(await flow.submit() == .unresolved)
    #expect(await bank.requests.count == 1)
}

@Test func declineIsTerminal() async throws {
    let bank = Bank(response: .declined)
    let flow = TransferCoordinator(try intent(), gateway: bank)
    #expect(await flow.submit() == .declined)
    #expect(await flow.reconcile() == .declined)
    #expect(await flow.submit() == .declined)
    #expect(await bank.requests.count == 1)
    #expect(await bank.lookups.isEmpty)
}

// Hold the gateway open so a second tap definitely overlaps the first.
private actor SuspendedBank: TransferGateway {
    let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var completion: CheckedContinuation<Outcome, Never>?
    private(set) var count = 0

    init() { (started, signal) = AsyncStream.makeStream(of: Void.self) }

    func send(_ transfer: Transfer) async -> Outcome {
        count += 1
        guard count == 1 else { return .declined }
        return await withCheckedContinuation { continuation in
            completion = continuation
            signal.yield(())
            signal.finish()
        }
    }

    func finish() {
        completion?.resume(returning: .settled(receipt: "once"))
        completion = nil
    }

    func lookup(key: UUID) -> Outcome? { nil }
}

@Test(.timeLimit(.minutes(1))) func doubleTapWhileAwaitingTheBank() async throws {
    let bank = SuspendedBank()
    let flow = TransferCoordinator(try intent(), gateway: bank)
    async let initial = flow.submit()
    for await _ in bank.started { break }
    #expect(await flow.submit() == .submitting)
    #expect(await bank.count == 1)
    await bank.finish()
    let result = await initial
    #expect(result == .completed(receipt: "once"))
}
