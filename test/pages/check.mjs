// Open the page in <root> with the harness <harness>, print JSON of the value of <expression> (which may `await`) and
// the console log.
import { pathToFileURL } from 'node:url';
const [harness, root, expression] = process.argv.slice(2);
const { openPage } = await import(pathToFileURL(harness));
const s = await openPage({ root });
try {
  console.log(JSON.stringify({ value: await s.eval(`(async () => (${expression}))()`), logs: s.logs }));
} finally {
  await s.close();
}
