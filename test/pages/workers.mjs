// The driver of the test page of Web Workers (`wasm_pages_worker.mjs`): what the workers of modules `echo`, `failing`
// and `failing_nofail` replied, in `wasmPages.results`.
const start = (name) => new Worker(new URL('wasm_pages_worker.mjs', import.meta.url), { type: 'module', name });

// the first `n` messages of worker `w`, or its error event's message
const replies = (w, n) => new Promise((resolve) => {
  const got = [];
  w.onmessage = ({ data }) => { got.push(data); if (got.length === n) resolve(got); };
  w.onerror = (e) => { e.preventDefault(); resolve({ error: e.message }); };
});

export async function run(ctx) {
  const echo = start('echo'), failing = start('failing'), nofail = start('failing_nofail');
  const echoed = replies(echo, 100), failed = replies(failing, 1), errored = replies(nofail, 1);
  // sent before the worker loaded its module
  for (let i = 0; i < 100; i++) echo.postMessage(i);
  ctx.page.results = { echo: await echoed, failing: await failed, nofail: await errored };
}
