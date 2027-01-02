# Collectives

Retrieve the collectives of an account and the pages within one of them.

@Metadata {
    @PageColor(purple)
}

## Overview

The Collectives app is not part of a Nextcloud installation, and unlike every other app covered here, it advertises no capability.
To find out whether it is available, look for the entry with the identifier `collectives` in ``Server/navigation()``.
Pages are returned flat and in the server's order; their hierarchy is reconstructed from ``CollectivePage/parentId``.

## Topics

### Retrieving Collectives

- ``Server/collectives()``
- ``Server/pages(inCollective:)``
- ``Collective``
- ``CollectivePage``
- ``MembershipLevel``
