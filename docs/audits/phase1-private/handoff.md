# Private signing handoff for the Prime release owner

**Hold the upgrade.** No push, release, channel change, installation or signing with an existing release key has been authorized here. The owner can review the source offline. Keep private keys and credentials on the signing system.

## Local input

Under the isolated project root, the private working directory is

```text
tests/vm/.work/phase1-private/8d9bfb60e26c1bde2a295e8605d386908847f549/
```

Use only `owner-input.bundle` and `owner-input.sha256` as the source handoff. The bundle contains the complete Git history of the local candidate branch and the two previous release tags. Keep it private. Its SHA-256 is

```text
7d9f309683c314e55a4403637a2fcbe4448692579700bbe921c8081a42dfd829
```

A fresh local checkout passed Git object checks. The branch `foundation/phase-1` points to **8d9bfb60e26c1bde2a295e8605d386908847f549** in this bundle. The only included tags are `v2026.12.0` and `v2026.12.1`. The later evidence commit is excluded. Review the [candidate changes](candidate-files.txt) and [full path list since the ProBook release](changes-from-probook.txt).

## Return requested from the authorized signer

1. Confirm the checksum and exact revision in an isolated local checkout, following the existing release review process. Keep the checkout disconnected from publishing remotes.
2. When separately authorized, use the existing trusted Prime signer to make a unique, annotated OpenPGP-signed `v*` tag on that exact commit. The local tag and verification operations are documented in `tools/release-sign.sh`. Do not create a new release key or replace the installed trust list.
3. Return a **local Git bundle** containing the exact signed tag and reachable commit, its SHA-256 and the tag name. Do not publish any refs. Do not include any signing material.
4. Before proposing a hardware upgrade, verify the exact tag and target independently with the unmodified installed trust from both previous releases. Repeat the private upgrade in isolation using each deployed channel and confirm the updater rejects tampered and unsigned inputs. Confirm an authorized private delivery path. A returned bundle alone does not install an update or authorize the next step.

## QA artifacts stay separate

The neighboring `candidate.bundle` is signed only for disposable testing. Its SHA-256 is `ea3965a0a5133f3622fc218cba73a828100baa7220feb5c6e67c988423e24f53`. The disposable public fingerprint is `9F2D4F1DC09BC634218B48841C97F9C602C9BE37`. Neither the QA tag nor the QA public key belongs in a hardware update or the installed trust list.
