# TransferKit

**What should a payment screen do if the bank processes a transfer and the response never reaches the phone?**

This Swift 6 sample models a single USD payment from confirmation to receipt. A second tap can happen while the first call is suspended. The user can also close the app before the response arrives. In both cases the client needs a way to ask what happened to the original request.

## Run the lost-response scenario

With a Swift 6 toolchain, run these commands from the repository root.

```sh
swift test
swift run transfer-demo
```

The [in-memory bank](Sources/TransferDemo/main.swift) writes a receipt and then throws. The demo simulates reopening the confirmation screen with the original intent.

```text
Response lost: unresolved
Another tap: unresolved
After lookup: completed(receipt: "demo-001")
Ledger entries: 1
```

## How the client decides

The [coordinator](Sources/TransferKit/Transfer.swift) owns one immutable intent. It changes state **before** suspending at each network boundary. A concurrent caller sees the in-flight state immediately.

| Observation | State | Next action |
| --- | --- | --- |
| New confirmed intent | `ready` | Send once |
| Submit or lookup in flight | `submitting` or `checking` | Wait for the initiating call |
| Timeout, cancellation, pending, restored intent or failed lookup | `unresolved` | Check by the original key |
| Server confirms no record | `ready` | Allow explicit retry with the same key |
| Receipt or final decline | `completed` or `declined` | Display the result |

[Tests](Tests/TransferKitTests/TransferTests.swift) use a suspended gateway to force two taps to overlap. Other cases cover validation, app restoration, uncertain outcomes and terminal states.

## Integration boundaries

- Store the intent and its UUID durably before sending. On relaunch, reload the same intent with `restoring: true`. The demo keeps it in memory.
- Use integer cents for this single-currency example. Create a fresh intent when the recipient or amount changes.
- A real backend must bind the key to the authenticated account and payload and deduplicate requests atomically. A stale replica or expired key cannot establish absence. Return an error in those cases and keep the transfer unresolved.
- The demo uses fictional data. It has no network access, bank credentials or real payment processing.
