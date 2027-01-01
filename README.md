# grocery-sync

A shared grocery list for a family or group. When someone is at the store they tap
**I'm at the store**; everyone else sees that and can add items, which show up on the
shopper's list right away.

iOS app in SwiftUI. Accounts, data and live updates run on
[Supabase](https://supabase.com/dashboard/project/igdtvnadlqvxbvflmbuw).

## How it fits together

- `GrocerySync/` is the app. `GroceryStore` keeps the lists: changes show immediately, are
  saved on the phone, and are sent when there's a connection.
- `supabase/migrations/` is the database, including the rules for who can see what.
- The order of the store's sections (**Arrange sections**) is saved only on the phone, separately
  for each group.
- "The usuals" are learned by the database: each checked item counts as bought when it
  leaves the basket.
- People join a group with its invite code. Anyone in the group can share it.
  Whoever opened the group can remove people, which also changes the code.

## One-time Supabase setting

In **Authentication → Sign In / Providers → Email**, turn off **Confirm email**. Supabase's
built-in email service only delivers to the project's own team, so family members would
never get a confirmation email.

## Turning on password reset emails

**Forgot password?** emails a code. Until these steps are done, only members of the Supabase
project's own team can get one, and the email won't show the code.

1. Create a Gmail account just for the app. Don't use a personal one: the password in step 3
   gives access to the whole mailbox.
2. Turn on [2-Step Verification](https://myaccount.google.com/security) for it.
3. Create an [app password](https://myaccount.google.com/apppasswords) and copy it. Never commit it.
4. In Supabase's [SMTP settings](https://supabase.com/dashboard/project/igdtvnadlqvxbvflmbuw/auth/smtp), turn on
   custom SMTP: host `smtp.gmail.com`, port `465`, the Gmail address as both sender and username,
   and the app password as the password.
5. In [email templates](https://supabase.com/dashboard/project/igdtvnadlqvxbvflmbuw/auth/templates), open the reset
   password one. Set the subject to `Your GrocerySync code` and paste in
   `supabase/templates/recovery.html`.

## Turning on push notifications

The app can notify the group when someone gets to the store and when they ring last call.
Until the steps below are done, both still show inside the app while it's open. This
needs a paid Apple Developer Program membership.

1. In Xcode, select the **GrocerySync** target → **Signing & Capabilities** → **+ Capability** →
   **Push Notifications**. (With a free account, adding this stops the app from installing.)
2. In [Apple's developer site](https://developer.apple.com/account/resources/authkeys/list), create a key
   with **Apple Push Notifications service (APNs)** enabled, for both sandbox and production. Download the `.p8` file.
3. In Supabase, open **Edge Functions → Secrets** and add `APNS_KEY` (the whole contents of the
   `.p8` file), `APNS_KEY_ID` and `APNS_TEAM_ID`. Never commit the key.
4. Run the app on a phone and tap **Turn on** in Your Market.

The messages are sent by `supabase/functions/announce`.

## Run it on an iPhone

You need a Mac with Xcode 26 and an iPhone on iOS 17 or later.

1. Open `GrocerySync/GrocerySync.xcodeproj` and let it finish fetching packages.
2. Select the **GrocerySync** target → **Signing & Capabilities** and choose your Apple ID under **Team**.
3. Connect the iPhone by cable, tap **Trust**, and turn on **Settings → Privacy & Security → Developer Mode**.
4. Choose the iPhone at the top of the Xcode window and press **Run** (⌘R).
5. If iOS blocks the app, trust your certificate in **Settings → General → VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days until you press Run again. Sharing
it through TestFlight needs a paid Apple Developer Program membership.

## Tests

- App: ⌘U in Xcode.
- Backend (needs Docker and Node): in `supabase/tests`, run `npm install`, `npm start`, `npm test`.

Both also run on every pull request.
