// StyleVault — delete-account (Supabase Edge Function, Deno)
//
// Google Play requires an in-app "Delete account and data" option. A phone app cannot delete a login by itself,
// so it calls this function. It verifies the caller's token, then
//   1. deletes every photo in  wardrobe/{user_id}/…  (storage files are NOT removed by database cascades),
//   2. deletes the auth user — the database then cascades and removes profile, entitlements, items, looks and plans.
// The user can only ever delete THEMSELVES: the id comes from the verified token, never from the request body.
//
// Secrets used (provided automatically by Supabase): SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.

import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "content-type": "application/json" } });

export interface Deps {
  getUser(token: string): Promise<{ id: string } | null>;
  /** Lists up to `limit` file names directly inside the user's folder. */
  listFiles(userId: string, limit: number): Promise<string[]>;
  removeFiles(paths: string[]): Promise<void>;
  deleteUser(userId: string): Promise<void>;
}

export function createHandler(deps: Deps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    if (req.method !== "POST") return json(405, { error: "METHOD_NOT_ALLOWED" });

    const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
    const user = token ? await deps.getUser(token).catch(() => null) : null;
    if (!user) return json(401, { error: "UNAUTHORIZED", message: "Please sign in again" });

    try {
      for (let round = 0; round < 200; round++) { // 200 × 1000 files is far beyond any wardrobe
        const names = await deps.listFiles(user.id, 1000);
        if (names.length === 0) break;
        await deps.removeFiles(names.map((n) => `${user.id}/${n}`));
      }
      await deps.deleteUser(user.id);
      return json(200, { ok: true });
    } catch (e) {
      // Nothing is half-deleted silently: the app shows this and the user can simply try again.
      return json(500, { error: "DELETE_FAILED", message: e instanceof Error ? e.message : "Could not delete the account" });
    }
  };
}

function realDeps(): Deps {
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const bucket = () => admin.storage.from("wardrobe");
  return {
    getUser: async (token) => {
      const { data, error } = await admin.auth.getUser(token);
      return error || !data.user ? null : { id: data.user.id };
    },
    listFiles: async (userId, limit) => {
      const { data, error } = await bucket().list(userId, { limit });
      if (error) throw new Error(`Could not list photos: ${error.message}`);
      return (data ?? []).filter((f) => f.id !== null).map((f) => f.name); // skip sub-folder placeholders
    },
    removeFiles: async (paths) => {
      const { error } = await bucket().remove(paths);
      if (error) throw new Error(`Could not delete photos: ${error.message}`);
    },
    deleteUser: async (userId) => {
      const { error } = await admin.auth.admin.deleteUser(userId);
      if (error) throw new Error(`Could not delete login: ${error.message}`);
    },
  };
}

if (!Deno.env.get("STYLEVAULT_NO_SERVE")) {
  let handler: ((r: Request) => Promise<Response>) | undefined;
  Deno.serve((req) => (handler ??= createHandler(realDeps()))(req));
}
