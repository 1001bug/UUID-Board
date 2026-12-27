# UUID-Board

🔗 **Live demo:** [https://1001bug.github.io/UUID-Board/](https://1001bug.github.io/UUID-Board/)


 
A very simple web group chat. No accounts, no passwords: **the link is the key**.
 
It works in very basic browsers, including the Amazon Kindle browser and browsers with JavaScript turned off. Modern browsers (ES6+) get extra features.

 
## ⚠️ Privacy: read this first
 
- Messages are stored on the server **in plain text**. There is no end-to-end encryption.
- **Anyone who has the signed link or the chat words can read and write in the chat.**
- Do not use UUID-Board for anything sensitive.
 
 
## Tech
 
- **Back end:** Perl 5.36 with [Mojolicious](https://mojolicious.org/)
- **Database:** SQLite 3.39
- **Front end:** vanilla JavaScript and vanilla CSS, no build step
- **Process model:** a single-threaded server process. No Redis, PostgreSQL or external pub/sub.
- **Reverse proxy:** Nginx + SystemD locked down Hypnotoad

## Features short
- Basic features without JavaScript (post text and reaction)
- Extra features with modern ES6+ browsers (image, audio, reply-to, less whole page reloads)
- Live interaction if Server Side Events (SSE) connections established
- Text message (limited length, def. 160 chars)
- Support some formatting (bold, underscore, strike, hidden)
- Image (take, select or paste, 2M limit + resize on serverside)
- Audio message (limited length, def. 30 sec)
- Reply to previous message
- React with Check, Thumb Up/Down, Satisfied/Dissatisfied countless time (no limit)
- Share access by signed link, QRcode, BIP39 words
- Anyone can clear the whole chat
- Anyone can lock the chat to prevent the publication of new messages (permanently).
- Initially user assigned with random ID (reset to next random anytime)
- Can set any nickname (length restriction only)
- Set chat name (for themself)
 
## Distinctiveness
- Server stores only messages
- No user accounts, no sessions on the server
- Messages stored as-is in **in plain text**
- All user settings (user id, nickname, chat list, chat names) stored in cookie
- On chat open only N messages are shown, even if more in database
- Messages are periodically truncated based on the number (per chat) or age.


## Features (full)
 
### Identity
- Each visitor gets a random alphanumeric ID (`[a-zA-Z0-9]`), which can be reset at any time.
- Draws 8 bytes (64 bits) from a cryptographically secure RNG, Base64url-encodes them (11 chars) until result contains only `[A-Za-z0-9]` (no spec chars `[-_]`)
- Optional nickname with only length restriction.
- User ID and nickname are stored per message as a post-time snapshot (no users table); changing or resetting them affects only new messages, never existing ones.
- All user data (ID, nickname, chat list) lives in a signed cookie in the browser.
- "Reset all" clears that data to leave without a trace in the browser.
 
### Chats
- Group chat (many to many), not peer-to-peer.
- Create an empty chat with a random UUID.
- A chat is joined via a signed link or QR code. Invites cannot be revoked: once issued, the link stays valid indefinitely.
- Silent membership. A participant who only reads and never posts leaves no trace of presence.
- Save link or list of [BIP39](https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki) words to get back to a chat from another browser or device.
- Chat can be cleared and/or locked by anyone who has access but cannot be deleted (itself)
- Chat ID is UUID v4 (pure random)

### Home page
- Your chat list with last message content, unread mark and counter.
- Each chat has two semi-unique icons, with shapes and colours derived from its ID.
- Main actions:
  - Create a new chat
  - Set nickname
  - Reset your user ID to a new random one
  - Mini help page.
  - Reset all and leave
- Per-chat actions:
  - copy or share the signed link
  - view properties (ID, QR code and BIP39 words)
  - Rename (for you only)
  - Remove from your list (the chat stays on the server)
 
### Chat page
- Newest messages at the bottom, and the list opens scrolled to the bottom (display: flex;flex-flow: column-reverse nowrap; should work in non JS environment as well).
- Your messages are blue and on the right. Everyone else's are gray and on the left.
- Each message shows the author's nickname and/or ID, the time and the content.
- Reply to any message possible. Click the reply reference to jump to the original.
- React to other people's messages with ✅ 👍 👎 🔥 💀. Totals are unlimited, with at most +10 per action.
- Text input with a numeric and graphical length counter.
- A slide-down menu shows the limits and holds the "delete all messages" and "lock chat" actions.
 
### Message types
 
| Type  | Notes |
|-------|-------|
| Text  | Limited length, simple formatting |
| Image | Upload size limit, server-side auto rotation and resized to a maximum resolution |
| Audio | Limited to N seconds, ffmpeg processing |
 
Text formatting:
 
| You type            | You get       |
|---------------------|---------------|
| `*bold*`            | bold          |
| `_underline_`       | underlined    |
| `~line-through~`    | struck out    |
| `\|\|hidden text\|\|` | hidden text |
 
## Progressive enhancement
 
| Capability | What you get |
|------------|--------------|
| No JavaScript | Open chat, send text, react messages, manage user id, nickname, chat list using page reloads |
| ES6+ | Take, select, paste image, record audio, reply-to, live character counter, copy/share buttons, most updates without reloading |
| ES6+ and SSE | Server-Sent Events makes possible of instant messages and notices such as `<user> joined the chat` or `<user> reacted 👍 to <message>` |
 
If SSE fails, browser falls back to periodic `fetch` refresh requests.
 
### Message retention
 
Each chat keeps a limited number of messages. A page shows the newest N, and every N minutes the server deletes messages above that number or older than max-age defined from the database. All values are server settings.
 
### Deleting and locking
 
- **Delete all messages:** empties the chat, which can still be used. Works in locked chat too.
- **Lock chat:** does not delete the messages, does not prevent reactions but makes impossible to post new messages. This cannot be undone.
- There is no way to delete chat itself. Record about chat ID stays in DB anyway
 
## License
 
GNU General Public License v3.0
 
