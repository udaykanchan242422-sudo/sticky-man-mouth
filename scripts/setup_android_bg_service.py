name: Build StickCut Studio v4 (Android APK, AAB, Windows & Web)

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  build_android_and_web:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Setup Java 17
        uses: actions/setup-java@v4
        with:
          distribution: 'temurin'
          java-version: '17'

      - name: Setup Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: 'stable'
          cache: true

      - name: Generate Android & Web platform files
        run: flutter create . --project-name stickcut_studio --platforms=android,web --org com.stickcut.studio

      - name: Inject Android Lock-Screen Foreground Service & Hardware Surface MP4 Encoder
        run: python3 scripts/setup_android_bg_service.py

      - name: Install dependencies
        run: flutter pub get

      - name: Build Android Release APK (Direct Mobile Install)
        run: flutter build apk --release

      - name: Build Android Play Store Bundle (AAB)
        run: flutter build appbundle --release

      - name: Build Web App
        run: flutter build web --release

      - name: Upload Android APK
        uses: actions/upload-artifact@v4
        with:
          name: stickcut-v4-android-apk
          path: build/app/outputs/flutter-apk/app-release.apk

      - name: Upload Play Store AAB
        uses: actions/upload-artifact@v4
        with:
          name: stickcut-v4-playstore-aab
          path: build/app/outputs/bundle/release/app-release.aab

      - name: Upload Web Build
        uses: actions/upload-artifact@v4
        with:
          name: stickcut-v4-web-build
          path: build/web

  build_windows:
    runs-on: windows-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Install unzip for Flutter action
        run: choco install unzip -y

      - name: Setup Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: 'stable'
          cache: true

      - name: Generate Windows platform files
        run: flutter create . --project-name stickcut_studio --platforms=windows --org com.stickcut.studio

      - name: Install dependencies
        run: flutter pub get

      - name: Build Windows Desktop App (.exe)
        run: flutter build windows --release

      - name: Upload Windows App Bundle
        uses: actions/upload-artifact@v4
        with:
          name: stickcut-v4-windows-app
          path: build/windows/x64/runner/Release
