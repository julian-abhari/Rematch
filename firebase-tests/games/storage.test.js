// NOTE: projectId MUST be "demo-no-project" (what `firebase emulators:exec` auto-detects).
// Storage rules read Firestore via firestore.get()/exists() in the project the emulator was
// started with; seeding a different projectId makes legitimate requests look like missing docs.
const { initializeTestEnvironment } = require("@firebase/rules-unit-testing");
const fs = require("fs");
const path = require("path");
const ROOT = path.dirname(path.dirname(__dirname));
let env;
beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-no-project",
    firestore: { rules: fs.readFileSync(path.join(ROOT, "firestore.rules"), "utf8") },
    storage: { rules: fs.readFileSync(path.join(ROOT, "storage.rules"), "utf8") },
  });
});
afterAll(async () => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore(); await env.clearStorage();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const d = ctx.firestore();
    await d.collection("matches").doc("m1").set({ participantIds: ["alice", "bob"] });
    await d.collection("users").doc("dave").set({ friendIds: ["alice"] });
    await d.collection("users").doc("carol").set({ friendIds: [] });
    await d.collection("games").doc("g1").set({ createdBy: "alice" });
  });
});
const put = (uid, p) => env.authenticatedContext(uid).storage().ref(p).put(Buffer.from("x"), { contentType: "image/jpeg" });
test("participant uploads", async () => { await put("alice", "matches/m1/a.jpg"); });
test("stranger cannot upload", async () => { await expect(put("carol", "matches/m1/b.jpg")).rejects.toBeDefined(); });
test("friend cannot upload", async () => { await expect(put("dave", "matches/m1/c.jpg")).rejects.toBeDefined(); });
test("friend can read, stranger cannot", async () => {
  await put("alice", "matches/m1/d.jpg");
  await env.authenticatedContext("dave").storage().ref("matches/m1/d.jpg").getDownloadURL();
  await expect(env.authenticatedContext("carol").storage().ref("matches/m1/d.jpg").getDownloadURL()).rejects.toBeDefined();
});
test("upload to nonexistent match denied", async () => { await expect(put("alice", "matches/nope/a.jpg")).rejects.toBeDefined(); });
test("game cover: creator ok, other denied", async () => {
  await put("alice", "games/g1/cover.jpg");
  await expect(put("bob", "games/g1/cover2.jpg")).rejects.toBeDefined();
});

const putType = (uid, p, type, bytes = Buffer.from("x")) =>
  env.authenticatedContext(uid).storage().ref(p).put(bytes, { contentType: type });
test("participant can upload video", async () => { await putType("bob", "matches/m1/v.mp4", "video/mp4"); });
test("non image/video denied", async () => { await expect(putType("alice", "matches/m1/x.pdf", "application/pdf")).rejects.toBeDefined(); });
test("oversize (>60MB) media denied", async () => {
  await expect(putType("alice", "matches/m1/big.mp4", "video/mp4", Buffer.alloc(61 * 1024 * 1024))).rejects.toBeDefined();
}, 30000);
test("participant can delete, friend and stranger cannot", async () => {
  await put("alice", "matches/m1/del.jpg");
  await expect(env.authenticatedContext("dave").storage().ref("matches/m1/del.jpg").delete()).rejects.toBeDefined();
  await expect(env.authenticatedContext("carol").storage().ref("matches/m1/del.jpg").delete()).rejects.toBeDefined();
  await env.authenticatedContext("bob").storage().ref("matches/m1/del.jpg").delete();
});
test("unauthenticated cannot read or upload", async () => {
  await put("alice", "matches/m1/u.jpg");
  const anon = env.unauthenticatedContext().storage();
  await expect(anon.ref("matches/m1/u.jpg").getDownloadURL()).rejects.toBeDefined();
  await expect(anon.ref("matches/m1/u2.jpg").put(Buffer.from("x"), { contentType: "image/jpeg" })).rejects.toBeDefined();
});
test("game cover: any signed-in user reads; cannot overwrite or delete; missing game denied", async () => {
  await put("alice", "games/g1/cover.jpg");
  await env.authenticatedContext("carol").storage().ref("games/g1/cover.jpg").getDownloadURL();
  await expect(env.authenticatedContext("alice").storage().ref("games/g1/cover.jpg").delete()).rejects.toBeDefined();
  await expect(put("alice", "games/nogame/cover.jpg")).rejects.toBeDefined();
});

// Cover re-upload: the creator may overwrite (retry after a failed setCoverPath); nobody else can.
test("game cover: creator can re-upload; others cannot overwrite; nobody can delete", async () => {
  await put("alice", "games/g1/cover.jpg");
  await put("alice", "games/g1/cover.jpg");
  await expect(put("bob", "games/g1/cover.jpg")).rejects.toBeDefined();
  await expect(env.authenticatedContext("bob").storage().ref("games/g1/cover.jpg").delete()).rejects.toBeDefined();
  await expect(env.authenticatedContext("alice").storage().ref("games/g1/cover.jpg").delete()).rejects.toBeDefined();
});
test("game cover: non-image and >10MB covers denied, even for the creator", async () => {
  await expect(putType("alice", "games/g1/cover.jpg", "application/pdf")).rejects.toBeDefined();
  await expect(putType("alice", "games/g1/cover.jpg", "image/jpeg", Buffer.alloc(11 * 1024 * 1024))).rejects.toBeDefined();
  await putType("alice", "games/g1/cover.jpg", "image/jpeg", Buffer.alloc(1024 * 1024));
}, 30000);
test("game cover: only games/{id}/cover.jpg is writable under games/", async () => {
  await expect(put("alice", "games/g1/other.jpg")).rejects.toBeDefined();
});

test("game cover: only an admin can delete it", async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().collection("users").doc("boss").set({ role: "admin" });
  });
  await put("alice", "games/g1/cover.jpg");
  await expect(env.authenticatedContext("alice").storage().ref("games/g1/cover.jpg").delete()).rejects.toBeDefined();
  await env.authenticatedContext("boss").storage().ref("games/g1/cover.jpg").delete();
});
