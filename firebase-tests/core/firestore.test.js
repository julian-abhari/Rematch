// ==== core ====
// Firestore security rules tests for users, usernames, friendRequests, and matches

const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const fs = require("fs");
const path = require("path");

describe("Firestore Security Rules", () => {
  let testEnv;

  beforeAll(async () => {
    // Read rules file content directly to avoid path resolution issues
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

  beforeEach(async () => {
    // Clear Firestore before each test
    await testEnv.clearFirestore();
  });

  describe("User profiles (users/{uid})", () => {
    it("should allow signed-in users to read any user profile", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("users").doc("alice").set({
          displayName: "Alice",
          userTag: "alice_player",
        })
      );

      const bob = testEnv.authenticatedContext("bob");
      await assertSucceeds(
        bob.firestore().collection("users").doc("alice").get()
      );
    });

    it("should allow users to write only their own profile", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("users").doc("alice").set({
          displayName: "Alice",
          userTag: "alice_player",
        })
      );

      await assertFails(
        alice.firestore().collection("users").doc("bob").set({
          displayName: "Bob",
          userTag: "bob_player",
        }),
        "Permission denied"
      );
    });

    it("should deny unauthenticated reads", async () => {
      const unauth = testEnv.unauthenticatedContext();

      await assertFails(
        unauth.firestore().collection("users").doc("alice").get(),
        "Permission denied"
      );
    });
  });

  describe("Usernames (usernames/{tag})", () => {
    it("should allow reading username tags", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("usernames").doc("alice_player").set({
          uid: "alice",
        })
      );

      const bob = testEnv.authenticatedContext("bob");
      await assertSucceeds(
        bob.firestore().collection("usernames").doc("alice_player").get()
      );
    });

    it("should allow creating username with matching uid", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("usernames").doc("alice_player").set({
          uid: "alice",
        })
      );
    });

    it("should deny creating username with mismatched uid", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertFails(
        alice.firestore().collection("usernames").doc("bob_player").set({
          uid: "bob",
        }),
        "Permission denied"
      );
    });
  });

  describe("Friend requests (friendRequests/{id})", () => {
    it("should allow creating friend request", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );
    });

    it("should allow reading own friend requests", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );

      await assertSucceeds(
        alice.firestore().collection("friendRequests").doc("alice_bob").get()
      );
    });

    it("should allow recipient to read and update friend request", async () => {
      const alice = testEnv.authenticatedContext("alice");
      const bob = testEnv.authenticatedContext("bob");

      await assertSucceeds(
        alice.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );

      await assertSucceeds(
        bob.firestore().collection("friendRequests").doc("alice_bob").get()
      );

      await assertSucceeds(
        bob.firestore().collection("friendRequests").doc("alice_bob").update({
          status: "accepted",
        })
      );
    });

    it("should deny reading other users friend requests", async () => {
      const alice = testEnv.authenticatedContext("alice");
      const charlie = testEnv.authenticatedContext("charlie");

      await assertSucceeds(
        alice.firestore().collection("friendRequests").doc("alice_bob").set({
          fromUid: "alice",
          toUid: "bob",
          status: "pending",
        })
      );

      await assertFails(
        charlie.firestore().collection("friendRequests").doc("alice_bob").get(),
        "Permission denied"
      );
    });
  });

  describe("Matches (matches/{id})", () => {
    beforeEach(async () => {
      // Set up user profiles and friend relationships
      const alice = testEnv.authenticatedContext("alice");
      const bob = testEnv.authenticatedContext("bob");

      await alice.firestore().collection("users").doc("alice").set({
        displayName: "Alice",
        userTag: "alice_player",
        friendIds: ["bob"],
      });

      await bob.firestore().collection("users").doc("bob").set({
        displayName: "Bob",
        userTag: "bob_player",
        friendIds: ["alice"],
      });
    });

    it("should allow participants to create matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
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
      const alice = testEnv.authenticatedContext("alice");

      await assertFails(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "charlie"],
          participants: [{ uid: "alice" }, { uid: "charlie" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        }),
        "Permission denied"
      );
    });

    it("should allow participants to read matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").get()
      );

      const bob = testEnv.authenticatedContext("bob");
      await assertSucceeds(
        bob.firestore().collection("matches").doc("match1").get()
      );
    });

    it("should allow friends of participants to read matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      // Charlie is friend with alice, should be able to read the match
      const charlie = testEnv.authenticatedContext("charlie");

      await alice.firestore().collection("users").doc("alice").update({
        friendIds: ["bob", "charlie"],
      });

      await charlie.firestore().collection("users").doc("charlie").set({
        displayName: "Charlie",
        userTag: "charlie_player",
        friendIds: ["alice"],
      });

      await assertSucceeds(
        charlie.firestore().collection("matches").doc("match1").get()
      );
    });

    it("should allow participants to update matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").update({
          description: "Updated description",
        })
      );

      const bob = testEnv.authenticatedContext("bob");
      await assertSucceeds(
        bob.firestore().collection("matches").doc("match1").update({
          description: "Bob updated it",
        })
      );
    });

    it("should allow participants to delete matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").delete()
      );

      // Verify it's deleted
      await assertFails(
        alice.firestore().collection("matches").doc("match1").get(),
        "No such document"
      );
    });

    it("should deny non-participants from updating matches", async () => {
      const alice = testEnv.authenticatedContext("alice");

      await assertSucceeds(
        alice.firestore().collection("matches").doc("match1").set({
          participantIds: ["alice", "bob"],
          participants: [{ uid: "alice" }, { uid: "bob" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice"] },
          playedAt: new Date(),
          createdBy: "alice",
        })
      );

      const charlie = testEnv.authenticatedContext("charlie");

      await assertFails(
        charlie.firestore().collection("matches").doc("match1").update({
          description: "Charlie tried to edit",
        }),
        "Permission denied"
      );
    });
  });
});
