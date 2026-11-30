# Official unnotarized release preparation

The first official release is **v1.0.0 (build 10)** for Apple Silicon and macOS 15 or later. The official channel uses an ad-hoc signature. The separate [Developer ID workflow](releasing.md) requires signing, Apple notarization and Gatekeeper verification.

Build 10 was prepared by [run 46444763979](https://github.com/bstack-tools/ContextLens/actions/runs/46444763979). The [acceptance record](release-acceptance/1.0.0.json) identifies the exact ZIP, DMG and source and records the completed compatibility checks. The [previous preview](https://github.com/bstack-tools/ContextLens/releases/tag/v0.3.1-preview.2) remains available.

## Candidate baseline

[Prepare-only run 42601149595](https://github.com/bstack-tools/ContextLens/actions/runs/42601149595) prepared the integrated Retina source below; its promotion job was skipped. Independent package verification and exact-byte native engineering checks passed all 14 engineering cases, including real Finder Light/Dark, drag/install/eject/launch, Low/High capture, Review/Mark Up, Hand Off and lifecycle/recovery. The seven owner-approved genuine Retina screenshots are integrated in the README; [the kit](screenshot-kit/README.md) describes their provenance.

| Identity | Value |
|---|---|
| Source | `d0323bb84c08d5f42c29cae5635931bf2d825d98` |
| Version / build / architecture | 0.3.1 / 6 / arm64 |
| ZIP SHA-256 | `78692e2ec6997dbcdbfaf17021f43347aec5938eca8e29f25c22b79b11c94c70` |
| DMG SHA-256 | `32b3b53b0576a3fe8d2e8c3bf6700de9e0d6b5bdd4066c8657975229c920407c` |
| Bundle inventory SHA-256 | `ee4613c20e6d9b2eb4c476b860709f4e97f87e09bbed9259330fb9b88bb662ed` |
| Release-input SHA-256 | `b82101587ee58ee3369720fcd621dc824f51c6aeab53add29e934f6a4843ecc2` (516 files) |
| Artifact expiry | 9 December 2026, 18:31:01 SGT |

This historical baseline provides regression evidence. The repository cleanup changed protected release inputs, so prepare and independently verify a fresh candidate from the reviewed source.

Five human security cases on that baseline remained pending: genuine quarantined first launch, user-controlled Open Anyway, fresh Screen Recording denial, grant/relaunch, and permission revocation/recovery. The v1.0.0 candidate requires its own interactive and compatibility checks. v1.0 build 9 raises the minimum supported system to macOS 15 at the maintainer’s request. Build 10 gives Screen Recording controls a separate row so onboarding can display full button labels. The exact build 10 candidate requires clean installation on macOS 15 and current macOS, fresh security approval, mixed-display and sleep/wake observations. macOS 14 support is excluded; observations from builds 7–9 do not attest build 10 packages.

## Prepare, verify, accept, promote

1. Review the proposed source changes and run CI and Publication Security. For pre-merge acceptance, use the `release-candidate/vVERSION` branch, matching the unused version in `config/version.json`. Inspect [release-input freshness](release-acceptance/README.md#candidate-freshness) before freezing the candidate commit.
2. With maintainer authorization, dispatch `.github/workflows/unnotarized-stable.yml`, operation `prepare`, on that release branch or `main`. Preparation has read-only Contents permission, runs CI, builds one ad-hoc app and uploads both packages as a 30-day artifact.
3. Download that exact artifact into a fresh directory and verify it on an independent Mac:

   ```sh
   gh run download RUN_ID --repo bstack-tools/ContextLens --name official-candidate-1.0.0 --dir CANDIDATE
   (cd CANDIDATE && shasum -a 256 -c SHA256SUMS)
   .build/dmg-python/bin/python scripts/unnotarized-release.py verify-assets CANDIDATE
   ```

   Install hash-pinned build-only DMG dependencies as described in [installer tooling](../distribution/dmg/README.md). Verification covers source/input provenance, strict signatures, portable embedded CLI, ZIP paths/CRCs, private DMG mount/filesystem/layout, a temporary install copy, clean detach and identical bundle inventories. It cannot prove first-launch security or GUI behavior.
4. Generate the schema version 2 record from the verified candidate and complete its interactive and compatibility checks. Use [the acceptance procedure](release-acceptance/README.md), [the matrix](beta-acceptance.md) and [native testing](native-testing.md). Preserve synthetic evidence privately. Never reset the owner's TCC, remove quarantine or replace the owner's installation.
5. Record actual observations reviewed by a maintainer for the tested source, assets and bundle inventory. If prepared from a release branch, merge with a merge commit or fast-forward to preserve the candidate commit and its protected inputs in `main` history. Commit the passing acceptance record and require green CI and Publication Security on `main`.
6. With explicit authorization, dispatch `promote` from `main` with the original successful prepare run and typed confirmation. It rechecks freshness and acceptance before any remote mutation, verifies both containers without rebuilding, and refuses existing tags or assets.
7. After publication, separately generate, review and test the stable cask from the published ZIP using [Homebrew procedures](homebrew.md). Keep preview assets and the working preview cask intact.

See [installer geometry and reproducible packaging](../distribution/dmg/README.md), [publication security](publication-security.md), [preview downloads](preview-releases.md) and [contribution rules](../CONTRIBUTING.md).
