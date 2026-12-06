# Queued tests (do not compile while a run is in progress)

`NetworkLedgerItemTests.swift` is the P4 class `Item_pub_network_ledger` for pub-network-ledger.

When run `20261117-193123` has finished:

1. Move `NetworkLedgerItemTests.swift` into `TESTING/RigorousUITests/`.
2. Add `Item_pub_network_ledger` to the P4 `uitest` class list in `run-rigorous.sh`.
3. Add the Reduce Motion test `Item_pub_network_ledger/testReduceMotionUsesAStillBar` to the Reduce Motion P4 pass.
4. Run the full `./run-rigorous.sh` (not only this item).

`InlyDoctorItemTests.swift` is the P4 class `Item_admin_inly_doctor` for admin-inly-doctor.

When run `20261117-193123` has finished:

1. Move `InlyDoctorItemTests.swift` into `TESTING/RigorousUITests/`.
2. Add `Item_admin_inly_doctor` to the P4 `uitest` class list in `run-rigorous.sh`.
3. Run the full `./run-rigorous.sh` (not only this item).

`WeeklyCheckInItemTests.swift` is the P4 class `Item_pub_weekly_bloodbook_checkin` for pub-weekly-bloodbook-checkin.

When run `20261117-193123` has finished:

1. Move `WeeklyCheckInItemTests.swift` into `TESTING/RigorousUITests/`.
2. Add `Item_pub_weekly_bloodbook_checkin` to the P4 `uitest` class list in `run-rigorous.sh`.
3. Run the full `./run-rigorous.sh` (not only this item).

`WorkFocusItemTests.swift` is the P4 class `Item_pub_work_focus` for pub-work-focus.

When run `20261117-193123` has finished:

1. Move `WorkFocusItemTests.swift` into `TESTING/RigorousUITests/`.
2. Add `Item_pub_work_focus` to the P4 `uitest` class list in `run-rigorous.sh`.
3. Run the full `./run-rigorous.sh` (not only this item).

