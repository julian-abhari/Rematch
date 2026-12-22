// ==== core ====
// Firestore security rules tests for users, usernames, friendRequests, and matches

const {
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const fs = require("fs");
const path = require("path");

let testEnv;

beforeAll(async () => {
  const rulesPath = path.join(__dirname, "../../firestore.rules");
  const rulesContent = fs.readFileSync(rulesPath, "utf8");

  testEnv = await initializeTestEnvironment({
    projectId: "rematch-test",
    firestore: {
      rules: rulesContent,
    },
  });
});

afterAll(async () => {
  await testEnv.cleanup();
});

const _dbCache = new WeakMap();
function db(ctx) {
  if (!_dbCache.has(ctx)) _dbCache.set(ctx, ctx.firestore());
  return _dbCache.get(ctx);
}

// Helper to check if an operation succeeds
async function assertOperationSucceeds(operation) {
  try {
    await operation;
  } catch (err) {
    throw new Error(`Operation should have succeeded but failed: ${err.message}`);
  }
}

// Helper to check if an operation fails with permission denied
async function assertOperationFails(operation) {
  try {
    await operation;
    throw new Error(`Operation should have failed but succeeded`);
  } catch (err) {
    // Check for permission denied in various formats
    const isPermissionDenied = err.message.includes("PERMISSION_DENIED") || 
                               err.message.includes("Permission denied") ||
                               err.message.includes("false for");
    if (!isPermissionDenied) {
      throw new Error(`Operation failed with unexpected error: ${err.message}`);
    }
  }
}

// Seed a standard world with fixed IDs
async function seedStandardWorld() {
  const ctx = testEnv.authenticatedContext("seed");
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    
    // Users: alice friendIds [bob,dave], bob friendIds [alice], dave friendIds [alice], carol stranger friendIds []
    await db.collection("users").doc("alice").set({
      displayName: "Alice",
      userTag: "alice_player",
      friendIds: ["bob", "dave"],
    });
    await db.collection("users").doc("bob").set({
      displayName: "Bob",
      userTag: "bob_player",
      friendIds: ["alice"],
    });
    await db.collection("users").doc("dave").set({
      displayName: "Dave",
      userTag: "dave_player",
      friendIds: ["alice"],
    });
    await db.collection("users").doc("carol").set({
      displayName: "Carol",
      userTag: "carol_player",
      friendIds: [],
    });

    // Match m1 with participants alice and bob, created by alice
    await db.collection("matches").doc("m1").set({
      participantIds: ["alice", "bob"],
      participants: [{ uid: "alice", score: 10 }, { uid: "bob", score: 5 }],
      mode: "versus",
      result: { type: "win", winnerUids: ["alice"] },
      playedAt: new Date(),
      createdBy: "alice",
    });

    // Friend request from alice to bob (pending)
    await db.collection("friendRequests").doc("alice_bob_pending").set({
      fromUid: "alice",
      toUid: "bob",
      status: "pending",
    });

    // Friend request from bob to dave (accepted)
    await db.collection("friendRequests").doc("bob_dave_accepted").set({
      fromUid: "bob",
      toUid: "dave",
      status: "accepted",
    });

    // Username tags
    await db.collection("usernames").doc("alice_player").set({ uid: "alice" });
    await db.collection("usernames").doc("bob_player").set({ uid: "bob" });
    await db.collection("usernames").doc("dave_player").set({ uid: "dave" });
    await db.collection("usernames").doc("carol_player").set({ uid: "carol" });
  });
}

// Clear Firestore before each test
beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedStandardWorld();
});

