// StyleVault — pin-auth (Supabase Edge Function, Deno)
//
// Mobile number + 4-digit PIN login with NO paid SMS. The phone number is NOT verified (anyone can register any
// number), so the PIN is the only secret. It is protected by:
//   * PBKDF2-SHA256 (100k rounds, random salt) hashes in public.pin_credentials (no app access, see 002_retail.sql),
//   * a lockout: 5 wrong PINs → 15 minutes locked for that number.
// On success the function signs in a normal Supabase user (email "<phone>@phone.stylevault.app") with a fresh random
// password it sets just for this login, and returns the session tokens. No extra secret is needed.
//
// Request:  POST { action: "signup" | "login", phone: "98xxxxxxxx", pin: "1234", name?: "Asha" }
// Response: 200 { access_token, refresh_token }  ·  4xx { error, message }
// Secrets (provided automatically by Supabase): SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_ANON_KEY.

import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "content-type": "application/json" } });

export const MAX_FAILS = 5;
export const LOCK_MINUTES = 15;
const ROUNDS = 100_000;

/** "98765 43210", "+91 9876543210", "09876543210" → "919876543210"; anything else → null. */
export function normalizePhone(v: unknown): string | null {
  let d = String(v ?? "").replace(/\D/g, "");
  if (d.length === 11 && d.startsWith("0")) d = d.slice(1);
  if (d.length === 10) d = "91" + d;
  return /^91[6-9]\d{9}$/.test(d) ? d : null;
}
export const emailFor = (phone: string) => `${phone}@phone.stylevault.app`;

const b64 = (b: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(b)));
export function randomB64(bytes: number): string {
  return b64(crypto.getRandomValues(new Uint8Array(bytes)));
}
export async function hashPin(pin: string, saltB64: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]);
  const salt = Uint8Array.from(atob(saltB64), (c) => c.charCodeAt(0));
  return b64(await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt, iterations: ROUNDS }, key, 256));
}
/** Constant-time string compare. */
function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let x = 0;
  for (let i = 0; i < a.length; i++) x |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return x === 0;
}

export interface Cred { phone: string; user_id: string; pin_hash: string; salt: string; failed: number; locked_until: string | null }
export interface Deps {
  findCred(phone: string): Promise<Cred | null>;
  insertCred(c: Cred): Promise<void>;
  updateCred(phone: string, patch: Partial<Cred>): Promise<void>;
  /** Creates the auth user; returns its id, or null when that email already exists. */
  createUser(phone: string, name: string): Promise<string | null>;
  deleteUser(id: string): Promise<void>;
  setPassword(id: string, password: string): Promise<void>;
  signIn(email: string, password: string): Promise<{ access_token: string; refresh_token: string }>;
  now(): number;
}

async function session(deps: Deps, phone: string, userId: string) {
  const pw = randomB64(32);
  await deps.setPassword(userId, pw);
  const s = await deps.signIn(emailFor(phone), pw);
  return json(200, { access_token: s.access_token, refresh_token: s.refresh_token });
}

