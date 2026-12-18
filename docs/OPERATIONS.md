# Running DAWROK in production

## Limits of the free Spark plan

The project runs on Firebase's free Spark plan. Each day, Firestore allows:

- 50,000 document reads
- 20,000 writes
- 20,000 deletes
- 1 GiB of stored data

The quota resets at midnight Pacific time, which is 10:00 in Gaza all year.

When a quota runs out, Firestore refuses requests until the reset. There is no bill: the free plan's hard stop is its spending cap.

A rule's `get()` counts as a read. A booking therefore costs about 5 writes and 15–25 reads. Watch usage under Firebase console → Firestore → Usage.

## Daily backup (free, from this computer)

Google's managed backups, TTL deletes and restores need the Blaze plan. The scripts below do the same work from a computer that holds the admin key.

1. In the Firebase console, open Project settings → Service accounts. Choose **Generate new private key** and save the file outside the repository, for example as `C:\keys\dawrok-admin.json`.
2. Install the scripts' packages once: `npm install --prefix scripts`
3. Test one backup:

   ```
   set GOOGLE_APPLICATION_CREDENTIALS=C:\keys\dawrok-admin.json
   node scripts/backup_firestore.mjs D:\dawrok-backups
   ```

4. Make it daily with Windows Task Scheduler. Create a basic task that runs daily at 03:00:
   - Program: `node`
   - Arguments: `scripts\backup_firestore.mjs D:\dawrok-backups`
   - Start in: the project folder

   Add the variable from step 3 to the task's environment, or put both lines in a `.bat` file and schedule that.

The script keeps the newest 14 backups. Each backup reads every document, and those reads count against the 50,000 free reads a day. If the database holds more than about 30,000 documents, the script stops and says so. At that size, move to Blaze and Google's managed daily backups: `gcloud firestore backups schedules create --database='(default)' --recurrence=daily --retention=7d`. Backups contain citizens' personal data, so keep them on an encrypted drive. Never put them in the repository, a public folder, or a GitHub Actions artifact: the repository is public.

### Testing a restore (once a month)

```
npx firebase-tools emulators:start --only firestore --project demo-dawrok
set FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
node scripts/restore_backup.mjs D:\dawrok-backups\dawrok-20261218-0300.jsonl
```

Open http://127.0.0.1:4000/firestore and check that the facilities, queues and bookings are there.

`scripts/validate_backup.mjs` runs the same round trip in CI.

Restoring the real database overwrites live data. It needs the flag typed in full: `--to-project dawrok-f908e`.

## Cleaning old data

Run this after the backup. It deletes:

- window scan logs older than 30 days
- read citizen notifications older than 90 days
- past days' booking guards and queue counters older than 60 days

```
node scripts/cleanup_old_data.mjs           # counts only
node scripts/cleanup_old_data.mjs --apply   # deletes, up to 5000 a run
```

It never deletes bookings, audit logs, credit, recharge requests or subscriptions.

## Errors (Crashlytics)

Crashes and unexpected errors from the Android and iOS apps appear under Firebase console → Crashlytics.

To get an email for each new issue, go to Project settings → Integrations, or open your profile → Alerts, and turn on Crashlytics alerts.

## Health

- The admin dashboard → Admin profile → **System health** runs live checks.
- For an outside monitor, such as UptimeRobot (free, every 5 minutes), watch this address. It answers 200 while Firestore is up:
  `https://firestore.googleapis.com/v1/projects/dawrok-f908e/databases/(default)/documents/billing/settings`

## If the project moves to Blaze: budget and alerts

1. Open Google Cloud console → Billing → **Budgets & alerts** → Create budget.
2. Choose the project `dawrok-f908e` and set an amount, for example $10 a month.
3. Set email alerts at 50%, 90% and 100%.

A budget only sends alerts; it does not stop spending. To stop spending at the limit, the budget publishes to Pub/Sub, and a small Cloud Function disables billing on the project (Google's "cap costs" guide). Disabling billing stops the app, as on Spark.

Under Firebase console → AI Logic, set a per-user request limit for the assistant.
