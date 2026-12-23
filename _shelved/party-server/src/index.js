// Skirmish party server.
//
// A party is a room with a short code and up to four phones in it. The host's
// phone runs the match; this only passes messages between the phones. Nothing
// is saved but who is in the room, and that goes when the room closes.
//
//   POST /new                      -> { code, key }   (the key makes you the host)
//   WS   /party/CODE?id=&name=&level=&v=&key=
//
// Text messages are JSON and are about the room. Binary messages are the
// match's: the first byte says who for (255 = everyone else) on the way in, and
// who from on the way out. Friends can only send to the host.

import { DurableObject } from "cloudflare:workers";

const LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no I, O, 0 or 1
const CODE_LENGTH = 4;
const MOST_PLAYERS = 4;
const EVERYONE = 255;
const BIGGEST = 512 * 1024;

// How long somebody who drops off keeps their place, in milliseconds.
const GRACE = { lobbyHost: 5 * 60_000, lobby: 2 * 60_000, match: 30_000 };
// A room nobody ever joined, and the longest any room lasts.
const UNUSED = 2 * 60_000;
const LONGEST = 6 * 60 * 60_000;

const makeCode = () => {
  const bytes = crypto.getRandomValues(new Uint8Array(CODE_LENGTH));
  return [...bytes].map((b) => LETTERS[b % LETTERS.length]).join("");
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/") return new Response("Skirmish party server is running.");

    if (url.pathname === "/new" && request.method === "POST") {
      for (let attempt = 0; attempt < 8; attempt++) {
        const code = makeCode();
        const key = crypto.randomUUID();
        const room = env.PARTY.get(env.PARTY.idFromName(code));
        if (await room.claim(code, key)) return Response.json({ code, key });
      }
      return Response.json({ error: "busy" }, { status: 503 });
    }

    const match = url.pathname.match(/^\/party\/([A-Z0-9]{4})$/);
    if (match) {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Expected a WebSocket", { status: 426 });
      return env.PARTY.get(env.PARTY.idFromName(match[1])).fetch(request);
    }
    return new Response("Not found", { status: 404 });
  },
};

