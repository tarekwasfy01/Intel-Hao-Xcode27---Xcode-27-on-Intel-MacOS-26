# Upstream snapshot

- Repository: https://github.com/tarekwasfy01/Local-Workspace-MCP-OpenAI-to-local-files-
- Default branch at retrieval: `main`
- Retrieved commit: `c1ffe86fca73f8b6daee09e22107e8aa35040563`
- License: MIT (`LICENSE`)
- Local modifications in Intel-Hao-Xcode27: `main_darwin.go` adds an Intel
  macOS local HTTP entry point; `mcp.go` filters the Darwin tool/resource
  surface to profile-controlled workspace tools, MCP control, and fixed
  installer-action requests
  that opens the OpenAI tunnel setup sheet, and replaces the upstream
  agent-bus bootstrap instructions on macOS. These are integration changes,
  not part of the retrieved upstream commit.

Windows executable payloads, local Git metadata, and the embedded Windows
tunnel client are not included in the installer app bundle. The app builds a
Darwin sidecar from the shared Go source. See `docs/MCP-PORT.md` and
`docs/MCP-SETUP.md` for platform compatibility and security notes.
