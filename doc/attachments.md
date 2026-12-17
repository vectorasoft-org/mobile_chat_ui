# Attachments: sender contract

This page is for any client that sends a message with attachments to the chat
engine: the web widget, another app class, a server-side worker. A message
carries its attachments in the `attachments` array. Each item is a JSON object.
Its `type` value decides how the mobile app draws it.

Send one of the six `type` values in the table below. Any other value renders
as a plain gray box with the `fallback` text of the item, or
`[Unsupported Attachment]` when the item has none. The user then sees that a
message has something, but not what.

## Types

| `type`           | The receiver shows                               | Tap                                | Long press             |
|------------------|--------------------------------------------------|------------------------------------|------------------------|
| `image`          | The image                                        | Full-screen viewer with pinch zoom | Download, Delete       |
| `video`          | Thumbnail with a play button                     | Video player                       | Play, Download, Delete |
| `voiceRecording` | Audio player with play, pause and seek           | Play or pause                      | Download, Delete       |
| `audio`          | Card with an audio icon, name and size           | Download, then open                | Download, Delete       |
| `file`           | Row with an icon or a small image, name and size | Download, then open                | Download, Delete       |
| `location`       | Static map preview, title and coordinates        | Open in the maps app               | Open in maps, Delete   |

## Rules for every type

