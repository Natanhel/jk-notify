import Foundation

/// Real `jk --json` output captured from a live controller, plus synthetic variants
/// for states that are hard to capture on demand (running / queued / failure).
enum Fixtures {
    /// `jk run view MyTest 183 --json` (captured live).
    static let runViewSuccess = """
    {"id":"MyTest/183","number":183,"jobPath":"MyTest","url":"https://jenkins.example/job/MyTest/183/","status":"completed","result":"SUCCESS","startTime":"2024-10-28T10:46:22Z","durationMs":86537,"estimatedDurationMs":86537,"scm":{"branch":"refs/remotes/origin/master","commit":"9d0b423"},"causes":[{"type":"user","userName":"Danny Pivnik"}],"queue":{"id":42},"displayName":"MyTest #183"}
    """

    /// `jk run ls MyTest --limit 1 --json` (captured live).
    static let runListSuccess = """
    {"schemaVersion":"1.0","items":[{"id":"MyTest/183","number":183,"status":"completed","result":"SUCCESS","durationMs":86537,"startTime":"2024-10-28T10:46:22Z","branch":"refs/remotes/origin/master","commit":"9d0b423","url":"https://jenkins.example/job/MyTest/183/","queueId":42}]}
    """

    /// `jk run ls` on a controller with no matching runs — `items` omitted entirely.
    static let runListEmpty = #"{"schemaVersion":"1.0"}"#

    /// Synthetic in-progress run: result absent, elapsed < estimate.
    static let runRunning = """
    {"number":184,"jobPath":"MyTest","status":"running","durationMs":40000,"estimatedDurationMs":86537,"startTime":"2024-10-28T11:00:00Z","url":"https://jenkins.example/job/MyTest/184/"}
    """

    /// Synthetic finished failure on build 184.
    static let runFailure = """
    {"number":184,"jobPath":"MyTest","status":"completed","result":"FAILURE","durationMs":50000,"estimatedDurationMs":86537,"url":"https://jenkins.example/job/MyTest/184/"}
    """

    /// `jk run view` with a user cause (lowercase userId).
    static let runViewWithCause = """
    {"number":183,"status":"completed","result":"SUCCESS","durationMs":86537,"causes":[{"type":"user","userId":"danny.p","userName":"Danny Pivnik","description":"Started by user Danny Pivnik"}]}
    """

    /// `jk run ls --select causes` (causes nested under fields, capitalized keys).
    static let runListWithCauses = """
    {"schemaVersion":"1.0","items":[{"id":"MyTest/183","number":183,"status":"completed","result":"SUCCESS","durationMs":86537,"url":"https://jenkins.example/job/MyTest/183/","fields":{"causes":[{"Type":"hudson.model.Cause$UserIdCause","UserID":"danny.p","UserName":"Danny Pivnik"}]}}]}
    """

    /// `jk run ls --select causes` triggered by a timer (no user) — "ran by me" must not match.
    static let runListTimerCause = """
    {"schemaVersion":"1.0","items":[{"number":7,"status":"completed","result":"SUCCESS","fields":{"causes":[{"Type":"hudson.triggers.TimerTrigger$TimerTriggerCause"}]}}]}
    """

    /// `jk job ls --json` (captured live, trimmed).
    static let jobList = """
    [{"name":"MyTest","url":"https://jenkins.example/job/MyTest/","color":"blue"},{"name":"Carambola","url":"https://jenkins.example/job/Carambola/","color":""}]
    """

    static func run(_ json: String) -> Run {
        try! JSONDecoder().decode(Run.self, from: Data(json.utf8))
    }
}
