const token = location.hash.slice(1);
history.replaceState(null, "", "/");
const status = document.querySelector("#status");
const count = document.querySelector("#count");
const awake = document.querySelector("#awake");
let workers = [], completed = 0, errors = 0, wakeLock = null;
const supported = Math.max(1, Math.min(navigator.hardwareConcurrency || 2, 4));
count.value = supported >= 4 ? "4" : supported >= 2 ? "2" : "1";
function render() {
  status.textContent = `${workers.length} workers · ${completed} completed · ${errors} errors`;
}
async function requestWakeLock() {
  if (!workers.length || !awake.checked || !("wakeLock" in navigator) ||
      document.visibilityState !== "visible" || wakeLock) return;
  try {
    wakeLock = await navigator.wakeLock.request("screen");
    wakeLock.addEventListener("release", () => { wakeLock = null; });
  } catch (_) {}
}
function releaseWakeLock() {
  if (wakeLock) { const current = wakeLock; wakeLock = null; current.release().catch(()=>{}); }
}
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") requestWakeLock();
});
awake.onchange = () => awake.checked ? requestWakeLock() : releaseWakeLock();
document.querySelector("#start").onclick = () => {
  if (!token || workers.length) return;
  for (let i=0; i<Number(count.value); i++) {
    const w = new Worker("/worker.js");
    w.onmessage = e => { if (e.data === "done") completed++; else errors++; render(); };
    w.onerror = () => { errors++; render(); };
    workers.push(w); w.postMessage(token);
  }
  requestWakeLock();
  render();
};
document.querySelector("#stop").onclick = () => {
  workers.forEach(w=>w.terminate()); workers=[]; releaseWakeLock(); render();
};
if (!token) status.textContent = "Open the pairing URL from the local helper.";
else fetch("/v1/info", {headers:{Authorization:"Bearer "+token}}).then(r=>{
  if (!r.ok) throw Error("Pairing expired");
  return r.json();
}).then(urls=>{
  document.querySelector("#pairs").textContent = "Phone pairing URLs (keep private):\n"+(urls||[]).join("\n");
}).catch(()=>{ status.textContent = "Connection failed. Reopen the pairing URL."; });
