// SPDX-License-Identifier: AGPL-3.0-only
// Exercise the real queue without a device, sleeps, engine or file access.
@MainActor
func checkPreviewLoads() async {
    let queue = PreviewLoadQueue()
    var events: [String] = []
    await queue.submit {
        events.append("reading slice")
        await queue.submit {
            events.append("unexpected intermediate read")
            return 2
        } install: { _ in
            events.append("unexpected intermediate result")
        }
        await queue.submit {
            events.append("reading plates")
            return [3, 4]
        } install: { plates in
            precondition(plates == [3, 4])
            events.append("installed plates")
        }
        events.append("finished slice")
        return "obsolete failure"
    } install: { failure in
        events.append(failure)
    }
    precondition(events == ["reading slice", "finished slice", "reading plates", "installed plates"])

    // An explicit external open supersedes a successful but slower slice.
    // If the external read fails, surface that failure and allow recovery.
    events.removeAll()
    await queue.submit {
        await queue.submit { "external failure" } install: { events.append($0) }
        return "obsolete slice"
    } install: { events.append($0) }
    await queue.submit { "retry" } install: { events.append($0) }
    precondition(events == ["external failure", "retry"], "Unexpected publication order: \(events)")
}

await checkPreviewLoads()
print("Preview queue checks passed")
