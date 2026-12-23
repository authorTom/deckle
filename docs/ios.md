# iPhone and iPad app

[← Back to the README](../README.md)

A native app for a [server library](features.md#where-notes-are-stored). It keeps
a copy of your library on the device, so you can read, write and plan with no
connection, and it syncs when there is one.

## Installing it

The app isn't in the App Store. You build it from this repository with a Mac:

1. Install [Xcode](https://developer.apple.com/xcode/) 16 or later.
2. Open `ios/Deckle.xcodeproj`.
3. Select the **Deckle** target, then **Signing & Capabilities**. Choose your
   team, and change the bundle identifier to one of your own, such as
   `com.example.deckle`.
4. Plug in your iPhone or iPad, choose it at the top of the window and press Run.

It needs iOS 17 or later. With a free Apple account the app stops opening after
seven days until you run it from Xcode again. Your notes stay where they are. A
paid developer account makes that a year, and lets you share it through TestFlight.

## Connecting

Enter the address you open Deckle at and the library password. The app uses
the password, not an API token, so your own edits aren't recorded as an agent's.
The password is kept in the device's Keychain.

- **On your home network**, an address such as `http://192.168.1.20:8080` works.
  iOS asks once whether Deckle may look for devices on your network. Say yes.
- **Away from home**, use a VPN such as Tailscale, or put Deckle behind HTTPS.
  See [Security](security.md).

If a proxy asks for its own sign-in before Deckle's, the app can't get past it.
Let `/api/` through, or use a VPN.

The app works with any 4.x server. Update the server too when you can: it then
refuses a save that would overwrite something newer, even when two devices save
in the same instant, and it tells other open copies about changes as they happen.

## What it does

Everything in [Features](features.md) that applies to a phone: notes with a
Markdown editor, today's note, wikilinks and backlinks, properties, version
history, files of any type, folders, projects, briefs, activity and review,
tasks, bookmarks, search, the recycle bin, imports (ZIPs included), export as
Markdown, PDF or ZIP, and the same themes.

It also has a few things of its own: *Add a task* and *Open today's note* for Siri
and Shortcuts, the system share sheet, and an optional notification when a brief
needs an answer or a review.

Some things differ from the web app:

- The editor shows Markdown marks in grey instead of hiding them. Tap **Done** to
  see the finished page.
- Version history and *Compare* need a connection.
- Notifications come from a background check that iOS schedules, so they can be
  some time behind.

## Working offline

Every note is kept on the device, along with files up to 20 MB each (you can
change that in Settings). Bigger ones are fetched when you open them.

Anything you do offline is saved on the device straight away and sent later:
within a couple of seconds when connected, otherwise when you're back. The Notes
screen says when you're offline and how many changes are waiting.

### If the same thing changed in two places

| What changed | What happens |
| --- | --- |
| Different parts of a note | Both changes are kept, in one note |
| The same lines of a note | The server's version stays, and yours is saved beside it with "(from this device)" in its name |
| Tasks and bookmarks | Combined item by item, and field by field |
| A note edited here, deleted elsewhere | Your edit is kept |
| A brief an agent has moved on | Your decision is applied only if it still makes sense |

The app tells you when it had to keep two versions. Nothing is thrown away
without a copy.

Signing out removes the copy on the device. If changes are still waiting to be
sent, it warns you first.

## How it is built

`ios/DeckleKit` is the library and its sync, with no user interface. Its tests
run against a real Deckle server, on a Mac or on Linux:

```bash
ios/scripts/test-kit.sh
```

`ios/Deckle` is the SwiftUI app. Its tests drive it in a simulator, including
taking the server away and bringing it back:

```bash
ios/scripts/test-app.sh          # or: ios/scripts/test-app.sh iPad
```

There are no third-party packages.

A sync goes in this order: folder and file moves made on the device, then notes
and files that changed, then tasks, bookmarks and reviews, and last a pull of
whatever is new on the server. Each step can be repeated safely, so a connection
that drops halfway does no harm.
