// ==== core: sign-up, usernames, friend requests, unfriend ====
// Models the EXACT call sequences the app makes (FirestoreUserRepository.claimUserTag,
// FirestoreFriendRepository.*) against the shipped firestore.rules.
const { initializeTestEnvironment } = require("@firebase/rules-unit-testing");
const firebase = require("firebase/compat/app");
require("firebase/compat/firestore");
const fs = require("fs");
const path = require("path");

const FV = () => firebase.firestore.FieldValue;
const DAY = 24 * 60 * 60 * 1000;

let testEnv;
beforeAll(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-fixr-core",
    firestore: { rules: fs.readFileSync(path.join(__dirname, "../../firestore.rules"), "utf8") },
  });
});
afterAll(async () => testEnv.cleanup());
beforeEach(async () => testEnv.clearFirestore());

const as = (uid) => testEnv.authenticatedContext(uid).firestore();
const admin = (fn) => testEnv.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
const ok = (p) => expect(p).resolves.not.toThrow();
const denied = (p) => expect(p).rejects.toThrow(/PERMISSION_DENIED|permission|false for|evaluation error/i);

// Mirrors FirestoreUserRepository.claimUserTag: transaction that reads the lock, then writes user + lock.
async function claimTag(uid, tag, extra = {}) {
  const db = as(uid);
  await db.runTransaction(async (tx) => {
    const lockRef = db.collection("usernames").doc(tag.toLowerCase());
    const lock = await tx.get(lockRef);
    if (lock.exists) throw new Error("User tag already taken");
    tx.set(db.collection("users").doc(uid), {
      id: uid, displayName: uid, userTag: tag, userTagLower: tag.toLowerCase(),
      friendIds: [], onboardingComplete: true, createdAt: new Date(), ...extra,
    });
    tx.set(lockRef, { uid });
  });
}
// A fully set-up user (rules disabled) with optional friends.
async function seedUser(uid, friendIds = []) {
  await admin(async (db) => {
    await db.collection("users").doc(uid).set({ displayName: uid, userTag: uid, userTagLower: uid, friendIds });
    await db.collection("usernames").doc(uid).set({ uid });
  });
}
async function seedMatch(id, participantIds) {
  await admin((db) => db.collection("matches").doc(id).set({ participantIds, createdBy: participantIds[0], playedAt: new Date() }));
}

describe("users create (review_auth_v2 Blocker 1)", () => {
  it("normal sign-up via the claimUserTag transaction passes", async () => {
    await ok(claimTag("newbie", "newbie_tag"));
    await ok(as("newbie").collection("users").doc("newbie").get());
  });

  it("ATTACK: create users/me with friendIds:[victim] is denied, and the victim's match stays unreadable", async () => {
    await seedUser("victim");
    await seedMatch("vm", ["victim", "someoneelse"]);
    await denied(claimTag("mallory", "mallory", { friendIds: ["victim"] }));
    // no doc exists, so the attacker cannot read the victim's match
    await denied(as("mallory").collection("matches").doc("vm").get());
    // the same through a plain batch (no transaction)
    const db = as("mallory");
    const b = db.batch();
    b.set(db.collection("users").doc("mallory"), { userTag: "mallory", friendIds: ["victim"] });
    b.set(db.collection("usernames").doc("mallory"), { uid: "mallory" });
    await denied(b.commit());
    await denied(as("mallory").collection("matches").doc("vm").get());
  });

  it("ATTACK: create without friendIds then add the victim by update is denied (no accepted request)", async () => {
    await seedUser("victim");
    await seedMatch("vm", ["victim", "x"]);
    await ok(claimTag("mallory", "mallory"));
    await denied(as("mallory").collection("users").doc("mallory").update({ friendIds: ["victim"] }));
    await denied(as("mallory").collection("users").doc("mallory").update({ friendIds: FV().arrayUnion("victim") }));
    await denied(as("mallory").collection("matches").doc("vm").get());
  });

  it("ATTACK: delete own user doc, then recreate it with friendIds is denied", async () => {
    await seedUser("victim");
    await seedMatch("vm", ["victim", "x"]);
    await ok(claimTag("mallory", "mallory"));
    // account deletion: user doc + lock in one batch
    const db = as("mallory");
    const del = db.batch();
    del.delete(db.collection("users").doc("mallory"));
    del.delete(db.collection("usernames").doc("mallory"));
    await ok(del.commit());
    await denied(claimTag("mallory", "mallory", { friendIds: ["victim"] }));
    await denied(as("mallory").collection("matches").doc("vm").get());
    // a clean re-sign-up works but grants nothing
    await ok(claimTag("mallory", "mallory"));
    await denied(as("mallory").collection("matches").doc("vm").get());
  });

  it("friendIds may be omitted or [] on create, never non-empty (even an array with the own uid)", async () => {
    await denied(claimTag("a1", "a1tag", { friendIds: ["a1"] }));
    const db = as("a2");
    const b = db.batch();
    b.set(db.collection("users").doc("a2"), { userTag: "a2tag", displayName: "A2" });
    b.set(db.collection("usernames").doc("a2tag"), { uid: "a2" });
    await ok(b.commit());
  });

  it("cannot create another user's doc, or a doc without a matching lock", async () => {
    await denied(as("a").collection("users").doc("b").set({ userTag: "b", friendIds: [] }));
    await denied(as("a").collection("users").doc("a").set({ userTag: "nolock", friendIds: [] }));
    await denied(as("a").collection("users").doc("a").set({ friendIds: [] }));
    await seedUser("bob");
    // userTag points at somebody else's lock
    await denied(as("a").collection("users").doc("a").set({ userTag: "bob", friendIds: [] }));
  });
});

