// A foreign import library with a suspending import.
export const suspendingImports = (host) => ({
  later: new WebAssembly.Suspending(async (x) => { await new Promise((r) => setTimeout(r, 1)); return x + 1; }),
});
