# Talk

Retrieve the conversations of an account and their latest messages, start a one-to-one conversation with another user, and send text and files into a conversation.

@Metadata {
    @PageColor(purple)
}

## Overview

These calls are what a client such as a share extension, a Shortcuts action or a widget needs to read from Talk and to hand content over to it without being a Talk client itself.
Calling and moderating are out of scope.
The Talk app is not part of a Nextcloud installation, and whether it is available is advertised through the ``Talk`` capability, which, unlike the ``Notes``, ``Notifications`` and ``Activity`` capabilities, is visible to anonymous clients as well.

### Listing Conversations

Conversations come back in the server's own order, which is no order at all, so a client presenting a list sorts them by ``Conversation/lastActivity`` itself.
``Conversation/lastMessage`` is the last message of a conversation, or `nil` when there is none or the account may not see it. Its ``ChatMessage/message`` keeps the `{placeholder}` markers and its ``ChatMessage/messageParameters`` resolve them, which is all a one-line preview under the conversation's name needs.
The image of a conversation is whatever the server resolved it to, from an uploaded picture to an icon it generated, and is commonly an SVG document rather than a bitmap.
Each explicit avatar fetch bypasses the local HTTP cache.
Cache images between displays, refreshing when ``Conversation/avatarVersion`` changes and periodically even if it does not, for example once a day.
In one-to-one conversations that version says nothing at all: it is the same value for every such conversation and never moves when the other person changes their profile picture.
Keep separate cached images for each server, account, conversation token and appearance.

### Reading Messages

``Server/messages(ofConversation:limit:)`` returns the latest messages of a conversation, newest first and at most 200 of them.
Each is a ``ChatMessage`` with the text and its `{placeholder}` markers, the parameters which resolve them, who sent it, when, the reactions and whether it was deleted.
That is all a widget rendering the recent history of a conversation needs. The newest of the returned messages is usually the conversation's ``Conversation/lastMessage``.
The returned messages include system messages, for example when somebody starts a call or reacts to a message. ``ChatMessage/systemMessage`` tells what a system message announces, so a client can leave out the ones it does not want to show.

### Sending

To find the conversation with a person, search the users with ``Server/searchUsers(_:)`` and pass the identifier of the chosen one to ``Server/createConversation(with:)``.
This returns the one-to-one conversation which already exists rather than creating a second one, so calling it before every message is safe.
Messages and files are sent as the authenticated account into the conversation a ``Conversation/token`` addresses, and none of these calls keeps any state between two of them.
Sending a file requires Talk 24 or newer with its folders per conversation enabled, which ``Talk/storesAttachmentsPerConversation`` tells in advance.
The file is uploaded into the account's files first, where it stays and counts towards the quota.

### Errors

A missing Talk app, an unknown conversation and, when sending a file, a release older than Talk 24 are all reported as ``RainmakerError/notFound``, because the server answers each of them the same way.
A conversation the account may not write to is reported as ``RainmakerError/readOnly``.

## Topics

### Listing Conversations

- ``Server/conversations()``
- ``Server/conversationAvatar(_:darkTheme:)``
- ``Conversation``
- ``ConversationType``
- ``ConversationAvatar``
- ``ChatMessage``

### Reading Messages

- ``Server/messages(ofConversation:limit:)``

### Sending

- ``Server/createConversation(with:)``
- ``Server/sendMessage(_:toConversation:)``
- ``Server/sendFile(_:toConversation:caption:)``
