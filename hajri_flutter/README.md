# Hajri Flutter app (core stage)

Included: class sign-in, subscription check, PIN login, sync, owner Home (today, batches, data, audit log), attendance with past dates, students, fees, batches and teachers, monthly plans, QR, receipts, WhatsApp, Excel export, PIN-protected delete, tablet rail.

Offline: after one sign-in and sync with internet, the app opens and saves changes without internet, and uploads them when back online. A subscription check older than 7 days needs internet.

Differences from the request: no go_router or secure storage, class data is cached unencrypted, and the design is simpler than the web app.

## Run
    flutter create . --platforms=android,ios --project-name hajri
    flutter pub get
    flutter test
    flutter run --dart-define=SUPABASE_URL=https://vkdfjivhxvcokzbexesv.supabase.co --dart-define=SUPABASE_ANON_KEY=your_publishable_key --dart-define=SUPPORT_WHATSAPP=91XXXXXXXXXX

`flutter create` adds the android and ios folders. Delete the sample test/widget_test.dart it creates.
Use a separate test Supabase project with made-up data first. Class data is cached unencrypted on the device in this stage.