describe("usernames (one tag per uid, tied to users.userTag)", () => {
  it("a user cannot claim a second tag (squatting) - before or after sign-up", async () => {
    await ok(claimTag("sam", "sam_tag"));
    await denied(as("sam").collection("usernames").doc("sam_squat").set({ uid: "sam" }));
    const db = as("sam");
    const b = db.batch();
    b.set(db.collection("usernames").doc("sam_squat2"), { uid: "sam" });
    b.set(db.collection("usernames").doc("sam_squat3"), { uid: "sam" });
    await denied(b.commit());
  });
  it("a lock cannot be created without a user doc, for someone else's uid, or with a bad format", async () => {
    await denied(as("sam").collection("usernames").doc("lonely").set({ uid: "sam" }));
    await ok(claimTag("sam", "sam_tag"));
    await denied(as("sam").collection("usernames").doc("sam_tag").set({ uid: "other" }));
    await denied(claimTag("zed", "Z")); // too short / uppercase lock id
    await denied(claimTag("zed", "bad tag!"));
  });
  it("a taken tag cannot be claimed by another user", async () => {
    await ok(claimTag("sam", "sam_tag"));
    await expect(claimTag("eve", "sam_tag")).rejects.toThrow("User tag already taken"); // client check
    await expect(claimTag("eve", "SAM_TAG")).rejects.toThrow("User tag already taken");
    // and the rules refuse it even if a modified client skips the check
    const db = as("eve");
    const b = db.batch();
    b.set(db.collection("users").doc("eve"), { userTag: "sam_tag", friendIds: [] });
    b.set(db.collection("usernames").doc("sam_tag"), { uid: "eve" });
    await denied(b.commit());
  });
  it("users.userTag is immutable, other profile fields are not", async () => {
    await ok(claimTag("sam", "sam_tag"));
    const u = as("sam").collection("users").doc("sam");
    await ok(u.update({ displayName: "Sam Updated" }));
    await ok(u.set({ displayName: "Sam 2", userTag: "sam_tag", userTagLower: "sam_tag" }, { merge: true })); // updateUser (merge)
    await denied(u.update({ userTag: "other_tag" }));
    await denied(u.update({ userTagLower: "other_tag" }));
  });
  it("a lock cannot be released alone, only together with the user doc (account deletion)", async () => {
    await ok(claimTag("sam", "sam_tag"));
    await denied(as("sam").collection("usernames").doc("sam_tag").delete());
    await denied(as("eve").collection("usernames").doc("sam_tag").delete());
    const db = as("sam");
    const b = db.batch();
    b.delete(db.collection("users").doc("sam"));
    b.delete(db.collection("usernames").doc("sam_tag"));
    await ok(b.commit());
    await ok(claimTag("eve", "sam_tag")); // tag is free again
  });
  it("locks are immutable (no update)", async () => {
    await ok(claimTag("sam", "sam_tag"));
    await denied(as("sam").collection("usernames").doc("sam_tag").set({ uid: "sam", extra: 1 }));
  });
  it("TRADEOFF (documented): every signed-in user can read any user profile and tag lock; anonymous cannot", async () => {
    await seedUser("victim", ["x"]);
    await ok(as("anyone").collection("users").doc("victim").get());
    await ok(as("anyone").collection("usernames").doc("victim").get());
    await denied(testEnv.unauthenticatedContext().firestore().collection("users").doc("victim").get());
  });
});

