// The driver of the test page of JavaScript Promise Integration: loads the module `suspending`.
import { load } from './wasm_pages.mjs';

export async function run(ctx) {
  const s = await load('suspending', { imports: () => ({ loadlib: { base: () => 100 } }) });
  const promise = s.exports.later_plus(1);
  ctx.page.results = {
    one: ctx.exports.one(), jspi: [ctx.jspi, s.jspi], promise: promise instanceof Promise, later: await promise,
    fromLoad: await s.exports.from_load(),
  };
}
