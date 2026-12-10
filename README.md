# Space Cleaner for iPhone

A sideloadable iPhone app (iOS 18 or later, built for iPhone 17) that frees space without a Mac.

## What it does

**Overview tab**
- Free and used storage, plus a one-tap analysis of where your photo library's space goes (big videos, hidden Live Photo videos, screenshots, RAW files and more)
- A checklist of space only iOS can free (offloading apps, WhatsApp media, Messages attachments, streaming downloads), with an Open Settings button

**Photos tab**
- *Delete clutter:* screenshots, screen recordings, receipts and documents, and blurry or poor shots (the last two are found by Apple's on-device image analysis)
- *Keep the best, remove the rest:* exact duplicates, similar shots of the same moment (the best-looking one is kept) and unused burst frames
- *Biggest space hogs:* videos over 50 MB, slo-mo and time-lapse videos, and RAW/ProRAW photos
- *Shrink without deleting:*
  - **Compress videos** re-saves videos in HEVC. Converting 4K to 1080p often saves 60–80%.
  - **Live Photos → still** removes the hidden 3-second video from each Live Photo and keeps the photo.

**Files tab** (works on a folder you choose, such as On My iPhone or Downloads)
- Files you haven't used in 30, 60 or 90 days, or a year
- Large files over 25 MB
- Duplicate files with identical contents
- Junk: leftover .zip/.rar/.apk/.exe/.dmg files, partial downloads and empty files

Every deletion asks you first. Deleted photos go to **Recently Deleted**, so empty that album in Photos to actually get the space back.

## Build the .ipa without a Mac (free, about 10 minutes)

1. Create a free account at **github.com** if you don't have one.
2. Click **+ → New repository**, name it `SpaceCleaner`, and click **Create repository**.
3. On the new repository page, click **uploading an existing file**. Unzip `SpaceCleaner.zip` on your PC and drag in **everything inside the SpaceCleaner folder**, including the hidden `.github` folder. In Windows Explorer, turn on View → Show → Hidden items so you can see it. Then click **Commit changes**.
   - If dragging doesn't keep the `.github/workflows/build.yml` folder structure, click **Add file → Create new file**, type `.github/workflows/build.yml` as the name, and paste in the contents of that file.
4. Open the **Actions** tab. A build named **Build unsigned IPA** starts on its own. If it doesn't, select it and click **Run workflow**.
5. After about 5–10 minutes the run turns green. Open it, scroll to **Artifacts**, and download **SpaceCleaner-ipa**. It downloads as a .zip containing `SpaceCleaner.ipa`.
6. In 3uTools, sign and install `SpaceCleaner.ipa` with your Apple ID, just as you planned.
7. On the iPhone, open the app and choose **Allow Full Access** when it asks about Photos.

If the build turns red, open the failed step, copy the error text and send it to Claude so it can fix the code.

## Notes and limits

- With a free Apple ID, sideloaded apps expire after 7 days. Re-sign in 3uTools to keep using the app. Your photos are not affected.
- iOS doesn't let any app read other apps' private storage, such as WhatsApp's or Instagram's caches. The Overview tab tells you where to clear those.
- "Last used" for files is based on iOS's last-opened and last-modified dates. iOS doesn't always record when a file was opened, so treat it as approximate.
- Compressed videos and converted Live Photos keep their date, location and favourite status, but not album membership.
