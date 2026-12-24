// A small web app that follows the platform's rules: it listens on PORT, answers
// /healthz, and takes its settings from environment variables.
const http = require("node:http");

const server = http.createServer((req, res) => {
  if (req.url === "/healthz") return res.end("ok\n");
  res.end(`Hello from ${process.env.APP_ENV || "my computer"}\n`);
});

if (require.main === module) {
  server.listen(process.env.PORT || 8080);
  process.on("SIGTERM", () => server.close(() => process.exit(0)));
}
module.exports = server;
