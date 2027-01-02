# Activity Stream

Retrieve what the server recorded about an account: files being created, changed and shared, calendar events being scheduled, and whatever else an installed app contributes.

@Metadata {
    @PageColor(purple)
}

## Overview

Whether the activity app is installed is advertised through the ``Activity`` capability.

## Topics

### Retrieving Activities

- ``Server/activities(filter:since:limit:sort:previews:objectType:objectId:)``
- ``Server/activityFilters()``
- ``ActivityFilter``
- ``ActivitySort``

### Activities

- ``ActivityPage``
- ``ActivityItem``
- ``ActivityRichText``
- ``ActivityRichObject``
- ``ActivityPreview``