describe("Firestore Security Rules", () => {
  describe("User profiles (users/{uid})", () => {
    it("should allow signed-in users to read any user profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");
      await assertOperationSucceeds(
        db(aliceCtx).collection("users").doc("alice").get()
      );
      await assertOperationSucceeds(
        db(aliceCtx).collection("users").doc("bob").get()
      );
    });

    it("should allow users to write only their own profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");
      
      await assertOperationSucceeds(
        db(aliceCtx).collection("users").doc("alice").update({ displayName: "Alice Updated" })
      );

      await assertOperationFails(
        db(aliceCtx).collection("users").doc("bob").update({ displayName: "Bob Updated" })
      );
    });

    it("should deny unauthenticated reads", async () => {
      const unauth = testEnv.unauthenticatedContext();

      await assertOperationFails(
        db(unauth).collection("users").doc("alice").get()
      );
    });

    it("user A cannot write user B's profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("users").doc("bob").set({
          displayName: "Bob",
          userTag: "bob_player",
        })
      );
    });
  });

  describe("Usernames (usernames/{tag})", () => {
    it("should allow reading username tags", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        db(aliceCtx).collection("usernames").doc("alice_player").get()
      );
    });

    it("should allow creating username with matching uid when the user doc carries that tag (same commit)", async () => {
      const daveCtx = testEnv.authenticatedContext("dave");
      // dave's seeded user doc already exists (userTag dave_player); a NEW tag must come with a new profile,
      // so a second lock for the same uid is refused (one tag per account) ...
      await assertOperationFails(
        db(daveCtx).collection("usernames").doc("dave_new").set({ uid: "dave" })
      );
      // ... while a brand-new account claims user doc + lock together.
      const erinCtx = testEnv.authenticatedContext("erin");
      const batch = db(erinCtx).batch();
      batch.set(db(erinCtx).collection("users").doc("erin"), { displayName: "Erin", userTag: "erin_new", friendIds: [] });
      batch.set(db(erinCtx).collection("usernames").doc("erin_new"), { uid: "erin" });
      await assertOperationSucceeds(batch.commit());
    });

    it("should deny creating username with mismatched uid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("usernames").doc("bob_player").set({
          uid: "bob",
        })
      );
    });

    it("usernames cannot be overwritten by another user", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("usernames").doc("alice_player").set({
          uid: "bob",
        })
      );
    });
  });

  describe("Friend requests (friendRequests/{id})", () => {
    it("should allow creating friend request with own fromUid", async () => {
      const daveCtx = testEnv.authenticatedContext("dave");

      await assertOperationSucceeds(
        db(daveCtx).collection("friendRequests").doc("dave_bob").set({
          fromUid: "dave",
          toUid: "bob",
          status: "pending",
        })
      );
    });

    it("friendRequests cannot be created with another user's fromUid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("friendRequests").doc("bob_fake_request").set({
          fromUid: "bob",
          toUid: "dave",
          status: "pending",
        })
      );
    });

    it("should allow reading own friend requests as sender", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        db(aliceCtx).collection("friendRequests").doc("alice_bob_pending").get()
      );
    });

    it("should allow reading own friend requests as recipient", async () => {
      const bobCtx = testEnv.authenticatedContext("bob");

      await assertOperationSucceeds(
        db(bobCtx).collection("friendRequests").doc("alice_bob_pending").get()
      );
    });

    it("should deny reading other users friend requests", async () => {
      const carolCtx = testEnv.authenticatedContext("carol");

      await assertOperationFails(
        db(carolCtx).collection("friendRequests").doc("alice_bob_pending").get()
      );
    });

    it("should allow recipient to accept friend request", async () => {
      const bobCtx = testEnv.authenticatedContext("bob");

      await assertOperationSucceeds(
        db(bobCtx).collection("friendRequests").doc("alice_bob_pending").update({
          status: "accepted",
        })
      );
    });

    it("should allow recipient to decline friend request", async () => {
      const bobCtx = testEnv.authenticatedContext("bob");

      await assertOperationSucceeds(
        db(bobCtx).collection("friendRequests").doc("alice_bob_pending").update({
          status: "declined",
        })
      );
    });

    it("sender cannot accept their own request", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("friendRequests").doc("alice_bob_pending").update({
          status: "accepted",
        })
      );
    });

    it("third party cannot read friend request", async () => {
      const daveCtx = testEnv.authenticatedContext("dave");

      await assertOperationFails(
        db(daveCtx).collection("friendRequests").doc("alice_bob_pending").get()
      );
    });
  });

  describe("Matches (matches/{id})", () => {
    it("should allow participants to create matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        db(aliceCtx).collection("matches").doc("new_match_alice_bob").set({
          participantIds: ["alice", "bob"],
          visibleTo: ["alice", "bob"],
          participants: [{ uid: "alice", score: 10 }, { uid: "bob", score: 5 }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );
    });

    it("should deny creating matches with non-friend participants", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("matches").doc("match_with_carol").set({
          participantIds: ["alice", "carol"],
          participants: [{ uid: "alice" }, { uid: "carol" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );
    });

    it("should allow participants to read matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        db(aliceCtx).collection("matches").doc("m1").get()
      );

      const bobCtx = testEnv.authenticatedContext("bob");
      await assertOperationSucceeds(
        db(bobCtx).collection("matches").doc("m1").get()
      );
    });

    it("a friend of a participant CAN read but cannot update/delete it", async () => {
      const daveCtx = testEnv.authenticatedContext("dave");

      // Dave is friend of alice (a participant), so can read
      await assertOperationSucceeds(
        db(daveCtx).collection("matches").doc("m1").get()
      );

      // But cannot update
      await assertOperationFails(
        db(daveCtx).collection("matches").doc("m1").update({
          description: "Dave tried to edit",
        })
      );

      // And cannot delete
      await assertOperationFails(
        db(daveCtx).collection("matches").doc("m1").delete()
      );
    });

    it("a stranger CANNOT read someone else's match", async () => {
      const carolCtx = testEnv.authenticatedContext("carol");

      await assertOperationFails(
        db(carolCtx).collection("matches").doc("m1").get()
      );
    });

    it("a participant cannot add a non-friend to participantIds", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        db(aliceCtx).collection("matches").doc("m1").update({
          participantIds: ["alice", "bob", "carol"],
        })
      );
    });

    it("should allow participants to update matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        db(aliceCtx).collection("matches").doc("m1").update({
          description: "Updated by alice",
        })
      );

      const bobCtx = testEnv.authenticatedContext("bob");
      await assertOperationSucceeds(
        db(bobCtx).collection("matches").doc("m1").update({
          description: "Updated by bob",
        })
      );
    });

    it("should allow participants to delete matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      // Create a match for alice to delete
      await assertOperationSucceeds(
        db(aliceCtx).collection("matches").doc("alice_match_to_delete").set({
          participantIds: ["alice", "bob"],
          visibleTo: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        db(aliceCtx).collection("matches").doc("alice_match_to_delete").delete()
      );
    });

    it("should deny non-participants from updating matches", async () => {
      const carolCtx = testEnv.authenticatedContext("carol");

      await assertOperationFails(
        db(carolCtx).collection("matches").doc("m1").update({
          description: "Carol tried to update",
        })
      );
    });

    it("should deny non-participants from deleting matches", async () => {
      const carolCtx = testEnv.authenticatedContext("carol");

      await assertOperationFails(
        db(carolCtx).collection("matches").doc("m1").delete()
      );
    });
  });
});

