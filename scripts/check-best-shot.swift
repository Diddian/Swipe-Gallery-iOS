import Foundation

@main
struct BestShotRegression {
    static func main() throws {
        var count = 0
        func check(_ exact: @autoclosure () -> Bool, _ subject: String) {
            guard exact() else { fatalError("FAIL: \(subject)") }
            count += 1
        }
        let ids = ["a", "b", "c"]
        let local = BestShotPreviewPlan(ids: ids, loaded: [])
        check(local.missing == ids, "first attempt requests exact bounded group")
        check(BestShotPreviewPlan(ids: ids, loaded: ["b", "foreign"]).missing == ["a", "c"],
              "retry requests only missing original IDs in stable order")
        check(BestShotPreviewPlan(ids: ids, loaded: ["a", "b", "foreign"]).missing == ["c"],
              "same count with foreign preview does not authorize commit")
        check(BestShotPreviewPlan(ids: ids, loaded: Set(ids)).missing.isEmpty, "successful recovery allows review")
        for mask in 0..<8 {
            let loaded = Set(ids.enumerated().filter { mask & (1 << $0.offset) != 0 }.map { $0.element })
            let plan = BestShotPreviewPlan(ids: ids, loaded: loaded)
            check(Set(plan.missing).isDisjoint(with: loaded) && Set(plan.missing).union(loaded) == Set(ids),
                  "partial preview plans never repeat loaded IDs or expand group")
        }
        check(BestShotSelection(ids: ["a"]) == nil, "single photo excluded")
        check(BestShotSelection(ids: ["a", "b", "a"]) == nil, "duplicate rejected")
        check(BestShotSelection(ids: (0..<14).map(String.init)) == nil, "comparison does not expand similarity bound")
        var pick = BestShotSelection(ids: ids)!
        check(pick.currentID == "a" && pick.decision == nil, "starts with photo in view, no implicit keeper")
        pick.browse(to: "x")
        check(pick.currentID == "a", "foreign photo cannot enter comp")
        pick.browse(to: "b")
        pick.chooseCurrent()
        pick.browse(to: "c")
        check(pick.currentID == "c" && pick.keeperID == "b", "browse does not change keeper")
        let decision = pick.decision!
        check(decision.keeperID == "b" && decision.queueIDs == ["a", "c"], "all and only other group items eligible")
        check(decision.matches(["c", "a", "b"]), "reorder benign")
        check(!decision.matches(["a", "b", "x"]), "same count different photo rejected")
        check(!decision.matches(["a", "b", "b", "c"]), "duplicate snapshot rejected")
        check(!decision.matches(["a", "b"]), "partial PhotoKit resolution rejected")
        pick.chooseCurrent()
        check(pick.decision?.keeperID == "c" && decision.keeperID == "b", "confirmation snapshot immutable")
        var ledger = ReviewLedger()
        ledger.record(.kept, for: "other")
        ledger.record(.queued, for: "pending")
        ledger.rate("a", stars: 4)
        let pristine = ledger
        check(!ledger.recordBestShot(decision, resolvedIDs: ["a", "b"], thumbnails: [:]), "partial group untouched")
        check(ledger.decisions == pristine.decisions && ledger.history.count == pristine.history.count, "no partial mutation")
        check(ledger.recordBestShot(decision, resolvedIDs: ids, thumbnails: [:]), "confirmed exact group records")
        check(Set(ledger.pending) == ["a", "c", "pending"] && ledger.keptIDs == ["b", "other"], "never changes other decisions")
        check(ledger.ratings["a"] == 4 && ledger.history.count == pristine.history.count + 3, "no rating or history reset")
        check(ledger.history.allSatisfy { $0.action != .deleted }, "changes queue only")
        check(!ledger.recordBestShot(decision, resolvedIDs: ids, thumbnails: [:]), "duplicate commit rejected")
        let groupUndo = ledger.undoTarget.flatMap(ledger.intactBestShotUndoIDs(for:))
        check(groupUndo == ["b", "a", "c"], "one undo targets the complete group in keeper-first order")
        var undoLedger = ledger
        for id in groupUndo ?? [] { undoLedger.record(.returned, for: id) }
        check(undoLedger.pending == ["pending"] && undoLedger.keptIDs == ["other"], "group undo leaves existing decisions untouched")
        let reloadedGroup = try JSONDecoder().decode(ReviewLedger.self, from: JSONEncoder().encode(ledger))
        check(reloadedGroup.undoTarget.flatMap(reloadedGroup.intactBestShotUndoIDs(for:)) == groupUndo,
              "group identity and full undo survive restart")
        let decodedLegacy = try JSONDecoder().decode(ReviewLedger.self, from: JSONEncoder().encode(pristine))
        check(decodedLegacy.undoTarget.flatMap(decodedLegacy.intactBestShotUndoIDs(for:)) == nil,
              "old ungrouped history preserves individual undo")
        var changed = ledger
        changed.record(.returned, for: "b")
        changed.record(.kept, for: "b")
        check(ledger.undoTarget.flatMap(changed.intactBestShotUndoIDs(for:)) == nil,
              "undo cannot overwrite a later decision even if it matches the original value")
        ledger.record(.returned, for: "a")
        check(ledger.undoTarget.flatMap(ledger.intactBestShotUndoIDs(for:)) == nil,
              "individual queue return disables implicit whole-group rollback")
        check(!ledger.recordBestShot(decision, resolvedIDs: ids, thumbnails: [:]), "partially fresh group does not replace existing decision")
        check(ledger.decisions["a"] == nil, "newly returned item unchanged")
        let encoded = try JSONEncoder().encode(ledger)
        let reloaded = try JSONDecoder().decode(ReviewLedger.self, from: encoded)
        check(reloaded.decisions == ledger.decisions && reloaded.ratings == ledger.ratings, "queue and keeper survive restart")
        print("PASS \(count) Best Shot domain/ledger checks")
    }
}
