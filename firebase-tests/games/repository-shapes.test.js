/**
 * Documents written by FirestoreGameRepository (bare-slug ids, merge-safe library) must be accepted by the rules.
 * Positive-shape tests only; rejection tests for the games rules live with the rules owner.
 */
const { initializeTestEnvironment } = require("@firebase/rules-unit-testing");
const fs = require("fs");
const path = require("path");

const PROJECT_ROOT = path.dirname(path.dirname(__dirname));
const RULES = fs.readFileSync(path.join(PROJECT_ROOT, "firestore.rules"), "utf8");
const ALICE = "alice_repo_shape";

describe("FirestoreGameRepository document shapes", () => {
  let testEnv;
  beforeAll(async () => {
    testEnv = await initializeTestEnvironment({ projectId: "demo-fs-games-shapes", firestore: { rules: RULES } });
  });
  afterAll(async () => { await testEnv.cleanup(); });
  beforeEach(async () => { await testEnv.clearFirestore(); });

  it("creates a game with id == slug, then the creator sets the cover path", async () => {
    const db = testEnv.authenticatedContext(ALICE).firestore();
    const ref = db.collection("games").doc("catan");
    await ref.set({
      id: "catan", title: "Catan", titleLower: "catan", kind: "board", mode: "versus",
      createdBy: ALICE, createdAt: require("firebase/compat/app").default.firestore.FieldValue.serverTimestamp(),
    });
    await ref.update({ coverPhotoPath: "games/catan/cover.jpg" });
    const snap = await ref.get();
    expect(snap.data().coverPhotoPath).toBe("games/catan/cover.jpg");
  });

  it("library: add is create-if-missing; house rules update touches only houseRules (favorite survives)", async () => {
    const db = testEnv.authenticatedContext(ALICE).firestore();
    const lib = db.collection("users").doc(ALICE).collection("games").doc("catan");
    await lib.set({ addedAt: new Date(), favorite: false, hidden: false }, { merge: true });
    await lib.update({ favorite: true });
    await lib.update({ houseRules: "No trading turn 1" });          // updateHouseRules on an existing entry
    const after = (await lib.get()).data();
    expect(after.favorite).toBe(true);
    expect(after.houseRules).toBe("No trading turn 1");
  });
});
