// A JS part with a suspending import.
export const imports = () => ({
  testsuspart: { later: new WebAssembly.Suspending(async (x) => { await new Promise((r) => setTimeout(r, 1)); return x + 10; }) },
});
