// WiFiDrop — compartir archivos y textos en la red local
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const QRCode = require('qrcode');

const PORT = Number(process.env.PORT) || 8080;
const PUBLIC = path.join(__dirname, 'public');
const STORE = path.join(os.tmpdir(), 'wifidrop');
const TTL_MS = 60 * 60 * 1000; // los archivos se borran a la hora
fs.mkdirSync(STORE, { recursive: true });

const clients = new Map(); // id -> { id, name, type, res }
const files = new Map();   // fid -> { path, name, size, mime, created }

const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml',
  '.json': 'application/json', '.webmanifest': 'application/manifest+json',
};

function lanIPs() {
  const out = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const i of list || []) if (i.family === 'IPv4' && !i.internal) out.push(i.address);
  }
  return out;
}
const urls = () => lanIPs().map(ip => `http://${ip}:${PORT}`);

function sse(res, event, data) { res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`); }
const peerList = () => [...clients.values()].map(({ id, name, type }) => ({ id, name, type }));
function broadcastPeers() { const p = peerList(); for (const c of clients.values()) sse(c.res, 'peers', p); }

function deliver(fromId, to, event, payload) {
  const from = clients.get(fromId);
  const sender = from ? { id: from.id, name: from.name, type: from.type } : { id: fromId, name: 'Desconocido', type: 'desktop' };
  const targets = to === 'all' ? [...clients.values()].filter(c => c.id !== fromId) : [clients.get(to)].filter(Boolean);
  for (const t of targets) sse(t.res, event, { ...payload, from: sender, at: Date.now() });
  return targets.length;
}

function json(res, code, obj) { res.writeHead(code, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(obj)); }
function readBody(req, limit = 1e6) {
  return new Promise((ok, fail) => {
    let s = ''; req.on('data', d => { s += d; if (s.length > limit) { fail(new Error('too big')); req.destroy(); } });
    req.on('end', () => ok(s)); req.on('error', fail);
  });
}

const server = http.createServer(async (req, res) => {
  const u = new URL(req.url, 'http://x');
  const q = Object.fromEntries(u.searchParams);
  try {
    // Canal de eventos en vivo (Server-Sent Events)
    if (u.pathname === '/events') {
      const id = (q.id || '').slice(0, 64);
      if (!id) return json(res, 400, { error: 'id' });
      res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
      res.write('retry: 2000\n\n');
      const old = clients.get(id); if (old) old.res.end();
      const me = { id, name: (q.name || 'Dispositivo').slice(0, 40), type: ['phone', 'tablet', 'desktop'].includes(q.type) ? q.type : 'desktop', res };
      clients.set(id, me);
      broadcastPeers();
      const ping = setInterval(() => res.write(': ping\n\n'), 20000);
      req.on('close', () => { clearInterval(ping); if (clients.get(id) === me) { clients.delete(id); broadcastPeers(); } });
      return;
    }

    if (u.pathname === '/api/rename' && req.method === 'POST') {
      const { id, name } = JSON.parse(await readBody(req));
      const c = clients.get(id); if (c && name) { c.name = String(name).slice(0, 40); broadcastPeers(); }
      return json(res, 200, { ok: true });
    }

    if (u.pathname === '/api/text' && req.method === 'POST') {
      const { from, to, text } = JSON.parse(await readBody(req));
      if (!text) return json(res, 400, { error: 'text' });
      const n = deliver(from, to, 'text', { text: String(text).slice(0, 100000) });
      return json(res, 200, { delivered: n });
    }

    // Subida en streaming: el cuerpo es el archivo crudo, va directo a disco
    if (u.pathname === '/api/upload' && req.method === 'POST') {
      const fid = crypto.randomBytes(12).toString('hex');
      const dest = path.join(STORE, fid);
      const out = fs.createWriteStream(dest);
      let aborted = false;
      req.on('aborted', () => { aborted = true; out.destroy(); fs.rm(dest, () => {}); });
      req.pipe(out);
      out.on('finish', () => {
        if (aborted) return;
        const meta = { path: dest, name: (q.name || 'archivo').slice(0, 255), size: fs.statSync(dest).size, mime: q.mime || 'application/octet-stream', created: Date.now() };
        files.set(fid, meta);
        const n = deliver(q.from, q.to, 'file', { fid, name: meta.name, size: meta.size, mime: meta.mime });
        json(res, 200, { fid, delivered: n });
      });
      out.on('error', e => json(res, 500, { error: e.message }));
      return;
    }

    const m = u.pathname.match(/^\/api\/file\/([a-f0-9]{24})$/);
    if (m) {
      const f = files.get(m[1]);
      if (!f || !fs.existsSync(f.path)) return json(res, 404, { error: 'El archivo expiró' });
      const disp = q.inline ? 'inline' : 'attachment';
      const headers = {
        'Content-Type': f.mime, 'Accept-Ranges': 'bytes',
        'Content-Disposition': `${disp}; filename*=UTF-8''${encodeURIComponent(f.name)}`,
      };
      const range = req.headers.range && req.headers.range.match(/bytes=(\d*)-(\d*)/);
      if (range) {
        const start = range[1] ? Number(range[1]) : 0;
        const end = range[2] ? Math.min(Number(range[2]), f.size - 1) : f.size - 1;
        res.writeHead(206, { ...headers, 'Content-Range': `bytes ${start}-${end}/${f.size}`, 'Content-Length': end - start + 1 });
        return fs.createReadStream(f.path, { start, end }).pipe(res);
      }
      res.writeHead(200, { ...headers, 'Content-Length': f.size });
      return fs.createReadStream(f.path).pipe(res);
    }

    if (u.pathname === '/api/info') {
      const list = urls();
      const qr = list[0] ? await QRCode.toString(list[0], { type: 'svg', margin: 1 }) : '';
      return json(res, 200, { urls: list, qr });
    }

    // Archivos estáticos
    const rel = u.pathname === '/' ? 'index.html' : u.pathname.slice(1);
    const file = path.normalize(path.join(PUBLIC, rel));
    if (!file.startsWith(PUBLIC) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) return json(res, 404, { error: 'no encontrado' });
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream' });
    fs.createReadStream(file).pipe(res);
  } catch (e) {
    if (!res.headersSent) json(res, 500, { error: e.message });
  }
});

// Limpieza de archivos viejos
setInterval(() => {
  const now = Date.now();
  for (const [fid, f] of files) if (now - f.created > TTL_MS) { fs.rm(f.path, () => {}); files.delete(fid); }
}, 5 * 60 * 1000);

server.requestTimeout = 0; // permitir subidas grandes y lentas
server.listen(PORT, '0.0.0.0', async () => {
  const list = urls();
  console.log('\n  WiFiDrop listo. Abrí en cualquier dispositivo de esta red:\n');
  for (const l of list) console.log('   ' + l);
  if (list[0]) console.log('\n' + await QRCode.toString(list[0], { type: 'terminal', small: true }));
});
