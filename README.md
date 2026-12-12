# StickCut Studio — Flutter Cross-Platform Starter (No VS Code Needed!)

Yeh starter project ek hi Flutter (Dart) codebase se **Android (.apk + Play Store .aab)**, **Windows Laptop App (.exe)**, aur **Web** build karne ke liye ready hai — bina laptop par VS Code ya Android Studio install kiye!

## Step-by-Step: GitHub par Cloud Build kaise chalayein (5 Minutes)

1. **ZIP Extract karo:** Is `stickcut_flutter_starter.zip` ko extract karo.
2. **GitHub Repo banao:** `github.com` par login karo → **New Repository** (`stickcut-studio`, Public) banao.
3. **Files Upload karo:** Repo mein **Add file → Upload files** par click karo aur saari extracted files/folders (`pubspec.yaml`, `lib/`, `assets/`, `.github/`) upload karke **Commit changes** dabao.
4. **Auto-Build dekho:** Repo ke upar **Actions** tab par click karo — **"Build StickCut Studio"** workflow apne aap start ho jayega (ya **Run workflow** dabao).
5. **App Download karo:** 3–5 minute mein build complete hone par usi run ke neeche **Artifacts** section mein aapko 4 downloads milenge:
   - `stickcut-android-apk` → Seedha apne Android phone mein install karo!
   - `stickcut-playstore-aab` → Google Play Console par upload karne ke liye.
   - `stickcut-windows-app` → Apne Windows laptop par `.exe` chalao.
   - `stickcut-web-build` → Kisi bhi browser mein chalao.

## Bina VS Code ke Aage Code Edit kaise karein?
- Chrome browser mein **studio.firebase.google.com** (Firebase Studio) kholo aur apna GitHub repo import kar lo.
- Wahan Flutter + Dart pehle se installed milta hai — aap browser mein hi naye features (`file_picker`, `just_audio`, `ffmpeg_kit_flutter`) add karke GitHub par push kar sakte ho, aur har push par naya APK/EXE cloud mein apne aap ban jayega!
