# MCP setup: macOS, local CLI, and browser clients

## Current app behavior

The installer starts the bundled Darwin x86_64 MCP sidecar automatically with
filesystem root `/` and full access. Agents select directories by traversing
the root with relative paths; no folder picker or user selection is needed.
The sidecar listens on `http://127.0.0.1:8765/mcp`. The installer window
shows its active profile and can stop it. Health is available at
`http://127.0.0.1:8765/health`.

Full mode exposes file reads and writes, moves, copies, deletions, project
indexing/search, build/test, and shell-command/session tools. Commands run as
the logged-in user and are not sandboxed. Path-based file tools can address
any user-accessible path below `/`; shell commands can also use paths outside
their working directory. This does not grant root or bypass SIP, TCC, or
ordinary macOS file permissions.

The `control_local_mcp` tool can switch profiles with `start_full`,
`start_readonly`, or `off`. The `off` profile removes filesystem, shell,
build/test, and installer-operation tools but keeps the MCP endpoint and its
control tool available, so the agent can re-enable a profile. The installer's
Stop MCP button fully terminates the endpoint. `request_installer_action` starts the fixed
actions `install_resume` or `aot_resume`; it cannot pass a shell command.
Required macOS administrator authorization remains controlled by macOS.
OpenAI tunnel setup remains a separate guided flow.

## ChatGPT browser through OpenAI Secure MCP Tunnel

The installer includes the official OpenAI `tunnel-client` source and builds
its Intel macOS CLI into the app. Choose **Connect ChatGPT via tunnel**. The setup sheet opens the OpenAI
Tunnels and Runtime API Keys pages, accepts the tunnel ID and a restricted
Runtime API key, saves the key in macOS Keychain, and starts the tunnel client.
The client forwards to `http://127.0.0.1:8765/mcp`; no inbound port or public
HTTP server is opened on the Mac. Health status is checked through a temporary
loopback-only endpoint. The app suppresses the tunnel client's output to avoid
writing credentials to the installer log.

The user must create or select the tunnel in the OpenAI Platform and create a
restricted Runtime API key with **Tunnels Read** and **Use** for that tunnel.
Tunnel creation/editing requires **Tunnels Read** and **Manage**. The app does
not ask for an OpenAI admin key and does not call the admin tunnel CRUD API.
An administrator or workspace role may be needed for the OpenAI Platform and
ChatGPT workspace steps; the app cannot grant those roles or configure a
workspace on the user's behalf. The same tunnel is then selected in ChatGPT's
custom MCP server flow. Current ChatGPT UI calls this **Plugins → Add custom
MCP server → Connection → Tunnel**; workspace/plan permissions apply.

The MCP exposes `/` as its filesystem root, so the assistant can locate project
and upstream source files itself. `control_local_mcp` can change the profile,
including switching to the control-only `off` profile while keeping the endpoint
alive. It may call `request_openai_tunnel_setup` to foreground
the installer and show the sheet. That UI request cannot create an OpenAI
account resource or read the key. Initial tunnel provisioning is completed in
OpenAI Platform; a saved tunnel and key reconnect automatically. Never send
credentials through MCP or chat.

Official references:

