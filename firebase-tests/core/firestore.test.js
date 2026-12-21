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

// Helper to check if an operation succeeds
async function assertOperationSucceeds(operation) {
  try {
    await operation;
  } catch (err) {
    throw new Error(`Operation should have succeeded but failed: ${err.message}`);
  }
}

// Helper to check if an operation fails with permission denied
async function assertOperationFails(operation, expectedMessage = "Permission denied") {
  try {
    await operation;
    throw new Error(`Operation should have failed but succeeded`);
  } catch (err) {
    if (!err.message.includes(expectedMessage)) {
      throw new Error(`Operation failed with unexpected error: ${err.message}`);
    }
  }
}

describe("Firestore Security Rules", () => {
  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  describe("User profiles (users/{uid})", () => {
    it("should allow signed-in users to read any user profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await aliceCtx.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
      });

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice").get()
      );
    });

    it("should allow users to write only their own profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice").set({
          displayName: "Alice",
          userTag: "alice_player",
        })
      );

      await assertOperationFails(
        aliceCtx.firestore().collection("users").doc("bob").set({
          displayName: "Bob",
          userTag: "bob_player",
        })
      );
    });

    it("should deny unauthenticated reads", async () => {
      const unauth = testEnv.unauthenticatedContext();

      await assertOperationFails(
        unauth.firestore().collection("users").doc("alice").get()
      );
    });

    it("user A cannot write user B's profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        aliceCtx.firestore().collection("users").doc("bob").set({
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
        aliceCtx.firestore().collection("usernames").doc("alice_player").set({
          uid: "alice",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("usernames").doc("alice_player").get()
      );
    });

    it("should allow creating username with matching uid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("usernames").doc("alice_player").set({
          uid: "alice",
        })
      );
    });

    it("should deny creating username with mismatched uid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        aliceCtx.firestore().collection("usernames").doc("bob_player").set({
          uid: "bob",
        })
      );
    });

    it("usernames can't be overwritten by another user", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        aliceCtx.firestore().collection("usernames").doc("alice_player").set({
          uid: "bob",
        })
      );
    });
  });

  describe("Friend requests (friendRequests/{id})", () => {
    it("should allow creating friend request", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );
    });

    it("should allow reading own friend requests", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice_bob").get()
      );
    });

    it("should allow recipient to read and update friend request", async () => {
      const bobCtx = testEnv.authenticatedContext("bob");

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice_bob").get()
      );

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice_bob").update({
          status: "accepted",
        })
      );
    });

    it("should deny reading other users friend requests", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie");

      await assertOperationFails(
        charlieCtx.firestore().collection("friendRequests").doc("alice_bob").get()
      );
    });

    it("friendRequests can't be created with another user's fromUid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        aliceCtx.firestore().collection("friendRequests").doc("bob_charlie").set({
          fromUid: "bob",
          toUid: "charlie",
          status: "pending",
        })
      );
    });
  });

  describe("Matches (matches/{id})", () => {
    it("should allow participants to create matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await aliceCtx.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
        friendIds: ["bob"],
      });

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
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
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "charlie"],
          participants: [{ uid: "alice" }, { uid: "charlie" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );
    });

    it("should allow participants to read matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await aliceCtx.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
        friendIds: ["bob"],
      });

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").get()
      );
    });

    it("should allow friends of participants to read matches", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie");

      await charlieCtx.firestore().collection("users").doc("charlie").set({
        displayName: "Charlie",
        userTag: "charlie_player",
        friendIds: ["alice"],
      });

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").get()
      );
    });

    it("a stranger CANNOT read someone else's match", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie");

      await charlieCtx.firestore().collection("users").doc("charlie").set({
        displayName: "Charlie",
        userTag: "charlie_player",
        friendIds: [],
      });

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match1").get()
      );
    });

    it("a friend of a participant CAN read but cannot update/delete it", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie");

      await charlieCtx.firestore().collection("users").doc("charlie").set({
        displayName: "Charlie",
        userTag: "charlie_player",
        friendIds: ["alice"],
      });

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").get()
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match1").update({
          description: "Charlie tried to edit",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match1").delete()
      );
    });

    it("a participant cannot add a non-friend to participantIds", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await assertOperationFails(
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "charlie"],
          participants: [{ uid: "alice" }, { uid: "charlie" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );
    });

    it("should allow participants to update matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await aliceCtx.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
        friendIds: ["bob"],
      });

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").update({
          description: "Updated description",
        })
      );
    });

    it("should allow participants to delete matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice");

      await aliceCtx.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
        friendIds: ["bob"],
      });

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match1").delete()
      );

      await assertOperationFails(
        aliceCtx.firestore().collection("matches").doc("match1").get()
      );
    });

    it("should deny non-participants from updating matches", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie");

      await charlieCtx.firestore().collection("users").doc("charlie").set({
        displayName: "Charlie",
        userTag: "charlie_player",
        friendIds: [],
      });

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match1").update({
          description: "Charlie tried to edit",
        })
      );
    });
  });
});