// ---- the app's friend-request client call sequences --------------------------------------
// sendFriendRequest(fromUid, toUserTag), as implemented in FirestoreFriendRepository.
async function sendFriendRequestClient(fromUid, toTag) {
  const db = as(fromUid);
  const lock = await db.collection("usernames").doc(toTag.toLowerCase()).get();
  if (!lock.exists) throw new Error("userNotFound");
  const toUid = lock.data().uid;
  if (toUid === fromUid) throw new Error("cannotAddSelf");
  const requestId = `${fromUid}_${toUid}`;
  // existing-request check: a QUERY whose filters match the read rule (never a get() of a missing doc)
  const existing = await db.collection("friendRequests")
    .where("fromUid", "==", fromUid).where("toUid", "==", toUid).get();
  const prior = existing.docs[0];
  if (prior && prior.data().status !== "declined") throw new Error("requestAlreadyExists");
  if (prior && prior.data().status === "declined") {
    // re-send after a decline: rules allow it after 24h (or for legacy docs without respondedAt)
    await db.collection("friendRequests").doc(requestId).set({
      id: requestId, fromUid, toUid, status: "pending", createdAt: new Date(),
    });
    return requestId;
  }
  const me = await db.collection("users").doc(fromUid).get();
  if ((me.data().friendIds || []).includes(toUid)) throw new Error("alreadyFriends");
  await db.collection("friendRequests").doc(requestId).set({
    id: requestId, fromUid, toUid, status: "pending", createdAt: new Date(),
  });
  return requestId;
}
async function acceptClient(toUid, requestId) {
  const db = as(toUid);
  const snap = await db.collection("friendRequests").doc(requestId).get();
  const { fromUid, status } = snap.data();
  if (status !== "pending") throw new Error("invalidRequestState");
  await db.collection("friendRequests").doc(requestId).update({ status: "accepted", respondedAt: FV().serverTimestamp() });
  await db.collection("users").doc(toUid).update({ friendIds: FV().arrayUnion(fromUid) });
}
async function declineClient(toUid, requestId) {
  await as(toUid).collection("friendRequests").doc(requestId).update({ status: "declined", respondedAt: FV().serverTimestamp() });
}
// mirrorFriendRequests: both directions, one friend per write.
async function mirrorClient(uid) {
  const db = as(uid);
  const sent = await db.collection("friendRequests").where("fromUid", "==", uid).where("status", "==", "accepted").get();
  const got = await db.collection("friendRequests").where("toUid", "==", uid).where("status", "==", "accepted").get();
  const me = await db.collection("users").doc(uid).get();
  const have = new Set(me.data().friendIds || []);
  const add = [...sent.docs.map((d) => d.data().toUid), ...got.docs.map((d) => d.data().fromUid)].filter((x) => !have.has(x));
  for (const f of [...new Set(add)]) {
    await db.collection("users").doc(uid).update({ friendIds: FV().arrayUnion(f) });
  }
}
async function unfriendClient(uid, friendUid) {
  const db = as(uid);
  const a = await db.collection("friendRequests").where("fromUid", "==", uid).where("toUid", "==", friendUid).get();
  const b = await db.collection("friendRequests").where("fromUid", "==", friendUid).where("toUid", "==", uid).get();
  const batch = db.batch();
  batch.update(db.collection("users").doc(uid), { friendIds: FV().arrayRemove(friendUid) });
  batch.update(db.collection("users").doc(friendUid), { friendIds: FV().arrayRemove(uid) });
  [...a.docs, ...b.docs].forEach((d) => batch.delete(d.ref));
  await batch.commit();
}

