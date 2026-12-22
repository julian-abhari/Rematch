// ==== matches: friends feed (visibleTo), tournament-participant reads, reads of missing docs ====
// Spec: orchestrator decisions 1-3 (HANDOFF_FIX_feedrules.md). Models the exact queries the app issues:
//   feed:        matches where visibleTo array-contains <me> orderBy playedAt desc limit n
//   tournament:  matches where tournamentId == X [and tournamentRound == n]
const { initializeTestEnvironment } = require("@firebase/rules-unit-testing");
const firebase = require("firebase/compat/app");
require("firebase/compat/firestore");
const fs = require("fs");
const path = require("path");

let testEnv;
beforeAll(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-feedrules",
    firestore: { rules: fs.readFileSync(path.join(__dirname, "../../firestore.rules"), "utf8") },
  });
});
afterAll(async () => testEnv.cleanup());

const as = (uid) => testEnv.authenticatedContext(uid).firestore();
const admin = (fn) => testEnv.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
const ok = (p) => expect(p).resolves.not.toThrow();
const denied = (p) => expect(p).rejects.toThrow(/PERMISSION_DENIED|permission|false for|evaluation error|for 'list'|for 'get'/i);

// Friend graph: alice-bob, alice-carol, bob-carol are mutual friends; dave is a stranger; erin is dave's friend only.
beforeEach(async () => {
  await testEnv.clearFirestore();
  await admin(async (db) => {
    const friends = { alice: ["bob", "carol"], bob: ["alice", "carol"], carol: ["alice", "bob"], dave: ["erin"], erin: ["dave"] };
    for (const [uid, friendIds] of Object.entries(friends)) {
      await db.collection("users").doc(uid).set({ displayName: uid, userTag: uid, userTagLower: uid, friendIds });
    }
  });
});

const T = (n) => new Date(Date.now() - n * 60000);
const matchDoc = (by, participantIds, visibleTo, extra = {}) => ({
  participantIds, participants: participantIds.map((uid) => ({ uid })), mode: "versus",
  result: { type: "win", winnerUids: [participantIds[0]] }, playedAt: T(1), createdBy: by, visibleTo, ...extra,
});
const feedQuery = (uid) => as(uid).collection("matches").where("visibleTo", "array-contains", uid).orderBy("playedAt", "desc").limit(30).get();

