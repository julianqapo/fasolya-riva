# Parked design: guest count on a bill

**Status: parked by the owner (2026-11-27). Not part of the app. Do not build or use it.**
Bring it up when the Floor needs to show how many people sit at a table (the playground's "4 👤" on a table tile and
"Guests 4" in its details column, `parked/apple-design/`), then ask the owner before building it.

## The problem it solves

The Floor shows how many people sit at each table, so a waiter sees at a glance which table needs more chairs, plates
or a bigger dish. Today only a booking keeps how many people come (`booking.people_count`); a walk-in table has no
count at all.

## The design

- Table `reservation`: a new field `guest_count` (integer, at least 1).
- The waiter types it when they open the table.
- A trigger function raises the count whenever someone joins the table (a new `join_table` row for that bill), so a
  customer who joins from the app is counted without anyone typing it.

## To settle before building

- Whether the waiter may lower it (someone left early), and whether leaving the table (`leave_table`) lowers it.
- A bill opened from a booking: start from `booking.people_count`.
