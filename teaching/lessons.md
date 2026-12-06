# Inly SI lessons: Mac - Inly Admin Network

Each lesson comes from a scored case in mac-inly-admin-network.jsonl. Status: proposed, accepted or rejected (Ry decides). Nothing here has been used to train a model yet.

## L1 (case 2026-11-18-relay-001): proposed
Check the right thing before fixing. Confirm with launchd state (launchctl print gui/<uid>/com.inly.adminrelay), the real binary name (inlyadmin-relay), its TCP listener (lsof on that pid) and the Bonjour advert (_inlyadmin._tcp). The relay's port changes every start, so never test a fixed port. Don't restart something you haven't proven is down.
Student blind score: 0.125 / 1.
