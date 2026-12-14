# Free iPhone installation from Windows

This route uses the **native Flutter iPhone app**, not the Windows HTML file. Native PhotoKit access is necessary to scan the whole accessible Photos library. The app offers a date range or **Entire photo library — all dates**. Choose full photo access in iPhone permissions if you want every accessible photo included; limited access remains explicitly incomplete.

The free route has three parts:

1. Put only the prepared source code on a public GitHub repository.
2. Run GitHub's macOS build workflow to produce an unsigned `.ipa` app file.
3. Install/sign that file for your own iPhone with AltStore Classic and a free Apple Account.

No Apple Developer Program membership, App Store submission or paid signing certificate is used. The free installation expires after seven days unless refreshed through AltServer on your PC. This is a personal testing route, not a permanent App Store installation. AltStore has its own free-account app limits. A successful cloud build and real-device permission/scan test are still required; Windows photo-folder tests do not validate native iPhone access.

## Stage 1 — GitHub source upload

The agent prepares `GitHub-Upload` using `node tool/prepare_github_upload.js`. It contains only selected source files, native configuration, the geographic dataset, tests, licenses and the build workflow. It excludes photo files, CSVs, JSON backups, local browser data, developer caches and credentials. The launcher PNGs under `ios/Runner/Assets.xcassets` are template artwork, not personal photos.

1. Sign in to GitHub on your Windows PC.
2. Click **+**, then **New repository**.
3. Name it **staytrace-personal**.
4. Choose **Public**. Standard hosted macOS runner usage is currently free for public repositories. The public repository contains application code, never your photo library or travel results.
5. Select **Add a README file**, then click **Create repository**.
6. Click **Add file → Upload files**.
7. On your PC, open `C:\Users\islam\Documents\StayTrace\GitHub-Upload`.
8. Select the **contents inside** that folder and drag them into GitHub's upload area. Do not drag the outer `GitHub-Upload` folder. Include `.github` and the other dot-prefixed files/folders; they are ordinary files in Windows.
9. Confirm that GitHub lists `pubspec.yaml`, `lib`, `ios`, `assets`, `test` and `.github/workflows/build-iphone.yml` at the repository root.
10. Click **Commit changes**. Do not upload your original project folder, copied photos, exported CSVs or backups.

The optional `StayTrace-iPhone-source.zip` is a copy of the prepared source for transport/review. GitHub does not extract a ZIP when it is uploaded. Upload the extracted folder contents, not the ZIP itself.

## Stage 2 — Build the app

1. Open the repository's **Actions** tab.
2. Select **Build iPhone app (free personal testing)**.
3. Click **Run workflow**, then the green **Run workflow** button.
4. Open the new run. Wait for a green tick. The first build downloads development tools and may take several minutes.
5. If a step goes red, open that step and share its error text. Do not enter payment details to work around a build failure.
6. After success, scroll to **Artifacts** and download **StayTrace-iPhone**. This ZIP contains **StayTrace-unsigned.ipa**.

No Apple ID, Apple password, signing certificate, App Store Connect key or photos are needed by this GitHub workflow. It publishes only a downloadable build artifact, not an App Store app or public release. A cloud release build passed the 27 tests, full Flutter static analysis and iPhone compilation on 12 December 2026: https://github.com/islamrihan/staytrace-personal/actions/runs/48978446814. The resulting unsigned IPA still needs personal signing/installing and a real-device permission/scan check.

## Stage 3 — AltStore Classic

Use **AltStore Classic**, not AltStore PAL. Follow the current official Windows instructions:

https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows

In outline:

1. Install the prerequisites listed in those official instructions and AltServer on Windows.
2. Connect your unlocked iPhone and trust the PC.
3. Use AltServer to install AltStore Classic onto your iPhone.
4. Enter your Apple Account only in the official local signing tools/Apple prompts. Never put your Apple password, recovery key or verification code in GitHub or this chat.
5. Complete Apple's trust/Developer Mode steps manually if requested.
6. Leave AltServer running with the phone connected, or on the same Wi-Fi network with the required device pairing.
7. On the phone, download the successful GitHub artifact in Safari. In Files, extract the ZIP to obtain `StayTrace-unsigned.ipa`.
8. Open AltStore Classic, go to **My Apps**, tap **+**, and select that IPA from Files. AltStore signs and installs it for your free account. If the app selection controls differ, follow the current official AltStore guide.
9. Open StayTrace from the Home Screen. Allow photo access when scanning. For a full-library scan, allow full access, turn on **Entire photo library — all dates**, and tap **Scan entire accessible library**.
10. Keep the app open while scanning. Review results and export a complete backup. Missing GPS, missing/invalid dates and unresolved countries remain unknown.

Refresh the app before the seven-day signing period expires. Keep AltServer available for refresh; do not delete/reinstall the app as a routine refresh, because uninstalling can remove local data. Keep your JSON evidence backups independently.

## Updating an existing personal installation

Keep AltServer running and your iPhone connected and unlocked. Download the
artifact from the specific new successful workflow run, extract its ZIP in Files,
then use AltStore **My Apps > +** to select the IPA from that newly extracted
folder. Use the same Apple Account. Install over the existing app; do not delete
StayTrace, because uninstalling removes its local records. An older downloaded
IPA does not contain later fixes, even if the filename is the same.

The December 2026 startup fix moves isolate callbacks outside widget scopes.
CI checks both a fresh launch and a launch with saved local data, in addition to
the core evidence tests. On-device photo permission and scan checks remain
necessary after installation.

## Sources checked

- Native full-library APIs: https://developer.apple.com/documentation/photokit/fetching-assets
- GitHub runner availability/cost: https://docs.github.com/en/actions/how-tos/write-workflows/choose-where-workflows-run/choose-the-runner-for-a-job
- AltStore Windows: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
- Seven-day expiry: https://faq.altstore.io/altstore-classic/your-altstore
- Refresh through AltServer: https://faq.altstore.io/altstore-classic/altserver
- AltStore open-source code/license: https://github.com/altstoreio/AltStore
