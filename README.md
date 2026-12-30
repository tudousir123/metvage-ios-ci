# Metvage iOS CI Mirror

Sanitized public mirror for running iOS Simulator builds and XCTest suites on GitHub Actions (`macos-15`).

- Contains no server IPs, cloud bucket identifiers, signing team IDs, `.env` files, or prior private commit history.
- Cloud endpoints are replaced with RFC 5737 placeholder hosts (`198.51.100.10`) and sample hosts.
- Synced via `sync-ios-ci.py` with automated pre-push secret scanning.
