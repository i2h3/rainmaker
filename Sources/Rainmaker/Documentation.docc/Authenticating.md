# Authentication

Obtain an app password through the server's login flow and revoke it again once it is no longer needed.

## Overview

``Server/login()`` begins a login flow, which the user completes in a browser, and ``Server/awaitGrant(of:interval:deadline:)`` waits for its result.
A client which needs a loop of its own calls ``Server/poll(_:)``, which returns `nil` while the user has not completed the flow and throws only for real failures, so a client polling it can tell an unreachable server from a pending flow, while the deprecated ``Server/poll(_:token:)`` throws in both cases.
``Server/exchangeOneTimeToken()`` needs no browser, because the user scans a QR code of the web interface instead.

## Topics

### Logging In

- ``Server/login()``
- ``Server/awaitGrant(of:interval:deadline:)``
- ``Server/poll(_:)``
- ``Server/poll(_:token:)``
- ``Server/exchangeOneTimeToken()``
- ``LoginFlow``
- ``LoginResult``

### Logging Out

- ``Server/deleteAppPassword()``
