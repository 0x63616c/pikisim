# Security Policy

## Supported Versions

Security updates are applied to the latest commits on `main` and the latest tagged release.

| Version | Supported |
| ------- | --------- |
| `main` / latest release | :white_check_mark: |
| Older snapshots | :x: |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report vulnerabilities privately through **[GitHub Private Vulnerability Reporting](https://github.com/0x63616c/pikisim/security/advisories/new)**. You will receive an acknowledgment within 48 hours, and we will coordinate a fix and disclosure timeline with you directly in the private advisory workspace.

## Local Security Architecture

Piki runs locally on your development machine or CI runner and enforces strict local isolation by default:

- **Loopback-Only Web UI (`127.0.0.1`)**: `piki ui` (`PikiViewerServer`) binds exclusively to `INADDR_LOOPBACK` (`127.0.0.1`), never `0.0.0.0`.
- **DNS-Rebinding & Cross-Origin Protection**: Every HTTP request to `PikiViewerServer` validates a loopback `Host` allowlist (`127.0.0.1`, `localhost`, `[::1]`). Cross-origin CORS (`Access-Control-Allow-Origin`) is disabled, framing is blocked (`X-Frame-Options: DENY`, `frame-ancestors 'none'`), and state-mutating `POST` requests enforce same-origin `Origin` checks and `Content-Type: application/json`.
- **Owner-Only Unix Domain Sockets & Sandboxes**: Simulator sandboxes (`~/.piki`, `0700`) and RPC control sockets (`ctrl.sock`, `0600`) are restricted to the local user account running `piki`.
