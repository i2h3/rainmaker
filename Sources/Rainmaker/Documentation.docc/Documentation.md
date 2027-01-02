# ``Rainmaker``

A simple Swift library to interact with Nextcloud programmatically.

@Metadata {
    @PageColor(purple)
    @PageImage(purpose: icon, source: "Rainmaker", alt: "Logo of Rainmaker")
}

## Overview

Rainmaker intentionally sticks to the basics and does not attempt to cover all the Nextcloud features.
It is stateless and is built using first-party frameworks like Foundation.
For the simplest use cases, you might prefer this over [NextcloudKit](https://github.com/nextcloud/NextcloudKit).

Every feature which talks to a server is a method of ``Server``, which needs nothing but the address of the server and, for most features, the credentials of an account:

```swift
let server = Server(address: URL(string: "https://cloud.example.com")!, password: "app password", user: "alice")
let items: [Item] = try await server.enumerate(at: "/", recursively: false)
```

The articles below group those methods by the feature they belong to, together with the types they return.

## Installation

Add the package `https://github.com/i2h3/rainmaker` to the dependencies of your Xcode project or package manifest, and its product `Rainmaker` to your target.
The Swift Package Manager is the only supported way.

## Topics

### Essentials

- ``Server``
- <doc:CommandLineInterface>

### Features

- <doc:ManagingFiles>
- <doc:Authenticating>
- <doc:Users>
- <doc:DiscoveringServerFeatures>
- <doc:UnifiedSearch>
- <doc:ObservingChanges>
- <doc:ActivityStream>
- <doc:UserNotifications>
- <doc:WorkingWithNotes>
- <doc:WorkingWithTalk>
- <doc:WorkingWithAssistant>
- <doc:RunningAITasks>
- <doc:Collectives>

### Errors

An error specific to this library is a ``RainmakerError``, while those of the connection and of the local file system come as `URLError` and `CocoaError`. The documentation of each method says which errors it throws.

- ``RainmakerError``

### Extending Rainmaker

- <doc:CustomRequests>
