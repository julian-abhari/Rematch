// Static contract: every compound Firestore query the app issues has a composite index in
// firestore.indexes.json, and the file only uses shapes the Firebase CLI accepts.
// (The emulator does not enforce indexes, so this is the guard.)
// When you add a query with where+order on different fields, add it to QUERIES and to the file.
const fs = require("fs");
const path = require("path");
const idx = JSON.parse(fs.readFileSync(path.join(__dirname, "../../firestore.indexes.json"), "utf8"));

// field spec: "name:array" (array-contains / array-contains-any), "name:asc", "name:desc"
const QUERIES = [
  ["matches", ["participantIds:array", "playedAt:desc"], "FirestoreMatchRepository getMatches / getMatches(with:) / observeMatches"],
  ["matches", ["visibleTo:array", "playedAt:desc"], "FirestoreMatchRepository getFriendsFeed / observeFriendsFeed (visibleTo array-contains + orderBy playedAt)"],
  ["matches", ["participantIds:array", "gameId:asc", "playedAt:desc"], "FirestoreMatchRepository.getMatches(for:gameId:)"],
  ["matches", ["tournamentId:asc", "tournamentRound:asc", "playedAt:desc"], "getMatches(forTournament:round:)"],
  ["tournaments", ["participantIds:array", "createdAt:desc"], "getTournaments(for:), observeTournaments"],
  ["tournaments", ["participantIds:array", "status:asc", "createdAt:desc"], "getTournaments(for:status:)"],
  ["friendRequests", ["toUid:asc", "status:asc", "createdAt:desc"], "getPendingRequests / observeFriendRequests"],
];

const spec = (f) => `${f.fieldPath}:${f.arrayConfig ? "array" : f.order.toLowerCase().slice(0, f.order === "ASCENDING" ? 3 : 4)}`;

describe("firestore.indexes.json", () => {
  it("is valid for the Firebase CLI: known arrayConfig, order or arrayConfig per field, no single-field composites, no empty overrides entries", () => {
    for (const i of idx.indexes) {
      expect(i.queryScope).toBe("COLLECTION");
      expect(i.fields.length).toBeGreaterThanOrEqual(2); // single-field indexes are automatic
      for (const f of i.fields) {
        expect(!!f.arrayConfig !== !!f.order).toBe(true);
        if (f.arrayConfig) expect(f.arrayConfig).toBe("CONTAINS"); // array-contains-any uses CONTAINS too
        if (f.order) expect(["ASCENDING", "DESCENDING"]).toContain(f.order);
      }
    }
    for (const o of idx.fieldOverrides || []) expect(Array.isArray(o.indexes)).toBe(true);
  });

  it.each(QUERIES)("covers %s %j (%s)", (collection, fields) => {
    const have = idx.indexes.filter((i) => i.collectionGroup === collection).map((i) => i.fields.map(spec));
    expect(have).toContainEqual(fields);
  });
});
