# COU Member App

Flutter app for church members and the church's other website users (leaders, staff, admins).

## Signing in
- **Members** use their **member number or pledge number** (or username or email) and the same password they use on the
  church website. The first time, they use the starting password, confirm the phone number the church has for them and
  create their own password before anything else opens.
- **Everyone else** with an active website login uses their website **username or email** and password, then enters a
  6-digit code emailed to them. Members who also hold another role (leaders, staff) enter the code too.

Users without a member record see Home, Word, Church and Profile (with change password). Pledges, notes, Amens, sending
testimonies and prayer requests, prayer time, notifications and profile editing need a member record. There is no open
registration: an administrator creates the login on the website.

## What members can do
- **Home:** the Word for Today (verse, reflection and prayer) with the member's reading week ("Amen, I have read it"),
  today's prayer and devotional, the latest service summary, announcements, upcoming programs and their pledge summary.
- **Word:** Word for Today with earlier verses, Prayers, Service Summaries, Grow in Faith, Testimonies, Prayer Requests,
  Order of Service (with links to songs) and Church Songs.
- **Pledges:** their own pledges with payment history, and their project and event contributions. Tithe, thanksgiving,
  offertory and Good Samaritan giving is deliberately not shown to members.
- **Prayer time:** a popup at the member's own prayer times and days (Profile > Notification settings).
- **Church:** announcements, upcoming programs, Health and Education department tips
- **Profile:** their details, change password (also changes the website password), sign out

- **Forgot password:** from the sign-in screen, the member enters their number, receives a 6-digit code by SMS and
  email (the phone and email on their member record), and sets a new password. They are then signed in.

- **Notifications:** a bell on Home and a notifications page list what the church has sent. Under **Notification settings**
  (Profile or the side menu) members choose, for each kind of message, push, email and/or SMS: announcements, events,
  upcoming programs, health and education tips, pledges, payments received, and reminders (pledge balance on Saturday
  from 8 am, a short push on Sunday from 7 am before service, and programs and events the day before). New members get push and email on and SMS off, except reminders, which
  keep SMS on as the website already texted them.

Members can also edit their profile, change or reset their password, send testimonies and prayer requests and choose their reminders.

## Server
The app talks to the member API in the church website repository (`api/member/`). Before the app is used:
1. Deploy the website code that contains `api/member/`.
2. Run `database/member_mobile_api.sql` on the database (and `database/member_content.sql` for verses, hymns,
   Order of Service and tips).
3. Run `mobile_app_login_codes.sql` (emailed sign-in codes) and, for the Word, prayer and fellowship pages,
   `word_and_finance_access.sql`, `member_word_reads.sql`, `member_amens.sql`, `notes_and_word_reading.sql`,
   `prayer_reminders.sql` and `faith_growth.sql` from the same folder, in that order.

Sign-in is locked for 15 minutes after 5 failed attempts for the same number (or 20 from one IP address).
Reset codes expire after 15 minutes and allow 5 tries; an account can request 3 codes an hour (10 per IP address).
Sending codes uses the website's SMTP settings and the active `sms_settings` row. A reset signs the member out of the app
on every device. Members with no phone or email on file still need the church office to reset their password.

### Notifications
1. Run `database/member_notifications.sql` on the database.
2. Schedule `cron/member_notifications.php` every 10 minutes (`*/10 * * * * /usr/bin/php /path/to/cron/member_notifications.php`).
   The first run only records what already exists, so members are not sent old items. This job also sends the
   weekend pledge reminders, so remove the old `cron/weekly_pledge_reminders.php` job from the crontab. Each run sends up to 200
   queued notifications. Emails use the website's SMTP settings; SMS uses the active `sms_settings` row.
3. Push notifications (Firebase Cloud Messaging):
   - Create a Firebase project, add an Android app with package `org.rongorocou.cou_member_app`, download
     `google-services.json` to `android/app/` and rebuild the app. Without that file the app builds as normal with push off.
   - In Firebase, Project settings > Service accounts > Generate new private key, and upload it to the website as
     `config/firebase-service-account.json` (kept out of git). Without it, push shows as "not switched on" in the app.
   - iOS also needs `GoogleService-Info.plist` and an APNs key in Firebase; not set up yet.

Sign-in tokens last 90 days; deactivating a member or their login ends app access immediately.

## Development
```
flutter pub get
flutter run                                   # uses https://cou.kemmytech.com/api/member/
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/member/   # local server from the Android emulator
flutter analyze
flutter test                                  # widget tests (the live API test is skipped)
```

To test against a running API:
```
flutter test test/live_api_test.dart --dart-define=LIVE_API_URL=http://127.0.0.1:8000/api/member/ \
  --dart-define=LIVE_MEMBER_NO=<member no> --dart-define=LIVE_PLEDGE_NO=<pledge no> --dart-define=LIVE_PASSWORD=<password>
```

## Releasing
- Android package / iOS bundle id: `org.rongorocou.cou_member_app` (change in `android/app/build.gradle.kts`
  and the Xcode project before the first store upload if you prefer another id).
- Release builds are still signed with the debug key; set up a release keystore before uploading to Google Play.
- Replace the default Flutter launcher icon.
