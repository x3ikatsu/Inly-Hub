// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// EXAMPLE DATA ONLY. Invented for mockups, previews and tests. Nothing here is a real receipt, email, card or account.
// The card number below is a made-up all-zero number; it is masked to its last 4 digits the moment a record is indexed.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

public enum ExampleRecords {
    public static let all: [Record] = [
        Record(
            id: "example-receipt-registrar", kind: .receipt, date: RecordDate.day("2026-12-09") ?? Date(),
            title: "Example registrar receipt",
            body: """
            EXAMPLE DATA, not a real receipt
            Merchant: Example Registrar, Inc.
            Item: inlysi.us domain registration, 1 year
            Paid: $12.34 USD on Dec 9, 2026
            Card: Visa 4000 0000 0000 0000
            Receipt no. EX-0001
            """, isExample: true),
        Record(
            id: "example-email-registrar", kind: .email, date: RecordDate.day("2026-12-09") ?? Date(),
            title: "Example registrar: your domain is registered",
            body: """
            From: Example Registrar <noreply@example.invalid>
            Subject: Your inlysi.us registration is complete

            Thanks for registering inlysi.us with Example Registrar.
            Your domain renews automatically on Dec 9, 2027.
            """, isExample: true),
        Record(
            id: "example-receipt-storage", kind: .receipt, date: RecordDate.day("2026-11-20") ?? Date(),
            title: "Example cloud storage receipt",
            body: """
            EXAMPLE DATA, not a real receipt
            Merchant: Example Cloud Storage
            Item: 2 TB plan, monthly
            Paid: $9.99 USD on Nov 20, 2026
            Card: Mastercard ending 1111
            """, isExample: true),
        Record(
            id: "example-room-domain", kind: .room, date: RecordDate.day("2026-12-10") ?? Date(),
            title: "Example room: site address",
            body: """
            EXAMPLE DATA, not real room history
            Ry: Is the new address live yet?
            Marketing: Yes, the site now answers at the new address.
            Dev: The privacy contact in the app moves to it as well.
            """, isExample: true),
        Record(
            id: "example-email-token", kind: .email, date: RecordDate.day("2026-12-01") ?? Date(),
            title: "Example hosting: your access token",
            body: """
            From: Example Hosting <noreply@example.invalid>
            Subject: Your access token

            Your token: sk_example_FAKEFAKEFAKE1234567890
            Keep it private. It was created on Dec 1, 2026.
            """, isExample: true)
    ]
}
