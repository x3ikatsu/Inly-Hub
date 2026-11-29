# Branch protection for `main`

This file records Ry's decision for `main`. It does not apply any settings on GitHub. Security applies them.

`main` requires both of these, enforced for admins too (no bypass):

1. Passing status checks. The required check is **`Inly Hub`**, the `hub` job in [`.github/workflows/inly-hub.yml`](../.github/workflows/inly-hub.yml).
2. **1** approving review.

Ry will add a second GitHub account to approve. Merges are blocked until a second collaborator account exists.
