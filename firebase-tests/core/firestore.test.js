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
  describe("User profiles (users/{uid})", () => {
    it("should allow signed-in users to read any user profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice1");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice1").set({
          displayName: "Alice",
          userTag: "alice_player",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice1").get()
      );
    });

    it("should allow users to write only their own profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice2");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice2").set({
          displayName: "Alice",
          userTag: "alice_player",
        })
      );

      await assertOperationFails(
        aliceCtx.firestore().collection("users").doc("bob2").set({
          displayName: "Bob",
          userTag: "bob_player",
        })
      );
    });

    it("should deny unauthenticated reads", async () => {
      const unauth = testEnv.unauthenticatedContext();

      await assertOperationFails(
        unauth.firestore().collection("users").doc("alice3").get()
      );
    });

    it("user A cannot write user B's profile", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice4");

      await assertOperationFails(
        aliceCtx.firestore().collection("users").doc("bob4").set({
          displayName: "Bob",
          userTag: "bob_player",
        })
      );
    });
  });

  describe("Usernames (usernames/{tag})", () => {
    it("should allow reading username tags", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice5");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("usernames").doc("alice_player5").set({
          uid: "alice5",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("usernames").doc("alice_player5").get()
      );
    });

    it("should allow creating username with matching uid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice6");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("usernames").doc("alice_player6").set({
          uid: "alice6",
        })
      );
    });

    it("should deny creating username with mismatched uid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice7");

      await assertOperationFails(
        aliceCtx.firestore().collection("usernames").doc("bob_player7").set({
          uid: "bob7",
        })
      );
    });

    it("usernames can't be overwritten by another user", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice8");

      await assertOperationFails(
        aliceCtx.firestore().collection("usernames").doc("alice_player8").set({
          uid: "bob8",
        })
      );
    });
  });

  describe("Friend requests (friendRequests/{id})", () => {
    it("should allow creating friend request", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice9");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice9_bob9").set({
          fromUid: "alice9",
          toUid: "bob9",
          status: "pending",
        })
      );
    });

    it("should allow reading own friend requests", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice10");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice10_bob10").set({
          fromUid: "alice10",
          toUid: "bob10",
          status: "pending",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("friendRequests").doc("alice10_bob10").get()
      );
    });

    it("should allow recipient to read and update friend request", async () => {
      const bobCtx = testEnv.authenticatedContext("bob11");

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice11_bob11").set({
          fromUid: "alice11",
          toUid: "bob11",
          status: "pending",
        })
      );

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice11_bob11").get()
      );

      await assertOperationSucceeds(
        bobCtx.firestore().collection("friendRequests").doc("alice11_bob11").update({
          status: "accepted",
        })
      );
    });

    it("should deny reading other users friend requests", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie12");

      await assertOperationFails(
        charlieCtx.firestore().collection("friendRequests").doc("alice12_bob12").get()
      );
    });

    it("friendRequests can't be created with another user's fromUid", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice13");

      await assertOperationFails(
        aliceCtx.firestore().collection("friendRequests").doc("bob13_charlie13").set({
          fromUid: "bob13",
          toUid: "charlie13",
          status: "pending",
        })
      );
    });
  });

  describe("Matches (matches/{id})", () => {
    it("should allow participants to create matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice14");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice14").set({
          displayName: "Alice",
          userTag: "alice_player",
          friendIds: ["bob14"],
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match14").set({
          participantIds: ["alice14", "bob14"],
          participants: [{ uid: "alice14", score: 10 }, { uid: "bob14", score: 5 }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice14"] },
          playedAt: new Date(),
          createdBy: "alice14",
        })
      );
    });

    it("should deny creating matches with non-friend participants", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice15");

      await assertOperationFails(
        aliceCtx.firestore().collection("matches").doc("match15").set({
          participantIds: ["alice15", "charlie15"],
          participants: [{ uid: "alice15" }, { uid: "charlie15" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice15"] },
          playedAt: new Date(),
          createdBy: "alice15",
        })
      );
    });

    it("should allow participants to read matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice16");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice16").set({
          displayName: "Alice",
          userTag: "alice_player",
          friendIds: ["bob16"],
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match16").set({
          participantIds: ["alice16", "bob16"],
          participants: [{ uid: "alice16" }, { uid: "bob16" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice16"] },
          playedAt: new Date(),
          createdBy: "alice16",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match16").get()
      );
    });

    it("should allow friends of participants to read matches", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie17");

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("users").doc("charlie17").set({
          displayName: "Charlie",
          userTag: "charlie_player",
          friendIds: ["alice17"],
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match17").set({
          participantIds: ["alice17", "bob17"],
          participants: [{ uid: "alice17" }, { uid: "bob17" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice17"] },
          playedAt: new Date(),
          createdBy: "alice17",
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match17").get()
      );
    });

    it("a stranger CANNOT read someone else's match", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie18");

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("users").doc("charlie18").set({
          displayName: "Charlie",
          userTag: "charlie_player",
          friendIds: [],
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match18").set({
          participantIds: ["alice18", "bob18"],
          participants: [{ uid: "alice18" }, { uid: "bob18" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice18"] },
          playedAt: new Date(),
          createdBy: "alice18",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match18").get()
      );
    });

    it("a friend of a participant CAN read but cannot update/delete it", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie19");

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("users").doc("charlie19").set({
          displayName: "Charlie",
          userTag: "charlie_player",
          friendIds: ["alice19"],
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match19").set({
          participantIds: ["alice19", "bob19"],
          participants: [{ uid: "alice19" }, { uid: "bob19" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice19"] },
          playedAt: new Date(),
          createdBy: "alice19",
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match19").get()
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match19").update({
          description: "Charlie tried to edit",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match19").delete()
      );
    });

    it("a participant cannot add a non-friend to participantIds", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice20");

      await assertOperationFails(
        aliceCtx.firestore().collection("matches").doc("match20").set({
          participantIds: ["alice20", "charlie20"],
          participants: [{ uid: "alice20" }, { uid: "charlie20" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice20"] },
          playedAt: new Date(),
          createdBy: "alice20",
        })
      );
    });

    it("should allow participants to update matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice21");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice21").set({
          displayName: "Alice",
          userTag: "alice_player",
          friendIds: ["bob21"],
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match21").set({
          participantIds: ["alice21", "bob21"],
          participants: [{ uid: "alice21" }, { uid: "bob21" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice21"] },
          playedAt: new Date(),
          createdBy: "alice21",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match21").update({
          description: "Updated by participant",
        })
      );
    });

    it("should allow participants to delete matches", async () => {
      const aliceCtx = testEnv.authenticatedContext("alice22");

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("users").doc("alice22").set({
          displayName: "Alice",
          userTag: "alice_player",
          friendIds: ["bob22"],
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match22").set({
          participantIds: ["alice22", "bob22"],
          participants: [{ uid: "alice22" }, { uid: "bob22" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice22"] },
          playedAt: new Date(),
          createdBy: "alice22",
        })
      );

      await assertOperationSucceeds(
        aliceCtx.firestore().collection("matches").doc("match22").delete()
      );
    });

    it("should deny non-participants from updating matches", async () => {
      const charlieCtx = testEnv.authenticatedContext("charlie23");

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("users").doc("charlie23").set({
          displayName: "Charlie",
          userTag: "charlie_player",
          friendIds: [],
        })
      );

      await assertOperationSucceeds(
        charlieCtx.firestore().collection("matches").doc("match23").set({
          participantIds: ["alice23", "bob23"],
          participants: [{ uid: "alice23" }, { uid: "bob23" }],
          mode: "versus",
          result: { type: "win", winnerUids: ["alice23"] },
          playedAt: new Date(),
          createdBy: "alice23",
        })
      );

      await assertOperationFails(
        charlieCtx.firestore().collection("matches").doc("match23").update({
          description: "Charlie tried to update",
        })
      );
    });
  });
});
