# iOS per-flavor Firebase config

Each iOS flavor needs its own `GoogleService-Info.plist`, stored (git-ignored) at:

    ios/config/<flavor>/GoogleService-Info.plist

| Flavor | Bundle ID | Secret CI restores it from |
|---|---|---|
| production | com.orderjarz.pos | `IOS_GOOGLE_SERVICE_INFO_PRODUCTION_BASE64` |
| staging | com.orderjarz.pos.staging | `IOS_GOOGLE_SERVICE_INFO_STAGING_BASE64` |
| studioProduction | com.orderjarz.studio | `IOS_GOOGLE_SERVICE_INFO_STUDIOPRODUCTION_BASE64` |
| studioStaging | com.orderjarz.studio.staging | `IOS_GOOGLE_SERVICE_INFO_STUDIOSTAGING_BASE64` |
| staffProduction | com.orderjarz.staff | `IOS_GOOGLE_SERVICE_INFO_STAFFPRODUCTION_BASE64` |
| staffStaging | com.orderjarz.staff.staging | `IOS_GOOGLE_SERVICE_INFO_STAFFSTAGING_BASE64` |

## Where the files come from

1. Firebase console > Project settings > Your apps > Add app > iOS.
2. Register **one iOS app per bundle ID** in the table above (six apps).
3. Download `GoogleService-Info.plist` for each and put it in the matching folder.
4. Upload the APNs authentication key (.p8, created in the Apple Developer account) under
   Project settings > Cloud Messaging > Apple app configuration, so FCM can deliver pushes.

## How the build uses them

The Runner target has a "Copy GoogleService-Info.plist" Run Script phase. The flavor is the part of
the build configuration after the first dash (`Release-staging` -> `staging`). If the file exists it
is copied into the app bundle; if not, the build prints a warning and carries on (it never fails).

## CI

CI recreates each file before building, for example:

    mkdir -p ios/config/staging
    echo "$IOS_GOOGLE_SERVICE_INFO_STAGING_BASE64" | base64 --decode > ios/config/staging/GoogleService-Info.plist

Encode a file for the secret with `base64 -w0 GoogleService-Info.plist` (macOS: `base64 -i file`).
Never commit these files (see `ios/.gitignore`).
