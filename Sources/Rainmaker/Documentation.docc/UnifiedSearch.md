# Unified Search

Search files, Talk messages, notes, calendar events and whatever else the apps of the server offer by a term.

@Metadata {
    @PageColor(purple)
}

## Overview

The search of the server is divided into providers, which its apps contribute: one for files, one for the messages of Talk, one for its conversations and so on.
``Server/searchProviders()`` lists them, and ``Server/search(_:in:limit:)`` searches one of them.

A ``SearchResult`` keeps the address it opens at in a browser, if its provider names a valid one. Many also carry details such as the path of a file, with which a client can open the result by itself.

To search everything, search every provider at the same time, and ignore those which fail rather than losing what the others found.
Leave out those whose ``SearchProvider/isExternal`` is `true` unless the user wants them, because they pass the term on to a service outside of the server.

## Topics

### Searching

- ``Server/searchProviders()``
- ``Server/search(_:in:limit:)``
- ``SearchProvider``
- ``SearchResult``
