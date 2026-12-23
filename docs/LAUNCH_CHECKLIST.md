# Pebble launch checklist

**23 December 2026 · Worldwide target · Android first · Hold public release**

The [launch fixes](https://github.com/Jamie-Bray/Pebble/pull/69) and
[first visual sprint](https://github.com/Jamie-Bray/Pebble/pull/70) passed CI
and merged into main. See the [sign-in and backup guide](ACCOUNT_AND_BACKUP.md)
when testing a signed candidate. A successful GitHub
run does not prove the stores, payments, email delivery or a restore on another
device work. Record the commit, build, device, date and result when checking
an item. Keep account details, keys, receipts and personal photos out of Git.

## Before distributing a candidate

- [ ] **Jamie and release lead** · Retire the Anthropic key mentioned in the
  [5 October incident](../supabase/DEPLOY_PLAN.md). Production metadata still
  shows 5 October. Check usage, replace the secret securely and verify a harmless
  AI draft on a test installation. If no safe key is available, keep the builder
  off and confirm manual creation still works. Never send a key in a chat.
- [x] **Release lead** · The public [privacy page](https://pebbleroutines.com/privacy)
  and [terms](https://pebbleroutines.com/terms) both show 23 December and match
  the sprint client. Production migration 028 was recorded and verified.
- [x] **Release lead** · Reviewed [pricing PR #67](https://github.com/Jamie-Bray/Pebble/pull/67)
  and included its store notes and example prices in the sprint branch. No
  live prices were changed. The paywall uses RevenueCat product data.
- [x] **Release lead** · Verified three active Supabase maintenance schedules,
  the deployed AI routine builder and the completion email function. Check
  real delivery and cleanup separately. AI photo descriptions stay off in
  the launch app.
- [ ] **Jamie** · Cloudflare mail routing is configured at the domain level.
  Check that support@pebbleroutines.com and privacy@pebbleroutines.com
  receive mail. Confirm the outstanding owner details in [store notes](store/OWNER_NOTES.md).
- [ ] **Release lead** · Verify CI on the candidate commit including the separate
  screenshot step. On 23 December the complete Play bundle list showed 39
  as the highest upload and the active internal test. Build 40 is the next
  candidate. Recheck before upload to avoid a version collision. Follow
  [the signed build guide](BUILD_AND_RELEASE.md), one build at a time.
- [ ] **Jamie and release lead** · Check the UK store plans, RevenueCat offering
  and Personal Premium entitlement. On 23 December Play Console showed
  `personal_premium` with active `monthly` and `yearly` plans in 175 markets.
  **The UK plans still show £0.89 and £6.49.** The intended UK prices are
  £1.79 monthly and £14.99 annually. Resolve the difference in the store
  before launch and keep the app on the live store offer.
  Verify each price and renewal period against the actual Play confirmation
  sheet and another locale. Prices come from the store through RevenueCat.
  Offline or missing offers must not allow a purchase at an invented price.

## Worldwide release checks

- [ ] **Distribution** · Confirm intended countries and regions in both stores,
  including subscription availability. Verify the listing, support, privacy
  disclosures, age rating and any country-specific requirements for each market
  before enabling it. Record any exclusions.
- [ ] **Prices** · The pound prices above are UK examples. Compare the local
  store confirmation sheet with the RevenueCat offer, purchase button and
  renewal text. Include a decimal-comma currency, a zero-decimal currency
  and a device whose language differs from its store country. Check long
  amounts at large text sizes. Only claim a saving for comparable offers.
- [ ] **Language** · The current app has English copy and nine English regional
  formats. Other devices fall back to UK English when there is no supported
  English preference. Confirm the initial language list and state it clearly
  in the listings. For translations, check plural forms, long labels and
  right-to-left navigation with a fluent reader.
- [ ] **Local time and access** · Try 12- and 24-hour clocks, month-first and
  day-first dates, daylight saving changes and a time zone change. Verify
  reminders and the last check on Home. Test starting, resuming, switching
  routines and finding skipped steps on a small phone at double text size,
  with TalkBack and VoiceOver on their respective platforms.

## Android internal test

Use an install from Google Play and dedicated test accounts. Test on the
phone and tablet using non-personal routines and images.

| Check | Expected result | Evidence |
|---|---|---|
| Fresh install and upgrade | Create manually, edit a visible step and a later step under Show all, finish, reopen and check history. Existing routines and history survive the upgrade. | Pending |
| Reminders and widget | Open the intended routine from a notification or widget with Pebble closed and open. Check denied permissions, restart and a different clock format. | Pending |
| Sign-in and consent | Try an email code and Google. Decline backup, sign out and back in, and check it stays off. Reopen after a policy update and confirm the new choice. | Pending |
| Buy and restore | Use a licence tester. Check monthly and annual offers, cancellation, restore, app restart, lapse and renewal. Access matches the confirmed entitlement and unconfirmed expiry never deletes history. | Pending |
| Two devices | Enable backup deliberately. Save a note, photos and a voice tip, then restore on the tablet. Open each item. Edit offline, reconnect, pause, restart and switch accounts. No cross-account data or silent re-enrolment. | Pending |
| AI builder | On a fresh test install try a free draft, refusal of a second free draft, a paid draft and offline fallback. Check prompt disclosure. Photo descriptions are off for launch. | Pending |
| Completion email | With a consenting test recipient, check invitation, accept, delivery, step notes, skipped items and stopping mail. No attached photos. | Pending |
| Account deletion | Use a disposable account. Check the app and [web request](https://pebbleroutines.com/delete-account), access afterwards, local data explanation and separate subscription cancellation. | Pending |

## Store submission

- [ ] **Android** · Complete the [listing](store/GOOGLE_PLAY_LISTING.md),
  [Data safety answers](store/DATA_SAFETY_ANSWERS.md), reviewer access and
  content rating against the signed app. Replace screenshots with current
  Home and store prices. Verify whether crash reporting is enabled in this build.
- [ ] **Closed test** · Check Play Console production access. For personal
  accounts created after 13 November 2023, [Google requires](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)
  at least 12 testers continuously opted in for 14 days before applying.
  Keep real feedback and fixes for the application.
- [ ] **Sharing** · Verify a shared routine opens the web preview. Add the
  [store signing identifiers](../web/.well-known/README.md) and verify on
  installed devices before promising automatic app opening.
- [ ] **iPhone** · Follow the [iOS setup checklist](../IOS_SETUP_CHECKLIST.md).
  Verify Apple sign-in, subscriptions, restore, notifications, permissions and
  backup on a physical iPhone via TestFlight. Reconcile the [Apple listing](store/APP_STORE_LISTING.md)
  and [privacy answers](store/APP_PRIVACY_LABELS.md) with the submitted build.

## Release decision

Jamie approves each store rollout after the relevant checks above have evidence.
Halt distribution for incorrect billing, missing or mixed account data, unexpected
uploads, sign-in failures or repeated startup crashes. Preserve local data and
pause rollout while investigating. Use a higher build number for a corrective
release. Follow the [deployment plan](../supabase/DEPLOY_PLAN.md) for website
or server recovery. After rollout, check sign-in, purchases, backup, email and
crashes on the released version before widening availability.
