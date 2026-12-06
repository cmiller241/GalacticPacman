// tools/serve.mjs — tiny static file server for the web build.
//   node tools/serve.mjs [port]     then open http://localhost:8080
// Also lets tools/map-editor.html (http://localhost:8080/tools/map-editor.html)
// save lua/levels/MapLayout.lua straight back to disk — from this machine only.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const port = Number(process.argv[2]) || 8080;
const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.svg': 'image/svg+xml',
  '.wav': 'audio/wav', '.mp3': 'audio/mpeg', '.ogg': 'audio/ogg', '.json': 'application/json', '.map': 'application/json',
};
const MAP_LAYOUT = path.join(root, 'lua', 'levels', 'MapLayout.lua');
const isLocal = (req) => ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(req.socket.remoteAddress);

http.createServer((req, res) => {
  if (req.method === 'POST' && req.url === '/__save/map-layout') {
    if (!isLocal(req)) { res.writeHead(403); res.end('Local only'); return; }
    let body = '';
    req.setEncoding('utf8');
    req.on('data', (chunk) => {
      body += chunk;
      if (body.length > 2_000_000) { res.writeHead(413); res.end(); req.destroy(); }
    });
    req.on('end', () => {
      if (!body.trimStart().startsWith('--') && !body.trimStart().startsWith('return')) {
        res.writeHead(400); res.end('Not a layout file'); return;
      }
      fs.writeFile(MAP_LAYOUT, body, (err) => {
        res.writeHead(err ? 500 : 200, { 'Content-Type': 'text/plain' });
        res.end(err ? String(err) : 'saved');
      });
    });
    return;
  }
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p.endsWith('/')) p += 'index.html';
  const file = path.join(root, p);
  if (!file.startsWith(root)) { res.writeHead(403); res.end(); return; }
  fs.readFile(file, (err, data) => {
    if (err) { res.writeHead(404); res.end('Not found'); return; }
    res.writeHead(200, { 'Content-Type': types[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(data);
  });
}).listen(port, () => console.log(`Serving ${root} at http://localhost:${port}`));
