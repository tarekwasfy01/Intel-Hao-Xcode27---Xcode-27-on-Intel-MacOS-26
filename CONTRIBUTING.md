# Contributing

## Before making a change

Read `docs/STATUS.md`, `docs/TECHNICAL-GUIDE.md`, `docs/INSTALLER-FLOW.md`,
`docs/LICENSING.md`, and the feature-specific notes. The installer edits an
Xcode app bundle and can install privileged system components, so distinguish
the repeatable product build from machine-specific investigations.

## Branch and patch workflow

1. Fork the repository or create a feature branch.
2. Keep changes small and scoped; preserve unrelated local modifications.
3. Keep upstream source pristine when possible. Put integration changes in
   separate patch files and record the exact upstream commit/license.
4. Do not commit Xcode `.app` bundles, XIP/PKG files, Apple frameworks, SDKs,
   simulator runtimes, dyld caches, user logs, credentials, signing keys, or
   local machine configuration.
5. Add a technical note for behavior changes, supported-host limits, rollback
   behavior, and known failure modes.

## Build and verification

The installer app is built with `scripts/build-installer-app.sh`. Its current
build includes an Intel Darwin Go MCP sidecar and therefore needs Go on the
maintainer machine. Verify the Go port with:

```sh
cd third_party/local-workspace-mcp-upstream
GOCACHE=/private/tmp/intelhao-go-cache GOPROXY=off \
  GOOS=darwin GOARCH=amd64 go test ./...
```

Then build the full app with the matching Hao archive described by
`releases/prebuilt-tahoe.json`. Keep tests on synthetic fixtures where
possible; never use a user's whole disk as a test root.

## MCP security requirements

The shipped Darwin MCP profile is local, read-only, and limited to the folder
chosen by the user. Changes that add writes, deletes, command execution,
additional roots, HTTP exposure, authentication, or tunnels require explicit
threat analysis, tests, and a user-visible authorization design. Do not let
an agent grant itself roots or permissions. Do not publish an unauthenticated
public endpoint.

## Pull requests and reports

Open a PR with purpose, user-visible effects, rollback behavior, build/test
results, supported host, and MCP/filesystem permissions. Do not copy support
reports into a PR without reviewing and redacting them. See
`docs/DIAGNOSTICS.md` for the public issue-report workflow.
