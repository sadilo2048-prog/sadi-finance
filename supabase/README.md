# Sadi Finance cloud setup

Sadi Finance uses a local-first model: the app keeps working on the phone, then syncs each signed-in user's records to their own protected rows in Supabase.

## 1. Create the Supabase project

1. Create a project in the Supabase dashboard.
2. Open **SQL Editor** and run `migrations/202612050001_initial_schema.sql`.
3. In **Project Settings → API**, copy the Project URL and the publishable key. These are client configuration values; never put the `service_role` key in the mobile app or repository.

## 2. Configure Google sign-in

1. Create/configure the Google OAuth consent screen and OAuth client IDs in Google Cloud.
2. Enable Google as an Authentication provider in Supabase.
3. Add the Supabase callback URL shown by the provider setup to the Google OAuth client's authorized redirect URIs.
4. Register the Android package `com.sadilo.sadifinance` and its signing certificate fingerprints in Google Cloud.
5. Configure the app's deep-link callback after the Supabase project URL is known.

Google sign-in is OAuth-based. Sadi Finance must never ask for or store a Google password.

## 3. Google Drive backup

For private app-only backup, request the narrow `https://www.googleapis.com/auth/drive.appdata` scope and store a versioned JSON backup in Drive's hidden `appDataFolder`. This is separate from the Supabase sync: Drive provides an independent restore copy, while Supabase provides multi-device account sync.

The Drive scope and Google OAuth consent configuration must be reviewed before release. If the user revokes the app's Drive access or removes its app data, the Drive copy may no longer be available.

## 4. Client configuration

The Flutter app will read only the Supabase Project URL and publishable key from build-time configuration. Keep real values out of Git. Do not add a service-role key to the APK, source code, GitHub Actions artifacts, or client-side environment.

## Data isolation

Both cloud tables have Row Level Security enabled. Every row is associated with `auth.uid()`, and policies allow an authenticated user to access only their own records.
