const [captured] = capturedTools;
const call = input => captured.execute(input);
const valid = {
  int8: -1, int16: -1, int32: -1, byte: 1, uint16: 1, uint32: 1,
  signed: -1, unsigned: 1, int128: -1, uint128: 1, single: 0.5, double: -0.25
};
const max = Number.MAX_SAFE_INTEGER;
const bounds = {
  int8: [-128, 127], int16: [-32768, 32767], int32: [-2147483648, 2147483647],
  byte: [0, 255], uint16: [0, 65535], uint32: [0, 4294967295],
  signed: [-max, max], unsigned: [0, max], int128: [-max, max], uint128: [0, max],
  single: [-max, max], double: [-max, max]
};

async function roundTrip(input) {
  const before = attempts.length;
  const decoded = await call(input);
  if (attempts.length !== before + 1 || attempts.at(-1).status !== 200 ||
      attempts.at(-1).options.body !== JSON.stringify(input)) {
    throw Error("Wrong request for " + JSON.stringify(input));
  }
  return decoded;
}

for (const [key, [low, high]] of Object.entries(bounds)) {
  const field = captured.inputSchema.properties[key];
  const integer = key !== "single" && key !== "double";
  if (field.type !== (integer ? "integer" : "number") ||
      field.minimum !== low || field.maximum !== high) throw Error("Wrong schema for " + key);
  for (const value of [low, high, valid[key]]) {
    const input = {...valid, [key]: value};
    const decoded = await roundTrip(input);
    const expected = key === "single" ? Math.fround(value) : value;
    if (typeof decoded[key] !== "number" ||
        (key === "single" ? Math.fround(decoded[key]) : decoded[key]) !== expected) {
      throw Error("Failed round trip for " + JSON.stringify(input));
    }
  }
  for (const value of [low - 1, high + 1, null, "1", ...(integer ? [0.5] : [])]) {
    await refuses({...valid, [key]: value});
  }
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
const echo = await roundTrip(query);
if (echo.filter.tags[0] !== "story" || echo.weight !== 0.25 || echo.archived !== true) {
  throw Error("Lost optional input");
}
// Crystal omits nil fields on output. The request body above distinguishes
// explicit null from omission before either is decoded as nil.
for (const optional of [{}, {filter: null}, {weight: null}, {filter: null, weight: null}]) {
  const decoded = await roundTrip({...valid, ...optional});
  if ("filter" in decoded || "weight" in decoded || decoded.archived !== false) {
    throw Error("Wrong nil or default value for " + JSON.stringify(optional));
  }
}
for (const weight of [-max, max]) {
  if ((await roundTrip({...query, weight})).weight !== weight) throw Error("Lost weight limit");
}
for (const tags of [[], [""], ["first", "second"], ["\uD7FF", "\uD800\uDC00", "\uDBFF\uDFFF", "\uE000"]]) {
  const decoded = await roundTrip({...query, filter: {tags}, archived: false});
  if (JSON.stringify(decoded.filter.tags) !== JSON.stringify(tags) || decoded.archived !== false) {
    throw Error("Lost tags or explicit false");
  }
}
for (const input of [undefined, null, [], "object"]) await refuses(input);
// JSON.stringify writes null for a hole. Even an inherited item is not an
// element supplied by the caller.
const gap = ["first", "middle", "last"];
delete gap[1];
for (const tags of [Array(1), gap, Object.setPrototypeOf(Array(1), ["inherited"])]) {
  await refuses({...query, filter: {tags}});
}
for (const invalid of [{filter: []}, {filter: {}}, {filter: {tags: [], extra: 1}},
    {filter: {tags: null}}, {filter: {tags: 1}}, {filter: {tags: [null]}},
    {filter: {tags: [1]}}, {filter: {tags: ["ok", 1]}}, {weight: "1"},
    {weight: -max - 1}, {weight: max + 1}, {weight: 1e20}, {archived: 1}, {archived: null}]) {
  await refuses({...query, ...invalid});
}
// UTF-16 code units at both ends of each surrogate range require a partner.
for (const tag of ["\uD800", "\uDBFF", "\uDC00", "\uDFFF", "a\uD800b", "\uDC00\uD800"]) {
  await refuses({...query, filter: {tags: ["ok", tag]}});
}
// A required property must survive JSON serialization.
const hidden = Object.defineProperty({}, "tags", {value: ["ok"]});
await refuses({...query, filter: hidden});
// A nested serializer must not replace validated elements on the wire.
let reads = 0;
const tags = ["first", "second"];
Object.defineProperty(tags, 0, {get() { return ++reads === 1 ? "first" : null; }});
Object.defineProperty(tags, "toJSON", {value: () => [null]});
const nested = await call({...query, filter: {tags}});
if (reads !== 1 || nested.filter.tags.join() !== "first,second" ||
    !attempts.at(-1).options.body.includes('"tags":["first","second"]')) {
  throw Error("Callback did not preserve the validated nested array");
}
return true;
