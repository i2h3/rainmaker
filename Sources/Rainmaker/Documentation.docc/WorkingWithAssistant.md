# Nextcloud Assistant

Chat with Nextcloud Assistant in the sessions its web interface shows.

## Overview

Nextcloud Assistant is not part of a Nextcloud installation, and whether it is available is advertised through the ``Assistant`` capability.
Whether it can answer at all depends on the AI providers behind it, which ``Server/taskTypes()`` reveals, see <doc:DiscoveringServerFeatures>.

Assistant's chat endpoints live below the OCS root but answer with plain JSON rather than within the OCS envelope.
An app which is missing, or which the account may not use, is reported as ``RainmakerError/appUnavailable(app:)`` for `"assistant"`, and a session or message which does not exist as ``RainmakerError/notFound``.

### Sessions

Assistant keeps each conversation in an ``AssistantSession``.
The server renames sessions on its own, from the first message or a generated title, so a client keeping track of a session stores its ``AssistantSession/id`` rather than looking it up by title.
``Server/searchAssistantMessages(_:)`` finds the sessions with messages containing a text, as the search field of Assistant's web interface does, and returns an ``AssistantSearchMatch`` for each.

### Messages and Answers

Messages come back as ``AssistantMessage`` values in pages, oldest first within a page, and older pages are loaded by skipping the messages already loaded.

Assistant does not answer within a request.
A client adds the user's message with ``Server/sendAssistantMessage(_:attachments:toSession:)``, asks for the answer with ``Server/requestAssistantReply(inSession:)``, which schedules a task, and polls ``Server/assistantReply(forTask:inSession:)`` until it is no longer ``AssistantReply/pending(slowPickup:)``:

```swift
let message = try await server.sendAssistantMessage("What is Nextcloud?", toSession: session.id)
let task = try await server.requestAssistantReply(inSession: session.id)

while true {
    switch try await server.assistantReply(forTask: task, inSession: session.id) {
        case .pending:
            try await Task.sleep(for: .seconds(1))
        case let .completed(answer):
            print(answer.content)
            return
        case let .needsConfirmation(message, actions):
            print(message.content, "Waiting for: \(actions.map(\.name))")
            return
        case let .failed(userFacingMessage):
            print(userFacingMessage ?? "No answer.")
            return
        @unknown default:
            return
    }
}
```

The answer goes on without the client.
After a restart, ``Server/assistantSessionState(_:)`` finds the task of an answer to typed text again, but not the one of an answer to a voice message, so a client keeps the identifier of that one itself.

A voice message is sent with empty content and its uploaded recording as an ``AssistantAttachmentType/audio`` ``AssistantAttachment``.
The server transcribes it, answers and speaks the answer in a single task, then writes the transcript into the user's message and attaches the spoken answer to its own.

### Confirming Actions

With Context Agent installed, Assistant can act on the user's behalf, for example by sending a message in Talk.
It performs harmless actions right away, but stops at anything that reaches other people, takes something away or cannot be taken back, and ``Server/assistantReply(forTask:inSession:)`` then reports ``AssistantReply/needsConfirmation(_:actions:)`` with the ``AssistantAction`` values waiting.
``Server/answerAssistantActions(confirming:inSession:)`` confirms or rejects them, and its answer can ask for the next confirmation.
The confirmation names no action, so it applies to whatever waits at that moment.
Ask ``Server/assistantSessionState(_:)`` right before it, to confirm only what the user saw.

### Files

A file is attached by uploading it first with ``Server/uploadAssistantFile(_:fileName:)-(URL,String?)``, which stores it in the folder `Assistant` of the user's files, where it stays.
``Server/downloadAssistantAttachment(_:of:to:force:)`` downloads an attachment of either side, such as a spoken answer to play it.

## Topics

### Messages and Answers

- ``Server/assistantMessages(inSession:limit:skippingNewest:)``
- ``Server/assistantMessage(_:inSession:)``
- ``Server/sendAssistantMessage(_:attachments:toSession:)``
- ``Server/deleteAssistantMessage(_:inSession:)``
- ``Server/requestAssistantReply(inSession:)``
- ``Server/assistantReply(forTask:inSession:)``
- ``Server/assistantSessionState(_:)``
- ``AssistantMessage``
- ``AssistantRole``
- ``AssistantAttachment``
- ``AssistantAttachmentType``
- ``AssistantReply``
- ``AssistantSessionState``

### Confirming Actions

- ``Server/answerAssistantActions(confirming:inSession:)``
- ``AssistantAction``

### Files

- ``Server/uploadAssistantFile(_:fileName:)-(URL,String?)``
- ``Server/uploadAssistantFile(_:fileName:)-(Data,String)``
- ``Server/downloadAssistantAttachment(_:of:to:force:)``
- ``AssistantUpload``
- ``AssistantFile``

### Sessions

- ``Server/assistantSessions()``
- ``Server/createAssistantSession(title:)``
- ``Server/updateAssistantSession(_:title:isRemembered:)``
- ``Server/deleteAssistantSession(_:)``
- ``Server/searchAssistantMessages(_:)``
- ``Server/minimumAssistantSearchLength``
- ``AssistantSession``
- ``AssistantSearchMatch``
