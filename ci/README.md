# Workflow files waiting for the `workflow` token scope

These two files belong in `.github/workflows/` so GitHub runs them on every push and pull request.
The personal access token used from the build environment does not carry the `workflow` scope, and
GitHub refuses any push that creates or edits files under `.github/workflows/` without it.

To switch them on, either
- move them back (GitHub web UI: Add file, paste the contents), or
- add the `workflow` scope to the token and push them from the usual place.

Until then the same checks run by hand before every push:

    node scripts/ci.mjs

`scripts/ci.mjs` is what `ci.yml` runs. It checks that every inline script parses, that the shared
asset versions match across pages, that local links point at files that exist, that JSON parses,
and that nothing that looks like a secret or a localhost address is shipped.
