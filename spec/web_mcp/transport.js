const call = input => captured.execute(input);
const valid = {byte: 1, signed: -1, unsigned: 1, single: 0.5, double: -0.25};
const max = Number.MAX_SAFE_INTEGER;
const bounds = {byte: [0, 255], signed: [-max, max], unsigned: [0, max],
  single: [-max, max], double: [-max, max]};
for (const [key, [low, high]] of Object.entries(bounds)) {
  const field = captured.inputSchema.properties[key];
  if (field.minimum !== low || field.maximum !== high) throw Error("Wrong bounds for " + key);
  for (const value of [low, high, valid[key]]) {
    const input = {...valid, [key]: value};
    const before = attempts.length;
    const decoded = await call(input);
    const expected = key === "single" ? Math.fround(value) : value;
    if (attempts.length !== before + 1 || attempts.at(-1).status !== 200 ||
        attempts.at(-1).options.body !== JSON.stringify(input) ||
        (key === "single" ? Math.fround(decoded[key]) : decoded[key]) !== expected) {
      throw Error("Failed round trip for " + JSON.stringify(input));
    }
  }
  await refuses({...valid, [key]: low - 1});
  await refuses({...valid, [key]: high + 1});
  const missing = {...valid};
  delete missing[key];
  await refuses(missing);
}
for (const key of ["single", "double"]) {
  for (const value of [1e20, -1e20, 3.5e38, -3.5e38, Infinity, -Infinity, NaN]) {
    await refuses({...valid, [key]: value});
  }
}
const query = {...valid, filter: {tags: ["story"]}, weight: 0.25, archived: true};
const echo = await call(query);
if (echo.filter.tags[0] !== "story" || echo.weight !== 0.25 || echo.archived !== true) {
  throw Error("Lost optional input");
}
for (const invalid of [{filter: []}, {filter: {}}, {filter: {tags: 1}}, {filter: {tags: [1]}},
    {weight: "1"}, {weight: 1e20}, {archived: 1}]) {
  await refuses({...query, ...invalid});
}
return true;
