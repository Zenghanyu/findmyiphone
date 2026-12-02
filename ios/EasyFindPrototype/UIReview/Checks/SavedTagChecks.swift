import Foundation

// Host-only check. Compile with the production SavedTagHistory.swift and EasyFindCore.
@main
struct SavedTagChecks {
  @MainActor static func main() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("history.json")
    let history = SavedTagHistory(url: url)
    let key = UUID(), bag = UUID()
    let first = Date(timeIntervalSinceReferenceDate: 100)
    var attempt = TagAttempt()
    precondition(!attempt.confirm(token: attempt.token, id: key)) // discovery is not selection
    attempt = TagAttempt(selectedID: key)
    let cancelled = attempt.token
    attempt = TagAttempt(selectedID: key) // cancel/fail, then select the same UUID again
    precondition(!attempt.confirm(token: cancelled, id: key))
    precondition(!attempt.confirm(token: attempt.token, id: bag))
    precondition(!attempt.beginBatteryRequest(whileRanging: true))
    precondition(!FileManager.default.fileExists(atPath: url.path))
    precondition(attempt.confirm(token: attempt.token, id: key))
    history.recordConnection(id: key, name: "Key", at: first)
    precondition(!attempt.confirm(token: attempt.token, id: key))
    precondition(!attempt.beginBatteryRequest(whileRanging: false))
    precondition(attempt.beginBatteryRequest(whileRanging: true))
    precondition(!attempt.beginBatteryRequest(whileRanging: true))
    precondition(attempt.acceptBattery(22, token: cancelled, id: key) == nil)
    precondition(attempt.acceptBattery(22, token: attempt.token, id: bag) == nil)
    precondition(attempt.acceptBattery(0, token: attempt.token, id: key) == 0)
    history.recordBattery(id: key, level: 0, at: first)
    history.recordConnection(id: bag, name: "Bag", at: first + 10)
    precondition(history.records.map(\.id) == [bag, key])
    precondition(history.rename(key, to: "  My Wallet\n"))
    precondition(!history.rename(key, to: "  \n"))
    precondition(history.setLinkAlert(id: key, enabled: true))
    history.recordConnection(id: key, name: "Key 2", at: first + 20)
    let restart = SavedTagHistory(url: url)
    precondition(restart.records.map(\.id) == [key, bag] && restart.records == history.records)
    precondition(restart.records[0].name == "My Wallet" && restart.records[0].advertisedName == "Key 2")
    precondition(restart.records[0].linkAlertEnabled && !restart.records[1].linkAlertEnabled)
    precondition(restart.records[0].battery?.level == 0)
    precondition(restart.records[0].battery?.measuredAt == first && restart.records[1].battery == nil)
    precondition(restart.forget(key))
    restart.recordBattery(id: key, level: 100) // a forgotten item cannot be re-created by battery
    precondition(SavedTagHistory(url: url).records.map(\.id) == [bag])
    restart.recordConnection(id: key, name: "New broadcast")
    precondition(restart.records[0].name == "New broadcast" && !restart.records[0].linkAlertEnabled)
    precondition(restart.records[0].battery == nil)
    // Old on-disk schema: no alias, opt-in or battery required.
    try Data("[{\"id\":\"\(bag.uuidString)\",\"name\":\"Legacy\",\"lastConnected\":100}]".utf8).write(to: url)
    let legacy = SavedTagHistory(url: url)
    precondition(legacy.records.first?.name == "Legacy" && legacy.records.first?.linkAlertEnabled == false)

    let broken = Data("unreadable".utf8)
    try broken.write(to: url)
    let damaged = SavedTagHistory(url: url)
    precondition(damaged.loadFailed)
    damaged.recordConnection(id: bag, name: "Bag")
    let preserved = try Data(contentsOf: url)
    precondition(preserved == broken)
    print("PASS: pending/confirmed attempt boundaries, battery scope, dedup/order, reload, forget, corrupt-file preservation")
  }
}
