/**
 * Tournament Firestore Rules Tests
 * 
 * Run with: firebase emulators:exec --config firebase.local.json --only firestore "npm test --prefix firebase-tests"
 */

const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { readFileSync } = require("fs");
const { join } = require("path");

// Read rules file content directly
const rulesContent = readFileSync(join(__dirname, "../../firestore.rules"), "utf8");

describe("Tournament Security Rules", () => {
  let testEnv;
  let aliceDb, bobDb, charlieDb;

  beforeAll(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "rematch-test",
      firestore: {
        rules: rulesContent,
      },
    });
  });

  beforeEach(async () => {
    // Get authenticated database contexts for each user
    aliceDb = testEnv.authenticatedContext("alice").firestore();
    bobDb = testEnv.authenticatedContext("bob").firestore();
    charlieDb = testEnv.authenticatedContext("charlie").firestore();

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
    await testEnv.cleanup();
  });

  describe("Tournament Creation", () => {
    it("should allow a user to create a tournament with themselves and friends as participants", async () => {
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
        aliceDb.collection("tournaments").add(tournamentData)
      );
    });

    it("should reject tournament creation with non-friend participants", async () => {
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
        aliceDb.collection("tournaments").add(tournamentData),
        "permission-denied"
      );
    });

    it("should reject tournament creation without at least 2 participants", async () => {
      const tournamentData = {
        participantIds: ["alice"],  // Only one participant
        title: "Invalid Tournament",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      };

      await assertFails(
        aliceDb.collection("tournaments").add(tournamentData),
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

      await assertSucceeds(
        bobDb.collection("tournaments").doc(tournamentId).get()
      );
    });

    it("should allow friends of participants to read the tournament", async () => {
      // Need a fourth user who is friend with a participant
      // Seed test data with security rules disabled since we're creating users and updating other users' profiles
      await testEnv.withSecurityRulesDisabled(async (env) => {
        const adminDb = env.firestore();
        
        // Create dave user with alice in friendIds
        await adminDb.collection("users").doc("dave").set({
          displayName: "Dave",
          userTag: "dave_ptero",
          userTagLower: "dave_ptero",
          friendIds: ["alice"],  // Dave is friends with Alice
          onboardingComplete: true,
          createdAt: new Date(),
        });

        // Update alice to add dave as friend
        await adminDb.collection("users").doc("alice").update({
          friendIds: ["bob", "dave"]
        });

        // Create the tournament
        await adminDb.collection("tournaments").doc("test-tournament-2").set({
          participantIds: ["alice", "bob"],
          title: "Game Night",
          gameIds: ["chess"],
          coveredGameIds: [],
          status: "upcoming",
          createdBy: "alice",
          createdAt: new Date(),
        });
      });

      const daveDb = testEnv.authenticatedContext("dave").firestore();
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

    it("should prevent coveredGameIds from shrinking (without status revert)", async () => {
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
          coveredGameIds: ["chess"]  // Shrinking without status revert - should fail
        }),
        "permission-denied"
      );
    });

    it("should allow coveredGameIds to shrink when reverting completed→ongoing", async () => {
      const tournamentId = "test-tournament-6-revert";
      
      // Set up a completed tournament with history
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night - Revert Test",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: ["chess", "mario-kart"],  // Both covered
        status: "completed",
        completedAt: new Date(),
        round: 1,
        history: [
          { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
        ],
        createdBy: "alice",
        createdAt: new Date(),
      });

      // Shrinking coveredGameIds IS allowed when status reverts to ongoing (match deletion case)
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess"],  // Shrinking - allowed because status reverts
          status: "ongoing",  // Status transition: completed → ongoing
          completedAt: null,
          history: []  // Also shrinking history (allowed with status revert)
        })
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

    it("should prevent history from shrinking (without status revert)", async () => {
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
          ]  // Shrinking without status revert - should fail
        }),
        "permission-denied"
      );
    });

    it("should allow history to shrink when reverting completed→ongoing", async () => {
      const tournamentId = "test-tournament-9-revert";
      
      // Set up a completed tournament with history
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night - History Revert Test",
        gameIds: ["chess"],
        coveredGameIds: ["chess"],
        status: "completed",
        completedAt: new Date(),
        round: 1,
        history: [
          { round: 1, completedAt: new Date(), winnerUids: ["alice"] }
        ],
        createdBy: "alice",
        createdAt: new Date(),
      });

      // Shrinking history IS allowed when status reverts to ongoing (match deletion case)
      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          history: [],  // Shrinking - allowed because status reverts
          status: "ongoing",  // Status transition: completed → ongoing
          coveredGameIds: [],
          completedAt: null
        })
      );
    });
  });

  describe("Tournament Security - Additional Tests", () => {
    it("should prevent changing participantIds after creation", async () => {
      const tournamentId = "test-tournament-participants-immutable";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      // Changing participantIds should be denied (even for participants)
      await assertFails(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          participantIds: ["alice", "bob", "charlie"]  // Adding a new participant - should fail
        }),
        "permission-denied"
      );
    });

    it("should prevent stranger from updating tournament", async () => {
      const tournamentId = "test-tournament-stranger-update";
      
      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Private Tournament",
        gameIds: ["chess"],
        coveredGameIds: [],
        status: "upcoming",
        createdBy: "alice",
        createdAt: new Date(),
      });

      // Charlie is not a participant and should be denied
      await assertFails(
        charlieDb.collection("tournaments").doc(tournamentId).update({
          title: "Hacked!"  // Stranger trying to update - should fail
        }),
        "permission-denied"
      );
    });

    it("should prevent friend (non-participant) from updating tournament", async () => {
      const tournamentId = "test-tournament-friend-update";
      
      // Setup: alice and bob are participants, dave is alice's friend but not a participant
      await testEnv.withSecurityRulesDisabled(async (env) => {
        const adminDb = env.firestore();
        
        // Create dave user with alice in friendIds
        await adminDb.collection("users").doc("dave").set({
          displayName: "Dave",
          userTag: "dave_ptero",
          userTagLower: "dave_ptero",
          friendIds: ["alice"],  // Dave is friends with Alice
          onboardingComplete: true,
          createdAt: new Date(),
        });

        // Update alice to add dave as friend
        await adminDb.collection("users").doc("alice").update({
          friendIds: ["bob", "dave"]
        });

        // Create the tournament with only alice and bob as participants
        await adminDb.collection("tournaments").doc(tournamentId).set({
          participantIds: ["alice", "bob"],
          title: "Private Tournament",
          gameIds: ["chess"],
          coveredGameIds: [],
          status: "upcoming",
          createdBy: "alice",
          createdAt: new Date(),
        });
      });

      const daveDb = testEnv.authenticatedContext("dave").firestore();
      
      // Dave is a friend of alice (a participant) but NOT a participant himself
      // He can READ but should NOT be able to UPDATE
      await assertFails(
        daveDb.collection("tournaments").doc(tournamentId).update({
          title: "Hacked by friend!"  // Friend (non-participant) trying to update - should fail
        }),
        "permission-denied"
      );
    });

    it("should allow friend (non-participant) to read tournament", async () => {
      const tournamentId = "test-tournament-friend-read";
      
      // Setup: alice and bob are participants, dave is alice's friend but not a participant
      await testEnv.withSecurityRulesDisabled(async (env) => {
        const adminDb = env.firestore();
        
        // Create dave user with alice in friendIds
        await adminDb.collection("users").doc("dave").set({
          displayName: "Dave",
          userTag: "dave_ptero",
          userTagLower: "dave_ptero",
          friendIds: ["alice"],  // Dave is friends with Alice
          onboardingComplete: true,
          createdAt: new Date(),
        });

        // Update alice to add dave as friend
        await adminDb.collection("users").doc("alice").update({
          friendIds: ["bob", "dave"]
        });

        // Create the tournament with only alice and bob as participants
        await adminDb.collection("tournaments").doc(tournamentId).set({
          participantIds: ["alice", "bob"],
          title: "Private Tournament",
          gameIds: ["chess"],
          coveredGameIds: [],
          status: "upcoming",
          createdBy: "alice",
          createdAt: new Date(),
        });
      });

      const daveDb = testEnv.authenticatedContext("dave").firestore();
      
      // Dave is a friend of alice (a participant), so he CAN read the tournament
      await assertSucceeds(
        daveDb.collection("tournaments").doc(tournamentId).get()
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
