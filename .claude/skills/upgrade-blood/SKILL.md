---
name: upgrade-blood
description: Move this repository to a new Blood version. Use only when the user has asked for the upgrade.
---

Do this in its own pull request, with no other change.

1. Read the new release's `UPGRADE.md` on https://github.com/anomalyco/blood/releases.
2. Change `toolchain` in `workspace.blood`. Update the version named in `AGENTS.md`.
3. Run `blood pkg update`, and commit `package.lock`.
4. In every file under `.github/workflows/`, set the `setup-blood` commit to the one the new tag points at, and change the version comment beside it:
   `gh api repos/anomalyco/blood/commits/vX.Y.Z --jq .sha`
5. Run `blood guide` again, then fix what the new version refuses.
6. Run `sh tools/gate.sh`, and put its output in the pull request.
7. Run the `live` workflow on the branch, because the TLS code may have changed.
