// WiFiDrop — cliente
const $ = s => document.querySelector(s);

const ICONS = {
  phone: '<svg viewBox="0 0 24 24"><rect x="6" y="2" width="12" height="20" rx="2"/><path d="M11 18h2"/></svg>',
  tablet: '<svg viewBox="0 0 24 24"><rect x="4" y="2" width="16" height="20" rx="2"/><path d="M11 18h2"/></svg>',
  desktop: '<svg viewBox="0 0 24 24"><rect x="2" y="4" width="20" height="13" rx="2"/><path d="M8 21h8M12 17v4"/></svg>',
  all: '<svg viewBox="0 0 24 24"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/></svg>',
  download: '<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3"/></svg>',
  copy: '<svg viewBox="0 0 24 24"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>',
  check: '<svg viewBox="0 0 24 24"><path d="M20 6 9 17l-5-5"/></svg>',
  x: '<svg viewBox="0 0 24 24"><path d="M18 6 6 18M6 6l12 12"/></svg>',
  file: '<svg viewBox="0 0 24 24"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6"/></svg>',
  video: '<svg viewBox="0 0 24 24"><rect x="2" y="5" width="15" height="14" rx="2"/><path d="m22 7-5 5 5 5z"/></svg>',
  audio: '<svg viewBox="0 0 24 24"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>',
  zip: '<svg viewBox="0 0 24 24"><path d="M21 8v13H3V8M1 3h22v5H1zM10 12h4"/></svg>',
  msg: '<svg viewBox="0 0 24 24"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>',
};
const COLORS = ['#0ea5e9', '#8b5cf6', '#f97316', '#10b981', '#ef4444', '#eab308', '#ec4899', '#14b8a6', '#6366f1'];
const ANIMALS = ['Zorro', 'Búho', 'Panda', 'Tigre', 'Delfín', 'Koala', 'Lobo', 'Pingüino', 'Halcón', 'Gato', 'Oso', 'Ciervo', 'Puma', 'Cóndor'];
const TRAITS = ['Azul', 'Veloz', 'Dorado', 'Sabio', 'Feliz', 'Valiente', 'Tranquilo', 'Brillante', 'Ágil', 'Curioso'];

// Almacenamiento local seguro (puede no estar disponible)
const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { localStorage.setItem(k, v); } catch {} },
};
const pick = a => a[Math.floor(Math.random() * a.length)];
const hash = s => [...s].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7);
const colorFor = id => COLORS[hash(id) % COLORS.length];
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
function fmtSize(b) { const u = ['B', 'KB', 'MB', 'GB']; let i = 0; while (b >= 1024 && i < 3) { b /= 1024; i++; } return `${b.toFixed(i ? 1 : 0)} ${u[i]}`; }
function deviceType() {
  const ua = navigator.userAgent;
  if (/iPad|Tablet/i.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) || (/Android/i.test(ua) && !/Mobile/i.test(ua))) return 'tablet';
  if (/Mobi|iPhone|Android/i.test(ua)) return 'phone';
  return 'desktop';
}

const me = {
  id: store.get('wd_id') || (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + Date.now()),
  name: store.get('wd_name') || `${pick(ANIMALS)} ${pick(TRAITS)}`,
  type: deviceType(),
};
store.set('wd_id', me.id); store.set('wd_name', me.name);

let peers = [];
let target = null;           // a quién le vamos a enviar ('all' o id)
const progress = {};         // id destino -> 0..1
let unread = 0;

function avatarHTML(id, type, cls = '') {
  const bg = id === 'all' ? '' : `style="background:${colorFor(id)}"`;
  return `<span class="avatar ${cls}" ${bg}>${ICONS[id === 'all' ? 'all' : type]}</span>`;
}

function renderMe() {
  $('#meName').textContent = me.name;
  $('#meAvatar').outerHTML = avatarHTML(me.id, me.type, 'sm').replace('class="avatar sm"', 'id="meAvatar" class="avatar sm"');
}

function renderPeers() {
  const others = peers.filter(p => p.id !== me.id);
  const list = others.length > 1 ? [{ id: 'all', name: 'Todos', type: 'all' }, ...others] : others;
  $('#peers').innerHTML = list.map(p => {
    const pr = progress[p.id];
    const C = 2 * Math.PI * 52;
    const ring = pr != null ? `<svg class="ring" viewBox="0 0 112 112"><circle class="bg" cx="56" cy="56" r="52"/><circle class="fg" cx="56" cy="56" r="52" stroke-dasharray="${C}" stroke-dashoffset="${C * (1 - pr)}"/></svg><span class="pct">${Math.round(pr * 100)}%</span>` : '';
    return `<button class="peer ${p.id === 'all' ? 'all' : ''}" data-id="${esc(p.id)}">
      ${avatarHTML(p.id, p.type).replace('</span>', ring + '</span>')}
      <span class="peer-name">${esc(p.name)}</span></button>`;
  }).join('');
}

