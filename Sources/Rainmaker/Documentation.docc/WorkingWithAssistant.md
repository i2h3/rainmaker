# Nextcloud Assistant

Chat with Nextcloud Assistant in the sessions its web interface shows.

## Overview

Nextcloud Assistant is not part of a Nextcloud installation, and whether it is available is advertised through the ``Assistant`` capability.
Whether it can answer at all depends on the AI providers behind it, which ``Server/taskTypes()`` reveals, see <doc:DiscoveringServerFeatures>.

Assistant's chat endpoints live below the OCS root but answer with plain JSON rather than within the OCS envelope.
A route which does not exist, because the app is missing, is reported as ``RainmakerError/appUnavailable(app:)`` for `"assistant"`, and a session or message which does not exist as ``RainmakerError/notFound``.

### Sessions

Assistant keeps each conversation in an ``AssistantSession``.
The server renames sessions on its own, from the first message or a generated title, so a client keeping track of a session stores its ``AssistantSession/id`` rather than looking it up by title.

## Topics

### Sessions

- ``Server/assistantSessions()``
- ``Server/createAssistantSession(title:)``
- ``Server/updateAssistantSession(_:title:isRemembered:)``
- ``Server/deleteAssistantSession(_:)``
- ``AssistantSession``
