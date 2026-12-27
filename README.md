# UUID-Board

🔗 **Live demo:** [https://1001bug.github.io/uuid-board/](https://1001bug.github.io/uuid-board/)


 
A very simple web group chat. No accounts, no passwords: **the link is the key**.
 
It works in very basic browsers, including the Amazon Kindle browser and browsers with JavaScript turned off. Modern browsers (ES6+) get extra features.

 
## ⚠️ Privacy: read this first
 
- Messages are stored on the server **in plain text**. There is no end-to-end encryption.
- **Anyone who has the signed link or the chat words can read and write in the chat.**
- Any participant can delete all messages or permanently lock the chat.
- Nicknames and user IDs do not prove who someone is.
 
Do not use UUID-Board for anything sensitive.
 
 
## How it works
 
- **Back end:** Perl with [Mojolicious](https://mojolicious.org/)
- **Database:** SQLite
- **Front end:** vanilla JavaScript and vanilla CSS, no build step
- **Process model:** a single-threaded server process. No Redis, PostgreSQL or external pub/sub.
- **Reverse proxy:** Nginx + SystemD lockdown configs

The server stores only chat data: messages, their reactions and the "locked" flag of dead chats. It keeps no user table and no sessions.

## Features
 
### Identity
- Each visitor gets a random alphanumeric ID (`[a-zA-Z0-9]`), which can be reset at any time.
- Optional nickname.
- All user data (ID, nickname, chat list) lives in a signed cookie in your browser.
- "Reset all" clears that data so you can leave without a trace in the browser.
 
### Chats
- Group chat (many to many), not peer-to-peer.
- Create an empty chat with a random UUID.
- Invite others with a signed link, a QR code or a list of [BIP39](https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki) words.
- Save the words to get back to a chat from another browser or device.
 
### Home page
- Create a new chat, reset your user ID, reset all, open the mini help page.
- Your chat list. Each chat has two semi-unique icons, with shapes and colours derived from its ID.
- Per-chat actions:
  - copy or share the signed link
  - view properties (ID, BIP39 words and QR code)
  - rename (for you only)
  - remove from your list (the chat stays on the server)
 
### Chat page
- Newest messages at the bottom, and the list opens scrolled to the bottom (display: flex;flex-flow: column-reverse nowrap;).
- Your messages are blue and on the right. Everyone else's are gray and on the left.
- Each message shows the author's nickname and/or ID, the time and the content.
- Reply to any message possible. Click the reply reference to jump to the original.
- React to other people's messages with ✅ 👍 👎 🔥 💩. Totals are unlimited, with at most +10 per action.
- Text input with a numeric and graphical length counter.
- A slide-down menu shows the limits and holds the "delete all messages" and "lock chat" actions.
 
### Message types
 
| Type  | Notes |
|-------|-------|
| Text  | Limited length, simple formatting |
| Image | Upload size limit, server-side resized to a maximum resolution |
| Audio | Limited to N seconds |
 
Text formatting:
 
| You type            | You get       |
|---------------------|---------------|
| `*bold*`            | bold          |
| `_underline_`       | underlined    |
| `~line-through~`    | struck out    |
| `\|\|hidden text\|\|` | hidden text |
 
## Progressive enhancement
 
The server renders plain HTML pages that work with links and forms. JavaScript only adds to them.
 
| Capability | What you get |
|------------|--------------|
| No JavaScript | Read, send, reply, react and manage chats using page reloads |
| ES6+ | Live character counter, copy/share buttons, updates without reloading |
| ES6+ and Server-Sent Events | Instant messages and notices such as `<user> joined the chat` or `<user> reacted 👍 to <message>` |
 
If SSE is unavailable, the client falls back to periodic `fetch` requests.
 
The message list uses `display: flex; flex-flow: column-reverse nowrap;`, so it starts at the bottom without scripting.
 
### Message retention
 
Each chat keeps a limited number of messages. A page shows the newest N, and every N minutes the server deletes older messages from the database. Both values are server settings.
 
### Deleting and locking
 
- **Delete all messages:** empties the chat, which can still be used.
- **Lock chat:** does not delete the messages but makes the chat permanently dead. This cannot be undone.
 
## License
 
GNU General Public License v3.0
 
