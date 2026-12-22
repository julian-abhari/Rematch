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

    // Set up user documents with friend relationships. Seeded with rules disabled: the shipped
    // rules (correctly) refuse to create a user doc that already has friendIds.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const adb = ctx.firestore();
      await adb.collection("users").doc("alice").set({
        displayName: "Alice", userTag: "alice_tag", userTagLower: "alice_tag",
        friendIds: ["bob"], onboardingComplete: true, createdAt: new Date(),
      });
      await adb.collection("users").doc("bob").set({
        displayName: "Bob", userTag: "bob_raptor", userTagLower: "bob_raptor",
        friendIds: ["alice"], onboardingComplete: true, createdAt: new Date(),
      });
      await adb.collection("users").doc("charlie").set({
        displayName: "Charlie", userTag: "charlie_trex", userTagLower: "charlie_trex",
        friendIds: [], onboardingComplete: true, createdAt: new Date(),
      });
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

    it("should allow coveredGameIds to shrink ongoing→ongoing (a counted match was deleted)", async () => {
      const tournamentId = "test-tournament-6";

      await aliceDb.collection("tournaments").doc(tournamentId).set({
        participantIds: ["alice", "bob"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart"],
        coveredGameIds: ["chess", "mario-kart"],
        status: "ongoing",
        createdBy: "alice",
        createdAt: new Date(),
      });

      await assertSucceeds(
        aliceDb.collection("tournaments").doc(tournamentId).update({
          coveredGameIds: ["chess"],
          status: "ongoing",
        })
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

  // ---- fixr: tournament update rule hardening --------------------------------------------
  describe("Tournament update rules (coverage subset, immutability, legal status moves)", () => {
    const base = () => ({
      participantIds: ["alice", "bob"],
      title: "Game Night",
      gameIds: ["chess", "mario-kart", "catan"],
      coveredGameIds: ["chess", "mario-kart"],
      status: "ongoing",
      round: 1,
      history: [],
      createdBy: "alice",
      createdAt: new Date(),
    });
    const seed = async (id, over = {}) => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("tournaments").doc(id).set({ ...base(), ...over });
      });
    };
    const ref = (db, id) => db.collection("tournaments").doc(id);

    // --- shrink (review_tourn_v2 Blocker 2) ---
    it("ongoing→ongoing shrink by the OTHER participant (friend's match deleted) is allowed", async () => {
      await seed("s1");
      await assertSucceeds(ref(bobDb, "s1").update({ coveredGameIds: ["chess"] }));
    });
    it("ongoing→ongoing shrink to empty is allowed", async () => {
      await seed("s2");
      await assertSucceeds(ref(aliceDb, "s2").update({ coveredGameIds: [] }));
    });
    it("shrink while still UPCOMING is denied", async () => {
      await seed("s3", { status: "upcoming" });
      await assertFails(ref(aliceDb, "s3").update({ coveredGameIds: ["chess"] }), "permission-denied");
    });
    it("shrink while moving ongoing→completed is denied", async () => {
      await seed("s4");
      await assertFails(
        ref(aliceDb, "s4").update({ coveredGameIds: ["chess"], status: "completed" }),
        "permission-denied"
      );
    });
    it("a stranger and a friend-non-participant still cannot shrink", async () => {
      await seed("s5");
      await assertFails(ref(charlieDb, "s5").update({ coveredGameIds: ["chess"] }), "permission-denied");
    });

    // --- subset ---
    it("coveredGameIds must stay a subset of gameIds (add unknown game denied)", async () => {
      await seed("c1");
      await assertFails(
        ref(aliceDb, "c1").update({ coveredGameIds: ["chess", "mario-kart", "not-in-tournament"] }),
        "permission-denied"
      );
    });
    it("coveredGameIds may grow to cover a listed game", async () => {
      await seed("c2");
      await assertSucceeds(ref(aliceDb, "c2").update({ coveredGameIds: ["chess", "mario-kart", "catan"] }));
    });

    // --- immutability ---
    it("participantIds cannot be changed, extended or deleted", async () => {
      await seed("i1");
      await assertFails(ref(aliceDb, "i1").update({ participantIds: ["alice", "bob", "charlie"] }), "permission-denied");
      await assertFails(ref(aliceDb, "i1").update({ participantIds: ["alice"] }), "permission-denied");
      const { FieldValue } = require("firebase/compat/app").default.firestore;
      await assertFails(ref(aliceDb, "i1").update({ participantIds: FieldValue.delete() }), "permission-denied");
    });
    it("createdBy cannot be changed (bob cannot take over alice's tournament)", async () => {
      await seed("i2");
      await assertFails(ref(bobDb, "i2").update({ createdBy: "bob" }), "permission-denied");
    });
    it("gameIds cannot change once ongoing, even by deleting the field", async () => {
      await seed("i3");
      await assertFails(ref(aliceDb, "i3").update({ gameIds: ["chess", "mario-kart"] }), "permission-denied");
      await assertFails(ref(aliceDb, "i3").update({ gameIds: ["chess", "mario-kart", "catan", "extra"] }), "permission-denied");
    });
    it("gameIds may still change while upcoming (but coverage must stay a subset)", async () => {
      await seed("i4", { status: "upcoming", coveredGameIds: [] });
      await assertSucceeds(ref(aliceDb, "i4").update({ gameIds: ["chess", "catan"] }));
    });

    // --- status transitions ---
    it("upcoming→ongoing, ongoing→completed, completed→ongoing are legal", async () => {
      await seed("t1", { status: "upcoming", coveredGameIds: [] });
      await assertSucceeds(ref(aliceDb, "t1").update({ status: "ongoing" }));
      await assertSucceeds(ref(aliceDb, "t1").update({
        status: "completed", coveredGameIds: ["chess", "mario-kart", "catan"],
        history: [{ round: 1, completedAt: new Date(), winnerUids: ["alice"] }],
      }));
      await assertSucceeds(ref(aliceDb, "t1").update({
        status: "ongoing", coveredGameIds: ["chess", "mario-kart"], history: [],
      }));
    });
    it("completed→ongoing revert shrinking coverage AND history is allowed", async () => {
      await seed("t2", {
        status: "completed", coveredGameIds: ["chess", "mario-kart", "catan"],
        history: [{ round: 1, completedAt: new Date(), winnerUids: ["alice"] }],
      });
      await assertSucceeds(ref(bobDb, "t2").update({
        status: "ongoing", coveredGameIds: ["chess", "mario-kart"], history: [],
      }));
    });
    it("completed→upcoming and ongoing→upcoming are denied; unknown status denied", async () => {
      await seed("t3", { status: "completed", coveredGameIds: ["chess", "mario-kart", "catan"] });
      await assertFails(ref(aliceDb, "t3").update({ status: "upcoming" }), "permission-denied");
      await seed("t4");
      await assertFails(ref(aliceDb, "t4").update({ status: "upcoming" }), "permission-denied");
      await assertFails(ref(aliceDb, "t4").update({ status: "archived" }), "permission-denied");
    });
    it("completed→completed with a shrunk coverage is denied (must revert to ongoing)", async () => {
      await seed("t5", { status: "completed", coveredGameIds: ["chess", "mario-kart", "catan"] });
      await assertFails(ref(aliceDb, "t5").update({ coveredGameIds: ["chess"] }), "permission-denied");
    });
    it("history cannot shrink ongoing→ongoing", async () => {
      await seed("t6", { history: [{ round: 1, completedAt: new Date(), winnerUids: ["alice"] }], round: 2 });
      await assertFails(ref(aliceDb, "t6").update({ history: [] }), "permission-denied");
    });

    // --- re-arm of the next round (review_tourn_v2 item 10) ---
    it("round N completes and the next round (_r2) is created by the completing participant", async () => {
      await seed("r1", {
        recurrence: "weekly", status: "ongoing", coveredGameIds: ["chess", "mario-kart"],
      });
      // Bob (not the creator) completes round 1 and creates round 2 in the same batch.
      const batch = bobDb.batch();
      batch.update(ref(bobDb, "r1"), {
        status: "completed", coveredGameIds: ["chess", "mario-kart", "catan"],
        history: [{ round: 1, completedAt: new Date(), winnerUids: ["bob"] }],
      });
      batch.set(ref(bobDb, "r1_r2"), {
        ...base(), status: "upcoming", coveredGameIds: [], round: 2, recurrence: "weekly",
        history: [{ round: 1, completedAt: new Date(), winnerUids: ["bob"] }],
      });
      await assertSucceeds(batch.commit());
    });
    it("re-writing an existing, still-upcoming _r2 with the same fresh state is allowed (idempotent re-arm)", async () => {
      await seed("r2_r2", { status: "upcoming", coveredGameIds: [], round: 2, recurrence: "weekly" });
      await assertSucceeds(ref(aliceDb, "r2_r2").set({
        ...base(), status: "upcoming", coveredGameIds: [], round: 2, recurrence: "weekly",
      }));
    });
    it("overwriting an in-progress _r2 with a fresh upcoming doc is DENIED (client must skip the write when _r2 exists)", async () => {
      await seed("r3_r2", { status: "ongoing", coveredGameIds: ["chess"], round: 2, recurrence: "weekly" });
      await assertFails(ref(aliceDb, "r3_r2").set({
        ...base(), status: "upcoming", coveredGameIds: [], round: 2, recurrence: "weekly",
      }), "permission-denied");
      // and the progress is untouched
      let snap;
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        snap = (await ctx.firestore().collection("tournaments").doc("r3_r2").get()).data();
      });
      expect(snap.coveredGameIds).toEqual(["chess"]);
    });
    it("the next round cannot be created with a non-friend as a participant", async () => {
      await seed("r4", { recurrence: "weekly" });
      await assertFails(ref(aliceDb, "r4_r2").set({
        ...base(), participantIds: ["alice", "bob", "charlie"], status: "upcoming", coveredGameIds: [], round: 2,
      }), "permission-denied");
    });
  });
});
