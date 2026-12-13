// Chrome wraps callback exceptions in OperationError. Exercise the very same
// callback directly in the navigator-only page to check the original errors.
const native = typeof document.modelContext?.registerTool === "function";
const send = window.fetch;
const attempts = [];
let transport = send;
window.fetch = async (url, options) => {
  const attempt = {url, options};
  attempts.push(attempt);
  const response = await transport(url, options);
  attempt.status = response.status;
  return response;
};

function refuses(input, status = 0, message = "Invalid WebMCP input") {
  return refusesCall(call, input, status, message);
}

async function refusesCall(invoke, input, status = 0, message = "Invalid WebMCP input") {
  const before = attempts.length;
  try {
    await invoke(input);
  } catch (error) {
    if (attempts.length !== before + (status ? 1 : 0)) {
      throw Error("Unexpected fetch attempt count for " + JSON.stringify(input));
    }
    if (status && attempts.at(-1).status !== status) throw Error("Expected HTTP " + status);
    const expected = status ? "WebMCP request failed (" + status + ")" : message;
    const type = expected === "Invalid WebMCP input" ? TypeError : Error;
    if (native) {
      if (error.name !== "OperationError" || error.message !== "Tool execution failed.") throw error;
    } else if (error.constructor !== type || error.message !== expected) {
      throw error;
    }
    return;
  }
  throw Error("Accepted " + JSON.stringify(input));
}
