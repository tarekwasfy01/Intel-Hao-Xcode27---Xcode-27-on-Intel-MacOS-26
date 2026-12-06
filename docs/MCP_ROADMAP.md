# MCP roadmap

## Shipped in the current development build

- Vendored upstream Go source, license, commit metadata, and notices.
- Darwin x86_64 HTTP MCP sidecar built from upstream's portable Go package.
- Loopback-only listener with filesystem root `/` and profile-specific
  allowlists. Full mode enables file writes/deletes and shell/build/test tools;
  read-only and off (control-only) modes can be selected by the agent through
  the MCP control tool.
- Installer starts the local server automatically. The `control_local_mcp`
  tool can switch full/read-only/off profiles. Off preserves the control
  endpoint while disabling filesystem and shell tools; the GUI can terminate
  the server. Agents discover paths from `/` and do not require a folder picker.
- Official OpenAI tunnel-client source vendored with license/commit metadata
  and built as a Darwin x86_64 helper inside the app.
- Guided OpenAI Tunnel setup sheet: opens account pages, takes tunnel ID and
  restricted Runtime API key, saves key in Keychain, starts/stops the
  tunnel-client, and checks its loopback health endpoint.
- Saved tunnel credentials reconnect automatically and forward the active MCP
  profile. `request_installer_action` directly starts the fixed Install / Resume
  or Hao AOT action; macOS controls any required administrator prompt.

## Not shipped

- Upstream Win32/WebView2 desktop interface, Windows credential storage, or
  account administration UI.
- Automatic account-level tunnel creation or ChatGPT workspace configuration.
- Public inbound HTTPS MCP service or OAuth identity provider.
- Root privileges, bypass of SIP/TCC, or automatic Full Disk Access approval.
- Simulator/runtime support in the Xcode installer.

## Next engineering work

1. Add protocol-level integration tests for both profiles, MCP control
   actions, bad paths, symlink escapes, malformed
   JSON-RPC, size limits, and non-loopback listener rejection.
2. Verify shutdown behavior when the app exits, the user stops the service,
   or the server crashes; present a clear endpoint health state.
3. Add a local MCP Inspector workflow and a machine-readable compatibility
   matrix for ChatGPT/Codex/Claude clients.
4. Add a protocol-level end-to-end tunnel smoke test using an explicitly
   provisioned test tunnel, with no production account keys in CI.
5. Add clear tunnel disconnect/revoke guidance and a Keychain credential reset
   control in the app.
6. Keep local CLI access independent of any browser or hosted agent service.

Static GitHub Pages cannot host a live MCP server. A public HTTPS endpoint
requires a server reachable by the client; it cannot reach this Mac's local
files unless there is an explicit network route such as a reverse tunnel or
port-forwarded service. See [MCP-SETUP.md](MCP-SETUP.md).
