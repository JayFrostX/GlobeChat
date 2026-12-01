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
