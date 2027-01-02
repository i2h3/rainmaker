# AI Tasks

Run the server's AI features directly, such as generating speech from text or transcribing a recording.

@Metadata {
    @PageColor(purple)
}

## Overview

Nextcloud's task processing runs AI tasks of the kinds ``Server/taskTypes()`` lists, through whatever providers the server has.
A client schedules a ``ProcessingTask`` with ``Server/scheduleTask(ofType:input:appId:customId:includeWatermark:)``, polls ``Server/task(_:)`` until its ``ProcessingTask/status`` has ended, and reads the ``ProcessingTask/output``, downloading output files with ``Server/downloadTaskFile(_:ofTask:to:force:)``.

Inputs and outputs are keyed by the slot names the task's ``TaskType`` lists and hold ``TaskValue`` values, with files given by their identifiers.
Speech from text, for example, takes the text as the slot `input` and returns the identifier of the generated audio as the slot `speech`:

```swift
var task = try await server.scheduleTask(ofType: TaskType.textToSpeech, input: ["input": .string("Hello!")], appId: "example")

while task.status.hasEnded == false {
    try await Task.sleep(nanoseconds: 1_000_000_000)
    task = try await server.task(task.id)
}

if let speech = task.output?["speech"]?.intValue {
    try await server.downloadTaskFile(speech, ofTask: task.id, to: destination)
}
```

Tasks run in background jobs.
On a server whose background jobs run through AJAX or cron without a dedicated worker, a task can stay ``ProcessingTaskStatus/scheduled`` for minutes, which is no failure.

The server deletes a task and the files it generated about six months after the task last changed, and ``Server/task(_:)`` and ``Server/downloadTaskFile(_:ofTask:to:force:)`` then throw ``RainmakerError/notFound``.

## Topics

### Tasks

- ``Server/scheduleTask(ofType:input:appId:customId:includeWatermark:)``
- ``Server/task(_:)``
- ``Server/cancelTask(_:)``
- ``Server/deleteTask(_:)``
- ``Server/downloadTaskFile(_:ofTask:to:force:)``
- ``ProcessingTask``
- ``ProcessingTaskStatus``
- ``TaskValue``

### Task Types

- ``Server/taskTypes()``
- ``TaskType``
- ``TaskShapeSlot``
