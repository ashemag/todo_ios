# todo_ios

A minimal daily goals app for iPhone, built with SwiftUI. Plan each day as a short checklist, start every morning with the same habits, and end it with a gratitude list.

![Goals on iPhone: a day's checklist, reordering, and the gratitude list](docs/preview.png)

## Features

- **Daily checklist:** a goal list for every day of the month, with a day strip showing each day's progress. Tap to check a goal off; completed goals fold into a collapsible group.
- **Details:** tap a goal to give it a few lines of notes. Lists show the first line under the title.
- **Missed:** swipe left to mark a goal missed. It leaves the day's list and progress and waits in a collapsed group at the top, where you can restore it.
- **Morning template:** the habits you do every day, added to each day automatically. Editing the template updates today and upcoming days; past days and completed goals keep their own copies.
- **Priorities:** high, medium or low, shown as small bars. Lists sort by priority until you reorder them.
- **Long-press to reorder:** drag goals within a day or in the template. Your order sticks until you tap "Sort by priority".
- **Move to another day:** swipe right to send a goal to tomorrow, or pick any day.
- **Categories:** colored tags you create and edit yourself.
- **Gratitude:** a short numbered list under each day.
- **Quick entry:** Return adds a goal or gratitude line and keeps the keyboard up for the next one; Return on an empty line, a drag down or the keyboard button puts it away.
- **Opens on today:** after midnight, or after you've been away for a while.

Everything is stored on your phone. There's no account, no server and no network access.

## Requirements

- Xcode 15 or later
- iOS 17 or later (iPhone)

## Run it

1. Clone the repo and open `Goals.xcodeproj`.
2. Select the **Goals** target. Under **Signing & Capabilities**, pick your team and change the bundle identifier from `com.example.goals` to your own.
3. Choose your iPhone or a simulator, then press Run.

## How it works

| File | What it does |
| --- | --- |
| `GoalsApp.swift` | App entry point. Comes back to today on a new day. |
| `GoalsStore.swift` | View model. Applies each change immediately, then saves it. |
| `LocalStore.swift` | On-device storage (`APIClient`) |
| `Models.swift` | Goals, the template, categories, gratitude, priority ordering and date helpers |
| `GoalsView.swift` | Day strip, checklist, completed group, swipe actions and reordering |
| `GratitudeViews.swift` | The gratitude section |
| `Sheets.swift`, `CategoryViews.swift` | Morning template, categories, the goal editor, the move-to-day picker, and the priority and tag menus |

`LocalStore.swift` keeps all data in a single JSON file in the app's Application Support folder, written with iOS file protection. Deleting the app deletes the data.

The app talks to it through a small REST-style interface: `get` and `send` with a path such as `/goals/?month=2026-12` or `/goals/template/`. To sync with your own server instead, replace `APIClient` with a network client that answers the same paths. `LocalStore.swift` documents the rules the app expects:
- each day gets the template once, from the first day of use
- template changes carry forward to today and upcoming days, except to goals already done or missed
- a goal is done or missed, never both; moving it to another day clears missed
- lists sort by priority until reordered by hand

## License

[MIT](LICENSE) © Ashe Magalhaes
