# Draft responses for open GitHub issues

These are local drafts only. They were not posted. “Reported” and local
fixture results are kept separate from hardware verification.

## #1 — plain x86_64 cache and AMFI

> Thanks for the detailed follow-up. I updated the local installer path so a
> host cache UUID difference no longer prevents local skeleton generation, and
> added a focused test for generated-stub signature cleanup. Your report still
> shows AMFI terminating `xcodebuild` and other helpers after the manual GUI
> workaround, and the system-component installer requires an Apple entitlement
> the generated binary does not have. I have not reproduced this on a
> MacPro6,1, so I cannot call the plain-x86_64 workflow supported yet. Could
> you share whether an untouched Beta 4 test copy starts `xcodebuild -version`
> and a minimal device-SDK build, plus the AMFI log reason for each failed
> helper? Please omit account and machine identifiers.

## #3 — simulator alternatives

> I separated optional profile repair from the normal install and device-build
> path; the skip and opt-in behavior has local fixture coverage. I have not
> ported x86sim or simbox, and no simulator boot is verified. If you have a
> specific target (macOS x86_64 app simulation or iOS device-SDK build), please
> clarify it; those require different components.

## #4 — macOS 25G429 / cache tables

> Thanks for the read-only inventory. The reported 305 matching skeleton pairs
> establish linker-input coverage only. They do not establish ABI-table
> compatibility: your report still shows 16/16 cache-bound table mismatches,
> and no launch or build was run. The local Beta 4 work removes a build-label
> only stop and keeps host-cache identity visible, but I have not validated
> this host or produced a 25G429 runtime. Could you test a pristine isolated
> copy and share the final embed result, whether Xcode reaches Welcome, and one
> minimal macOS and iOS device build result? Please include the selected cache
> architecture and relevant exit codes, but no personal identifiers.

## #5 — 25G342 and updater selection

> I added numeric ordering coverage for dotted beta revisions (`beta3.5`,
> `beta3.10`), previews, stable releases, malformed tags, and no-downgrade
> behavior. GitHub release pagination is also handled in the local candidate.
> The historical install/update sequence has not been reproduced end to end,
> so this does not prove that the parser caused your earlier selection. If you
> can, please confirm the installed bundle version and the release tag/asset
> selected by the new candidate; no account details are needed.

## #6 — AMD host and free-space/update state

> The local candidate no longer rejects a macOS build solely because it differs
> from the pinned test build. That does not establish AMD runtime compatibility:
> CPU instruction, cache, artifact integrity, and actual tool execution remain
> separate checks. I have not tested your Ryzen host. If you retry, please
> report the selected runtime tag and digest, free space at preflight, and the
> first failing phase/exit code. Keep the existing Xcode and installer files
> intact until the candidate is independently validated.
