// The driver of the test workers' modules: each message `x` answered by the module's `plus_one(x)`; failures outside
// `run` posted as `{ failed }`.
export function run(ctx) {
  onmessage = ({ data }) => postMessage(ctx.exports.plus_one(data));
}

export const fail = (what, err) => postMessage({ failed: `${what}: ${err}` });
