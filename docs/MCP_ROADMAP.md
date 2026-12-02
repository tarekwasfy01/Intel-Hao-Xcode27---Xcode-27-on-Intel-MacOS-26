# MCP support roadmap

The first release is documentation and local scripts. A later MCP server may
run as a local sidecar or as part of the signed installer app; it must not
upload logs or Xcode contents by default.

Planned read-only tools:

- inspect host architecture and Tahoe version;
- locate Xcode and report its version, executable architectures and component
  receipt state;
- summarize Hao build/embedding logs and the newest relevant crash report;
- redact personal paths and identifiers in a support bundle preview.

Planned write actions, always requiring a clear user action:

- run a selected installer phase;
- reveal the original Xcode bundle;
- prepare a branch and pull request with reviewed, sanitized source changes.

The MCP service should be local-first. Static GitHub Pages cannot host a live
MCP server by itself; a future hosted service would require a separate
authenticated backend and a privacy review. It is not part of this prototype.

