# Asset build host follow-up

Beta 4.10 smoke builds completed for OceanMapDownloader macOS. PyManager
and ChemSplash iOS failed at asset compilation with
`No available simulator runtimes for platform iphonesimulator`.
The logs also reported that the simdiskimaged launchd job was unavailable.
The installed CoreSimulator framework was 1174.21 and its disk daemon was
arm64e-only. A saved host marker alone did not reflect the live files.

The next installer checks the live framework version, daemon architecture
and donor package identity before using the Xcode 26 asset fallback. It
invokes the existing backed-up Intel host repair when these differ, then
installs and converts the matching device profiles. It restarts the disk
daemon only if its launchd job is registered. An absent job or an active
Xcode/Simulator can still require intervention. The installer does not create
an undocumented launchd job.

This changes system-wide developer frameworks when the repair runs.
Keep Xcode and Simulator closed during repair. A matching local Xcode 26.5
is required for this fallback. Validate runtime discovery and a complete
device build after installation. Framework checks alone do not prove that
the service is healthy.
