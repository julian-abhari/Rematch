/**
 * Firebase Storage Rules Tests for Games and Media
 * 
 * Tests cover:
 * - Game cover photo upload/download permissions
 * - Match media upload/download permissions
 */

const {
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");

const fs = require("fs");
const path = require("path");

// Get the project root directory (parent of firebase-tests)
const PROJECT_ROOT = path.dirname(path.dirname(__dirname));

// Read rules file content
const STORAGE_RULES = fs.readFileSync(path.join(PROJECT_ROOT, "storage.rules"), "utf8");
const FIRESTORE_RULES = fs.readFileSync(path.join(PROJECT_ROOT, "firestore.rules"), "utf8");

const ALICE_UID = "alice_uid_123";
const BOB_UID = "bob_uid_456";
const CAROL_UID = "carol_uid_789";
const DAVE_UID = "dave_uid_012";

// Generate unique test IDs to avoid document collisions
function testId(prefix) {
  return `${prefix}-${Date.now()}-${Math.floor(Math.random() * 1000)}`;
}

describe("Storage Rules - Games and Media", () => {
  let testEnv;

  beforeAll(async () => {
    // Get emulator hosts from environment variables set by firebase emulators:exec
    const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST || "localhost:8281";
    const storageHost = process.env.FIREBASE_STORAGE_EMULATOR_HOST || "localhost:9291";
    
    const [firestoreHostAndPort] = firestoreHost.split(":");
    const [, firestorePort] = firestoreHost.split(":");
    const [storageHostAndPort] = storageHost.split(":");
    const [, storagePort] = storageHost.split(":");

    testEnv = await initializeTestEnvironment({
      projectId: "demo-storage-games-v3",
      storage: {
        rules: STORAGE_RULES,
        host: firestoreHostAndPort,
        port: parseInt(storagePort),
      },
      firestore: {
        rules: FIRESTORE_RULES,
        host: firestoreHostAndPort,
        port: parseInt(firestorePort),
      },
    });
  });

  afterAll(async () => {
    await testEnv.cleanup();
  });

  beforeEach(async () => {
    // Clear data BEFORE seeding - use testEnv methods directly, not via context
    await testEnv.clearFirestore();
    await testEnv.clearStorage();
  });

  describe("Game Cover Photos", () => {
    it("allows game creator to upload cover photo", async () => {
      const gameId = testId("game");
      
      // Seed game document in ONE call with rules-disabled context
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      // Fresh context for the actual test
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).resolves.not.toThrow();
    });

    it("prevents non-creator from uploading game cover", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("prevents overwriting game cover", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      // Alice uploads first
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("original data"), {
        contentType: "image/jpeg",
      });

      // Bob cannot overwrite
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      await expect(
        bobCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("new data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("prevents deletion of game cover", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      // Alice uploads cover
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("fake image data"), {
        contentType: "image/jpeg",
      });

      // Nobody can delete (rules say update/delete: if false)
      await expect(
        aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).delete()
      ).rejects.toThrow();
    });

    it("allows any signed-in user to read game covers", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      // Alice uploads cover
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("fake image data"), {
        contentType: "image/jpeg",
      });

      // Bob can read it
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      await expect(bobCtx.storage().ref(`games/${gameId}/cover.jpg`).getMetadata()).resolves.not.toThrow();
    });

    it("rejects oversized game cover (>10MB)", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      const oversizedData = Buffer.alloc(11 * 1024 * 1024, "x");

      await expect(
        aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(oversizedData, {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("rejects non-image game cover", async () => {
      const gameId = testId("game");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("games").doc(gameId).set({
          createdBy: ALICE_UID,
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref(`games/${gameId}/cover.jpg`).put(Buffer.from("fake pdf data"), {
          contentType: "application/pdf",
        })
      ).rejects.toThrow();
    });

    it("denies upload when game document does not exist", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      
      await expect(
        aliceCtx.storage().ref("games/nonexistent/cover.jpg").put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });
  });

  describe("Match Media", () => {
    beforeEach(async () => {
      // Seed common test data for match tests in ONE call
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        // Users setup
        await db.collection("users").doc(ALICE_UID).set({
          friendIds: [DAVE_UID],
        });
        await db.collection("users").doc(BOB_UID).set({
          friendIds: [],
        });
        await db.collection("users").doc(CAROL_UID).set({
          friendIds: [],
        });
        await db.collection("users").doc(DAVE_UID).set({
          friendIds: [ALICE_UID],
        });
      });
    });

    it("alice (participant) can upload match media", async () => {
      const matchId = testId("match");
      
      // Seed match document
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).resolves.not.toThrow();
    });

    it("alice (participant) can read match media", async () => {
      const matchId = testId("match");
      
      // Seed match and upload media in ONE call
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await expect(aliceCtx.storage().ref(`matches/${matchId}/photo.jpg`).getMetadata()).resolves.not.toThrow();
    });

    it("dave (friend of participant) can read match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      const daveCtx = testEnv.authenticatedContext(DAVE_UID);
      await expect(daveCtx.storage().ref(`matches/${matchId}/photo.jpg`).getMetadata()).resolves.not.toThrow();
    });

    it("dave (friend of participant) CANNOT upload match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const daveCtx = testEnv.authenticatedContext(DAVE_UID);

      await expect(
        daveCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("carol (stranger) cannot read match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      const carolCtx = testEnv.authenticatedContext(CAROL_UID);
      await expect(carolCtx.storage().ref(`matches/${matchId}/photo.jpg`).getMetadata()).rejects.toThrow();
    });

    it("carol (stranger) cannot upload match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const carolCtx = testEnv.authenticatedContext(CAROL_UID);

      await expect(
        carolCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("bob (participant) can upload match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().ref(`matches/${matchId}/photo2.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).resolves.not.toThrow();
    });

    it("bob (participant) can delete match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      // Bob can delete
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      await expect(bobCtx.storage().ref(`matches/${matchId}/photo.jpg`).delete()).resolves.not.toThrow();
    });

    it("alice can delete any media in her match (participant delete rule)", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      // Alice IS a participant, so she CAN delete
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await expect(aliceCtx.storage().ref(`matches/${matchId}/photo.jpg`).delete()).resolves.not.toThrow();
    });

    it("denies upload to non-existent match", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref("matches/nonexistent/photo.jpg").put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("rejects oversized match media (>60MB)", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      const oversizedData = Buffer.alloc(61 * 1024 * 1024, "x");

      await expect(
        aliceCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(oversizedData, {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });

    it("rejects non-image/non-video match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake pdf data"), {
          contentType: "application/pdf",
        })
      ).rejects.toThrow();
    });

    it("unauthenticated user cannot read match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        });
      });

      const unauthCtx = testEnv.unauthenticatedContext();
      await expect(unauthCtx.storage().ref(`matches/${matchId}/photo.jpg`).getMetadata()).rejects.toThrow();
    });

    it("unauthenticated user cannot upload match media", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
      });

      const unauthCtx = testEnv.unauthenticatedContext();

      await expect(
        unauthCtx.storage().ref(`matches/${matchId}/photo.jpg`).put(Buffer.from("fake image data"), {
          contentType: "image/jpeg",
        })
      ).rejects.toThrow();
    });
  });

  describe("Match Thumbnails", () => {
    it("allows participant to upload thumbnail", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/video.mp4`).put(Buffer.from("fake video data"), {
          contentType: "video/mp4",
        });
      });

      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().ref(`matches/${matchId}/video_thumb.jpg`).put(Buffer.from("fake thumbnail"), {
          contentType: "image/jpeg",
        })
      ).resolves.not.toThrow();
    });

    it("allows participant to read thumbnail", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/video_thumb.jpg`).put(Buffer.from("fake thumbnail"), {
          contentType: "image/jpeg",
        });
      });

      // Bob can read it (participant)
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      await expect(bobCtx.storage().ref(`matches/${matchId}/video_thumb.jpg`).getMetadata()).resolves.not.toThrow();
    });

    it("denies stranger access to thumbnail", async () => {
      const matchId = testId("match");
      
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.collection("matches").doc(matchId).set({
          participantIds: [ALICE_UID, BOB_UID],
        });
        await ctx.storage().ref(`matches/${matchId}/video_thumb.jpg`).put(Buffer.from("fake thumbnail"), {
          contentType: "image/jpeg",
        });
      });

      const carolCtx = testEnv.authenticatedContext(CAROL_UID);
      await expect(carolCtx.storage().ref(`matches/${matchId}/video_thumb.jpg`).getMetadata()).rejects.toThrow();
    });
  });
});
