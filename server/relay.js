// Zero-dependency TCP relay server for Friday Night Funkin': Idiots Galore.
// Pairs two players by Room Code (1 host + 1 guest) and forwards line-delimited JSON.
// Deploy to Railway, then enable Settings -> Networking -> TCP Proxy on the same port.

const net = require('net');

const PORT = parseInt(process.env.PORT || '25566', 10);
const HOST = '0.0.0.0';
const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/** @type {Map<string, { host: net.Socket | null, guest: net.Socket | null, createdAt: number }>} */
const rooms = new Map();

function generateCode() {
  for (let attempt = 0; attempt < 100; attempt++) {
    let code = '';
    for (let i = 0; i < 6; i++) {
      code += CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)];
    }
    if (!rooms.has(code)) return code;
  }
  return String(Date.now()).slice(-6);
}

function normalizeCode(raw) {
  if (typeof raw !== 'string') return '';
  return raw.trim().toUpperCase().replace(/[^A-Z0-9_-]/g, '').slice(0, 12);
}

function sendJson(socket, obj) {
  if (!socket || socket.destroyed || !socket.writable) return;
  try {
    socket.write(JSON.stringify(obj) + '\n');
  } catch (_) {}
}

function cleanupSocket(socket) {
  const code = socket._roomCode;
  if (!code) return;
  socket._roomCode = null;
  const room = rooms.get(code);
  if (!room) return;

  const peer = room.host === socket ? room.guest : room.host;
  if (room.host === socket) room.host = null;
  if (room.guest === socket) room.guest = null;

  if (peer && !peer.destroyed) {
    peer._roomCode = null;
    sendJson(peer, { type: 'relay_peer_left', room: code, reason: 'Partner disconnected' });
  }

  if (!room.host && !room.guest) {
    rooms.delete(code);
    console.log(`[ROOM] Closed ${code} (active: ${rooms.size})`);
  }
}

const server = net.createServer((socket) => {
  socket.setNoDelay(true);
  socket.setEncoding('utf8');
  socket._buffer = '';
  socket._roomCode = null;
  socket._isHost = false;
  socket._firstChunk = true;

  socket.on('data', (chunk) => {
    // Respond politely if Railway's HTTP health check hits this port
    if (socket._firstChunk) {
      socket._firstChunk = false;
      if (chunk.startsWith('GET ') || chunk.startsWith('HEAD ')) {
        const body = `Idiots Galore TCP relay online. Active rooms: ${rooms.size}\n`;
        socket.write(
          `HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: ${Buffer.byteLength(body)}\r\nConnection: close\r\n\r\n${body}`
        );
        socket.end();
        return;
      }
    }

    socket._buffer += chunk;
    if (socket._buffer.length > 4 * 1024 * 1024) {
      sendJson(socket, { type: 'relay_error', error: 'Message too large' });
      socket.destroy();
      return;
    }

    let nl;
    while ((nl = socket._buffer.indexOf('\n')) !== -1) {
      const line = socket._buffer.slice(0, nl).trim();
      socket._buffer = socket._buffer.slice(nl + 1);
      if (!line) continue;

      // Once paired inside a room, forward raw lines directly with minimal overhead
      if (socket._roomCode) {
        const room = rooms.get(socket._roomCode);
        if (room) {
          const peer = socket._isHost ? room.guest : room.host;
          if (peer && !peer.destroyed && peer.writable) {
            try {
              peer.write(line + '\n');
            } catch (_) {}
            continue;
          }
        }
      }

      let msg;
      try {
        msg = JSON.parse(line);
      } catch (_) {
        sendJson(socket, { type: 'relay_error', error: 'Invalid JSON' });
        continue;
      }

      if (msg.type === 'relay_create') {
        cleanupSocket(socket);
        let code = normalizeCode(msg.room);
        if (!code || rooms.has(code)) {
          code = code && rooms.has(code) ? generateCode() : generateCode();
        }
        rooms.set(code, { host: socket, guest: null, createdAt: Date.now() });
        socket._roomCode = code;
        socket._isHost = true;
        sendJson(socket, { type: 'relay_created', room: code });
        console.log(`[ROOM] Created ${code} (active: ${rooms.size})`);
      } else if (msg.type === 'relay_join') {
        cleanupSocket(socket);
        const code = normalizeCode(msg.room);
        const room = rooms.get(code);
        if (!room || !room.host || room.host.destroyed) {
          sendJson(socket, { type: 'relay_error', error: `Room "${code}" not found` });
          continue;
        }
        if (room.guest && !room.guest.destroyed) {
          sendJson(socket, { type: 'relay_error', error: `Room "${code}" is full` });
          continue;
        }
        room.guest = socket;
        socket._roomCode = code;
        socket._isHost = false;
        sendJson(room.host, { type: 'relay_paired', room: code, host: true });
        sendJson(socket, { type: 'relay_paired', room: code, host: false });
        console.log(`[ROOM] Paired ${code}`);
      } else if (msg.type === 'ping') {
        sendJson(socket, { type: 'pong', t: msg.t || 0 });
      } else {
        sendJson(socket, { type: 'relay_error', error: 'Create or join a room first' });
      }
    }
  });

  socket.on('close', () => cleanupSocket(socket));
  socket.on('error', () => cleanupSocket(socket));
});

server.listen(PORT, HOST, () => {
  console.log(`FNF Idiots Galore TCP Relay listening on ${HOST}:${PORT}`);
});
