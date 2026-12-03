// Open the page in <root> with the harness <harness>, print JSON of the value of <expression> (which may `await`) and
// the console log.
import { pathToFileURL } from 'node:url';
const [harness, root, expression] = process.argv.slice(2);
const { printFromPage } = await import(pathToFileURL(harness));
await printFromPage({ root }, async (s) => ({ value: await s.eval(`(async () => (${expression}))()`) }));
