// Open the page in <root> with the harness <harness>, given an `init` script and a `ready` expression; give its file
// input <file> and a wheel event; print JSON of what the page saw and the console log once its worker logged.
import { pathToFileURL } from 'node:url';
const [harness, root, file] = process.argv.slice(2);
const { openPage } = await import(pathToFileURL(harness));
const s = await openPage({ root, init: 'window.fromInit = 1;', ready: 'window.loaded === true' });
try {
  await s.setFiles('#files', [file]);
  await s.move(10, 10);
  await s.wheel(-120);
  const value = await s.waitFor('window.seen.files !== null && window.seen.wheel !== null && window.seen');
  for (let t = 0; !s.logs.includes('[log] from the worker') && t < 100; t++) await new Promise((r) => setTimeout(r, 100));
  console.log(JSON.stringify({ value, logs: s.logs }));
} finally {
  await s.close();
}
