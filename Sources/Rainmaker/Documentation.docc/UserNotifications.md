# Notifications

List what the server currently has queued for the authenticated user.

@Metadata {
    @PageColor(purple)
}

## Overview

These are what is worth retrieving again in response to ``ServerEvent/notifications``.
The server returns the 25 newest notifications at most, so there can be more of them than the returned array holds.
Whether the app providing them is installed at all is advertised through the ``Notifications`` capability.

## Topics

### Retrieving Notifications

- ``Server/notifications()``
- ``NotificationItem``
