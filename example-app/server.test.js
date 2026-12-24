const test = require("node:test");
const assert = require("node:assert");
const server = require("./server.js");

test("answers the health check", async () => {
  await new Promise((done) => server.listen(0, done));
  const res = await fetch(`http://127.0.0.1:${server.address().port}/healthz`);
  assert.equal(res.status, 200);
  server.close();
  server.closeAllConnections();
});
