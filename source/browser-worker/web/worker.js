importScripts("/wasm_exec.js");
async function run(token) {
  const go = new Go();
  const response = await fetch("/leaf.wasm");
  const {instance} = await WebAssembly.instantiate(await response.arrayBuffer(), go.importObject);
  go.run(instance).catch(()=>postMessage("error"));
  const headers = {Authorization:"Bearer "+token};
  let delay = 250;
  while (true) {
    try {
      const r = await fetch("/v1/job", {headers});
      if (r.status === 204) { delay = 250; continue; }
      if (r.status === 401 || r.status === 403) {
        postMessage("Pairing expired. Reopen the pairing URL.");
        return;
      }
      if (!r.ok) throw Error("poll");
      const job = await r.json();
      const bytes = Uint8Array.from(atob(job.data), c=>c.charCodeAt(0));
      const out = globalThis.haoLeaf(bytes);
      if (!out) { postMessage("error"); continue; }
      let binary = ""; for (const byte of out) binary += String.fromCharCode(byte);
      const result = await fetch("/v1/result", {method:"POST", headers:{...headers,"Content-Type":"application/json"},
        body:JSON.stringify({id:job.id,data:btoa(binary)})});
      postMessage(result.ok ? "done" : "expired");
      delay = 250;
    } catch (_) {
      postMessage("error");
      await new Promise(r=>setTimeout(r,delay));
      delay = Math.min(delay * 2, 8000);
    }
  }
}
onmessage = e => run(e.data).catch(()=>postMessage("error"));
