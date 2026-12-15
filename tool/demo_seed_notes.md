# Demo seed

Two Adds, then Usual day, lands on exactly 8.0h.

Source: `test/support/demo_seed.dart` (`DemoSeed`). Test: `test/demo_seed_test.dart`.

## Math

| Step | Combo | Duration | Logged |
|---|---|---|---|
| Add | Client standup (Core · Build) | 1.0h | 1.0h |
| Add | Ticket grooming (Core · Meet) | 1.5h | 2.5h |
| Usual day | API work, PR review, Inbox sweep, Release notes | 5.5h | 8.0h |

Each usual combo uses a distinct project and category, so Usual day keeps four rows after skipping the two Adds.

## Shoot

1. Assign Core, Platform, and Ops. Expected minutes for the film weekday: 480.
2. Warm history with `DemoSeed.historyForWeekday` (two earlier same weekdays) and, if wanted, `DemoSeed.personalization()`.
3. Clear the film day.
4. Cold open: Often logged visible, day empty, bar at 0. Compose (**A new thing**) may already be on the page. Do not spend the shot in it.
5. Add Client standup, then Ticket grooming.
6. Usual day → confirm (**4 to add**, primary **Confirm**).
7. Day-complete line once (`Sufficient for the day. One may stand down.`). Hold, then stop.

`flutter test test/demo_seed_test.dart` checks the 8.0h total.
