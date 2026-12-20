# 小说编辑器 · Novel Editor

[Live demo](https://novel-editor-jw.netlify.app/) · [中文使用说明](docs/guide.md) · [Mobile screenshot](test/mobile.png)

A Flutter editor for Chinese fiction. Read a chapter on a phone, attach a correction to the original passage, and review the proposed change on a computer. The signed-out demo uses fictional sample data and local storage. Sign in on each device to share a library.

![Desktop view of the editor](test/desktop.png)

## Try the review workflow

1. Open the demo book **雾港来信** and select a phrase in the third chapter.
2. Choose **标错** and save a comment. The note preserves the selected text, chapter revision, line, column and surrounding text.
3. Open **修订台** and propose a replacement. The text changes only after you confirm the comparison.
4. Open **版本历史** to compare earlier versions and restore a snapshot as a new revision.

The AI assistant prepares prompts for manual use. It does not automatically send manuscripts to a model.

## Architecture

- Flutter and Dart render the reading, editing, revision and reference views. Android runs the native app. Browsers use the compiled Flutter web client, with a service worker for offline resources.
- Sembast stores a local event log in IndexedDB on web and in application storage on Android. Each signed-in user has a separate local database. The app attempts to send changes as soon as possible and checks for new remote events every 12 seconds while running. Reopening or resuming also triggers synchronization.
- Supabase Auth provides email and password login. PostgreSQL stores append-only events. A per-user sequence cursor drives incremental reads. An event UUID makes retries idempotent. Every edit includes its expected parent, and one server transaction updates a chapter and the associated correction together. Rejected local versions remain accessible in the conflict view. The client does not merge concurrent text automatically.
- The public database API exposes an invoker wrapper. The elevated implementation in a private schema takes the account ID from the caller's JWT, uses fully qualified table names and validates each parent before updating heads. Direct table writes are revoked. Each signed-in reader sees only their own event rows.
- The web release directory contains compiled application assets and the fictional sample, without personal manuscripts, database backups or administrative credentials. Netlify serves that directory over HTTPS.

## Run and test

Use Flutter 3.44.4 with Dart 3.12.2 or a compatible SDK. On Windows use an ASCII-only working path if Java or Flutter cannot handle the desktop directory.

1. Create a Supabase project with email and password sign-in enabled. Apply both SQL files in [supabase/migrations](supabase/migrations) in filename order.
2. Copy [lib/config.example.dart](lib/config.example.dart) to `lib/config.dart`. Set the project reference and publishable key for your project. This local file is ignored by Git. Never put a service-role key in a client.
3. Run the following commands from the repository root.

~~~sh
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run
node tool/package.cjs
flutter build apk --release --split-per-abi
~~~

The Node packaging command on Windows prints a fresh isolated directory with a public subdirectory and Netlify configuration. To retest rendering and offline reopening with Playwright and Chrome available, run `node test/browser.cjs` followed by the absolute public folder path or the public HTTPS URL. Browser screenshots are saved in test. [SQL tests](test/policies.sql) create temporary test identities inside a rollback transaction and require an administrator on a dedicated test project.

Android delivery builds are signed using a development key and intended for direct personal testing. Use a dedicated signing key for store distribution. The test builds used an isolated Gradle workspace with Android compile SDK 36 for library modules. The web build has a smaller static Chinese font and a selected-chapter highlight fix added after the Android builds.

## Deploy from GitHub

Link the Netlify site to the GitHub repository and select `main` as the production branch. In the site's production environment, set `NOVEL_PROJECT_REF` and `NOVEL_PUBLISHABLE_KEY` to the Supabase project reference and its public client key. Keep administrative credentials out of this build. The app embeds both client settings in the browser bundle.

On a production push, [netlify.toml](netlify.toml) runs [the build script](tool/netlify-build.sh) in a fresh checkout. It verifies the Flutter SDK revision, installs locked dependencies, runs tests and publishes only `build/netlify/public`. A failed build leaves the previous release online. Compare the deployed `/revision.txt` with `git rev-parse HEAD` to verify the release. Database migrations are separate and require review.

To load an update on an installed web app, wait for sync, close all open editor windows and tabs, then reopen online. See the [phone installation guide](docs/guide.md).

## Limitations

Cloud access depends on the provider and free-tier quotas. The app stores full chapter versions, so history grows with editing. Browser caches can be evicted. Exports contain private text, retain them securely. JSON import adds current content as new books and does not reconstruct prior version chains. The browser download of pending.json is explicit. The older LAN app uses its own local queue.

## Credits

Noto Sans SC is included under the SIL Open Font License in assets/OFL.txt. Flutter package notices are bundled in the compiled app. The coastal illustration and sample chapters were created for the local predecessor. The project was developed with Codex assistance.
