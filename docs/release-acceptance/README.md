# Exact-candidate interactive acceptance

Official publication requires a completed `docs/release-acceptance/VERSION.json` record. Generate it from the exact candidate so the source, bundle inventory and asset hashes match the files you test.

1. Manually dispatch **Official Unnotarized Candidate and Promotion**, operation `prepare`, with the version in `config/version.json`. Use `main` or the matching `release-candidate/vVERSION` branch, for example `release-candidate/v0.3.1`. The job runs CI, builds one ad-hoc app and verifies both packages. It uploads a 30-day Actions artifact with read-only repository access.
2. Download that exact candidate artifact. Verify `SHA256SUMS`; retain its ZIP, DMG and `provenance.json` unchanged. On a disposable interactive Mac, use a genuine quarantined download to observe first-launch policy. An Actions download/locally copied app that never receives quarantine cannot prove Gatekeeper first-launch behavior.
3. Follow every required [beta acceptance step](../beta-acceptance.md), including Low and High capture, selected-window closure with another window present, target-app exit, ContextLens exit during capture, failed save/retry and persisted pending frames. Also inspect the actual Finder installer in light and dark modes and perform the real drag/copy/eject/launch flow. Preserve raw synthetic evidence privately.
4. Generate the pending schema version 2 record with the [hash-pinned DMG environment](../official-release-preparation.md#prepare-verify-accept-promote). For 0.3.1, run this from the repository root. This verifies the assets before creating the draft and preserves an existing acceptance record.

   ```sh
   contextlens_acceptance_draft=$(.build/dmg-python/bin/python scripts/unnotarized-release.py draft-acceptance CANDIDATE_DIR) &&
     (set -o noclobber; printf '%s\n' "$contextlens_acceptance_draft" > docs/release-acceptance/0.3.1.json)
   ```

   Keep the generated identity fields verbatim. Record a real tester identifier, an ISO 8601 `testedAt` timestamp with timezone offset, macOS version, architecture and `isolatedEnvironment: true`. Fill in every interactive case and [compatibility observation](#compatibility-observations) with the actual result and a safe evidence locator. Describe the actual Gatekeeper warning or decision. If Open Anyway was unnecessary under the recorded policy, state why. Leave unobserved cases pending and clear `blockers` only after resolving the findings.
5. Review the evidence with a maintainer and commit the acceptance record. If the candidate was prepared from a release branch, use a merge commit or a fast-forward to preserve the tested commit in `main` history. Keep the protected inputs identical and wait for CI and Publication Security on `main`. Never put personal desktop images, account identities, machine serial numbers or raw logs in the acceptance directory.
6. From `main`, dispatch operation `promote` with that successful prepare run ID, the version, and the exact confirmation `PUBLISH UNNOTARIZED VERSION`. The script requires current clean `main`, an unused version, the original successful official workflow and exact source, acceptance, asset and bundle matches. It verifies both containers, creates a draft, redownloads and verifies uploaded bytes, then publishes `ContextLens vVERSION` without rebuilding.

If a candidate changes, repeat acceptance for its new hashes. If its artifact expires, prepare a new candidate and repeat acceptance. A failed publication may leave a tag/draft: inspect it and resolve deliberately; the script refuses automated replacement or clobbering. The Developer ID workflow remains independent and requires its original signing/notarization credentials.

## Candidate freshness

See [official release preparation](../official-release-preparation.md) for the tested baseline, candidate identity, 14 native engineering results and five pending human security cases. Repository cleanup changes protected inputs, so a fresh candidate is required after integration. Earlier candidate hashes and observations cannot authorize replacement bytes.

New official bundles embed a versioned `releaseInputs` SHA-256 inventory in `official.json`, repeated in `provenance.json`. It binds every tracked input path, Git object ID and executable/symlink mode. The build dependency closure includes Swift source and the embedded CLI, SwiftPM manifests/lockfiles, all scripts and imported helpers, version/signing configuration, icon/license/resources, DMG artwork/layout/packaging and pinned dependencies, and workflows/toolchain configuration. Unknown/new files are protected by default, including files under docs. No production dependency is added.

The only exceptions are regular non-executable files explicitly listed in `config/release-input-policy.json`, plus this version's exact acceptance JSON path. The policy's documentation entries were reviewed against the actual build/package readers; a new documentation path needs an explicit policy change, which itself invalidates existing candidates. Symlink or executable-mode changes are never exempt. Ordinary README copy and listed engineering/screenshot instructions can change without replacing tested bytes. Acceptance JSON still passes every existing exact-candidate and human-observation check.

Promotion verifies the inventory against the candidate source, current main, and every intervening descendant tree. A protected change followed by a revert still requires a new candidate. Missing legacy inventories, changed dependencies, changed packaging, and mismatched provenance are refused. Main freshness and inputs are checked again after archive/mount verification, immediately before any tag/release mutation. Existing ancestry, signatures, asset hashes, human acceptance and unused-version gates remain. The Developer ID/notarization workflow is unchanged.

## Compatibility observations

Record one clean install on macOS 14 and one on the current supported macOS release. Supply the actual macOS version and private evidence locator for each compatibility observation. Verify an in-place upgrade from the latest published preview with a generated existing session, then test session reopen, embedded CLI, Screen Recording denial and grant, mixed-scale displays and sleep/wake. Record the previous version and installation path in the upgrade observation. The script checks the record and candidate identity. The maintainer checks that the stated current OS, upgrade origin and observations match what was run.
