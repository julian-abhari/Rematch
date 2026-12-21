/**
 * Firebase Storage Rules Tests for Games and Media
 * 
 * Tests cover:
 * - Game cover photo upload/download permissions
 * - Match media upload/download permissions
 */

const firebase = require("firebase/app");
require("firebase/firestore");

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

describe("Storage Rules - Games and Media", () => {
  let testEnv;

  beforeAll(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "demo-st-games",
      storage: {
        rules: STORAGE_RULES,
      },
      firestore: {
        rules: FIRESTORE_RULES,
      },
    });
  });

  afterAll(async () => {
    await testEnv.cleanup();
  });

  describe("Game Cover Photos", () => {
    it("allows any signed-in user to read game covers", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      // Setup: Alice uploads a cover
      await aliceCtx.storage().bucket("games/chess/cover.jpg").put(Buffer.from("fake image data"), {
        metadata: {
          contentType: "image/jpeg",
          createdBy: ALICE_UID,
        },
      });

      // Bob should be able to read it (get signed URL)
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      
      // In emulator, we can check if the file is readable by attempting to download
      const metadata = await bobCtx.storage().bucket("games/chess/cover.jpg").getMetadata();
      expect(metadata).toBeDefined();
    });

    it("allows game creator to upload cover photo", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().bucket("games/chess/cover.jpg").put(Buffer.from("fake image data"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: ALICE_UID,
          },
        })
      ).resolves.not.toThrow();
    });

    it("prevents non-creator from uploading game cover", async () => {
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      // Bob tries to upload cover with different owner - should fail
      await expect(
        bobCtx.storage().bucket("games/chess/cover.jpg").put(Buffer.from("fake image data"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: BOB_UID,
          },
        })
      ).rejects.toThrow();
    });

    it("prevents overwriting game cover with different owner", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      // Alice uploads first
      await aliceCtx.storage().bucket("games/chess/cover.jpg").put(Buffer.from("original data"), {
        metadata: {
          contentType: "image/jpeg",
          createdBy: ALICE_UID,
        },
      });

      // Bob tries to overwrite with different owner - should fail
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().bucket("games/chess/cover.jpg").put(Buffer.from("new data"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: BOB_UID,
          },
        })
      ).rejects.toThrow();
    });
  });

  describe("Match Media", () => {
    beforeEach(async () => {
      // Setup match in Firestore with participants
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await aliceCtx.firestore().collection("matches").doc("match-123").set({
        participantIds: [ALICE_UID, BOB_UID],
        createdBy: ALICE_UID,
      });
    });

    it("allows match creator to upload media", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      await expect(
        aliceCtx.storage().bucket("matches/match-123/photo1.jpg").put(Buffer.from("fake image data"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: ALICE_UID,
          },
        })
      ).resolves.not.toThrow();
    });

    it("allows participants to read match media", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      // Alice uploads media
      await aliceCtx.storage().bucket("matches/match-123/photo1.jpg").put(Buffer.from("fake image data"), {
        metadata: {
          contentType: "image/jpeg",
          createdBy: ALICE_UID,
        },
      });

      // Bob (participant) should be able to read it
      const bobCtx = testEnv.authenticatedContext(BOB_UID);
      const metadata = await bobCtx.storage().bucket("matches/match-123/photo1.jpg").getMetadata();
      expect(metadata).toBeDefined();
    });

    it("prevents non-participants from reading match media", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      // Setup: Create a match with only Alice as participant
      await aliceCtx.firestore().collection("matches").doc("match-456").set({
        participantIds: [ALICE_UID],
        createdBy: ALICE_UID,
      });

      await aliceCtx.storage().bucket("matches/match-456/photo1.jpg").put(Buffer.from("fake image data"), {
        metadata: {
          contentType: "image/jpeg",
          createdBy: ALICE_UID,
        },
      });

      // Bob (not a participant) should not be able to read it
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().bucket("matches/match-456/photo1.jpg").getMetadata()
      ).rejects.toThrow();
    });

    it("prevents non-creator from uploading match media", async () => {
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      // Bob tries to upload - should fail (not the creator)
      await expect(
        bobCtx.storage().bucket("matches/match-123/photo2.jpg").put(Buffer.from("new data"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: BOB_UID,
          },
        })
      ).rejects.toThrow();
    });
  });

  describe("Match Thumbnails", () => {
    beforeEach(async () => {
      // Setup match in Firestore
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);
      await aliceCtx.firestore().collection("matches").doc("match-123").set({
        participantIds: [ALICE_UID, BOB_UID],
        createdBy: ALICE_UID,
      });

      // Upload main media
      await aliceCtx.storage().bucket("matches/match-123/video1.mp4").put(Buffer.from("fake video data"), {
        metadata: {
          contentType: "video/mp4",
          createdBy: ALICE_UID,
        },
      });

      // Upload thumbnail (auto-generated)
      await aliceCtx.storage().bucket("matches/match-123/video1_thumb.jpg").put(Buffer.from("fake thumbnail data"));
    });

    it("allows participants to read match thumbnails", async () => {
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      // Bob (participant) should be able to read the thumbnail
      const metadata = await bobCtx.storage().bucket("matches/match-123/video1_thumb.jpg").getMetadata();
      expect(metadata).toBeDefined();
    });

    it("prevents direct upload of thumbnails", async () => {
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().bucket("matches/match-123/video1_thumb.jpg").put(Buffer.from("fake thumbnail"), {
          metadata: {
            contentType: "image/jpeg",
            createdBy: BOB_UID,
          },
        })
      ).rejects.toThrow();
    });

    it("prevents non-participants from reading thumbnails", async () => {
      const aliceCtx = testEnv.authenticatedContext(ALICE_UID);

      // Setup: Match with only Alice as participant
      await aliceCtx.firestore().collection("matches").doc("match-789").set({
        participantIds: [ALICE_UID],
        createdBy: ALICE_UID,
      });

      await aliceCtx.storage().bucket("matches/match-789/thumb.jpg").put(Buffer.from("thumbnail data"));

      // Bob should not be able to read it
      const bobCtx = testEnv.authenticatedContext(BOB_UID);

      await expect(
        bobCtx.storage().bucket("matches/match-789/thumb.jpg").getMetadata()
      ).rejects.toThrow();
    });
  });
});
