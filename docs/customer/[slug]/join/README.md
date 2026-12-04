# Join a table (`apps/customer/app/[slug]/join/[id]/[token]/`)

**For:** the link in a table's QR code (go.fasolya.com/<slug>/join/<bill>/<code>), opened by the phone's camera or by the
app's own Scan button (frame.tsx; only Fasolya's own join links are opened).
**Who:** a signed-in customer (others sign in first and come back).

It calls `join_reservation` through the cloud API (`table.join`), then opens the table page. A closed bill or a wrong code
answers NOT_FOUND with its own message ("ask the waiter for the table's code"); a place that has not paid (`SUBSCRIPTION_EXPIRED`)
says "This place is not taking orders right now. Ask the staff." (2026-12-04). Why a page and not a button: the QR code
is printed once and must work from any camera app.