describe("create: visibleTo audience", () => {
  it("POSITIVE: participants + the creator's friends is accepted (bob writes bob-vs-carol, shows to friend alice)", async () => {
    await ok(as("bob").collection("matches").doc("ok1").set(matchDoc("bob", ["bob", "carol"], ["bob", "carol", "alice"])));
  });
  it("POSITIVE: participants only is accepted", async () => {
    await ok(as("alice").collection("matches").doc("ok2").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"])));
  });
  it("NEGATIVE: missing visibleTo, non-list visibleTo, or one that omits a participant is denied", async () => {
    const noField = matchDoc("alice", ["alice", "bob"], null); delete noField.visibleTo;
    await denied(as("alice").collection("matches").doc("n1").set(noField));
    await denied(as("alice").collection("matches").doc("n2").set(matchDoc("alice", ["alice", "bob"], "alice")));
    await denied(as("alice").collection("matches").doc("n3").set(matchDoc("alice", ["alice", "bob"], ["alice"])));
  });
  it("NEGATIVE: a non-friend of the creator in visibleTo is denied (cannot push a match into a stranger's feed)", async () => {
    await denied(as("alice").collection("matches").doc("n4").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob", "dave"])));
    // only the CREATOR's friends count (erin is dave's friend, not alice's)
    await denied(as("alice").collection("matches").doc("n5").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob", "erin"])));
  });
});

describe("friends feed query (visibleTo array-contains me, orderBy playedAt desc, limit)", () => {
  beforeEach(async () => {
    await admin(async (db) => {
      await db.collection("matches").doc("bc").set(matchDoc("bob", ["bob", "carol"], ["bob", "carol", "alice"], { playedAt: T(5) }));
      await db.collection("matches").doc("bc2").set(matchDoc("carol", ["bob", "carol"], ["bob", "carol", "alice"], { playedAt: T(2) }));
      await db.collection("matches").doc("de").set(matchDoc("dave", ["dave", "erin"], ["dave", "erin"]));
    });
  });
  it("POSITIVE: a friend sees the third-party matches in the feed query, newest first", async () => {
    const snap = await feedQuery("alice");
    expect(snap.docs.map((d) => d.id)).toEqual(["bc2", "bc"]);
    await ok(as("alice").collection("matches").doc("bc").get());
  });
  it("NEGATIVE: a stranger's feed query returns nothing of it; another user's uid, or no filter, is denied", async () => {
    expect((await feedQuery("dave")).docs.map((d) => d.id)).toEqual(["de"]); // only his own world
    await denied(as("dave").collection("matches").where("visibleTo", "array-contains", "alice").orderBy("playedAt", "desc").limit(30).get());
    await denied(as("dave").collection("matches").orderBy("playedAt", "desc").limit(30).get());
    await denied(as("dave").collection("matches").doc("bc").get());
  });
  it("NEGATIVE: the feed audience gives READ only: a visibleTo friend cannot update or delete", async () => {
    await denied(as("alice").collection("matches").doc("bc").update({ description: "x" }));
    await denied(as("alice").collection("matches").doc("bc").delete());
  });
  // KNOWN LIMITATION (documented, not solved): visibleTo is a write-time snapshot. If carol later unfriends
  // alice, alice stays in visibleTo of carol's/bob's OLD matches and keeps seeing them; friends made later do
  // not see older matches. Pinned here so a future fix (Cloud Function re-sync) flips this on purpose.
  it("KNOWN LIMITATION: an ex-friend still sees matches written while they were a friend", async () => {
    await admin((db) => db.collection("users").doc("carol").update({ friendIds: ["bob"] }));
    await admin((db) => db.collection("users").doc("alice").update({ friendIds: ["bob"] }));
    expect((await feedQuery("alice")).docs.map((d) => d.id)).toEqual(["bc2", "bc"]);
  });
});

describe("update: visibleTo", () => {
  beforeEach(() => admin((db) => db.collection("matches").doc("m").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob", "carol"]))));
  it("POSITIVE: an edit that does not touch visibleTo is accepted (the app never sends it on update)", async () => {
    await ok(as("bob").collection("matches").doc("m").update({ description: "rematch!" }));
  });
  it("POSITIVE: recomputing visibleTo with the updater's friends (participants kept) is accepted", async () => {
    await ok(as("bob").collection("matches").doc("m").update({ visibleTo: ["alice", "bob"] }));
  });
  it("NEGATIVE: removing a participant, adding a non-friend, a non-list, or deleting the field is denied", async () => {
    await denied(as("alice").collection("matches").doc("m").update({ visibleTo: ["alice", "carol"] }));
    await denied(as("alice").collection("matches").doc("m").update({ visibleTo: ["alice", "bob", "dave"] }));
    await denied(as("alice").collection("matches").doc("m").update({ visibleTo: "alice" }));
    await denied(as("alice").collection("matches").doc("m").update({ visibleTo: firebase.firestore.FieldValue.delete() }));
  });
});

describe("reading a document that does not exist", () => {
  beforeEach(() => admin(async (db) => {
    await db.collection("matches").doc("exists").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"]));
    await db.collection("tournaments").doc("t1").set({ participantIds: ["alice", "bob"], createdBy: "alice", status: "ongoing", gameIds: [], createdAt: T(9) });
  }));
  it("POSITIVE: a signed-in user reads a missing match / tournament (exists == false, no error), also in a transaction", async () => {
    expect((await as("carol").collection("matches").doc("gone").get()).exists).toBe(false);
    expect((await as("alice").collection("tournaments").doc("t1_r2").get()).exists).toBe(false);
    const db = as("alice");
    const exists = await db.runTransaction(async (tx) => (await tx.get(db.collection("tournaments").doc("t1_r2"))).exists);
    expect(exists).toBe(false);
  });
  it("NEGATIVE: a stranger is still denied on an EXISTING match and tournament", async () => {
    await denied(as("dave").collection("matches").doc("exists").get());
    await denied(as("dave").collection("tournaments").doc("t1").get());
  });
  it("NEGATIVE: unauthenticated reads are denied, existing or missing", async () => {
    const anon = testEnv.unauthenticatedContext().firestore();
    await denied(anon.collection("matches").doc("gone").get());
    await denied(anon.collection("tournaments").doc("t1_r2").get());
    await denied(anon.collection("matches").doc("exists").get());
  });
});

describe("tournament matches between OTHER participants (3-player tournament: A and B play, C recomputes)", () => {
  beforeEach(() => admin(async (db) => {
    await db.collection("tournaments").doc("t3").set({ participantIds: ["alice", "bob", "carol"], createdBy: "alice", status: "ongoing", gameIds: ["g"], createdAt: T(9) });
    await db.collection("tournaments").doc("tx").set({ participantIds: ["alice", "bob"], createdBy: "alice", status: "ongoing", gameIds: ["g"], createdAt: T(9) });
    await db.collection("matches").doc("ab").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"], { tournamentId: "t3", tournamentRound: 1 }));
    await db.collection("matches").doc("ab_x").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"], { tournamentId: "tx", tournamentRound: 1 }));
    await db.collection("matches").doc("ab_r2").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"], { tournamentId: "t3", tournamentRound: 2 }));
  }));
  const q = (uid, t, round) => {
    let c = as(uid).collection("matches").where("tournamentId", "==", t);
    if (round != null) c = c.where("tournamentRound", "==", round);
    return c.get();
  };
  it("POSITIVE: C (participant of the tournament, not in the match) reads the A-vs-B match by get and by the recompute query", async () => {
    await ok(as("carol").collection("matches").doc("ab").get());
    expect((await q("carol", "t3", 1)).docs.map((d) => d.id)).toEqual(["ab"]);
    expect((await q("carol", "t3")).docs.map((d) => d.id).sort()).toEqual(["ab", "ab_r2"]);
    expect((await q("alice", "t3", 1)).docs.map((d) => d.id)).toEqual(["ab"]);
  });
  it("NEGATIVE: a stranger is denied the same queries and gets; so is C for a tournament she is not in (list query)", async () => {
    await denied(q("dave", "t3", 1));
    await denied(q("dave", "t3"));
    await denied(as("dave").collection("matches").doc("ab").get());
    await denied(q("carol", "tx", 1)); // list: not provable (friend access exists only for single gets)
    await denied(q("frank", "tx", 1));
    await denied(as("frank").collection("matches").doc("ab_x").get()); // frank: no friend, not in tx
  });
  it("NEGATIVE: a bare matches query by C is denied, and tournament membership gives no write access", async () => {
    await denied(as("carol").collection("matches").get());
    await denied(as("carol").collection("matches").doc("ab").update({ description: "x" }));
    await denied(as("carol").collection("matches").doc("ab").delete());
  });
  it("NEGATIVE: a match whose tournamentId is missing / non-string / points to a missing tournament grants nothing", async () => {
    await admin(async (db) => {
      await db.collection("matches").doc("nt").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"]));
      await db.collection("matches").doc("ghost").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"], { tournamentId: "nope", tournamentRound: 1 }));
      await db.collection("matches").doc("num").set(matchDoc("alice", ["alice", "bob"], ["alice", "bob"], { tournamentId: 7 }));
    });
    // frank is a participant of a real tournament but a friend of nobody
    await admin((db) => db.collection("tournaments").doc("t4").set({ participantIds: ["frank", "alice"], createdBy: "alice", status: "ongoing", gameIds: [], createdAt: T(9) }));
    await denied(as("frank").collection("matches").doc("nt").get());
    await denied(as("frank").collection("matches").doc("ghost").get());
    await denied(as("frank").collection("matches").doc("num").get());
  });
});
