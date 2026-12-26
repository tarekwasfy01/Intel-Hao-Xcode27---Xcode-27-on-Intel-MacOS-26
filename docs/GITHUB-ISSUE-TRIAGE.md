# GitHub issue triage

Reviewed 2026-12-25 from the public rendered issue pages. The case-by-case
machine-readable record is [`issue-cases.json`](issue-cases.json). It avoids
copying personal identifiers or raw reports.

The public pages expose six issues, with #2 closed. The GitHub connector/API
and pull-request inventory were not available in this session, so this is not
a complete PR/fix-commit audit. Comment permalinks that could not be captured
from the rendered pages are `null`; the issue URL remains the source record.

## #1 and #2 — plain x86_64 cache, AMFI, and report privacy

The initial #1 failure was cache-flavor selection: the host had only a plain
`x86_64` cache, while the old embed path assumed the maintainer's `x86_64h`
cache. Current source enumerates both cache names and generates a temporary
host-local skeleton set when the UUID differs. This does not claim that
runtime ABI tables or the whole Xcode process graph work on that Mac.

The later #1 comments materially change the status. Beta 2 reportedly embedded
307 local skeletons and installed successfully, but AMFI then killed the main
stub. A later manual path reached Welcome after stripping/re-signing and
patching the stored ARM CDHash and writing license preferences. The issue
author then reported that `xcodebuild`, Git helpers, and simulator helpers
were still killed, and the GUI system-component installer lacked the private
installd entitlement. Those manual CDHash and license-preference changes are
not copied into this project. The local disposable-stub signature cleanup and
public-entitlement fixture are a narrow mitigation; no MacPro6,1 process-start
or build result is claimed.

Issue #2 is closed, but the report itself contained identifiers. The current
report sanitizer has synthetic tests for localized field labels, account and
device IDs, home paths, other `/Users` paths, network labels, query parameters,
and multiline credential blocks. No new report is being submitted.

## #3 — simulator request

The issue asks about x86sim and simbox. A simulator remains separate from
macOS and iOS device builds. The normal privileged Xcode installation path no
longer invokes profile mutation. An explicit simulator repair remains
available through `INTEL_HAO_REPAIR_SIMULATOR_PROFILES=YES` and is tested as a
separate flow. No CoreSimulator service or simulator boot has been validated
here.

## #4 — macOS 26.7.4 / 25G429

The reported read-only follow-up got past the original early build-string
gate and reported 310/310 images linked, 306 candidate paths, and 305
byte-identical skeleton pairs. It also reported 16/16 cache-bound tables
mismatched, 839/848 symbol exports, and 59/75 enumabi classes. No install,
launch, or build occurred. The two host caches were not directly compared.
Consequently, identical generated skeletons and a high import count do not
prove runtime compatibility. The local compatibility warning lets the
candidate reach a host-cache check; it does not mark the runtime verified.

## #5 — macOS 26.7.3 / 25G342 and support-report leak

The report says an older Beta 2 installer was running even though a Beta 3.5
PKG existed in Downloads. The old parser's inability to parse dotted beta
revisions is a plausible contributor, not a fully proven reconstruction of
that update chain. The new parser has direct ordering/property tests and
unparseable current versions do not trigger replacement. Live authenticated
update selection was not tested.

The report also exposed private fields. `scripts/redact-support-report.py`
was tightened and fixture-tested; logs are not sent automatically. Review of
the final report remains a user action.

## #6 — macOS 26.3 / 25D125 and AMD

The report's AMD host had no Xcode 27 XIP, a different host-cache UUID, and
6.1 GiB free. It stopped before the Xcode download. The installed Beta 2 and
the Beta 3.5 package in Downloads were separate states. The corrected version
ordering addresses a reproducible parser defect, but neither an AMD install
nor runtime/build compatibility is proven here. Free-space planning is a
separate prerequisite and does not change the ABI table requirements.

## Upstream source

Fresh Hao `main` matched the already vendored commit; no newer Hao code was
available to merge. NullMoth active provider source and the licensed Beta 12
Liberator snapshot are included. Beta 12 is not substituted for the active
provider because its standalone directory imports helpers not present there
and has not passed this project's provider/build interface checks. NullMoth
output is not copied into Hao's JIT/AOT cache.
