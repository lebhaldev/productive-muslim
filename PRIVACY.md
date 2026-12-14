# Nurday privacy policy

Last updated: 15 December 2026

Nurday is published by Leb Apps. Nurday keeps your personal data on your phone.

## Data that stays on this device
Your journal entries, mood, habits, habit check-offs, activities, prayer log, fasts, Quran reading, tasbih counts, your own duas, adhkar lists, night check-ins, saved items, zakat calculator entries, sadaqah log and settings are stored in a local database on your phone. Nurday has no account and no server of its own. They leave the phone only if you choose one of the backups below. Android's automatic Google backup is turned off for Nurday, so the phone does not copy them to Google on its own.

## Backups (optional, off by default)
- **Export to a file**: Settings → Backup → Export saves a JSON file wherever you choose. The file is not encrypted.
- **Google Drive**: if you tap "Connect Google Drive", Nurday asks Google for access to its own hidden app folder in *your* Drive (scope `drive.appdata`) and saves one backup file there, about once a day. Nurday cannot see any other file in your Drive, and the backup is not sent anywhere else. "Disconnect" stops backups and removes Nurday's access; the backup file stays in your Drive until you delete it (Google Drive → Settings → Manage apps → Nurday → Delete hidden app data).

## Sensors, widget and sharing
- **Live Qibla** reads the phone's motion and magnetic sensors while that screen is open, only to turn the compass. Readings are not stored or sent anywhere. Android's built-in geomagnetic model corrects it to true north, on the phone.
- **Home-screen widget** shows the next prayer from times the app has already calculated and saved on the phone.
- **Share as image** creates a picture of an ayah, hadith or quote and hands it to the share sheet only when you tap Share; where it goes is your choice.

## Journal lock
If you turn on Settings → Privacy → Lock journal, Nurday asks Android to check your fingerprint, face or screen lock. Nurday never sees or stores the fingerprint, face or PIN.

## Location
Location is optional, and Nurday never reads it in the background. It is requested only when you tap "Use my location" in Settings or search for mosques nearby. You can type a city instead.
- **Prayer times and Qibla** are calculated on the phone from your saved place. Nothing is sent to calculate them.
- **Weather**: coordinates rounded to about 1 km are sent to Open-Meteo. To show the place name, the app asks Android's built-in geocoder (part of the phone's system services, usually provided by Google) to name the rounded coordinates once; the name is kept on your phone.
- **Mosques nearby**: when you tap search, a position rounded to about 100 m and a search radius are sent to the OpenStreetMap Overpass service (overpass-api.de) to list mosques around it. Opening a result hands its coordinates to the maps app you choose.

## Sadaqah and zakat
The sadaqah tracker and the zakat calculator only record what you type: names, amounts, currencies and dates. They stay on the phone and in your own backups. Nurday makes no payments and sends these figures nowhere.

## Network requests
Nurday contacts only these services:
- **AlQuran Cloud** (api.alquran.cloud) and **Quran.com** (api.quran.com) to fetch the day's ayah and, when you open a surah in the Quran reader, its text and translation. The request contains the ayah or surah reference only.
- **Open-Meteo** (api.open-meteo.com, geocoding-api.open-meteo.com) for weather. The request contains the city text you type in the search box (to suggest matching places) or rounded coordinates.
- **AlQuran Cloud audio** (api.alquran.cloud and cdn.islamic.network) only when you tap Listen or play a surah: the request names the reciter and the ayah or surah number. Recitation is streamed, not stored.
- **OpenStreetMap Overpass** (overpass-api.de) only when you search for mosques nearby, with the rounded position described above.
- **Google** (Google sign-in and www.googleapis.com) only if you connect Google Drive backup, to save and read the backup file.

Hadith and quotes are bundled inside the app and need no network.

## Notifications
Reminders, prayer and adhan alerts, adhkar and check-in reminders are scheduled on the phone with Android's local notifications. If you allow "Alarms & reminders", prayer alerts are set for the exact minute. Nothing is sent to a server.

## No tracking
Nurday contains no analytics, advertising or crash-reporting SDKs.

## Deleting your data
Uninstalling the app, or clearing its storage in Android settings, deletes everything.

## Contact
Leb Apps · lebapplications@gmail.com
