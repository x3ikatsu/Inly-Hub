# Branch protection for `main`

**Status: NOT applied yet.** GitHub refused the ruleset on this private repo with `403 Upgrade to GitHub Pro or make this repository public`. Branch rules on a private repo need a paid plan (GitHub Pro on x3ikatsu, or a paid organization), and the repo stays private. Until then, the rules are a written policy followed by hand, and Security checks every PR before merge.

This file records Ry's decision for `main`. It does not change any settings on GitHub.

By policy, `main` requires both of these, including for admins (no bypass). GitHub does not enforce this yet.

1. Passing status checks. The required check is **`Inly Hub`**, the `hub` job in [`.github/workflows/inly-hub.yml`](../.github/workflows/inly-hub.yml).
2. **1** approving review.

Ry will add a second GitHub account to approve. By policy, nothing merges until a second collaborator account exists and has approved it. GitHub does not enforce this yet.
