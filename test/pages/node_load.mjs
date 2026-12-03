// Load module `main` of the page built in <root> in Node with WasmPages' loader; print JSON of its exports' results.
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
const [root] = process.argv.slice(2);
const { load } = await import(pathToFileURL(join(root, 'wasm_pages.mjs')));
const ctx = await load('main');
const x = ctx.exports;
console.log(JSON.stringify({ add: x.add_c(2, 40), sum: Number(x.sum_c()), twice: x.twice(21), jspi: ctx.jspi,
                             page: ctx.page ?? null }));