describe("friend requests: the app's real call sequences (review_auth_v2 Blocker 2)", () => {
  beforeEach(async () => {
    await seedUser("alice");
    await seedUser("bob");
  });

  it("BUG REPRODUCTION: the old pre-check, get() of the not-yet-existing doc, is denied by the shipped rules", async () => {
    await denied(as("alice").collection("friendRequests").doc("alice_bob").get());
  });

  it("new sequence: tag lookup, existence QUERY, own-profile read, create -> all allowed", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    expect(id).toBe("alice_bob");
    const snap = await as("bob").collection("friendRequests").where("toUid", "==", "bob").where("status", "==", "pending").get();
    expect(snap.size).toBe(1);
  });

  it("a second send is reported as already existing (query finds the pending request)", async () => {
    await sendFriendRequestClient("alice", "bob");
    await expect(sendFriendRequestClient("alice", "bob")).rejects.toThrow("requestAlreadyExists");
  });

  it("cannot send as someone else, to yourself, or with a wrong doc id", async () => {
    await denied(as("alice").collection("friendRequests").doc("bob_alice").set({ fromUid: "bob", toUid: "alice", status: "pending" }));
    await denied(as("alice").collection("friendRequests").doc("alice_alice").set({ fromUid: "alice", toUid: "alice", status: "pending" }));
    await denied(as("alice").collection("friendRequests").doc("wrong").set({ fromUid: "alice", toUid: "bob", status: "pending" }));
    await denied(as("alice").collection("friendRequests").doc("alice_bob").set({ fromUid: "alice", toUid: "bob", status: "accepted" }));
  });

  it("full flow: send -> accept (recipient side) -> sender mirrors on next launch", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    await acceptClient("bob", id);
    await mirrorClient("alice");
    const a = (await as("alice").collection("users").doc("alice").get()).data();
    const b = (await as("bob").collection("users").doc("bob").get()).data();
    expect(a.friendIds).toEqual(["bob"]);
    expect(b.friendIds).toEqual(["alice"]);
    await expect(sendFriendRequestClient("alice", "bob")).rejects.toThrow(/alreadyFriends|requestAlreadyExists/);
  });

  it("accepter-side mirror: accept's second write failed, the next launch repairs it", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    // first write only (status), second (friendIds) never happened
    await as("bob").collection("friendRequests").doc(id).update({ status: "accepted", respondedAt: FV().serverTimestamp() });
    expect((await as("bob").collection("users").doc("bob").get()).data().friendIds).toEqual([]);
    await mirrorClient("bob");
    expect((await as("bob").collection("users").doc("bob").get()).data().friendIds).toEqual(["alice"]);
  });

  it("friendIds still cannot be set for a PENDING or DECLINED request", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    await denied(as("alice").collection("users").doc("alice").update({ friendIds: FV().arrayUnion("bob") }));
    await declineClient("bob", id);
    await denied(as("alice").collection("users").doc("alice").update({ friendIds: FV().arrayUnion("bob") }));
    await denied(as("bob").collection("users").doc("bob").update({ friendIds: FV().arrayUnion("alice") }));
  });

  it("only the recipient answers, only a PENDING request, only status/respondedAt", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    const ref = (u) => as(u).collection("friendRequests").doc(id);
    await denied(ref("alice").update({ status: "accepted" })); // sender self-accept
    await denied(ref("bob").update({ status: "pending" }));
    await denied(ref("bob").update({ status: "accepted", toUid: "bob2" }));
    await denied(ref("bob").update({ status: "accepted", respondedAt: new Date() })); // client-set time
    await ok(ref("bob").update({ status: "declined", respondedAt: FV().serverTimestamp() }));
    await denied(ref("bob").update({ status: "accepted", respondedAt: FV().serverTimestamp() })); // not pending any more
  });
});