1. Set `type` to one of the six values above.
2. Give the attachment a name in `title`. See [File name](#file-name) for the
   other accepted keys.
3. Give a URL that the receiver can fetch. See [URLs](#urls).
4. Set `mime_type` to the real media type, for example `application/pdf` or
   `audio/webm`. The receiver uses it to pick the icon, the image preview and
   the extension of the saved file. A missing `mime_type` is treated as
   `application/octet-stream`.
5. Put the caption in the message `text` field, not in the attachment. The
   receiver draws `text` under the attachment. A voice recording usually has
   no `text`.

## File name

The receiver takes the name from the first of these keys that holds a
non-empty string:

1. `title`
2. `name`
3. `fallback`

When none of the three is present, the receiver uses a generic name for the
type. The URL is never used for the name: on this engine its last segment is an
id, not a file name.

The web client sends a voice note with `name` and no `title`, for example
`{name: voice.webm, type: audio, mime_type: audio/webm;codecs=opus}`.

| `type`               | Generic name    |
|----------------------|-----------------|
| `audio`              | `audio.ogg`     |
| `video`              | `video.mp4`     |
| `image`              | `image`         |
| `voiceRecording`     | `Voice message` |
| `file`, and the rest | `File`          |

## URLs

An attachment URL is stored on the message as the sender writes it. Three
forms work:

- A URL with a `/resource/` segment. The receiver keeps the part after
  `/resource/` and fetches it through its own member-gated
  `/chat/resource/{path}` route, so a URL minted by another app class still
  loads.
- A `data:` URI. The receiver draws the bytes without a request. Keep this
  small: it lives in the message body.
- Any other URL that the receiver can reach. The receiver fetches it as it is.

When the URL matches neither the first nor the third form, send the storage
path in `object.full_path` as well:

```json
{
  "type": "image",
  "image_url": "https://chat.example.com/server/static/abc?signature=s",
  "object": {"full_path": "77/room-1/photo.jpg"},
  "title": "photo.jpg"
}
```

The receiver replaces the URL with `{base}/chat/resource/77/room-1/photo.jpg`.
The `object` block is read for the primary URL key of the type only:
`image_url` for `image`, `thumb_url` for `location`, and `asset_url` for the
other types. A video thumbnail is a different object from the video, so the
receiver does not use the video's `full_path` for `thumb_url`.

The receiver sends its normal authentication headers with every fetch.

## image

| Key                                 | Required | Use                                                      |
|-------------------------------------|----------|----------------------------------------------------------|
| `image_url`                         | yes      | URL of the image. The receiver also accepts `url`        |
| `title`, `name`, `fallback`         | name     | File name                                                |
| `original_width`, `original_height` | no       | Kept for reference. The receiver scales the image itself |

```json
{
  "type": "image",
  "image_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/photo.jpg",
  "title": "photo.jpg"
}
```

An image that fails to load shows a placeholder icon in the bubble. A tap opens
the viewer, which shows the image with pinch zoom and a download button.

## video

| Key             | Required | Use                                                                                   |
|-----------------|----------|---------------------------------------------------------------------------------------|
| `asset_url`     | yes      | URL of the video file                                                                 |
| `thumb_url`     | no       | Thumbnail URL, or a `data:` URI. Send one: without it the bubble has no frame to show |
| `title`, `name` | name     | File name                                                                             |
| `mime_type`     | yes      | For example `video/mp4`                                                               |
| `file_size`     | no       | Size in bytes                                                                         |

```json
{
  "type": "video",
  "asset_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/clip.mp4",
  "thumb_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/clip_thumb.jpg",
  "title": "clip.mp4",
  "mime_type": "video/mp4",
  "file_size": 2140031
}
```

The upload response of `POST /chat/resource` carries `thumb_url` when the host
makes a thumbnail. Use it for `thumb_url`.

When both `asset_url` and `thumb_url` are absent, the receiver shows
`Video (invalid)`. When only `thumb_url` is absent, the bubble shows the play
button with no frame, and the tap still opens the player.

## voiceRecording

| Key               | Required | Use                                                      |
|-------------------|----------|----------------------------------------------------------|
| `asset_url`       | yes      | URL of the recording                                     |
| `duration`        | yes      | Duration in seconds                                      |
| `duration_millis` | no       | Duration in milliseconds. Takes priority over `duration` |
| `mime_type`       | yes      | For example `audio/ogg` or `audio/webm;codecs=opus`      |
| `title`, `name`   | name     | Title of the long-press menu                             |

```json
{
  "type": "voiceRecording",
  "asset_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/voice.ogg",
  "duration": 7,
  "duration_millis": 7120,
  "mime_type": "audio/ogg",
  "name": "voice.ogg"
}
```

The receiver also reads `duration` and `duration_millis` inside a `custom`
object, which is where the engine puts them on some responses.

A voice message with no `asset_url` or no duration shows `[Malformed Attachment]`.

Send `voiceRecording` for a recording that plays inline in the bubble. Send
`audio` for an audio file that the user downloads and opens.

## audio

| Key             | Required | Use                                                  |
|-----------------|----------|------------------------------------------------------|
| `asset_url`     | yes      | URL of the audio file                                |
| `mime_type`     | yes      | For example `audio/mpeg` or `audio/webm;codecs=opus` |
| `title`, `name` | name     | File name. Without it the receiver shows `audio.ogg` |
| `file_size`     | no       | Size in bytes, shown under the name                  |

```json
{
  "type": "audio",
  "asset_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/note.webm",
  "name": "note.webm",
  "mime_type": "audio/webm;codecs=opus",
  "file_size": 84211
}
```

A message with no `asset_url`, or with an empty one, shows
`Audio file (invalid)`.

## file

| Key             | Required | Use                                             |
|-----------------|----------|-------------------------------------------------|
| `asset_url`     | yes      | URL of the file                                 |
| `mime_type`     | yes      | Picks the icon or the image preview             |
| `title`, `name` | name     | File name. Without it the receiver shows `File` |
| `file_size`     | no       | Size in bytes, shown under the name             |

```json
{
  "type": "file",
  "asset_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/invoice.pdf",
  "title": "invoice.pdf",
  "mime_type": "application/pdf",
  "file_size": 12800
}
```

A `file` attachment with an image `mime_type` shows a small thumbnail of the
file instead of an icon. Any other `mime_type` shows an icon for its kind, and
an unknown kind shows a generic file icon.

For an image, send `type: image` instead. Then the user gets the viewer and a
full-size preview.

## location

| Key         | Required | Use                                         |
|-------------|----------|---------------------------------------------|
| `latitude`  | yes      | Latitude in degrees                         |
| `longitude` | yes      | Longitude in degrees                        |
| `title`     | no       | Label under the map. Defaults to `Location` |
| `thumb_url` | no       | Map thumbnail URL                           |

```json
{
  "type": "location",
  "latitude": 11.5564,
  "longitude": 104.9282,
  "title": "Phnom Penh",
  "thumb_url": "https://dms.example.com/api/merchant/v2/chat/resource/77/room-1/map.png"
}
```

The receiver draws the thumbnail at a 16:9 ratio. When `thumb_url` is empty,
it asks the host for the thumbnail:

```
GET {baseUrl}/chat/location/get-thumbnail?lat={lat}&lon={lon}
```

The host returns a PNG for those coordinates. Without this route, the receiver
shows a placeholder with the text `Map preview unavailable`. A message with no
`latitude` or no `longitude` shows `Location (invalid)`.

A location has no file. Its menu has Open in maps and Delete only.

## Several attachments in one message

The `attachments` array can hold more than one item. The receiver picks the
layout from the list:

| The array holds                      | The receiver shows                                         |
|--------------------------------------|------------------------------------------------------------|
| One item                             | The attachment in the bubble, with `message.text` under it |
| Two or more `image` or `video` items | A two-column grid, with `message.text` under the grid      |
| Two or more `file` items             | One row for each file, with `message.text` under the list  |
| Any other mix                        | The two-column grid                                        |

Send all the media of one message as `image` and `video` items and the grid
works. A mix of a video and a PDF lands in the grid, and the PDF cell shows its
icon.

## Where the item appears in the Media and Files panel

The room has a shared panel with a Media tab and a Files tab. The receiver sorts
each attachment from the `type` and `mime_type` values, in this order:

1. The item goes to Media when `type` is `video` or `image`, or when
   `mime_type` starts with `video/` or `image/`.
2. The item goes to Files when it is not in Media and has `asset_url` or
   `image_url`.

A voice note or an audio file goes to Files, with a microphone icon. Set
`mime_type` so the Files tab shows the right icon for the kind: PDF, a
spreadsheet, or a generic file.

## The saved file

The user can download any attachment, from the long-press menu or by tapping
it. The receiver names the saved file as follows:

- `image`, `video`, `audio` and `voiceRecording` get a generated name:
  `<prefix>_<timestamp>.<extension>`, where the prefix is `image`, `video` or
  `audio`. A `voiceRecording` uses the prefix `audio`.
- `file` keeps the attachment name from [File name](#file-name).

The extension comes from `mime_type`. The parameters of the type are dropped,
so `audio/webm;codecs=opus` is saved as `.webm`. When the type gives no
extension, the receiver uses `jpg` for `image`, `mp4` for `video`, `ogg` for
`audio` and `voiceRecording`, and `bin` for anything else.

A `mime_type` of `application/octet-stream` tells the receiver nothing. Send the
real type so the saved file opens in the right app.

## Checklist

Before your client sends a message with attachments, make sure that:

1. Every item has a `type` from the table at the top of this page.
2. Every item has a name in `title`, `name` or `fallback`.
3. Every item has the URL key for its type: `image_url` for `image`,
   `asset_url` for `video`, `voiceRecording`, `audio` and `file`, and
   `thumb_url` for `location`.
4. Every item has the real `mime_type`.
5. A `video` has a `thumb_url`, and a `voiceRecording` has a duration.
6. A URL that the receiver cannot reach carries `object.full_path` or a
   `/resource/` segment.
