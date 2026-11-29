# Branch protection for `main`

Apply these settings on `main`. Do not apply them from a pull request or from a token that happens to have admin rights; a person with admin access on the repository applies them in GitHub after this change is reviewed.

These are the only rules. Nothing else (stale-review dismissal, code owners, linear history, signed commits, or administrator bypass) is part of this request.

## GitHub → Settings → Branches → Branch protection rule

Branch name pattern: `main`

- Require a pull request before merging: **on**
  - Required number of approvals before merging: **1**
- Require status checks to pass before merging: **on**
  - Required status check: **`Inly Hub`**
    - This is the `hub` job in [`.github/workflows/inly-hub.yml`](../.github/workflows/inly-hub.yml). It builds the public Inly Hub scheme in Debug and Release for the iOS simulator, then runs `xcodebuild test`. It does not build Inly Admin and it does not use secrets.
- Allow force pushes: **off**
- Allow deletions: **off**

Do not enable "Do not allow bypassing the above settings" unless the repository owner asks for it. The four rules above are the whole set.

## Same settings as a repository ruleset

Settings → Rules → Rulesets → New branch ruleset.

- Target: branch `main` (include default branch, or include by name `main`)
- Require a pull request before merging
  - Required approvals: **1**
- Require status checks to pass
  - Required check: **`Inly Hub`**
- Block force pushes
- Restrict deletions

## API body

`PUT /repos/x3ikatsu/inly/branches/main/protection` with admin rights, after the `Inly Hub` check has run at least once so GitHub accepts the context name:

```json
{
  "required_status_checks": {
    "strict": false,
    "contexts": ["Inly Hub"]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": {
    "required_approving_review_count": 1,
    "dismiss_stale_reviews": false,
    "require_code_owner_reviews": false
  },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false,
  "required_linear_history": false,
  "required_conversation_resolution": false
}
```

`strict: false` means a branch does not have to be up to date with `main` before merging, beyond the required check having passed. That was not requested.

If GitHub shows the check as `Inly Hub / Inly Hub` instead of `Inly Hub`, use the name shown on the pull request's Checks tab. The workflow job's `name` is `Inly Hub`.
