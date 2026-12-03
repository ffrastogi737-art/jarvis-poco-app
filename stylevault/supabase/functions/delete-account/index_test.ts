// Run:  STYLEVAULT_NO_SERVE=1 deno test --allow-env --allow-net --allow-read --allow-write index_test.ts
Deno.env.set("STYLEVAULT_NO_SERVE", "1");
Deno.env.set("SUPABASE_URL", "http://localhost");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "x");

import { assertEquals } from "jsr:@std/assert@1";
const m = await import("./index.ts");

function setup(opts: { files?: string[]; failDelete?: boolean; failRemove?: boolean } = {}) {
  let files = [...(opts.files ?? [])];
  const log: string[] = [];
  const deps = {
    getUser: (t: string) => Promise.resolve(t === "good" ? { id: "u1" } : null),
    listFiles: (_id: string, limit: number) => Promise.resolve(files.slice(0, limit)),
    removeFiles: (paths: string[]) => {
      if (opts.failRemove) return Promise.reject(new Error("storage down"));
      log.push(`remove ${paths.join(",")}`);
      files = files.filter((f) => !paths.includes(`u1/${f}`));
      return Promise.resolve();
    },
    deleteUser: (id: string) => {
      if (opts.failDelete) return Promise.reject(new Error("auth down"));
      log.push(`deleteUser ${id}`);
      return Promise.resolve();
    },
  };
  return { log, handle: m.createHandler(deps) };
}
const post = (token: string | null) => new Request("http://x", { method: "POST", headers: token ? { authorization: `Bearer ${token}` } : {} });

Deno.test("401 without a valid token and nothing is deleted", async () => {
  const { handle, log } = setup({ files: ["a.jpg"] });
  assertEquals((await handle(post(null))).status, 401);
  assertEquals((await handle(post("bad"))).status, 401);
  assertEquals(log, []);
});

Deno.test("deletes the user's photos first, then the login", async () => {
  const { handle, log } = setup({ files: ["a.jpg", "b.jpg"] });
  const r = await handle(post("good"));
  assertEquals(r.status, 200);
  assertEquals(log, ["remove u1/a.jpg,u1/b.jpg", "deleteUser u1"]);
});

Deno.test("works for a user with no photos", async () => {
  const { handle, log } = setup();
  assertEquals((await handle(post("good"))).status, 200);
  assertEquals(log, ["deleteUser u1"]);
});

Deno.test("if photo deletion fails the login is NOT deleted and the user can retry", async () => {
  const { handle, log } = setup({ files: ["a.jpg"], failRemove: true });
  const r = await handle(post("good"));
  assertEquals(r.status, 500);
  assertEquals((await r.json()).error, "DELETE_FAILED");
  assertEquals(log, []);
});

Deno.test("login deletion failure is reported", async () => {
  const { handle } = setup({ failDelete: true });
  assertEquals((await handle(post("good"))).status, 500);
});