export class Party extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.room = null; // { code, key, made, started, version, members: [{ slot, id, name, level, goneAt }] }
    this.sockets = new Map(); // slot -> socket
    ctx.blockConcurrencyWhile(async () => {
      this.room = (await ctx.storage.get("room")) ?? null;
      for (const ws of ctx.getWebSockets()) {
        const slot = ws.deserializeAttachment()?.slot;
        if (slot !== undefined) this.sockets.set(slot, ws);
      }
    });
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  /// Takes this code for a new party. False if one is already using it.
  async claim(code, key) {
    if (this.room) return false;
    this.room = { code, key, made: Date.now(), started: false, version: null, members: [] };
    await this.save();
    return true;
  }

  async fetch(request) {
    const url = new URL(request.url);
    const ask = (name) => url.searchParams.get(name) ?? "";
    const { 0: client, 1: server } = new WebSocketPair();
    const refuse = (why) => {
      server.accept();
      server.send(JSON.stringify({ t: "bye", why }));
      server.close(4000, why);
      return new Response(null, { status: 101, webSocket: client });
    };

    const id = ask("id").slice(0, 64);
    const version = Number(ask("v"));
    const name = ask("name").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, 16) || "Player";
    const level = Math.max(1, Math.min(999, Number(ask("level")) || 1));
    if (!this.room || !id) return refuse("missing");
    const room = this.room;
    const isHost = ask("key") === room.key;

    let member = room.members.find((m) => m.id === id);
    if (!member) {
      if (!isHost && !room.members.some((m) => m.slot === 0)) return refuse("missing");
      if (!isHost && room.version !== version) return refuse("version");
      if (room.started) return refuse("started");
      const free = isHost ? [0] : [1, 2, 3].slice(0, MOST_PLAYERS - 1);
      const slot = free.find((s) => !room.members.some((m) => m.slot === s));
      if (slot === undefined) return refuse("full");
      member = { slot, id, name, level, goneAt: null };
      room.members.push(member);
      room.members.sort((a, b) => a.slot - b.slot);
      if (isHost) room.version = version;
    } else {
      if (room.version !== version) return refuse("version");
      member.name = name;
      member.level = level;
    }
    member.goneAt = null;

    // The same phone back on a new line: the old one is let go of quietly.
    const old = this.sockets.get(member.slot);
    this.sockets.set(member.slot, server);
    if (old) {
      old.serializeAttachment({ slot: undefined });
      try { old.close(4001, "replaced"); } catch {}
    }

    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ slot: member.slot });
    server.send(JSON.stringify({ t: "hello", slot: member.slot, ...this.roster() }));
    this.tellEveryone(member.slot);
    await this.save();
    return new Response(null, { status: 101, webSocket: client });
  }

  roster() {
    return {
      code: this.room.code,
      started: this.room.started,
      members: this.room.members.map((m) => ({ slot: m.slot, name: m.name, level: m.level, on: m.goneAt === null })),
    };
  }

  tellEveryone(except) {
    const text = JSON.stringify({ t: "members", ...this.roster() });
    for (const [slot, ws] of this.sockets) if (slot !== except) this.send(ws, text);
  }

  send(ws, data) {
    try { ws.send(data); } catch {}
  }

  async webSocketMessage(ws, message) {
    const slot = ws.deserializeAttachment()?.slot;
    if (slot === undefined || !this.room) return;

    if (typeof message !== "string") {
      if (message.byteLength < 2 || message.byteLength > BIGGEST) return;
      const bytes = new Uint8Array(message);
      const to = bytes[0];
      bytes[0] = slot;
      if (slot !== 0) return this.sockets.has(0) ? this.send(this.sockets.get(0), message) : undefined;
      if (to !== EVERYONE) return this.sockets.has(to) && to !== 0 ? this.send(this.sockets.get(to), message) : undefined;
      for (const [other, line] of this.sockets) if (other !== 0) this.send(line, message);
      return;
    }

    let ask;
    try { ask = JSON.parse(message); } catch { return; }
    if (ask.t === "leave") {
      await this.remove(slot, null);
    } else if (slot === 0 && (ask.t === "start" || ask.t === "open")) {
      this.room.started = ask.t === "start";
      // Back in the lobby: anybody who dropped off during the match is gone.
      if (!this.room.started) this.room.members = this.room.members.filter((m) => m.goneAt === null);
      this.tellEveryone();
      await this.save();
    } else if (slot === 0 && ask.t === "kick" && ask.slot > 0) {
      await this.remove(ask.slot, "kicked");
    }
  }

  async webSocketClose(ws) { await this.dropped(ws); }
  async webSocketError(ws) { await this.dropped(ws); }

  /// A line went dead: their place is kept for a while in case they come back.
  async dropped(ws) {
    const slot = ws.deserializeAttachment()?.slot;
    if (slot === undefined || this.sockets.get(slot) !== ws || !this.room) return;
    this.sockets.delete(slot);
    const member = this.room.members.find((m) => m.slot === slot);
    if (!member) return;
    member.goneAt = Date.now();
    this.tellEveryone();
    await this.save();
  }

  /// Out for good. The host going closes the party.
  async remove(slot, why) {
    if (slot === 0) return this.close("closed");
    const ws = this.sockets.get(slot);
    this.sockets.delete(slot);
    this.room.members = this.room.members.filter((m) => m.slot !== slot);
    if (ws) {
      ws.serializeAttachment({ slot: undefined });
      if (why) this.send(ws, JSON.stringify({ t: "bye", why }));
      try { ws.close(4000, why ?? "left"); } catch {}
    }
    this.tellEveryone();
    await this.save();
  }

  async close(why) {
    const text = JSON.stringify({ t: "bye", why });
    for (const ws of this.sockets.values()) {
      ws.serializeAttachment({ slot: undefined });
      this.send(ws, text);
      try { ws.close(4000, why); } catch {}
    }
    this.sockets.clear();
    this.room = null;
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
  }

  /// When a member who dropped off loses their place.
  deadline(member) {
    if (member.goneAt === null) return Infinity;
    if (this.room.started) return member.goneAt + GRACE.match;
    return member.goneAt + (member.slot === 0 ? GRACE.lobbyHost : GRACE.lobby);
  }

  async save() {
    if (!this.room) return;
    await this.ctx.storage.put("room", this.room);
    const empty = this.room.members.length === 0 ? this.room.made + UNUSED : Infinity;
    const next = Math.min(this.room.made + LONGEST, empty, ...this.room.members.map((m) => this.deadline(m)));
    await this.ctx.storage.setAlarm(Math.max(Date.now() + 100, next));
  }

  async alarm() {
    if (!this.room) return;
    const now = Date.now();
    if (now >= this.room.made + LONGEST) return this.close("closed");
    if (this.room.members.length === 0 && now >= this.room.made + UNUSED) return this.close("closed");
    for (const member of [...this.room.members]) {
      if (!this.room) return;
      if (now >= this.deadline(member)) await this.remove(member.slot, null);
    }
    await this.save();
  }
}
