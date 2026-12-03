// The driver of the test page of "c" imports: their results and tiers, in `wasmPages.results`.
export const imports = () => ({ c: { test_page_twice: (x) => 2 * x } });

export function run(ctx) {
  const x = ctx.exports, C = ctx.C, raw = ctx.cExports;
  const t0 = Date.now(), now = x.date_now(), t1 = Date.now();
  ctx.page.results = {
    add: x.add_c(2, 40), sum: Number(x.sum_c()), now: [t0, now, t1], twice: x.twice(21),
    // [a Wasm export of the C module, a function of its JavaScript]
    tiers: Object.fromEntries(['add', 'emscripten_date_now', 'test_page_twice'].map((n) =>
      [n, [n in raw, typeof C['_' + n] === 'function']])),
  };
}