export function createHandler(deps: Deps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    if (req.method !== "POST") return json(405, { error: "METHOD_NOT_ALLOWED" });
    let b;
    try { b = await req.json(); } catch { return json(400, { error: "BAD_REQUEST", message: "invalid JSON body" }); }
    const phone = normalizePhone(b?.phone), pin = String(b?.pin ?? ""), action = String(b?.action ?? "");
    if (!phone) return json(400, { error: "BAD_PHONE", message: "Enter a valid 10-digit Indian mobile number" });
    if (!/^\d{4}$/.test(pin)) return json(400, { error: "BAD_PIN", message: "PIN must be exactly 4 digits" });
    if (action !== "signup" && action !== "login") return json(400, { error: "BAD_REQUEST", message: "unknown action" });

    try {
      const cred = await deps.findCred(phone);
      if (action === "signup") {
        if (/^(\d)\1{3}$|^(1234|4321|0123|9876)$/.test(pin)) {
          return json(400, { error: "WEAK_PIN", message: "Please choose a PIN that is harder to guess" });
        }
        if (cred) return json(409, { error: "PHONE_TAKEN", message: "This number already has an account. Please log in." });
        const id = await deps.createUser(phone, String(b?.name ?? "").trim().slice(0, 40));
        if (!id) return json(409, { error: "PHONE_TAKEN", message: "This number already has an account. Please log in." });
        const salt = randomB64(16);
        try {
          await deps.insertCred({ phone, user_id: id, pin_hash: await hashPin(pin, salt), salt, failed: 0, locked_until: null });
        } catch (e) {
          await deps.deleteUser(id).catch(() => {}); // no half-made accounts
          throw e;
        }
        return await session(deps, phone, id);
      }

      // login
      if (!cred) return json(404, { error: "NO_ACCOUNT", message: "No account for this number yet. Tap Sign up." });
      const lockedUntil = cred.locked_until ? Date.parse(cred.locked_until) : 0;
      if (lockedUntil > deps.now()) {
        const mins = Math.ceil((lockedUntil - deps.now()) / 60000);
        return json(429, { error: "LOCKED", message: `Too many wrong PINs. Try again in ${mins} minute${mins === 1 ? "" : "s"}.` });
      }
      if (!same(await hashPin(pin, cred.salt), cred.pin_hash)) {
        const failed = cred.failed + 1;
        const lock = failed >= MAX_FAILS;
        await deps.updateCred(phone, {
          failed: lock ? 0 : failed,
          locked_until: lock ? new Date(deps.now() + LOCK_MINUTES * 60000).toISOString() : null,
        });
        return json(401, {
          error: lock ? "LOCKED" : "WRONG_PIN",
          message: lock ? `Too many wrong PINs. Try again in ${LOCK_MINUTES} minutes.` : `Wrong PIN. ${MAX_FAILS - failed} tries left.`,
        });
      }
      if (cred.failed || cred.locked_until) await deps.updateCred(phone, { failed: 0, locked_until: null });
      return await session(deps, phone, cred.user_id);
    } catch (e) {
      console.error("pin-auth failed", e instanceof Error ? e.message : e);
      return json(500, { error: "SERVER_ERROR", message: "Could not sign you in right now. Please try again." });
    }
  };
}

function realDeps(): Deps {
  const url = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const pub = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  // deno-lint-ignore no-explicit-any
  const ok = (r: { data: any; error: unknown }) => { if (r.error) throw r.error; return r.data; };
  return {
    findCred: async (phone) => ok(await admin.from("pin_credentials").select("*").eq("phone", phone).maybeSingle()) as Cred | null,
    insertCred: async (c) => { ok(await admin.from("pin_credentials").insert(c)); },
    updateCred: async (phone, patch) => { ok(await admin.from("pin_credentials").update({ ...patch, updated_at: new Date().toISOString() }).eq("phone", phone)); },
    createUser: async (phone, name) => {
      const { data, error } = await admin.auth.admin.createUser({
        email: emailFor(phone), password: randomB64(32), email_confirm: true,
        user_metadata: { phone, display_name: name },
      });
      if (error) {
        if (/already|registered|exists/i.test(error.message)) return null;
        throw error;
      }
      return data.user.id;
    },
    deleteUser: async (id) => { ok(await admin.auth.admin.deleteUser(id)); },
    setPassword: async (id, password) => { ok(await admin.auth.admin.updateUserById(id, { password })); },
    signIn: async (email, password) => {
      const s = ok(await pub.auth.signInWithPassword({ email, password })).session;
      if (!s) throw new Error("no session");
      return { access_token: s.access_token, refresh_token: s.refresh_token };
    },
    now: () => Date.now(),
  };
}

if (!Deno.env.get("STYLEVAULT_NO_SERVE")) {
  let handler: ((r: Request) => Promise<Response>) | undefined;
  Deno.serve((req) => (handler ??= createHandler(realDeps()))(req));
}
