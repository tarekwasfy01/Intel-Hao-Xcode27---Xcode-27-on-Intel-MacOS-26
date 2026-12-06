# OpenAI tunnel-client upstream snapshot

- Repository: https://github.com/openai/tunnel-client
- Retrieved commit: `91e5137351889b89c0c0d4d64cbdfb8f8d65bd5e`
- Upstream license: Apache-2.0 (`LICENSE`), with notices in `NOTICE`.
- Build target in this project: macOS `darwin/amd64`.
- Build entry point: `cmd/client`.
- Local integration: the installer starts the official runtime client against its loopback-only read-only MCP sidecar. It does not use admin tunnel-management APIs. The user creates/selects a tunnel and restricted runtime key in OpenAI Platform.

This directory is a source snapshot. It excludes only local Git metadata from application bundles; source files, upstream documentation, license, and notices remain available for review. The installer does not include credentials or tunnel IDs.
