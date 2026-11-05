# Cloud services: what you need to register

Ledge ships no API keys. Each of these services needs a free developer app that you create in your own account; paste its key into Settings › Cloud Sharing › (service). Every OAuth service uses the same redirect URI:

```
http://localhost:53682/
```

## Dropbox
1. Go to https://www.dropbox.com/developers/apps and choose **Create app**.
2. **Scoped access**, **App folder** access, name it (the folder Dropbox creates is Apps › your app name).
3. Permissions tab: tick `files.content.write`, `files.content.read`, `sharing.write`, `sharing.read`, `account_info.read`, then **Submit**.
4. Settings tab: under **Redirect URIs** add `http://localhost:53682/`.
5. Copy the **App key** into Ledge and press **Connect Dropbox**. (No app secret needed: Ledge uses PKCE.)

## Google Drive
1. Go to https://console.cloud.google.com, create a project.
2. **APIs & Services › Library**: enable **Google Drive API**.
3. **APIs & Services › OAuth consent screen**: External, add yourself as a test user, add the scope `.../auth/drive.file`.
4. **APIs & Services › Credentials › Create credentials › OAuth client ID**, type **Desktop app**. (Desktop clients accept any `http://localhost` redirect, so nothing else to enter.)
5. Copy the **Client ID** and **Client secret** into Ledge and press **Connect Google Drive**. Uploads go to a "Ledge" folder and get an "anyone with the link" reader link.

## OneDrive
1. Go to https://portal.azure.com › **Microsoft Entra ID › App registrations › New registration**.
2. Supported account types: **Accounts in any organizational directory and personal Microsoft accounts**.
3. Redirect URI: platform **Public client/native (mobile & desktop)**, `http://localhost:53682/`.
4. **API permissions**: Microsoft Graph delegated `Files.ReadWrite.AppFolder`, `offline_access`, `User.Read`.
5. Copy the **Application (client) ID** into Ledge and press **Connect OneDrive**. Uploads go to Apps › your app's folder and get an anonymous view link.

## Imgur
1. Go to https://api.imgur.com/oauth2/addclient.
2. Authorization type: **Anonymous usage without user authorization**. Callback URL can be any URL (it isn't used).
3. Copy the **Client ID** into Ledge. Uploads are anonymous; Delete & Revoke uses the upload's delete hash.

## No registration needed
- **iCloud**: uses your iCloud Drive (a "Ledge" folder) and macOS's link publishing.
- **Amazon S3 / S3-compatible**: your own bucket, access key and secret (secret kept in the Keychain).

## Limits and options
Large files upload in chunks (Dropbox sessions, Google Drive resumable, OneDrive sessions, S3 multipart). Several files upload as one ZIP, or into a shared folder when "Create ZIP archive" is off. Imgur uploads images one by one.
Password-protected links and expiration on Dropbox and OneDrive need a paid plan on those services; the service's error is shown if the account can't do it.

## Logos
- Google Drive: Google's official Drive product icon, https://www.gstatic.com/images/branding/product/2x/drive_2020q4_96dp.png (Resources/brand/google-drive.png).
- Dropbox: Dropbox's official glyph, https://cfl.dropboxstatic.com/static/images/logo_catalog/glyph_m1.svg (Resources/brand/dropbox.svg).
- OneDrive: Microsoft's OneDrive product icon from the Fluent/Fabric brand icon CDN, https://static2.sharepointonline.com/files/fabric/assets/brand-icons/product/svg/onedrive_48x1.svg (Resources/brand/onedrive.svg).
- Imgur: Imgur's own app icon, https://s.imgur.com/images/favicon-152.png (Resources/brand/imgur.png).
- iCloud, Amazon S3: SF Symbols.
