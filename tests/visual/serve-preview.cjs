// Run beside index.html with Node. The Web export is served only on this device.
const { createServer } = require('node:http');
const { createReadStream } = require('node:fs');
const { basename, extname, join } = require('node:path');

const mime = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm', '.png': 'image/png', '.pck': 'application/octet-stream',
};
const port = Number(process.env.MINING_PREVIEW_PORT || 8142);
createServer((request, response) => {
  const pathname = new URL(request.url, 'http://127.0.0.1').pathname;
  const name = pathname === '/' ? 'index.html' : pathname.slice(1);
  if (name !== basename(name) || !mime[extname(name)]) {
    response.writeHead(404).end();
    return;
  }
  const stream = createReadStream(join(__dirname, name));
  stream.once('open', () => {
    response.setHeader('Content-Type', mime[extname(name)]);
    stream.pipe(response);
  });
  stream.once('error', () => {
    if (response.headersSent) response.destroy();
    else response.writeHead(404).end();
  });
  response.once('close', () => stream.destroy());
}).listen(port, '127.0.0.1', () => console.log('http://127.0.0.1:' + port));