describe("declined request re-send (review_auth_v2 Should-fix 2)", () => {
  beforeEach(async () => {
    await seedUser("alice");
    await seedUser("bob");
  });
  const resendAs = () => as("alice").collection("friendRequests").doc("alice_bob")
    .set({ id: "alice_bob", fromUid: "alice", toUid: "bob", status: "pending", createdAt: new Date() });

  it("immediately after a decline the sender cannot re-send (cooldown), and the client sees the existing request", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    await declineClient("bob", id);
    await denied(resendAs());
  });
  it("after 24h the sender can re-send; the doc is pending again without respondedAt", async () => {
    await admin((db) => db.collection("friendRequests").doc("alice_bob").set({
      id: "alice_bob", fromUid: "alice", toUid: "bob", status: "declined",
      createdAt: new Date(Date.now() - 3 * DAY), respondedAt: new Date(Date.now() - 2 * DAY),
    }));
    await ok(sendFriendRequestClient("alice", "bob"));
    const d = (await as("alice").collection("friendRequests").doc("alice_bob").get()).data();
    expect(d.status).toBe("pending");
    expect(d.respondedAt).toBeUndefined();
  });
  it("a request declined before respondedAt existed can be re-sent", async () => {
    await admin((db) => db.collection("friendRequests").doc("alice_bob").set({
      id: "alice_bob", fromUid: "alice", toUid: "bob", status: "declined", createdAt: new Date(Date.now() - 9 * DAY),
    }));
    await ok(sendFriendRequestClient("alice", "bob"));
  });
  it("re-send cannot smuggle other changes (status accepted, swapped uids, kept respondedAt)", async () => {
    const old = { id: "alice_bob", fromUid: "alice", toUid: "bob", status: "declined",
      createdAt: new Date(Date.now() - 3 * DAY), respondedAt: new Date(Date.now() - 2 * DAY) };
    await admin((db) => db.collection("friendRequests").doc("alice_bob").set(old));
    const ref = as("alice").collection("friendRequests").doc("alice_bob");
    await denied(ref.set({ ...old, status: "accepted" }));
    await denied(ref.set({ ...old, status: "pending", toUid: "carol" }));
    await denied(ref.set({ ...old, status: "pending" })); // respondedAt still present
    await denied(as("bob").collection("friendRequests").doc("alice_bob").set({ ...old, status: "pending", createdAt: new Date() }));
  });
  it("a pending request cannot be re-written by the sender (no cooldown bypass, no resetting)", async () => {
    await sendFriendRequestClient("alice", "bob");
    await denied(resendAs());
  });
  it("sender cannot delete a declined request (decline sticks); recipient can; sender can cancel a pending one", async () => {
    const id = await sendFriendRequestClient("alice", "bob");
    await ok(as("alice").collection("friendRequests").doc(id).delete()); // cancel pending
    const id2 = await sendFriendRequestClient("alice", "bob");
    await declineClient("bob", id2);
    await denied(as("alice").collection("friendRequests").doc(id2).delete());
    await denied(as("carol").collection("friendRequests").doc(id2).delete());
    await ok(as("bob").collection("friendRequests").doc(id2).delete());
  });
});

