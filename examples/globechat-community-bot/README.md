# GlobeChat Community Bot

A starter multipurpose bot for GlobeChat using the Discord.js compatibility bridge.

## Features

- `/help` — list commands
- `/ping` — basic health check
- `/userinfo` — show a username or ID
- `/serverinfo` — show server details
- `/8ball` — random 8-ball answer
- `/poll` — post a text poll (members vote by replying with a letter)
- `/announce` — moderator-only announcement embed
- `/say` — moderator-only bot-authored message; does not display the command user's name
- `/welcome` — show the welcome message
- `!help` — prefix help shortcut

## Setup

1. Install Node.js 18 or newer.
2. Copy this folder to a machine or Node.js host that can stay online.
3. Run `npm install`.
4. Copy `.env.example` to `.env`.
5. Create a bot in the GlobeChat bot dashboard, copy its token into `GLOBECHAT_BOT_TOKEN`, and install the bot into your server.
6. Run `npm start`.

Never commit your real `.env` file or bot token.

## Important current API limitations

The current GlobeChat bot API supports sending and editing messages, command registration, slash-command invocation, and event polling. It does not yet expose message deletion, so `/clear` is registered but responds with an explanation instead of deleting messages. Automatic join welcomes are wired to the `guildMemberAdd` event, but will only run once the server bot API emits that event. The current API's member/permission payload may also vary, so test moderator checks against your server roles before relying on them.

The bot posts `/say` content as the bot account. It does not include an author attribution or reveal who invoked the command in the resulting message. The bot's own username/avatar remain visible, as expected.

## Running

```bash
npm install
npm start
```

Use `/help` in a server channel after the bot is online and installed.
