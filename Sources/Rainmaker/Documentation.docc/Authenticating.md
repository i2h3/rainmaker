# Authentication

Obtain an app password through the server's login flow and revoke it again once it is no longer needed.

@Metadata {
    @PageColor(purple)
}

## Overview

``Server/login()`` begins a login flow, which the user completes in a browser, and ``Server/awaitGrant(of:interval:deadline:)`` waits for its result.
A client which needs a loop of its own calls ``Server/poll(_:)``, which returns `nil` while the user has not completed the flow and throws only for real failures, so a client polling it can tell an unreachable server from a pending flow.
``Server/exchangeOneTimeToken()`` needs no browser, because the user scans a QR code of the web interface instead.

Methods which need credentials report a refused app password as ``RainmakerError/unexpectedStatus(code:)`` with `401`.
The server then either does not know it anymore or wants the client to delete everything it stored for the account, for example because the user lost the device.
``Server/isWipeRequested()`` tells the two apart.

## Topics

### Logging In

- ``Server/login()``
- ``Server/awaitGrant(of:interval:deadline:)``
- ``Server/poll(_:)``
- ``Server/exchangeOneTimeToken()``
- ``LoginFlow``
- ``LoginResult``

### Logging Out

- ``Server/deleteAppPassword()``

### Wiping a Device

- ``Server/isWipeRequested()``
- ``Server/confirmWipe()``