// ---- friendIds hardening (review finding: owner could write arbitrary friendIds) ----
describe("friendIds can only grow via an ACCEPTED friend request", () => {
  async function seed(requests = {}) {
    await testEnv.clearFirestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const d = ctx.firestore();
      await d.collection("users").doc("alice").set({ displayName: "Alice", friendIds: ["bob"] });
      await d.collection("users").doc("bob").set({ displayName: "Bob", friendIds: ["alice"] });
      await d.collection("users").doc("carol").set({ displayName: "Carol", friendIds: [] });
      await d.collection("users").doc("dave").set({ displayName: "Dave", friendIds: [] });
      for (const [id, data] of Object.entries(requests)) {
        await d.collection("friendRequests").doc(id).set(data);
      }
    });
  }

  it("user cannot add a stranger to their own friendIds (no request)", async () => {
    await seed();
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationFails(alice.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
  });

  it("user cannot add someone with only a PENDING request", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "pending" } });
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationFails(alice.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
  });

  it("user cannot add someone whose request was DECLINED", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "declined" } });
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationFails(alice.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
  });

  it("user can add the counterpart of an ACCEPTED request (appended)", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "accepted" } });
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationSucceeds(alice.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
  });

  it("sender can mirror the accepter into their own friendIds after acceptance", async () => {
    await seed({ dave_alice: { fromUid: "dave", toUid: "alice", status: "accepted" } });
    const dave = db(testEnv.authenticatedContext("dave"));
    await assertOperationSucceeds(dave.collection("users").doc("dave").update({ friendIds: ["alice"] }));
  });

  it("accepted request does not let a THIRD user add someone else", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "accepted" } });
    const dave = db(testEnv.authenticatedContext("dave"));
    await assertOperationFails(dave.collection("users").doc("dave").update({ friendIds: ["alice"] }));
  });

  it("cannot add two friends at once, even if both are accepted", async () => {
    await seed({
      carol_alice: { fromUid: "carol", toUid: "alice", status: "accepted" },
      dave_alice: { fromUid: "dave", toUid: "alice", status: "accepted" },
    });
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationFails(alice.collection("users").doc("alice").update({ friendIds: ["bob", "carol", "dave"] }));
  });

  it("user can unfriend (remove from own friendIds)", async () => {
    await seed();
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationSucceeds(alice.collection("users").doc("alice").update({ friendIds: [] }));
  });

  it("user cannot edit another user's friendIds", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "accepted" } });
    const carol = db(testEnv.authenticatedContext("carol"));
    await assertOperationFails(carol.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
  });

  it("other profile fields stay owner-writable without touching friendIds", async () => {
    await seed();
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationSucceeds(alice.collection("users").doc("alice").update({ displayName: "Alice B" }));
  });

  it("requester cannot self-accept; non-recipient cannot change request; fromUid/toUid are immutable", async () => {
    await seed({ carol_alice: { fromUid: "carol", toUid: "alice", status: "pending" } });
    const carol = db(testEnv.authenticatedContext("carol"));
    const alice = db(testEnv.authenticatedContext("alice"));
    await assertOperationFails(carol.collection("friendRequests").doc("carol_alice").update({ status: "accepted" }));
    await assertOperationFails(alice.collection("friendRequests").doc("carol_alice").update({ status: "accepted", toUid: "dave" }));
    await assertOperationSucceeds(alice.collection("friendRequests").doc("carol_alice").update({ status: "accepted" }));
  });
});
