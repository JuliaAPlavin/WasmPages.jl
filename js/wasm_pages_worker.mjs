// The script of a page's Web Workers, each running the module of its name (`startWorker` of wasm_pages.mjs).
import { startWorker } from './wasm_pages.mjs';
startWorker();
