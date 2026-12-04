// Run:  STYLEVAULT_NO_SERVE=1 deno test --allow-env --allow-net --allow-read --allow-write index_test.ts
Deno.env.set("STYLEVAULT_NO_SERVE", "1");
import { assert, assertEquals, assertNotEquals } from "jsr:@std/assert@1";
import * as m from "./index.ts";

function setup() {
  const creds = new Map<string, m.Cred>();
  const users = new Map<string, { phone: string; pw: string }>();
  let clock = Date.parse("2026-12-04T10:00:00Z");
  const log: string[] = [];
  const deps: m.Deps = {
    findCred: (p) => Promise.resolve(creds.get(p) ?? null),
    insertCred: (c) => { creds.set(c.phone, { ...c }); return Promise.resolve(); },
    updateCred: (p, patch) => { Object.assign(creds.get(p)!, patch); return Promise.resolve(); },
    createUser: (phone) => {
      if ([...users.values()].some((u) => u.phone === phone)) return Promise.resolve(null);
      const id = crypto.randomUUID(); users.set(id, { phone, pw: "" }); log.push("create"); return Promise.resolve(id);
    },
    deleteUser: (id) => { users.delete(id); log.push("delete"); return Promise.resolve(); },
    setPassword: (id, pw) => { users.get(id)!.pw = pw; return Promise.resolve(); },
    signIn: (email, pw) => {
      const u = [...users.entries()].find(([, u]) => m.emailFor(u.phone) === email && u.pw === pw);
      return u ? Promise.resolve({ access_token: "at-" + u[0], refresh_token: "rt-" + u[0] }) : Promise.reject(new Error("bad login"));
    },
    now: () => clock,
  };
  return { creds, users, log, deps, handle: m.createHandler(deps), tick: (ms: number) => { clock += ms; } };
}
const post = (body: unknown) => new Request("http://x/pin-auth", { method: "POST", body: JSON.stringify(body) });

Deno.test("phone numbers are normalised to 91XXXXXXXXXX; junk is rejected", () => {
  assertEquals(m.normalizePhone("98765 43210"), "919876543210");
  assertEquals(m.normalizePhone("+91-9876543210"), "919876543210");
  assertEquals(m.normalizePhone("09876543210"), "919876543210");
  assertEquals(m.normalizePhone("12345"), null);
  assertEquals(m.normalizePhone("5876543210"), null); // Indian mobiles start with 6-9
});

Deno.test("signup → session; the PIN is stored only as a salted hash; login works with the same PIN", async () => {
  const t = setup();
  const r = await t.handle(post({ action: "signup", phone: "9876543210", pin: "2580", name: "Asha" }));
  assertEquals(r.status, 200);
  const s = await r.json();
  assert(s.access_token.startsWith("at-") && s.refresh_token.startsWith("rt-"));
  const c = t.creds.get("919876543210")!;
  assert(!JSON.stringify(c).includes("2580"));
  assertNotEquals(c.pin_hash, await m.hashPin("2580", m.randomB64(16))); // salt matters
  assertEquals((await t.handle(post({ action: "login", phone: "+91 98765 43210", pin: "2580" }))).status, 200);
});

Deno.test("signup refuses a taken number, weak PINs, bad input", async () => {
  const t = setup();
  await t.handle(post({ action: "signup", phone: "9876543210", pin: "2580" }));
  assertEquals((await t.handle(post({ action: "signup", phone: "9876543210", pin: "3691" }))).status, 409);
  assertEquals((await (await t.handle(post({ action: "signup", phone: "9876500000", pin: "1111" }))).json()).error, "WEAK_PIN");
  assertEquals((await t.handle(post({ action: "signup", phone: "9876500000", pin: "12a4" }))).status, 400);
  assertEquals((await t.handle(post({ action: "signup", phone: "123", pin: "2580" }))).status, 400);
  assertEquals((await t.handle(post({ action: "hack", phone: "9876500000", pin: "2580" }))).status, 400);
});

Deno.test("5 wrong PINs lock the number for 15 minutes, even for the right PIN; then it works again", async () => {
  const t = setup();
  await t.handle(post({ action: "signup", phone: "9876543210", pin: "2580" }));
  for (let i = 1; i <= 4; i++) {
    const r = await t.handle(post({ action: "login", phone: "9876543210", pin: "0000" }));
    assertEquals(r.status, 401);
    assertEquals((await r.json()).message, `Wrong PIN. ${5 - i} tries left.`);
  }
  assertEquals((await (await t.handle(post({ action: "login", phone: "9876543210", pin: "0000" }))).json()).error, "LOCKED");
  assertEquals((await t.handle(post({ action: "login", phone: "9876543210", pin: "2580" }))).status, 429);
  t.tick(15 * 60000 + 1000);
  assertEquals((await t.handle(post({ action: "login", phone: "9876543210", pin: "2580" }))).status, 200);
  assertEquals(t.creds.get("919876543210")!.failed, 0);
});

Deno.test("login for an unknown number → 404; a failed credential save removes the half-made user", async () => {
  const t = setup();
  assertEquals((await t.handle(post({ action: "login", phone: "9876543210", pin: "2580" }))).status, 404);
  t.deps.insertCred = () => Promise.reject(new Error("db down"));
  const h = m.createHandler(t.deps);
  assertEquals((await h(post({ action: "signup", phone: "9876543210", pin: "2580" }))).status, 500);
  assertEquals(t.log, ["create", "delete"]);
  assertEquals(t.users.size, 0);
});
