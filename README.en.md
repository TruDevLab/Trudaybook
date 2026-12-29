# Trudaybook

[Русский](README.md) · **English** · [简体中文](README.zh.md)

A macOS workspace for mail, calendar, reminders, notes and phone in one window.
The Today home screen brings together your next actions.

![Today action queue](docs/day-en.png)

**Everything stays on your Mac.** Mail comes straight from your mail
servers, passwords live in the macOS Keychain, AI runs on this same Mac,
and the app has no server of its own. What goes where —
[in a separate section](#what-leaves-your-mac).

---

## Contents

- [Home](#home) · [Mail](#mail) · [Calendar](#calendar) · [Notes](#notes) ·
  [Phone](#phone)
- [Assistant on this Mac](#assistant-on-this-mac) · [More](#more) ·
  [Keyboard shortcuts](#keyboard-shortcuts)
- [What leaves your Mac](#what-leaves-your-mac)
- [Install](#install) · [Requirements](#requirements) ·
  [Limitations](#limitations) · [Development](#development)

---

## Home

On the left is the section bar: Home, Mail, Calendar, Notes and Phone
(⌃⌘1–⌃⌘5). Below it is “Now”: the date, the weather, the next meeting
with a join button and missed calls; at the bottom — connection status (mail
and phone: “online”, “error” or “away” under the icon), the assistant and
settings.

The Today home screen brings together actions that need your attention. It
shows the next meeting, overdue and today's reminders, emails you added or
that have returned from snooze, invitations awaiting a response, and missed
calls without a later answered conversation. Open an item, complete a
reminder or call back directly from the queue. Pin an email to add it to
a Today action list. Saved filters are available under Filters in Mail.
The switch at the top opens the classic timeline. In a narrow window, the
queue and the selected item take turns using the workspace.

On your first day, Today offers to set up mail and a SIP phone. You’ll only
see options you haven’t configured yet. Click × to dismiss the suggestion.
Starting the next day, Today shows at most one tip a day. You can turn
tips off in Settings → General → Home screen.

The universal **+** at the top right creates an email, meeting, reminder,
call or note. Click the adjacent arrow or hover to choose.

---

## Mail

![The Mail section: folder tree, list, email](docs/mail-en.png)

- iCloud, Gmail, Yandex, Mail.ru and any IMAP/SMTP server; corporate
  Exchange directly over EWS. Several mailboxes at once.
- Folder tree with automatic server updates and adjustable column widths.
- Conversation previews, Find Related for the complete thread including sent replies,
  and configurable read marking. Unread messages and threads containing unread
  mail are highlighted.
- In the regular mail list, click a thread to expand it and see your recent replies.
  Open any reply separately. Archiving incoming messages leaves your replies
  in Sent.
- Use the buttons above the list to archive, move or delete one or more
  messages. To move messages to a folder, select them from a single mailbox.
- At the top of **Mail**, choose **Mail** or **Chats** next to **Filters**.
  The app remembers your choice. You can also change it in **Settings → Mail → Mail view**.
  Choose **By thread** or **By person** above the chat list. By person groups
  emails from the same address and your replies across subjects within each mailbox.
  Incoming messages appear on the left and your replies on the right. Click the
  number next to a message’s time to see its To and Cc recipients.
  Click the reply arrow on a message. The subject, author and preview appear
  above the input field. Click the preview to jump back or **Full thread** to
  see replies from other participants. In **By thread**, ⌘E, an archive swipe
  and the archive button select the entire thread, including sent mail. Review
  the list before confirming. In **By person**, choose **Archive thread…** on
  a message and include sent mail if needed.
  The top right of each message shows its folder. Right-click a message and
  choose **Archive** or **Move to…**. The message stays in the chat.
  You have 10 seconds to undo the move.
  Embedded images appear automatically. Click the photo icon in the header to
  choose **Load remote images in this chat** or enable loading from a message.
  Permission lasts while this chat is open. Loading images may tell the sender
  you opened their email. Detected signatures and promotional banners at the end
  of messages are collapsed by default. Click **…** below a message to reveal them.
  Use the photo menu or Mail settings to choose **Hide**, **Text only** or
  **Show all** for all chats.
  Click the name below the reply field to add, move, or remove recipients.
  Long lists scroll. **Send** and ⌘↩ use everyone in To. **Send to All**
  also includes Cc. Return adds a line and **+** attaches files.
  Click **Aa** next to **+** to show the formatting toolbar. Click it again
  or press Esc to hide the toolbar and keep the formatting.
  The document icon shows the full email with formatting and recipients.
- Search by subject and people, and on the server — by message text.
- To and Cc each show up to three names on one line. Click “N more” to see
  all recipients.
- Replies with formatting, attachments and a signature; drafts save themselves.
  If the mail server is unavailable, the latest changes can be recovered from
  an encrypted local copy using the drafts menu in the Mail header.
  The formatting toolbar shows font and size, text styles, headings, paragraphs,
  lists, colors, links and tables; in a narrow editor, More reveals additional
  controls. Sending a message without a subject requires confirmation.
  Attachments are large tiles above the text; paste a screenshot with ⌘V
  right into the message.
- An email from the archive or another folder can be moved to the Inbox.
- “Out of office” auto-reply (Exchange): on or scheduled, separate text for
  colleagues and external senders; block your calendar for the same period.
- Priorities, swipes on a row, several emails at once, undo for archive and
  delete (⌘Z).

![A chat with a reply to a selected email and two attachments](docs/chats-en.png)

---

## Calendar

![The Calendar section: a month with meetings](docs/calendar-en.png)

- Year, month, week and day; week numbers; which calendars to show and their
  colors — in the panel on the right. Week and day open showing 8 hours
  (changeable in Settings); weather by the hour in the day view and by the
  day in the week and month.
- macOS calendars (iCloud, Google, Exchange via Internet Accounts) and
  Exchange directly; macOS reminders on the timeline.
- A new meeting — ＋, or drag ＋ onto the day and hour you want. An editor
  with recurrence, attendees and their availability.
- Create a Yandex Telemost meeting link in the meeting editor. Choose a
  waiting room mode and sign in to your Yandex account in the browser on
  first use. The link is inserted into the Location field.
- Respond to an invitation right in the meeting: accept, tentative, decline,
  propose another time. Forward someone else's meeting to a colleague (⇧⌘F).
- An email dragged onto the meetings column becomes a reminder at that time.
- Join an online meeting with one button (Zoom, Teams, Telemost); ⌃⌥⌘J —
  from any app.

---

## Notes

![The Notes section](docs/notes-en.png)

- Daily and freeform Markdown notes in configurable folders.
- Expandable folder tree, vault-wide search, tags and automatic filenames.
- Separate templates and optional note titles generated by local AI.
- Visual editing of tables, nested lists, tasks, code, images and links, with a Markdown source toggle.
- The first line of a new blank note is a heading. Press Enter to continue
  with normal body text.
- Start a line with a hyphen and a space in either editor. Return adds
  the next item. Press it on an empty item to finish. In the visual editor,
  Tab and Shift-Tab change the list level.
- For the daily agenda, the model picks priority tasks and emails. Titles
  and deadlines come from the original entries.

---

## Phone

![The Phone section](docs/phone-en.png)

Calls through your company's PBX (SIP) right in Trudaybook — turn it on in
Settings → Phone. The call log, the dialer, saved and favorite numbers; the
microphone and speaker can be changed even mid-call. In a narrow window
the keypad opens with the button next to the number. An incoming call shows
a small window above all others. The phone attempts to recover audio input
and output automatically if audio stops. With TLS the call is encrypted.

---

## Assistant on this Mac

**Settings → AI** defaults to the **built-in engine**. It processes text locally
with Metal. For Macs with at least 8 GB of memory, we recommend
**[Qwen3.5 4B](https://huggingface.co/unsloth/Qwen3.5-4B-GGUF)** (2.74 GB).
Trudaybook checks that at least 3 GB of disk space will remain after the download.

Click “Download” to get the model from Hugging Face. If Trudaybook finds
the same file in its cache or in Ollama, click “Install from Disk” or
“Import from Ollama”. Ollama can stay closed. After installation, click
“Test with Sample Email”.

**Your own model.** Click “Choose GGUF File…” and select a single text chat
model file from a trusted source. Compatible Qwen, Llama 3 and Gemma variants
are supported. Trudaybook checks the file and makes an independent copy. You
can switch between installed models and delete copies without touching the
originals. In [Ollama](https://ollama.com) mode, you can select a local model
you installed yourself, including one that supports images. Your choices are
saved. Check important details against the original email.

- **Chat** knows your meetings, emails, reminders and notes; tiles with ready
  requests (“My day”, “Awaiting reply”, “Summarize email”), questions by voice.
  A reminder, meeting or email is only **offered as a card** — you create
  and send it. ⌥⌘A — in any section.
- Ask **“What meetings do I have tomorrow?”** to see scheduling conflicts
  and links to the meetings in your calendar.
- **Tasks from email** use the request as the basis for the title. Review each reminder before
  saving it. “Tomorrow” is relative to the date of the email. Choose Edit…
  to adjust the title, due date and list.
- Ask **“Find emails about API”** to see up to ten of the latest matches
  in downloaded mail.
- **Email summary**, labels “Important”, “Conversation”, “Notifications”,
  “Newsletters”.
- **Typing suggestions** are off by default. In **Settings → AI**, turn on
  “Suggest text as I type an email”. When you pause at the end of a line,
  the local model may suggest a continuation based on the subject and draft.
  For replies, it also uses excerpts from the current thread already on
  this Mac. Press Tab to accept one word at a time, Esc to dismiss the
  suggestion, or ⌘Z to undo the last word you accepted.
- **Writing help** is available in the email editor and conversation view.
  Use “Write from notes” to turn an outline into an email. You can fix errors,
  simplify, shorten, organize or change the tone. With no selection, changes
  apply to the message above the signature. ⌘Z restores the original.
  Ask for a subject when the subject line is empty. Review bracketed prompts
  in reply templates and fill in your decisions before sending.
- **Check email** with the Check button above the message. In Chats,
  choose AI → Check email or click the checklist icon when AI is off.
  Even without a model, the editor flags missing attachments, links, blank
  subjects and unfilled placeholders. Select a long sentence or small print
  directly from a suggestion.
- **Check a reply** to see which questions and requests you may have missed.
  The local model checks up to six items from the latest message against
  your draft. Click the answer count to see the matches. Review the rest
  manually. If there are no questions, the model checks whether your reply
  is on topic. If you see a deadline warning in a short reply, click Compare
  to see both phrases. If an edit is available, review it and click Apply.
  Press ⌘Z to undo it. After editing, click Check again.

---

### Local MCP for Orca, Codex and Claude

In **Settings → MCP**, enable access to one mailbox's Inbox and optionally the calendar. Copy the command for Codex or Claude Code, or the JSON configuration for Orca and Claude Desktop. Keep Trudaybook open on this Mac.

Search and read messages, prepare replies, archive messages, view events and prepare meetings. Actions require confirmation in Trudaybook; the user sends emails and saves meetings. Passwords stay in Keychain. An external client may pass retrieved data to its cloud model; choose the client accordingly.

---

## More

**Find or Create (⌘O).** Type “Buy bread tomorrow” to see matching meetings,
reminders, emails and notes above four creation actions. Use the arrow keys
and Return to open a result. Tab switches between results and actions.
⌘1, ⌘2 and ⌘3 let you review a reminder, meeting or email. ⌘4 creates a note
with the original text. Press Esc to close. Type “tomorrow” to jump to that
day or leave the field empty to switch sections. Search runs on your Mac
using local data, including cached email and previously loaded Exchange
calendar dates. Narrow the search with the filters below the field.

**Create from Selection.** Select text such as “Review the budget tomorrow
from 2:30 PM to 3:15 PM” and choose **Services → Create in Trudaybook…**
in the app's menu. In the panel, press ⌘1 for a reminder, ⌘2 for a meeting,
⌘3 for an email or ⌘4 for a note. You can edit the note's file name and full text.
You send email and invitations from the editor. “Rewrite with AI” offers
wording from the selected local model.

In Trudaybook, use the Create menu or right-click selected text in a message
or note. **⌃⇧N** (Control + Shift + N) opens the panel while Trudaybook is running.
In **Settings → Text Capture**, choose **⌥Space**, record your own shortcut
or turn off the shortcut in other apps. Click “Select Example” and press the
shortcut to try it. Esc closes the panel without saving.
To capture selections from other apps, turn on “Get selected text when I press
the shortcut” and click “Open System Settings…”. On macOS 27.3, use + to add
Trudaybook under [System & App Protection Override](https://support.apple.com/en-us/149699)
and select only the apps you want to capture from. On earlier versions,
enable Trudaybook under Accessibility. Services work without this permission.
If the app can't share the selection,
paste it into the panel and press ⌘↩. In a chat, try the shortcut with the
pointer over the selected text.

- **Menu bar** — the month, today's meetings and “Join”.
- **Widgets** “Today” and “Inbox” (unread) on the desktop.
- **Notifications** for email and meetings have distinct sounds in Trudaybook
  pop-ups. Snooze a meeting alert or show it full screen when the meeting starts.
  You can reply to email from a macOS notification.
- **Look** — Liquid Glass on macOS 26, light and dark, backgrounds and the
  “Sky” theme that follows the time of day and the weather. Russian, English
  and Chinese.
- The **tutorial** covers ⌘O search, text capture, chats and the note editor
  using sample data. Replay it in **Settings → General**, the profile menu or Help.
- In **Settings**, press ⌘F, type a setting and press ↩ to open it.
  Find folders and templates under Notes.
- **Together with [Trunook](https://github.com/TruDevLab/Trunook)** (optional) —
  emails and calls as banners in the MacBook notch, a shared day note, weather.

---

## Keyboard shortcuts

| Keys | What it does |
|---|---|
| ⌃⌘1 … ⌃⌘5 | Home, Mail, Calendar, Notes, Phone |
| ⌃⌘N | Choose what to create |
| ⌘N / ⇧⌘N / ⌥⌘N | New email / meeting / reminder |
| ⌘J / ⇧⌘J | Open the daily note in a window / create a standalone note |
| ⌃⇧N | Create from selection (customize in Text Capture settings) |
| ⌘O / ⌥⌘O | Find or create / open message in a separate window |
| ⌘E / ⇧⌘U | Archive / mark selected messages as read or unread |
| ⌘R / ⇧⌘R / ⇧⌘F | Reply / reply all / forward |
| ⌘↩ | Send an email or a question to the assistant, depending on focus |
| ⌘S | Snooze or reschedule |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘F / ⌥⌘F | Search a document, Settings, Shortcuts or a list / go straight to the message or note list search |
| ⌘B / ⌘I | Bold / italic in an email or note |
| ⇧⌘7 / ⇧⌘8 / ⇧⌘9 | Start a numbered list / bulleted list / checklist in Notes |
| ⌘T / ⌘[ / ⌘] | Today / previous / next period in Calendar or day in daily notes |
| ⌥⌘1 … ⌥⌘4 | Day, week, month, year in Calendar |
| ⌥⌘A / ⌥⌘L / ⌥⌘P | Assistant / day calendar / phone |
| ⌃⌥⌘J | Join a meeting (from any app) |
| ⌘/ | Find a shortcut by action or key combination, such as `cmd+shift+u` |

---

## What leaves your Mac

- **Your mail servers** — only the ones you add: IMAP and SMTP (ports 993,
  465/587) or Exchange EWS (HTTPS).
- **Update check** — once a day, a request to `api.github.com` for the latest
  version, with the app's name and version in the header; a new version is
  downloaded from GitHub. Turn it off in Settings → Updates. The app connects
  nowhere else on its own: no analytics, no server of its own.
- **Remote images** are blocked by default. Click **Load** above an email to
  allow them for that email. In Chats, permission covers the entire conversation
  while it stays open. Loading images may tell the sender you opened their email.
  JavaScript in emails is always off.
- **Passwords** — in the macOS Keychain, never written to the log. The mail
  cache on disk is encrypted with a key kept in the Keychain.
- **Weather** comes from Trunook, if installed. Without it — only if you turn it
  on in Settings → Calendars → Weather: then the forecast is requested from
  Open-Meteo with coordinates rounded to about 10 km, or by city name.
- **AI** runs on this Mac. The built-in service has no network access.
  Ollama mode uses `127.0.0.1` and excludes cloud models.
  Ollama and models download only when you request them.
- **A response to an invitation** — to Exchange as a command to your own
  server; for a macOS calendar — as an email to the organizer from your mailbox.
- **Telemost** — sign in with Yandex ID and create links through the Yandex
  API when requested. The waiting room mode is sent to Yandex; the token
  is stored in Keychain. Meeting titles, descriptions and attendees stay
  in your calendar.
- The **SIP phone** connects only to the PBX you entered; audio goes directly
  to the other party or through the PBX. Without TLS, numbers and the call travel
  unencrypted — choose TLS for calls over the internet. The password is in
  Keychain; numbers and the call log stay on this Mac.
- Trudaybook talks to Trunook only through files in `~/Library/Application Support`
  on the same Mac; Trunook sees an incoming call through Accessibility, by the
  call window.

---

## Install

> **The app is signed with a self-made certificate:** the project has no paid
> Apple developer account. On someone else's Mac, Gatekeeper won't let it
> through by default. The reliable way is to build from source — a build
> signed with your own certificate raises no questions. If you install from
> the disk image, remove the quarantine afterwards with the command below.

**From source**

```bash
git clone https://github.com/TruDevLab/Trudaybook.git
cd Trudaybook
make cert      # your own signing certificate, once
make install   # build and put into Applications
```

**From the disk image** — download `Trudaybook-<version>.dmg` from the release
page, drag Trudaybook to Applications and remove the quarantine:

```bash
sudo xattr -r -c /Applications/Trudaybook.app
```

The image carries the same instructions in “Как установить.txt”. To check
the signature: `codesign --verify --deep --strict /Applications/Trudaybook.app`.

**Updates** arrive by themselves: once a day Trudaybook asks GitHub, downloads
a new version in the background and checks its signature — only a build
signed with the same certificate is installed. An “Update to …” button
appears in the window: click it and the app restarts as the new version,
with calendar and password access still granted. A build you signed with
your own certificate can't update this way — use `git pull` and `make install`.

With no mailbox connected, Trudaybook opens with sample emails and meetings,
so you can see how it works. Add mail in Settings → Mail.

---

## Requirements

- macOS 15 or later; Liquid Glass on macOS 26.
- The disk image is built for Apple silicon Macs. On an Intel Mac, build from
  source — the build targets your processor.
- To build: Command Line Tools with Swift 6 (`xcode-select --install`).
  Xcode isn't needed.
- For iCloud, Gmail, Yandex and Mail.ru — an app password, not your main
  account password.

## Limitations

- Not notarized — see the note above.
- Gmail and Microsoft 365 with OAuth sign-in aren't supported: only an app
  password (Gmail) or your own Exchange server with EWS.
- Someone else's meeting can't be moved — only the organizer can.
- A response to a meeting from a macOS calendar (iCloud, Google) goes to
  the organizer by email from your mailbox: EventKit can't respond itself,
  and only the server updates the status in your calendar. A directly
  connected Exchange calendar responds with its own command.

## Development

Architecture, build, tests and translation — see [DEVELOPMENT.md](DEVELOPMENT.md)
(in Russian).

Found a bug? [Open an issue](../../issues/new/choose) and attach
`~/Library/Logs/Trudaybook.log` with the addresses removed.

License — [MIT](LICENSE).
