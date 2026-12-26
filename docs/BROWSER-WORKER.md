# Experimental browser worker

The optional worker uses a Go HTTPS broker on the Mac and Go WebAssembly
inside independent browser Web Workers. The default Xcode launch remains local.
The adapter handles A64 ADD/SUB immediate and shifted register, MOV wide, and logical shifted register instructions. It samples
one in 4096 eligible interpreter calls and falls back to Hao when unavailable
or late. The local Hao result participates in first valid result selection,
so it will generally win over a phone on the network. Hao checks returned state against its reference interpreter before
accepting it. JIT blocks do not currently use this adapter.

## Use

1. Install the updated installer payload and quit Xcode.
2. Select **Start with Browser Worker** in the installer.
3. The Mac opens the pairing page. Copy a phone pairing URL onto the phone
   on the same trusted LAN. Check the URL and the certificate warning.
4. Select the number of workers and press **Start** in the phone browser.
   Keep the page in the foreground. Mobile browsers may suspend background tabs.
5. Use **Stop Worker** to stop the broker. Relaunch Xcode to detach the adapter.

The broker uses an ephemeral self-signed certificate. The browser may require
an explicit certificate exception. Pairing URLs contain a bearer secret.
Share them only with trusted devices and do not post the worker log. The
listener binds to the LAN while enabled. The local adapter uses a private
Unix socket. No source files or executable pages are sent, although register
values can contain sensitive data. Use a trusted network.

## CLI

After installation, run
`"$HOME/Library/Application Support/Intel-Hao-Xcode27/browser-tools/hao-workerctl" start`.
Use `status`, `pair` or `stop` with the same command. When already running,
the pairing URL is in `~/Library/Logs/Intel-Hao-Xcode27/browser-worker.log`.
Start Xcode through its Hao launcher after enabling the worker.

## Build and verification

Run `bash scripts/build-browser-worker.sh` with Go and Apple Command Line Tools.
The installer build bundles the resulting helper, WASM and adapter.
Run `python3 scripts/test-browser-worker.py` for a loopback integration smoke.
This test uses a simulated browser client and requires local socket access.
The WASM entry point can also be exercised in Node.

The worker is an experiment. Network latency can outweigh any benefit, and
this does not translate Apple frameworks or implement CoreSimulator. Full
Xcode builds, mobile browser pairing, and library validation in the installed
Xcode process remain to be verified on a real installation. Hao falls back
locally when the adapter cannot load or the broker does not respond.

## HomeCluster connection patterns

The browser interface follows the HomeCluster browser worker design found in
HomeCluster 0.5.0: independent Web Workers, hardware concurrency detection,
screen wake lock and reconnect with backoff. The Hao broker uses its own
protocol and pairing token. Existing HomeCluster workers cannot register
directly with this broker.
