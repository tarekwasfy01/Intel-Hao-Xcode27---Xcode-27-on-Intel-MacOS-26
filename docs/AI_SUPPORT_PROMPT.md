# Prompt for Codex, Claude or another coding agent

Copy the prompt below into an AI coding assistant. Keep the repository URL
current after the GitHub remote is created.

```text
You are helping with Intel-Hao-Xcode27, an experimental project to run Xcode
27.2 on Intel macOS 26 Tahoe using Hao. Start by reading the repository's
README.md, docs/STATUS.md, docs/INSTALLER-FLOW.md, docs/HAO-INTEGRATION.md and
docs/TEST_PLAN.md.

Use the installer workflow first only when the current host and the status
document say that step is ready. Do not assume the installer or Xcode is
working. Check logs and crash reports by timestamp and parent process so a
headless agent-started crash is not confused with a Finder-launched Xcode
crash. The latest known user report says Xcode reached an external-agent
access screen and crashed after Continue; obtain and inspect that exact crash
report before proposing a cause.

The project must not redistribute Xcode, Apple packages, SDKs, macOS system
images, shared caches or Apple libraries. Never ask for Apple account
passwords, verification codes, signing keys or provisioning profiles. Use
xcodes' own interactive Apple authentication flow when downloading Xcode.
Do not change SIP, NVRAM, kernel extensions or the System volume.

Inspect the code and logs, reproduce only on the user's permission and a
dedicated test machine, then propose the smallest source change. Explain the
failure and evidence in plain language. Before sharing diagnostics, redact
usernames, paths, Apple IDs, device identifiers and project names. If a fix is
well-supported, make a branch and prepare a pull request with the change,
reasoning, and relevant sanitized evidence. Never upload raw crash reports or
Apple software.

If the installer fails, continue with documented manual diagnosis rather
than repeatedly retrying the same failed step. Record new evidence and update
docs/STATUS.md and docs/TEST_PLAN.md.
```

