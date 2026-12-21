/**
 * Tournament Firestore Rules Tests
 * 
 * Run with: firebase emulators:exec --only firestore "npm test"
 */

import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";

describe("Tournament Security Rules", () => {
  let testEnv;
  let aliceDb, bobDb, charlieDb;

  beforeAll(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "rematch-test",
      firestore: {
        rules: require.resolve("../../firestore.rules"),
      },
    });
  });

  beforeEach(async () => {
    // Setup test users and friend relationships
    await testEnv.auth.createUser({ uid: "alice", email: "alice@test.com" });
    await testEnv.auth.createUser({ uid: "bob", email: "bob@test.com" });
    await testEnv.auth.createUser({ uid: "charlie", email: "charlie@test.com" });

    aliceDb = testEnv.firestore();
    bobDb = await testEnv.authenticatedContext("bob").firestore();
    charlieDb = await testEnv.authenticatedContext("charlie").firestore();

    // Set up user documents with friend relationships
    await aliceDb.collection("users").doc("alice").set({
      displayName: "Alice",
      userTag: "alice_dino",
      userTagLower: "alice_dino",
      friendIds: ["bob"],  // Alice is friends with Bob
      onboardingComplete: true,
      createdAt: new Date(),
    });

    await bobDb.collection("users").doc("bob").set({
      displayName: "Bob",
      userTag: "bob_raptor",
      userTagLower: "bob_raptor",
      friendIds: ["alice"],  // Bob is friends with Alice
      onboardingComplete: true,
      createdAt: new Date(),
    });

    await charlieDb.collection("users").doc("charlie").set({
      displayName: "Charlie",
      userTag: "charlie_trex",
      userTagLower: "charlie_trex",
      friendIds: [],  // Charlie has no friends
      onboardingComplete: true,
      createdAt: new Date(),
    });
  });

  afterEach(async () => {
    await testEnv.clearFirestore();
  });

  afterAll(async () => {
    await testEnv.teardown();
  });

  describe("Tournament Creation", () => {
    it("should allow a user to create a tournament with themselves and friends as participants", async () => {
      const aliceContext = await testEnv.authenticatedContext("alice");
      const db = aliceContext.firestore();

      const tournamentData = {
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: [],
        status: "upcoming",
        scheduledDate: new Date(Date.now() + 86400000),
        recurrence: "weekly",
        reminderTime: { hour: 19, minute: 0 },
        round: 1,
        history: [],
        createdBy: "alice",
        createdAt: new Date(),
      };

      await assertSucceeds(
        db.collection("tournaments").add(tournamentData)
      );
    });

    it("should reject tournament creation with non-friend participants", async () => {
      const aliceContext = await testEnv.authenticatedContext("alice");
      const db = aliceContext.firestore();

      const tournamentData = {
        participantIds: ["alice", "charlie"],  // Charlie is not Alice's friend
        title: "Invalid Tournament",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      };

      await assertFails(
        db.collection("tournaments").add(tournamentData),
        "permission-denied"
      );
    });

    it("should reject tournament creation without at least 2 participants", async () => {
      const aliceContext = await testEnv.authenticatedContext("alice");
      const db = aliceContext.firestore();

      const tournamentData = {
        participantIds: ["alice"],  // Only one participant
        title: "Invalid Tournament",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      };

      // This should fail the onlyMeAndFriends check (empty array after removing self)
      await assertFails(
        db.collection("tournaments").add(tournamentData),
        "permission-denied"
      );
    });
  });

  describe("Tournament Reading", () => {
    it("should allow participants to read their tournament", async () => {
      const tournamentId = "test-tournament-1";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      const bobContext = await testEnv.authenticatedContext("bob");
      const bobDb = bobContext.firestore();

      await assertSucceeds(
        bobDb.collection("tournaments").doc(tournamentId).get()
      );
    });

    it("should allow friends of participants to read the tournament", async () => {
      // Need a fourth user who is friend with a participant
      await testEnv.auth.createUser({ uid: "dave", email: "dave@test.com" });
      
      await aliceDb.collection("users").doc("alice").update({
        friendIds: ["bob", "dave"]
      });

      await aliceDb.collection("tournaments").doc("test-tournament-2").set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      const daveContext = await testEnv.authenticatedContext("dave");
      const daveDb = daveContext.firestore();

      await assertSucceeds(
        daveDb.collection("tournaments").doc("test-tournament-2").get()
      );
    });

    it("should reject reading tournaments where user is not participant or friend", async () => {
      await aliceDb.collection("tournaments").doc("test-tournament-3").set({
        participantIds: ["alice", "bob"],
        title: "Private Tournament",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      // Charlie is not a participant and not friends with anyone in the tournament
      await assertFails(
        charlieDb.collection("tournaments").doc("test-tournament-3").get(),
        "permission-denied"
      );
    });
  });

  describe("Tournament Updates", () => {
    it("should allow participants to update tournament while upcoming", async () => {
      const tournamentId = "test-tournament-4";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      const bobContext = await testEnv.authenticatedContext("bob");
      const bobDb = bobContext.firestore();

      await assertSucceeds(
        bobDb.collection("tournaments").doc(tournamentId).update({
          title: "Game Night - Updated"
        })
      );
    });

    it("should prevent changing gameIds after tournament starts", async () => {
      const tournamentId = "test-tournament-5";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: [],
        status: "ongoing",  // Already started
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertFails(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          gameIds: ["chess", "mario-kart", "catan"]  // Adding games
        }),
        "permission-denied"
      );
    });

    it("should prevent coveredGameIds from shrinking", async () => {
      const tournamentId = "test-tournament-6";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: ["chess", "mario-kart"],  // Both covered
        status: "ongoing",
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertFails(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess"]  // Shrinking - should fail
        }),
        "permission-denied"
      );
    });

    it("should allow coveredGameIds to grow", async () => {
      const tournamentId = "test-tournament-7";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: [],  // None covered
        status: "ongoing",
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess"]  // Growing - should succeed
        })
      );
    });

    it("should allow history to grow (append-only)", async () => {
      const tournamentId = "test-tournament-8";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: ["chess"],
        status: "completed",
        round: 1,
        history: [
          { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
        ],
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          history: [
            { round: 1, completedAt: new Date(), winnerUids: ["alice"] },
            { round: 2, completedAt: new Date(), winnerUids: ["bob"] }
          ]
        })
      );
    });

    it("should prevent history from shrinking", async () => {
      const tournamentId = "test-tournament-9";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: ["chess"],
        status: "completed",
        round: 2,
        history: [
          { round: 1, completedAt: new Date(), winnerUids: ["alice"] },
          { round: 2, completedAt: new Date(), winnerUids: ["bob"] }
        ],
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertFails(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          history: [
            { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
          ]  // Shrinking - should fail
        }),
        "permission-denied"
      );
    });
  });

  describe("Tournament Deletion", () => {
    it("should allow participants to delete their tournament", async () => {
      const tournamentId = "test-tournament-10";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertSucceeds(
        bobDb.collection("tournaments").doc(tournamentId).delete()
      );
    });

    it("should reject deletion by non-participants", async () => {
      await aliceDb.collection("tournaments").doc("test-tournament-11").set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertFails(
        charlieDb.collection("tournaments").doc("test-tournament-11").delete(),
        "permission-denied"
      );
    });
  });

  describe("Tournament Completion Flow", () => {
    it("should allow updating coveredGameIds when a counted match is added", async () => {
      const tournamentId = "test-tournament-12";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart", "catan"],
        coveredGameIds: [],
        status: "ongoing",
        round: 1,
        history: [],
        createdBy: "alice",
        createdAt: new Date(),
      });

      // First match covers chess
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess"]
        })
      );

      // Second match covers mario-kart
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess", "mario-kart"]
        })
      );

      // Third match completes the tournament
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess", "mario-kart", "catan"],
          status: "completed",
          completedAt: new Date(),
          history: [
            { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
          ]
        })
      );
    });

    it("should allow recurring tournament re-arm after completion", async () => {
      const tournamentId = "test-tournament-13";
      
      // Original completed tournament
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: ["chess", "mario-kart"],
        status: "completed",
        recurrence: "weekly",
        round: 1,
        history: [
          { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
        ],
        createdBy: "alice",
        createdAt: new Date(),
      });

      // New round (re-armed) - different document, same title
      const newTournamentId = "test-tournament-13-round2";
      
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(newTournamentId).set({
          participantIds: ["alice", "bob"],
          title: "Game Night",
          gameIds: ["chess", "mario-kart"],  // Same games (locked)
          coveredGameIds: [],  // Reset coverage
          status: "upcoming",
          recurrence: "weekly",
          round: 2,  // Incremented round
          history: [  // Carry forward history
            { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
          ],
          createdBy: "alice",
          createdAt: new Date(),
        })
      );
    });
  });
});
