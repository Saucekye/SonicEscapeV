// Sonic Escape relay server: room codes for online multiplayer.
// It doesn't run the game. It only passes messages between the players in a
// room; Player 1 (the host) is in charge of the game.
//
// Protocol (JSON text messages over WebSocket):
//   client -> server  {t:"host", name, max, public}
//                                            create a room (name up to 24 letters, max 2-8
//                                            players, public = shown in the room list);
//                                            reply {t:"room", code, id:1, name, max}
//   client -> server  {t:"join", code}       join a room;   reply {t:"joined", code, id, ids:[...], name, max}
//                                            or {t:"error", msg}
//   client -> server  {t:"rejoin", code, id} back in after the connection dropped;
//                                            reply {t:"rejoined", code, id, ids:[...], name, max, started}
//                                            (also works after the game crashed and the seat was let go,
//                                            as long as the room is still open)
//                                            or {t:"error", msg}
//   client -> server  {t:"bye"}              leaving on purpose (no seat kept)
//   client -> server  {t:"list"}             public rooms not yet started;
//                                            reply {t:"rooms", rooms:[{code, name, players, max}], online}
//                                            (online = how many people are connected)
//   client -> server  {t:"quick"}            matchmaking: join the fullest open public room
//                                            (reply as "join"), or host a new public one if
//                                            there's none (reply as "host")
//   anything else from a client is passed on to the other players in the room
//   with "from" set to the sender's id (add "to": id to send to one player only)
//   server -> clients {t:"peer_join", id} / {t:"peer_left", id} / {t:"host_left"}
// A player whose connection drops keeps their seat for SEAT_KEPT_MS: the others aren't
// told they left unless they don't come back in time.
//
// Run: npm install && npm start   (PORT env var, default 8080)

const { WebSocketServer } = require("ws");
const http = require("http");

const PORT = process.env.PORT || 8080;
const MAX_PLAYERS = 8;
const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // no I or O, easy to read out
const SEAT_KEPT_MS = 20000;
const rooms = new Map(); // code -> { players: Map<id, ws> }
const away = new Map();  // "code:id" -> timer, for seats being kept

function newCode() {
  let code;
  do {
    code = Array.from({ length: 4 }, () => CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)]).join("");
  } while (rooms.has(code));
  return code;
}

function roomName(msg) {
  return String(msg.name || "").replace(/[\x00-\x1f]/g, "").trim().slice(0, 24) || "Room";
}

function roomMax(msg) {
  const n = parseInt(msg.max, 10);
  return Number.isFinite(n) ? Math.min(Math.max(n, 2), MAX_PLAYERS) : MAX_PLAYERS;
}

function listRooms(rooms) {
  const out = [];
  for (const [code, room] of rooms) {
    if (room.public && !room.started && room.players.size > 0) out.push({ code, name: room.name, players: room.players.size, max: room.max });
  }
  return out;
}

// The open public room with the most players in it (null if none has space)
function quickRoom() {
  let best = null, bestSize = 0;
  for (const [code, room] of rooms) {
    const n = room.players.size;
    if (room.public && !room.started && n > 0 && n < room.max && n > bestSize) { best = code; bestSize = n; }
  }
  return best;
}

function hostRoom(ws, msg) {
  const code = newCode();
  const room = { players: new Map([[1, ws]]), name: roomName(msg), max: roomMax(msg), public: msg.public !== false, started: false };
  rooms.set(code, room);
  ws.room = code; ws.id = 1;
  send(ws, { t: "room", code, id: 1, name: room.name, max: room.max });
}

function joinRoom(ws, code) {
  const room = rooms.get(code);
  if (!room) return send(ws, { t: "error", msg: "No room with that code" });
  if (room.players.size >= room.max) return send(ws, { t: "error", msg: "Room is full" });
  if (room.started) return send(ws, { t: "error", msg: "That game has already started" });
  let id = 2;
  while (room.players.has(id) || away.has(code + ":" + id)) id++;
  room.players.set(id, ws);
  ws.room = code; ws.id = id;
  send(ws, { t: "joined", code, id, ids: [...room.players.keys()], name: room.name, max: room.max });
  broadcast(room, { t: "peer_join", id }, id);
}

function send(ws, msg) {
  if (ws.readyState === ws.OPEN) ws.send(JSON.stringify(msg));
}