describe("unfriend (review_auth_v2 Should-fix 2)", () => {
  beforeEach(async () => {
    await seedUser("alice");
    await seedUser("bob");
    await seedUser("mallory");
    await seedMatch("am", ["alice", "x"]);
    const id = await sendFriendRequestClient("alice", "bob");
    await acceptClient("bob", id);
    await mirrorClient("alice");
  });

  it("sanity: friends can read each other's matches", async () => {
    await ok(as("bob").collection("matches").doc("am").get());
  });

  it("two-sided unfriend: both friendIds shrink, the accepted request is deleted, access is revoked", async () => {
    await ok(unfriendClient("alice", "bob"));
    expect((await as("alice").collection("users").doc("alice").get()).data().friendIds).toEqual([]);
    expect((await as("bob").collection("users").doc("bob").get()).data().friendIds).toEqual([]);
    await denied(as("bob").collection("matches").doc("am").get());
    const left = await as("alice").collection("friendRequests").where("fromUid", "==", "alice").where("toUid", "==", "bob").get();
    expect(left.size).toBe(0);
  });

  it("the other side can unfriend too", async () => {
    await ok(unfriendClient("bob", "alice"));
    await denied(as("bob").collection("matches").doc("am").get());
  });

  it("after unfriending, the ex-friend cannot re-add via the old accepted request (it is gone)", async () => {
    await unfriendClient("alice", "bob");
    await denied(as("bob").collection("users").doc("bob").update({ friendIds: FV().arrayUnion("alice") }));
    await denied(as("alice").collection("users").doc("alice").update({ friendIds: FV().arrayUnion("bob") }));
  });

  it("a stranger cannot edit someone else's friendIds, even to remove a non-friend or themselves when not listed", async () => {
    await denied(as("mallory").collection("users").doc("alice").update({ friendIds: FV().arrayRemove("bob") }));
    await denied(as("mallory").collection("users").doc("alice").update({ friendIds: FV().arrayRemove("mallory") })); // not listed
    await denied(as("mallory").collection("users").doc("bob").update({ friendIds: [] }));
  });

  it("a friend cannot add themselves or others to someone's friendIds, nor touch other fields while unfriending", async () => {
    await denied(as("bob").collection("users").doc("alice").update({ friendIds: FV().arrayUnion("mallory") }));
    await denied(as("bob").collection("users").doc("alice").update({ friendIds: FV().arrayRemove("bob"), displayName: "pwned" }));
    await denied(as("bob").collection("users").doc("alice").update({ displayName: "pwned" }));
    // removing someone ELSE than yourself from another user's list
    await admin((db) => db.collection("users").doc("alice").update({ friendIds: ["bob", "carol"] }));
    await denied(as("bob").collection("users").doc("alice").update({ friendIds: FV().arrayRemove("carol") }));
    await ok(as("bob").collection("users").doc("alice").update({ friendIds: FV().arrayRemove("bob") }));
    expect((await as("alice").collection("users").doc("alice").get()).data().friendIds).toEqual(["carol"]);
  });

  it("after unfriend a NEW request round-trip works (delete removed the stale docs)", async () => {
    await unfriendClient("alice", "bob");
    const id = await sendFriendRequestClient("alice", "bob");
    await acceptClient("bob", id);
    await mirrorClient("alice");
    expect((await as("alice").collection("users").doc("alice").get()).data().friendIds).toEqual(["bob"]);
  });
});

describe("outgoing requests query (FirestoreFriendRepository.getOutgoingRequests)", () => {
  beforeEach(async () => {
    await seedUser("alice");
    await seedUser("bob");
    await seedUser("carol");
    await sendFriendRequestClient("alice", "bob");
    await sendFriendRequestClient("carol", "bob");
  });
  it("sender lists exactly their own pending requests (fromUid == me && status == pending)", async () => {
    const snap = await as("alice").collection("friendRequests").where("fromUid", "==", "alice").where("status", "==", "pending").get();
    expect(snap.docs.map((d) => d.id)).toEqual(["alice_bob"]);
  });
  it("NEGATIVE: listing someone else's outgoing requests is denied", async () => {
    await expect(as("alice").collection("friendRequests").where("fromUid", "==", "carol").where("status", "==", "pending").get()).rejects.toThrow(/for 'list'|PERMISSION_DENIED|permission/i);
  });
});

describe("matches: participantIds is unconditionally immutable", () => {
  it("an update that deletes participantIds is denied; normal edits pass", async () => {
    await seedUser("alice");
    await seedMatch("m", ["alice", "x"]);
    const ref = as("alice").collection("matches").doc("m");
    await ok(ref.update({ description: "edited" }));
    await denied(ref.update({ participantIds: FV().delete() }));
    await denied(ref.update({ participantIds: ["alice"] }));
    await denied(ref.update({ createdBy: "alice2" }));
  });
});