- [Secure MCP Tunnel guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [OpenAI tunnel-client onboarding](https://github.com/openai/tunnel-client/blob/master/docs/onboarding.md)
- [ChatGPT custom MCP setup](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)
- [OpenAI tunnel-client source](https://github.com/openai/tunnel-client)

## Codex CLI

With the installer running the MCP sidecar, register its local HTTP endpoint:

```sh
codex mcp add intel-hao-local-workspace --url http://127.0.0.1:8765/mcp
codex mcp list
```

The Codex CLI must be running on the same Mac. The endpoint is not reachable
from an OpenAI-hosted agent environment or a different computer. Remove the
entry with `codex mcp remove intel-hao-local-workspace` when no longer needed.

## Claude Code

Claude Code must also run on this Mac. Add the HTTP server in a project where
you want to use it:

```sh
claude mcp add --transport http intel-hao-local-workspace http://127.0.0.1:8765/mcp
claude mcp list
```

Remove it with `claude mcp remove intel-hao-local-workspace`. Check the
installed CLI's `claude mcp --help` if its syntax changes.

## ChatGPT browser: why plain HTTPS is different

A web browser chat runs remotely and cannot reach this Mac's loopback address.
To connect it, ChatGPT needs a server endpoint reachable from the internet.
There are two broad architectures:

1. **Remote HTTPS service:** deploy the MCP server to a host with public HTTPS,
   strong authentication, authorization, logging, and updates. This service
   can only access files on that host; it has no access to the Mac's local
   folders.
2. **Local Mac files:** keep the server on the Mac and provide a secure
   outbound relay/tunnel or an authenticated reverse proxy. Without some
   network path back to the Mac, a remote browser cannot access local files.
   A public HTTPS URL alone does not create that path.

This project bundles OpenAI's tunnel-client runtime and provides a guided
setup for an existing/provisioned OpenAI tunnel. Tunnel/account creation and
ChatGPT workspace configuration remain user actions on the official pages.
The app does not expose inbound ports, configure router forwarding, or create
an unauthenticated public MCP endpoint. The tunnel forwards only to the
loopback MCP listener and its active full or read-only profile.

ChatGPT's setup is performed by a workspace user with the required
permissions: open ChatGPT Plugins, add a custom MCP server, choose Tunnel,
select the configured Secure MCP Tunnel, review the discovered tools and risk
warning, then create the connection. The app cannot silently create or modify
ChatGPT account/workspace settings from this Mac.

Current product docs:

- [ChatGPT custom MCP setup](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)
- [OpenAI custom MCP server guide](https://developers.openai.com/api/docs/guides/custom-mcp-server)
- [Secure MCP Tunnel guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [OpenAI tunnel-client source and macOS distribution notes](https://github.com/openai/tunnel-client)

## Port and build details

The upstream core is Go and the protocol, path validation, search/index,
read/write, metadata, shell, and MCP request dispatch code compile on Darwin. The upstream
desktop entry point and tunnel/credential components use Windows APIs. Our
Darwin entry point reuses the common Go files and adds an HTTP server that
rejects non-loopback listen addresses. It overrides upstream permissions and
root configuration with the fixed read-only profile above.

Build the native sidecar from a clean checkout on an Intel Mac:

```sh
cd third_party/local-workspace-mcp-upstream
GOCACHE="$PWD/../../.work/go-build-cache" GOPROXY=off \
  GOOS=darwin GOARCH=amd64 go test ./...
GOCACHE="$PWD/../../.work/go-build-cache" GOPROXY=off \
  GOOS=darwin GOARCH=amd64 go build -trimpath \
  -o ../../.work/local-workspace-mcp .
```

`scripts/build-installer-app.sh` performs that build and includes the binary
and source snapshot in the app resources. The app build requires Go on the
maintainer/build machine; end users do not need Go, Python, or Homebrew for
the bundled server.

## Tests and security review required before enabling more tools

The macOS port needs automated coverage for rejected non-loopback binds,
root/path traversal, symlink escape, malformed/oversized MCP messages,
profile switching, tool-list filtering, shell commands, and stopping/restarting
the child process. The full profile is deliberately unsandboxed and should be
used only when that level of local and tunnel access is intended.

The upstream has API-backed and multi-agent features. Their presence in the
vendored source does not enable them in the macOS profile; only local
workspace/file/build/shell tools are exposed.

## Contribution workflow

1. Keep upstream source changes separate from Intel-Hao integration changes.
2. Record the upstream URL, commit, license, local patch, and checksums.
3. Use a feature branch; document security boundaries and failure modes.
4. Run formatting, Darwin compile/tests, app build, and the MCP protocol smoke
   checks before requesting review.
5. Do not commit Xcode archives, user folders, logs, credentials, tunnel keys,
   or the user's local MCP configuration.
6. Open a PR with scope, compatibility matrix, build output, and a concise
   data-access description. Do not publish a release or submit reports without
   explicit user action.

See [MCP port notes](MCP-PORT.md), [diagnostics](DIAGNOSTICS.md),
[contributing](../CONTRIBUTING.md), and [license notices](LICENSING.md).

To rebuild the complete installer app with the vendored MCP and OpenAI tunnel
helpers, follow [`BUILDING-INSTALLER.md`](BUILDING-INSTALLER.md). A Go source
or tunnel UI change requires rebuilding the app; editing a docs file alone
does not rebuild the embedded resource copy.
