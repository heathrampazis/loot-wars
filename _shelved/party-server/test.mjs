// Runs against a local server: npm start in one window, npm test in another.
import assert from "node:assert";
const base = process.env.PARTY ?? "http://localhost:8787";
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

class Phone {
  constructor(id, name) { this.id = id; this.name = name; }
  join(code, key = "", v = 1) {
    this.texts = []; this.packets = []; this.closed = null;
    const q = new URLSearchParams({ id: this.id, name: this.name, level: 7, v, key });
    this.ws = new WebSocket(`${base.replace("http", "ws")}/party/${code}?${q}`);
    this.ws.binaryType = "arraybuffer";
    this.ws.onmessage = (e) => e.data === "pong" ? (this.pong = true) : typeof e.data === "string" ? this.texts.push(JSON.parse(e.data)) : this.packets.push(new Uint8Array(e.data));
    this.ws.onclose = (e) => { this.closed = e.code; };
    return new Promise((r) => { this.ws.onopen = () => setTimeout(r, 120); this.ws.onerror = () => r(); });
  }
  say(o) { this.ws.send(JSON.stringify(o)); }
  send(to, ...bytes) { this.ws.send(new Uint8Array([to, ...bytes])); }
  get last() { return this.texts.at(-1); }
}

const { code, key } = await (await fetch(`${base}/new`, { method: "POST" })).json();
assert.match(code, /^[A-Z2-9]{4}$/);
const a = new Phone("a", "Heath"), b = new Phone("b", "Sam"), c = new Phone("c", "Jo"), d = new Phone("d", "Alex"), e = new Phone("e", "Late");

await b.join(code);
assert.equal(b.last.why, "missing", "nobody gets in before the host");
await a.join(code, key);
assert.equal(a.last.t, "hello"); assert.equal(a.last.slot, 0);
await b.join(code); await c.join(code); await d.join(code);
assert.deepEqual([b, c, d].map((p) => p.texts[0].slot), [1, 2, 3]);
assert.deepEqual(a.last.members.map((m) => m.name), ["Heath", "Sam", "Jo", "Alex"]);
await e.join(code); assert.equal(e.last.why, "full");
await e.join("ZZZZ"); assert.equal(e.last.why, "missing");

a.send(255, 9, 9); a.send(2, 5); b.send(0, 7); c.send(1, 8); await wait(100);
assert.deepEqual([...b.packets[0]], [0, 9, 9]);
assert.equal(d.packets.length, 1);
assert.deepEqual(c.packets.map((p) => [...p]), [[0, 9, 9], [0, 5]]);
assert.deepEqual(a.packets.map((p) => [...p]), [[1, 7], [2, 8]], "friends only ever reach the host");
b.ws.send("ping"); await wait(60); assert.ok(b.pong);

d.say({ t: "leave" }); await wait(100);
assert.equal(a.last.members.length, 3);
await e.join(code, "", 2); assert.equal(e.last.why, "version");
b.say({ t: "start" }); await wait(60); assert.equal(a.last.started, false, "only the host starts");
a.say({ t: "start" }); await wait(60); assert.equal(c.last.started, true);
await e.join(code); assert.equal(e.last.why, "started");

b.ws.close(); await wait(120);
assert.equal(a.last.members.find((m) => m.slot === 1).on, false);
await b.join(code);
assert.equal(b.last.slot, 1, "back in the same place"); assert.equal(a.last.members[1].on, true);

a.say({ t: "open" }); await wait(60);
a.say({ t: "kick", slot: 2 }); await wait(100);
assert.ok(c.texts.some((t) => t.t === "bye" && t.why === "kicked"));
await c.join(code); assert.equal(c.last.slot, 2);

// A whole map in one go, then a burst like a match.
const big = new Uint8Array(60_000).fill(3); big[0] = 255; a.ws.send(big); await wait(150);
assert.equal(b.packets.at(-1).length, 60_000);
b.packets = []; for (let i = 0; i < 400; i++) a.send(255, i & 255);
await wait(400); assert.equal(b.packets.length, 400); assert.ok(b.packets.every((p, i) => p[1] === (i & 255)), "in order");

a.say({ t: "leave" }); await wait(120);
assert.ok(b.texts.some((t) => t.t === "bye" && t.why === "closed"));
await b.join(code); assert.equal(b.last.why, "missing");
console.log("all good"); process.exit(0);
