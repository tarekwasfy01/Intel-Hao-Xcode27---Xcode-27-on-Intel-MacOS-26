# Local Workspace MCP: macOS port

## What is shipped

The installer vendors the full upstream Go source snapshot at
`third_party/local-workspace-mcp-upstream/` and bundles that source under
`InstallerPayload/upstream/Local-Workspace-MCP-Turbo/`. At app-build time it
also compiles a native Intel `local-workspace-mcp` sidecar from the same Go
package. The macOS entry point reuses the upstream protocol dispatcher,
workspace tools, path validation, index, and audit/tool implementations.

The upstream Windows GUI, WebView2 worker windows, DPAPI credential handling,
and Windows-only command sessions are not part of the macOS port. The installer
also bundles the official OpenAI tunnel-client source and builds a Darwin
x86_64 CLI. The local MCP is an HTTP service bound only to
`127.0.0.1:8765`. The installer starts it with filesystem root `/`; agents
choose which directories to inspect by using relative paths from that root.
No folder picker is required.

## macOS security profile

The installer starts in full mode. Its MCP control tool can switch the server
to read-only mode or an `off` control-only profile. The `off` profile keeps the
endpoint available to switch access back on; the installer UI can fully stop it:

- Full mode advertises file read/write/copy/move/delete, build/test, indexing,
  and shell-session tools. Path-based tools can address any location beneath
  `/` subject to normal path validation and macOS access checks;
- shell and build commands run as the logged-in user, start in the requested
  directory, and are not sandboxed. They can access paths outside the current
  working directory and invoke any executable available to that user;
- `control_local_mcp` switches among full access, read-only full-root access,
  and off (control-only). In off mode, filesystem and shell tools are hidden,
  but the control endpoint remains available. `request_installer_action` starts supported installer or
  AOT actions directly; macOS still owns privileged authorization prompts;
- API-backed and multi-agent worker tools are not exposed by the macOS port;
- the listener rejects non-loopback addresses;

The loopback service has no separate MCP authentication. Any local process
that can connect to it can use the enabled tools. If the OpenAI tunnel is
connected, the remote MCP client can also use the active profile. Full mode
does not bypass SIP, Unix permissions, TCC privacy controls, or grant root or
Full Disk Access. Protected locations may remain unavailable until macOS
grants the helper the necessary privacy permission.

## Browser access and transport choices

ChatGPT in a browser cannot connect to `127.0.0.1` on the user's Mac. A remote
browser needs an HTTPS-reachable endpoint. Running a server on the Mac and
making it reachable without a reverse tunnel requires exposing the Mac through
an inbound route such as router port forwarding, a public address, and a
valid TLS certificate, plus authentication and firewall rules. That exposes
the user's computer to internet traffic and is not enabled by this project.

The remote design is the loopback MCP service plus OpenAI's authenticated
outbound Secure MCP Tunnel. The installer has a guided setup sheet, stores the
restricted Runtime API key in macOS Keychain, and launches the bundled tunnel
client. A saved tunnel is reconnected on app launch and forwards the currently
active MCP profile. This means full mode can expose unsandboxed local-user
commands to the authorized remote tunnel client. No account admin key is
collected or used by the app. A separately hosted HTTPS MCP server is also
possible, but it can only access files present on that host; it does not grant
access to this Mac.

Current references:

- [OpenAI Secure MCP Tunnel guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [OpenAI tunnel-client source and supported installation](https://github.com/openai/tunnel-client)
- [Connect custom MCP servers in ChatGPT](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)

## Upstream and local changes

- Upstream: <https://github.com/tarekwasfy01/Local-Workspace-MCP-OpenAI-to-local-files->
- Pinned source commit: see `third_party/local-workspace-mcp-upstream/UPSTREAM.md`.
- Upstream license: MIT, preserved in `third_party/local-workspace-mcp-upstream/LICENSE`.
- Local macOS entry point: `main_darwin.go`.
- Local macOS transport: HTTP MCP on loopback, with profile-specific tool
  allowlists enforced in the shared dispatcher in `mcp.go`.
- Windows GUI and bundled `.exe` payloads are excluded from the app bundle.
- Build and architecture notes: `docs/MCP-SETUP.md`.

Do not treat compiling the Go core as a port of the upstream Windows desktop
application. The installer implements tunnel runtime startup and Keychain
storage, but the upstream Windows GUI, account provisioning console, worker
UI, and permission UI are not ported. See `third_party/openai-tunnel-client/UPSTREAM.md`.
