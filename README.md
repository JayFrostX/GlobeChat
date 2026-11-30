# GlobeChat
Dark, blue-accented chat application using vanilla JavaScript and Supabase.

## Included
- Email/password sign-up and sign-in through Supabase Auth
- User profiles (display name, about text, avatar URL)
- Create servers, join by invite code, and leave servers
- Text and voice-channel records (voice UI is currently a placeholder)
- Realtime text messages, message history, and own-message deletion
- Server membership display and database row-level security

## Deploy
1. In GitHub, open Settings → Pages and deploy from branch `main`, folder `/ (root)`.
2. In Supabase Authentication → URL Configuration, add your deployed Pages URL to allowed redirect URLs.
3. Register in the app. Confirm your email if confirmation is enabled.

The Supabase migration is in `supabase/migrations/`. The connected Supabase project was provisioned and migrated as part of the setup. Only a publishable key is used in browser code. Never put a service-role key in this repository.

## Not yet implemented
Direct-message conversations, friend workflows, file attachments, live voice/video, screen sharing, moderation dashboard, push notifications, and CI deployment automation. A voice channel record does not mean live voice calling is enabled.
