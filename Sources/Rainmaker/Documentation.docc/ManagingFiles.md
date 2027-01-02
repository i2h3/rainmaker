# Files

Browse, download, upload and reorganize the files of an account over WebDAV, and restore them from its trash bin.

@Metadata {
    @PageColor(purple)
}

## Overview

``Server/download(_:to:force:)`` and ``Server/upload(_:to:force:chunkSize:)`` transfer a file or the content of a folder.
Unless they are forced, they overwrite and delete nothing.
A forced transfer of a folder deletes everything in the destination which the source does not contain, however new it is.
A file which is on both sides is overwritten when it changed, unless the one in the destination is newer.
A single file never takes the place of a folder.
When somebody else changes, deletes or adds a file on the server while its local counterpart is being uploaded, it stays as they left it, and the upload ends with ``RainmakerError/destinationChanged(_:)``, or without force with ``RainmakerError/fileAlreadyExists(_:)``.
Symbolic links stand for what they lead to, and a folder which holds names the local volume treats as the same, such as `Photo.jpg` and `photo.jpg`, is not downloaded.
The server refuses some names, and the ``FileNaming`` capability tells which before anything is sent.

A file larger than the chunk size is uploaded in chunks the server assembles, which keeps large uploads within the request limits of the server and any reverse proxy in front of it.
The ``ChunkedUpload`` capability advertises the limits a server suggests for that.
When an upload ends with a timeout, a lost connection, a cancellation or an unexpected status, the server may still finish it.
Only the size and the date of the uploaded file, as ``Server/info(_:)`` returns them, prove that it has arrived. The old ones, or no file at all, prove nothing, because the server updates them last.
Give the server as long as the upload itself allows it, which is up to 30 minutes, and then upload the file again.
When the date is newer than that of the uploaded file by then, and the size is another one, the server holds only the beginning of the file, or a version somebody else has saved meanwhile. If it is cut off, delete it with ``Server/delete(_:)`` before uploading the file again, because even a forced upload skips a newer file without an error.
The error does not name the file, so compare all files with those on the server after the upload of a folder.

Deleted items go to the trash bin of the account, from which ``Server/restore(_:)-(TrashItem)`` brings back a single one, while ``Server/emptyTrash()`` removes all of them for good.
Whether the server offers one is advertised through the ``Trashing`` capability. Without one, a deleted item is gone for good.

### Errors

The features of this article report a locked file and an exhausted quota as ``RainmakerError/unexpectedStatus(code:)`` with `423` and `507`, not as ``RainmakerError/locked`` and ``RainmakerError/insufficientStorage``.

## Topics

### Browsing

- ``Server/enumerate(at:recursively:)->AsyncThrowingStream<Item,Error>``
- ``Server/enumerate(at:recursively:)->[Item]``
- ``Server/info(_:)``

### Transferring

- ``Server/download(_:to:force:)``
- ``Server/upload(_:to:force:chunkSize:)``
- ``Server/defaultChunkSize``
- ``Server/minimumChunkSize``

### Reorganizing

- ``Server/createDirectory(_:)``
- ``Server/delete(_:)``
- ``Server/move(_:to:overwrite:)``

### Trash Bin

- ``Server/trash()``
- ``Server/restore(_:)-(String)``
- ``Server/restore(_:)-(TrashItem)``
- ``Server/emptyTrash()``

### Data Models

- ``Item``
- ``Lock``
- ``Permission``
- ``Quota``
- ``AvailableQuota``
- ``TrashItem``
