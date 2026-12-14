# GitHub tooling waiting for the `workflow` token scope

These three files belong in `.github/` so GitHub runs them on every push and pull request:

- `ci.yml`      -> `.github/workflows/ci.yml`
- `codeql.yml`  -> `.github/workflows/codeql.yml`
- `dependabot.yml` -> `.github/dependabot.yml`

The personal access token used from the build environment does not carry the `workflow` scope, and
GitHub refuses any push or API call that creates files under `.github/workflows/` without it.

To switch them on, either move them back (GitHub web UI: Add file, paste the contents), or add the
`workflow` scope to the token and push them from the usual place.

Until then the same checks run by hand before every push:

    node scripts/ci.mjs

What is already on, without a workflow file:

- CodeQL default setup for JavaScript (runs on push to main, on pull requests and weekly).
- Secret scanning and push protection.
- Dependabot alerts and security updates.
- Branch protection on main: force pushes and branch deletion are blocked.

`dependabot.yml` stays here for the same reason: with no workflow file in `.github/workflows/`, the
Dependabot updater run fails with "workflow not found", so it is switched on together with the
workflows above.

`Ready Sites checks` runs on GitHub, but is not required for merges: requiring it could block direct pushes to `main`, so leave the setting unchanged until the owner approves a different workflow.