function broadcast(room, msg, exceptId) {
  for (const [id, ws] of room.players) if (id !== exceptId) send(ws, msg);
}

// A plain page for health checks (hosting services ping "/")
const server = http.createServer((req, res) => {
  res.writeHead(200, { "Content-Type": "text/plain" });
  res.end(`Sonic Escape relay: ${rooms.size} room(s) open\n`);
});
const wss = new WebSocketServer({ server, maxPayload: 64 * 1024 });

wss.on("connection", (ws) => {
  ws.room = null;
  ws.id = 0;
  ws.isAlive = true;
  ws.on("pong", () => (ws.isAlive = true));

  ws.on("message", (data) => {
    let msg;
    try { msg = JSON.parse(data.toString()); } catch { return; }
    if (!msg || typeof msg !== "object") return;

    if (!ws.room) {
      if (msg.t === "host") {
        hostRoom(ws, msg);
      } else if (msg.t === "list") {
        send(ws, { t: "rooms", rooms: listRooms(rooms), online: wss.clients.size });
      } else if (msg.t === "join") {
        joinRoom(ws, String(msg.code || "").toUpperCase().trim());
      } else if (msg.t === "quick") {
        const code = quickRoom();
        if (code) joinRoom(ws, code);
        else hostRoom(ws, { name: msg.name || "Matchmaking", max: msg.max, public: true });
      } else if (msg.t === "rejoin") {
        const code = String(msg.code || "").toUpperCase().trim();
        const id = parseInt(msg.id, 10);
        const room = rooms.get(code);
        if (!room || !(id >= 1)) return send(ws, { t: "error", msg: "That room has closed" });
        const key = code + ":" + id;
        const kept = away.has(key);
        const old = room.players.get(id);
        // In the room between runs someone new may have that number now
        if (!kept && old && !room.started) return send(ws, { t: "error", msg: "Join with the room code instead" });
        if (kept) { clearTimeout(away.get(key)); away.delete(key); }
        if (old && old !== ws) { old.room = null; old.close(); }
        room.players.set(id, ws);
        ws.room = code; ws.id = id;
        send(ws, { t: "rejoined", code, id, ids: [...room.players.keys()], name: room.name, max: room.max, started: room.started });
        if (!kept && !old) broadcast(room, { t: "peer_join", id }, id);
      }
      return;
    }

    const room = rooms.get(ws.room);
    if (!room) return;
    if (msg.t === "bye") return gone(ws.room, ws.id, ws);
    if (msg.t === "start" && ws.id === 1) room.started = true;
    if (msg.t === "lobby" && ws.id === 1) room.started = false; // back in the room after a run
    msg.from = ws.id;
    if (msg.to) {
      const target = room.players.get(msg.to);
      if (target) send(target, msg);
    } else {
      broadcast(room, msg, ws.id);
    }
  });

  // The connection dropped: keep the seat a while in case they come back
  ws.on("close", () => {
    const room = rooms.get(ws.room);
    if (!room || room.players.get(ws.id) !== ws) return;
    room.players.delete(ws.id);
    const code = ws.room, id = ws.id, key = code + ":" + id;
    if (away.has(key)) clearTimeout(away.get(key));
    away.set(key, setTimeout(() => { away.delete(key); gone(code, id, null); }, SEAT_KEPT_MS));
  });
});

// Really gone: tell the others
function gone(code, id, ws) {
  const room = rooms.get(code);
  if (!room) return;
  if (ws && room.players.get(id) === ws) room.players.delete(id);
  if (ws) ws.room = null;
  const key = code + ":" + id;
  if (away.has(key)) { clearTimeout(away.get(key)); away.delete(key); }
  if (id === 1) {
    // The host left: the game can't go on
    broadcast(room, { t: "host_left" });
    for (const other of room.players.values()) { other.room = null; other.close(); }
    rooms.delete(code);
  } else {
    broadcast(room, { t: "peer_left", id });
    let waiting = false;
    for (const k of away.keys()) if (k.startsWith(code + ":")) waiting = true;
    if (room.players.size === 0 && !waiting) rooms.delete(code);
  }
}

// Drop connections that stopped answering
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.isAlive) { ws.terminate(); continue; }
    ws.isAlive = false;
    ws.ping();
  }
}, 15000);

server.listen(PORT, () => console.log(`Sonic Escape relay listening on port ${PORT}`));
