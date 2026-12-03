// Open the page in <root> with the harness <harness> (a short timeout) and end as <mode> says: `close` closes the session,
// `eval` evaluates what throws, `exit` exits without closing it, `wait` prints "opened" and waits (to be interrupted).
import { pathToFileURL } from 'node:url';
const [harness, root, mode] = process.argv.slice(2);
const { openPage } = await import(pathToFileURL(harness));
const s = await openPage({ root, timeout: 5000 });
if (mode === 'exit') process.exit(3);
try {
  if (mode === 'eval') await s.eval('undefinedVariable');
  if (mode === 'wait') { console.log('opened'); await new Promise(() => setInterval(() => {}, 1000)); }
} finally {
  await s.close();
}