// ---------- Conexión en vivo ----------
function connect() {
  const es = new EventSource(`/events?id=${encodeURIComponent(me.id)}&name=${encodeURIComponent(me.name)}&type=${me.type}`);
  es.addEventListener('peers', e => { peers = JSON.parse(e.data); renderPeers(); });
  es.addEventListener('text', e => receive({ kind: 'text', ...JSON.parse(e.data) }));
  es.addEventListener('file', e => receive({ kind: 'file', ...JSON.parse(e.data) }));
  es.onerror = () => { peers = []; renderPeers(); };
}

// ---------- Envío ----------
function openSheet(id) {
  target = id;
  const p = id === 'all' ? { id: 'all', name: 'Todos', type: 'all' } : peers.find(x => x.id === id);
  if (!p) return;
  $('#sheetAvatar').outerHTML = avatarHTML(p.id, p.type, 'sm').replace('class="avatar sm"', 'id="sheetAvatar" class="avatar sm"');
  $('#sheetName').textContent = p.name;
  $('#textBox').hidden = true;
  $('#sheet').hidden = false;
}

function uploadOne(file, to) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    const qs = new URLSearchParams({ from: me.id, to, name: file.name || 'archivo', mime: file.type || 'application/octet-stream' });
    xhr.open('POST', '/api/upload?' + qs);
    xhr.upload.onprogress = e => { if (e.lengthComputable) { progress[to] = e.loaded / e.total; renderPeers(); } };
    xhr.onload = () => xhr.status === 200 ? resolve(JSON.parse(xhr.responseText)) : reject(new Error(xhr.statusText));
    xhr.onerror = () => reject(new Error('red'));
    xhr.send(file);
  });
}

async function sendFiles(files, to) {
  files = [...files]; if (!files.length || !to) return;
  $('#sheet').hidden = true;
  for (const f of files) {
    try { await uploadOne(f, to); toast(ICONS.check, f.name); }
    catch { toast(ICONS.x, f.name, true); }
  }
  delete progress[to]; renderPeers();
}

async function sendText(text, to) {
  if (!text.trim()) return;
  const r = await fetch('/api/text', { method: 'POST', body: JSON.stringify({ from: me.id, to, text }) });
  $('#sheet').hidden = true; $('#textInput').value = '';
  r.ok ? toast(ICONS.check, '💬') : toast(ICONS.x, '💬', true);
}

// ---------- Recepción ----------
const received = [];
function receive(item) {
  received.unshift(item);
  renderInbox();
  if ($('#inbox').hidden) { unread++; updateBadge(); }
  navigator.vibrate?.(80);
  const label = item.kind === 'text' ? item.text.slice(0, 40) : item.name;
  toast(item.kind === 'text' ? ICONS.msg : ICONS.download, `${item.from.name}: ${label}`, false, () => openInbox());
}
function updateBadge() { $('#badge').hidden = !unread; $('#badge').textContent = unread; }

function linkify(s) { return esc(s).replace(/(https?:\/\/[^\s<]+)/g, '<a href="$1" target="_blank" rel="noopener">$1</a>'); }
function fileIcon(mime, name) {
  if (mime.startsWith('video/')) return ICONS.video;
  if (mime.startsWith('audio/')) return ICONS.audio;
  if (/\.(zip|rar|7z|tar|gz)$/i.test(name)) return ICONS.zip;
  return ICONS.file;
}

function renderInbox() {
  $('#items').innerHTML = received.map((it, i) => {
    const meta = `<div class="meta">${avatarHTML(it.from.id, it.from.type, 'sm').replace('avatar sm', 'avatar sm" style="width:20px;height:20px;background:' + colorFor(it.from.id))}${esc(it.from.name)}${it.kind === 'file' ? ' · ' + fmtSize(it.size) : ''}</div>`;
    if (it.kind === 'text') {
      return `<div class="item"><div class="thumb">${ICONS.msg}</div><div class="info"><div class="text">${linkify(it.text)}</div>${meta}</div>
        <button class="act" data-copy="${i}" title="Copiar">${ICONS.copy}</button></div>`;
    }
    const url = `/api/file/${it.fid}`;
    const thumb = it.mime.startsWith('image/') ? `<img src="${url}?inline=1" alt="">` : fileIcon(it.mime, it.name);
    return `<div class="item"><a class="thumb" href="${url}?inline=1" target="_blank">${thumb}</a><div class="info"><div class="title">${esc(it.name)}</div>${meta}</div>
      <a class="act" href="${url}" download="${esc(it.name)}" title="Descargar">${ICONS.download}</a></div>`;
  }).join('');
}
function openInbox() { $('#inbox').hidden = false; unread = 0; updateBadge(); }

