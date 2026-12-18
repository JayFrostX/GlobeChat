# GlobeChat
A Discord-style community chat app with a dark interface, blue accents, and Supabase backend.

## Implemented
- Email/password account registration and login
- User profiles, avatars, about text, and presence status
- Create/join/leave servers using invite codes
- Text, announcement, and voice channel records
- Realtime server messages, message editing/deletion, pins, emoji reactions
- Private file uploads (10 MB limit; PNG, JPEG, GIF, WebP, PDF, TXT), downloadable only by members of the server
- Friend requests, acceptance, and private one-to-one DMs
- Server members, channel creation, and owner/admin/moderator/member role support
- RLS-protected database tables and per-user attachment upload paths
- WebRTC voice rooms with mic mute, optional camera, and screen sharing using Supabase Realtime signaling

## Setup / deployment
1. GitHub repository Settings → Pages → Deploy from branch `main`, folder `/ (root)`.
2. In Supabase Authentication → URL Configuration, add your deployed GitHub Pages URL to allowed redirect URLs.
3. Register in GlobeChat. Email confirmation may be required depending on your Auth settings.
4. Ensure all SQL in `supabase/migrations/` has been applied to your Supabase project.

Only a Supabase publishable key is used in browser code. Never place a service-role or secret key in this repository.

## Voice notes
Voice rooms use peer-to-peer WebRTC mesh with Supabase Realtime broadcast signaling and a public STUN server. Microphone access requires HTTPS (GitHub Pages qualifies) and browser permission. Peer-to-peer connectivity depends on NAT/firewall conditions; some networks require a TURN relay service for reliable connections. This is suitable for small rooms, not large Discord-scale voice servers. Use a managed SFU (such as LiveKit) plus TURN infrastructure for production-scale calls.

## Production follow-ups
Configure TURN/SFU infrastructure for reliable group voice, enable Supabase leaked-password protection, add automated browser/E2E tests, add rate limits and abuse reporting, and configure backups/monitoring.

## Desktop app (Electron)
GlobeChat also has a downloadable Electron desktop wrapper for Windows, macOS, and Linux. The desktop app opens the hosted GlobeChat site in a dedicated, hardened desktop window and uses the same Supabase accounts, servers, messages, and backend as the web app.

### Build locally
1. Install Node.js 22 or newer.
2. Run `npm install`.
3. Run `npm start` to open the desktop wrapper.
4. Run `npm run dist` to package an installer for your current operating system.

### Build installers with GitHub Actions
- Open **Actions → GlobeChat desktop builds → Run workflow** to build Windows, macOS, and Linux artifacts. Download the three platform artifacts from the completed workflow run.
- Push a tag named `desktop-v1.0.0` (increment the version for future releases) to create a GitHub Release containing the Windows `.exe`, macOS `.dmg` / `.zip`, and Linux `.AppImage` / `.deb` installers.

The desktop wrapper currently loads the live GitHub Pages site, so an internet connection and the hosted GlobeChat site are required. App builds do not contain a separate offline copy of the web app. macOS distribution is not code-signed or notarized yet, so Gatekeeper may show an additional warning when opening a locally built or unsigned release.


## Bot developers: Discord + GlobeChat

GlobeChat's compatibility bridge lets one command-handler codebase run on either Discord or GlobeChat. The bridge delegates to the real `discord.js` client when using Discord, and switches to GlobeChat's API when using the GlobeChat platform. It is a compatibility layer for common bot patterns, not a Discord gateway hosted by GlobeChat.

### Minimal changes to an existing discord.js bot

1. Install the dependency in the bot project: `npm install discord.js`.
2. Change only the import source from `discord.js` to the bridge file. ESM bots use `./sdk/discord-bridge.mjs`; CommonJS bots use `require("./sdk/discord-bridge.cjs")`. Keep the same imported classes and bot handlers.
3. Choose the platform and token in the environment. The command handlers and event handlers can stay the same.

For GlobeChat, set `GLOBECHAT_PLATFORM=globechat` and `GLOBECHAT_BOT_TOKEN=gcb_...`. For Discord, set `GLOBECHAT_PLATFORM=discord` and keep your existing `DISCORD_TOKEN`. The bridge automatically selects `GLOBECHAT_BOT_TOKEN` in GlobeChat mode, so your existing `client.login(process.env.DISCORD_TOKEN)` line can remain unchanged. Discord remains the default if the platform variable is omitted.

```js
import { Client, GatewayIntentBits, SlashCommandBuilder } from "./sdk/discord-bridge.mjs";

const client = new Client({
  platform: process.env.GLOBECHAT_PLATFORM || "discord",
  intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildMessages, GatewayIntentBits.MessageContent]
});

client.once("ready", async () => {
  console.log("Bot online:", client.user.username);
  await client.application.commands.create(
    new SlashCommandBuilder().setName("hello").setDescription("Say hello")
  );
});

client.on("messageCreate", async message => {
  if (!message.author.bot && message.content === "!hello") {
    await message.reply("Hello!");
  }
});

client.on("interactionCreate", async interaction => {
  if (!interaction.isChatInputCommand()) return;
  if (interaction.commandName === "hello") {
    await interaction.reply("Hello from the slash command!");
  }
});

await client.login(
  process.env.GLOBECHAT_PLATFORM === "globechat"
    ? process.env.GLOBECHAT_BOT_TOKEN
    : process.env.DISCORD_TOKEN
);
```

CommonJS bots can keep `require()` and change just the module path:

```js
const { Client, GatewayIntentBits, SlashCommandBuilder } = require("./sdk/discord-bridge.cjs");
```

### Register a slash command

```js
const hello = new SlashCommandBuilder()
  .setName("hello")
  .setDescription("Say hello");

await client.application.commands.create(hello);
```

GlobeChat users can type `/` in a server channel to discover installed bot commands, choose one, enter its arguments, and invoke it. The bridge delivers a Discord.js-shaped `interactionCreate` object with `isChatInputCommand()`, `commandName`, `options.getString()`, `options.getInteger()`, `reply()`, `deferReply()`, `editReply()`, and `followUp()`. Replies appear as the bot in the channel and use the existing GlobeChat message stream.

The bridge also converts a basic Discord.js embed payload into GlobeChat's rich embed format. More advanced Discord features (components/buttons, select menus, modals, voice gateway, webhooks, ephemeral interaction replies, and Discord-specific permission models) are not yet emulated. Existing bot handlers using those features still need platform-specific branches.

A GlobeChat bot process must run on an always-on Node.js host. Supabase Edge Functions provide the secure API and event queue, not a permanent process. Never commit bot tokens.
