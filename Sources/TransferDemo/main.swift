import Foundation
import TransferKit

actor DemoBank: TransferGateway {
    enum Failure: Error { case lostResponse }
    private var ledger: [UUID: Outcome] = [:]
    var count: Int { ledger.count }

    func send(_ transfer: Transfer) throws -> Outcome {
        if let result = ledger[transfer.key] { return result }
        ledger[transfer.key] = .settled(receipt: "demo-001")
        throw Failure.lostResponse
    }

    func lookup(key: UUID) -> Outcome? { ledger[key] }
}

let bank = DemoBank()
let payment = try Transfer(recipient: "coffee-shop", cents: 425)
let coordinator = TransferCoordinator(payment, gateway: bank)
print("Response lost:", await coordinator.submit())
print("Another tap:", await coordinator.submit())
let restored = TransferCoordinator(payment, gateway: bank, restoring: true)
print("After lookup:", await restored.reconcile())
print("Ledger entries:", await bank.count)
