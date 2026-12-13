# Prime Linux security

## Report privately

Use **Security → Report a vulnerability** on this repository. Include the
affected version and channel, expected behavior, observed impact and a
minimal reproduction using synthetic data. Omit credentials, private keys,
personal files and unredacted logs. Keep sensitive details out of public issues
and pull requests. Coordinate disclosure through the private advisory.

## Installing and updating

Verify the initial installation source and compare the release fingerprint
with an independently trusted copy. The installed public key authenticates
subsequent releases. Never accept a replacement key from an unverified update.

Use a signed stable channel for everyday systems. Development branches,
including main, follow unsigned commits by default. Set
`PRIME_REQUIRE_SIGNED=1` to require verification when testing other channels.
If verification fails, keep the last trusted version and follow the
[release guidance](docs/RELEASE.md). Report unexpected signing changes privately.

## Maintainers

Keep signing keys separate from everyday development credentials. Review
workflow, installer, updater and key changes before merging. Pin external
Actions to full commit hashes, verify their upstream provenance and review
Dependabot changes before merging. Use the minimum job permissions needed.
For a suspected compromise, pause publication, revoke affected credentials,
review repository access and recent releases, and coordinate recovery
through a trusted channel before resuming updates.