async function copyText(text, btn) {
  let ok = false;
  try { await navigator.clipboard.writeText(text); ok = true; } catch {
    // En http (no seguro) el portapapeles moderno no está disponible
    const ta = document.createElement('textarea'); ta.value = text; ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta); ta.select(); try { ok = document.execCommand('copy'); } catch {} ta.remove();
  }
  if (ok) { btn.innerHTML = ICONS.check; setTimeout(() => btn.innerHTML = ICONS.copy, 1200); }
}

function toast(icon, text, err = false, onClick) {
  const el = document.createElement('div');
  el.className = 'toast' + (err ? ' err' : '');
  el.innerHTML = icon + `<span>${esc(text)}</span>`;
  if (onClick) el.onclick = () => { onClick(); el.remove(); };
  $('#toasts').appendChild(el);
  setTimeout(() => el.remove(), 3500);
}

// ---------- QR / info ----------
async function loadInfo() {
  try {
    const { urls, qr } = await (await fetch('/api/info')).json();
    const url = urls.find(u => u.includes(location.hostname)) || urls[0] || location.origin;
    $('#emptyQR').innerHTML = $('#qrBig').innerHTML = qr;
    $('#emptyURL').textContent = $('#qrURL').textContent = url;
  } catch {}
}

// ---------- Eventos de UI ----------
$('#peers').addEventListener('click', e => { const b = e.target.closest('.peer'); if (b) openSheet(b.dataset.id); });
$('#actFile').onclick = () => $('#fileInput').click();
$('#actPhoto').onclick = () => $('#photoInput').click();
$('#fileInput').onchange = e => { sendFiles(e.target.files, target); e.target.value = ''; };
$('#photoInput').onchange = e => { sendFiles(e.target.files, target); e.target.value = ''; };
$('#actText').onclick = () => { $('#textBox').hidden = false; $('#textInput').focus(); };
$('#sendText').onclick = () => sendText($('#textInput').value, target);
$('#textInput').addEventListener('keydown', e => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) $('#sendText').click(); });
$('#btnInbox').onclick = openInbox;
$('#btnQR').onclick = () => $('#qrModal').hidden = false;
$('#clearInbox').onclick = () => { received.length = 0; renderInbox(); };
$('#items').addEventListener('click', e => { const b = e.target.closest('[data-copy]'); if (b) copyText(received[b.dataset.copy].text, b); });
document.querySelectorAll('.overlay').forEach(o => o.addEventListener('click', e => { if (e.target === o) o.hidden = true; }));
document.addEventListener('keydown', e => { if (e.key === 'Escape') document.querySelectorAll('.overlay').forEach(o => o.hidden = true); });

$('#me').onclick = async () => {
  const n = prompt('Nombre de este dispositivo', me.name);
  if (!n || !n.trim()) return;
  me.name = n.trim().slice(0, 40); store.set('wd_name', me.name); renderMe();
  fetch('/api/rename', { method: 'POST', body: JSON.stringify({ id: me.id, name: me.name }) });
};

// Arrastrar y soltar (computadora): soltar sobre un dispositivo
let dragDepth = 0;
document.addEventListener('dragenter', e => { if (e.dataTransfer?.types.includes('Files')) { dragDepth++; $('#dropHint').hidden = false; } });
document.addEventListener('dragleave', () => { if (--dragDepth <= 0) { dragDepth = 0; $('#dropHint').hidden = true; } });
document.addEventListener('dragover', e => {
  e.preventDefault();
  document.querySelectorAll('.peer').forEach(p => p.classList.toggle('drag', p.contains(e.target)));
});
document.addEventListener('drop', e => {
  e.preventDefault(); dragDepth = 0; $('#dropHint').hidden = true;
  const p = e.target.closest('.peer');
  document.querySelectorAll('.peer.drag').forEach(x => x.classList.remove('drag'));
  if (p && e.dataTransfer.files.length) sendFiles(e.dataTransfer.files, p.dataset.id);
  else if (e.dataTransfer.files.length) toast(ICONS.x, 'Soltalo sobre un dispositivo', true);
});

// Pegar (Ctrl+V) con el panel abierto: envía archivos o texto del portapapeles
document.addEventListener('paste', e => {
  if ($('#sheet').hidden || !target || e.target === $('#textInput')) return;
  const files = e.clipboardData.files;
  if (files.length) sendFiles(files, target);
  else { const t = e.clipboardData.getData('text'); if (t) sendText(t, target); }
});

renderMe(); renderPeers(); loadInfo(); connect();
