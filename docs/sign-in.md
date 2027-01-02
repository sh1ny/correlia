# People and sign-in

Correlia is invite only. A person signs in with a six-digit code sent to their email. There are no passwords and nobody can register.

The console has two sign-in pages, `/sign-in` and `/first-admin`. Every other page and call needs a session, as [Who may do what](#who-may-do-what) shows. Only the health checks, alert intake and the calls that sign someone in work without one. Every call on this page needs a server that has finished starting, with the `api` or `all` role. In run mode `development` or `test` it also answers only on this computer and only under a local host name. In `production` the server checks no caller address or host name. It listens only on this computer. Other computers get in only through [HTTPS](#https-for-other-computers).

## Mail settings

Correlia sends codes through your mail server. Set all five variables:

| Variable | Value |
|---|---|
| `CORRELIA_SMTP_HOST` | Host name or address of the mail server. Its certificate must be valid for this name. |
| `CORRELIA_SMTP_PORT` | 465 for TLS from the start. Every other port, such as 587, must offer `STARTTLS`. |
| `CORRELIA_SMTP_SENDER` | Address the mail comes from |
| `CORRELIA_SMTP_USERNAME` | Login name, in plain ASCII |
| `CORRELIA_SMTP_PASSWORD_FILE` | Path of a file with the password on one line, in plain ASCII |

The user that runs Correlia must own the password file, and nobody else may read it (`chmod 600`). It must be a regular file of at most 4096 bytes, not a link. Correlia reads the settings and the file only at startup, so restart it after a change.

Correlia checks the certificate before it logs in and logs in with LOGIN or PLAIN before it sends mail. It does not support TLS from the start on ports other than 465.

With only the port and sender set, Correlia connects to `127.0.0.1` without a login. It accepts plain local mail and uses STARTTLS if offered. The certificate must then be trusted and valid for `127.0.0.1`.

Setting any of the other three variables, even to an empty value, asks for a remote server. If a setting is then missing or unusable, Correlia never falls back to the catcher. It logs one line at startup with the name of the setting, sends no codes and runs everything else as usual.

Correlia waits up to 15 seconds for the mail server to accept a message. After that the request fails, but the message can still arrive. Its code does not work, and trying it can use up one of the five tries of a newer code. Ask for a new code. The old message can arrive after the new one, so if the code in the newest message is refused, try the one from the message before it.

A failed delivery is logged as `Could not send a sign-in code:` with the reason. The caller still gets the ordinary answer. The log never contains the address, the code or the mail server's reply. `the mail server refused the message` can also mean that the server offers neither LOGIN nor PLAIN.

With the Compose bundle, `compose.smtp.yaml` passes these settings to Correlia and `compose.mail.yaml` starts a demo mailbox instead. See [its guide](../tool/evaluation/bundle/README.md#send-codes-through-your-mail-server).

### A mailbox for local development

This starts a mailbox that only this computer can reach. It sends nothing onward and forgets its mail when it stops:

```sh
docker run -d --rm --name correlia-dev-mail \
  -p 127.0.0.1:1025:1025 -p 127.0.0.1:8025:8025 axllent/mailpit:v1.35.1
```

Start Correlia with `CORRELIA_SMTP_PORT=1025` and `CORRELIA_SMTP_SENDER=correlia@localhost`, and read the codes at `http://127.0.0.1:8025`. Stop the mailbox with `docker stop correlia-dev-mail`.

## Private values

The `passwords.yaml` section of each run mode needs `emailSecretHashPepper` and `serverSideSessionKeyHashPepper`. The server does not start without them. `mise run setup` creates both in a new file. The [README](../README.md#local-ingest-setup) explains how to add them to an older one.

Keep them when you upgrade or move the server. A new session value signs everyone out. A new email value invalidates the codes that are still waiting.

Correlia hashes codes and sessions with a native library. The health checks do not test that library. After you build or change a server image, sign in once to check it.

## Browser settings

A browser session is a cookie that page scripts cannot read. The server refuses a sign-in from a page that does not ask for the cookie with the header `x-serverpod-auth-mode: cookie`. The server configuration needs `authCookie` and `allowedOrigins`. Browsers can sign in and open live updates only from the listed origins.

`secure: false` is acceptable only while the console and the server are both on this computer over plain HTTP.

`correlia_server/config/development.yaml` lists the server's own console on port 8082 and `flutter run` on port 8083. `production.yaml` lists `http://127.0.0.1:18082`. To use another port, set `SERVERPOD_ALLOWED_ORIGINS` to a comma-separated list, which replaces the one in the file.

`codeSignIn.requestCode` and `codeSignIn.signIn` accept only POST in every run mode. Any other method gets `ConsoleAccessDeniedException` and uses up no request and no try. In production both also refuse a page whose origin is not listed, whether or not it asks for the cookie. A tool that sends no `Origin` header is not affected.

## Production on one machine

`config/production.yaml` runs Correlia for people who sit at the server itself. Open the console at exactly `http://127.0.0.1:18082`. The console calls the server at `http://127.0.0.1:18080`. `http://localhost:18082` shows the pages but cannot sign in, because a browser treats it as another origin and the server does not list it.

The [Compose bundle](../tool/evaluation/bundle/README.md) sets all of this up. To run the server yourself, provide these before the first start:

- PostgreSQL 16 on `127.0.0.1:5432` with a database `correlia` and the user `postgres`.
- A `production:` section in the private `config/passwords.yaml` with `database`, `serviceSecret` and the two [private values](#private-values).
- The storage key and the ingest files, as in [Ingest pipeline](ingest-pipeline.md).
- [Mail settings](#mail-settings) for your mail server.

The [Linux image](../tool/packaging/README.md) contains the right console and creates the database tables itself, so it needs only `--mode production`. If you start the server directly:

- Build the console for the production address first. `mise run build:web` alone builds it for port 8080:

  ```sh
  mise run build:web -- --dart-define=SERVER_URL=http://127.0.0.1:18080/
  ```

- Start the server with `--mode production --apply-migrations`, which creates or updates the tables.

Then [become the first admin](#become-the-first-admin) with the token from the server log.

The connection has no TLS and the cookie is sent over plain HTTP, which is safe only because nothing leaves this computer. Do not publish either port or set `CORRELIA_LISTEN_ADDRESS=0.0.0.0` on the machine itself. That value is for an isolated container whose ports are published on `127.0.0.1` only. The first line of the server log names the listen address and warns about this value.

### HTTPS for other computers

Put nginx with the site file [`nginx.conf.example`](../tool/evaluation/bundle/nginx.conf.example) in front of the two local ports. It admits one listed network under one name, keeps the console, the API and the live updates on one origin, and limits sign-in calls per address. Set `SERVERPOD_AUTH_COOKIE_SECURE=true` and set `SERVERPOD_ALLOWED_ORIGINS` to exactly that origin. These two settings alone do not make remote access safe. The [bundle guide](../tool/evaluation/bundle/README.md#open-correlia-to-your-network-over-https) gives the steps, and [ADR 0052](adr/0052-restricted-https-access.md) the accepted limits.

A caller over the site's limit gets HTTP 429 before Correlia sees the request.

## Become the first admin

Until the first admin exists, every start prints a new line in the server log:

```text
[correlia] First admin setup token: <token>
```

Only the token from the latest start works.

![First-admin form before you enter the setup token or email address](screenshots/first-sign-in.png)

1. Open `/first-admin` in the console. Paste the token, enter your email address and choose "Send me a code". The page marks a wrong token and sends nothing.
2. Read the code from your mailbox, enter it and choose "Create the admin". The console opens Incidents. Your address and the role "Admin" are at the bottom of the navigation.

If no mail arrives, check the [mail settings](#mail-settings). "Use another address" goes back with the token and address still filled in, so you can correct the address or ask again. A new request cancels the earlier code. If the server restarted in the meantime, copy the new token from the log.

If the page says "Not confirmed", the server may have created the admin even though its answer did not arrive. Open Incidents to see whether you are signed in. If not, try `/sign-in` with the same address before you use a token again.

After the claim the token no longer works and nobody can create a first admin again. From then on you sign in at `/sign-in` like everyone else.

The page uses `firstAdmin.requestCode(token, email)` and `firstAdmin.claim(token, email, code)`.

## Sign in

Open `/sign-in` in the console, enter your email address and then the code from your mailbox. Spaces in the code do not matter. The console opens Incidents. If you followed a link to filtered incidents, it opens that link. Your address and role are at the bottom of the navigation on the left. In a small window, open the menu to see them.

The page shows the same next step for every address, so it cannot tell you whether an address was invited or whether mail was sent. If no code arrives, check the address, look in the server log for a failed delivery, and ask an admin whether you are invited. "Use another address" goes back so you can ask again.

The page uses two calls. `codeSignIn.requestCode` takes an email and always gives the same answer, whether or not the address was invited. The answer comes before the server looks at the address, so the mail follows a moment later. If the server stops in between, no usable code arrives. A mail can still come from a request that was lost, and its code does not work. Ask again. `codeSignIn.signIn` takes the email and the code. It gives one refusal for every kind of failure.

- A code works once, for ten minutes, with at most five tries.
- A new code replaces the previous one.
- An address can ask five times in an hour. Later requests get the same answer but no mail. Signing in resets the count.
- The limit counts per address, not per caller. Anyone who can reach the server and knows an invited address can use up its requests or replace its code.
- A session ends after 12 hours without a call, or after seven days. The time of the last call is saved at most once a minute.
- If two calls for one address arrive at once, one of them may be refused or send no mail. Try again.
- The server works on four sign-in calls at a time, setup included. More calls do not wait. A code request then gets the usual answer but no mail, asking for a setup code fails without marking the token as wrong, and an exchange is refused. None of these uses up a code, a try or a request. Try again.

`me.get` returns your ID, email and current role. The console asks it on every load and shows nobody until it answers, so a changed role shows after a reload. `serverpod_auth_core.status.signOutDevice` signs this browser out. The other calls of the sign-in module are turned off.

## Sign out

Choose "Sign out" under your address at the bottom of the navigation. In a small window, open the menu first. It signs out this browser only, not your other devices. Both lists close, and the sign-in page says "You are signed out." If the session had already ended, the page says the same.

The incident filters, with the search text, the opening times, the order, the group and the chosen names, stay in the address bar and in the browser history after you sign out, and whoever signs in next at that address gets the same filters. They can also appear in the logs of a server or proxy that saw the address. The address contains no incident or permission, so everyone sees only the incidents they may read. It does contain the search text as you typed it. Do not search for secrets, and check the text before you send a link. A chosen team or rule is in the address by its key or ID. A chosen person or source is there by an internal ID. The ID of a person does not show the email address, but it tells when the person was added to Correlia. "My teams" and "Acknowledged by me" mean whoever opens the link.

If the page says that Correlia did not confirm the sign-out, the server's answer did not arrive or was a failure. Your session may still be active. The page does not try again on its own. Open Incidents or Alerts and reload the page there. If your address comes back, choose "Sign out" again.

## When the console stops showing the lists

The console opens Alerts and Incidents only after Correlia confirms who is signed in.

- The sign-in page appears in place of a list. You have no session, or yours ended while the page was open. In the second case the page also says "You are signed out." Sign in again.
- "Correlia could not check who is signed in. Reload the page to check again." Correlia did not answer or is still starting. This does not mean that you are signed out.
- "This console does not have access". You opened the console from another computer or at an address the server does not accept. Signing in does not change this. After you correct the address, choose "Try again".

If the connection drops while a list is open, the rows stay and the console reconnects by itself.

## Manage people

Only an admin can use these calls.

| Call | Effect |
|---|---|
| `people.invite(email, role)` | Lets the address sign in as `viewer`, `incidentOperator` or `admin`. It sends no mail. |
| `people.changeRole(email, role)` | Applies from the person's next call. They stay signed in. |
| `people.remove(email)` | Ends every session, cancels an unused code and deletes the person's [saved incident views](#saved-incident-views). |

To let a removed person back in, invite them again with the role they should have now. They need a new code.

The last admin cannot be removed or given another role. Make someone else an admin first.

A refused call returns a `PeopleException` with one of these reasons: `notAdmin`, `invalidEmail`, `alreadyInvited`, `notFound` or `lastAdmin`.

### Saved incident views

Each person can save the choices of the incident list under a name. Only that person can read, save or remove them through Correlia. An admin cannot see them either.

- Changing a role or signing out keeps them.
- `people.remove` deletes them. Inviting the person again starts an empty list.
- They are in the database and in every backup of it, with the names and the search texts as the person typed them. Anyone who can read the database or a backup can read them. Protect a backup like the accounts in it.
- Restoring an older backup brings back the views it has, also those removed since. Remove a person again if they left after that backup.

## Manage teams

A role in a team decides who can see and work its incidents and alerts. [What teams change](console-feed.md#what-teams-change) describes the effect. Only an installation admin can use these calls. A role in a team does not help, and an admin needs no role in it.

| Call | Effect |
|---|---|
| `teams.create(key, name)` | Registers a team without members. You do not join it. |
| `teams.rename(key, name)` | Changes the display name. Access stays the same. |
| `teams.search(prefix)` | Returns up to 50 teams whose name starts with this text. An empty text gives the first 50. |
| `teams.listMembers(key, after)` | Returns the team and up to 50 people with a role in it. |
| `teams.setMember(key, email, role)` | Sets the person's role in this team to `viewer` or `operator`, or takes it away when `role` is `remove`. |

The key is what rules and `team` labels name. It is exact, so `Payments`, `payments` and `payments ` with a space are three different keys. A key can never change, be deleted or pass to another team. The name is for people, and several teams can share one.

A key and a name each have 1 to 128 characters. They cannot be blank or contain control characters. Correlia stores them as you send them, spaces included. If a label is longer than 128 characters, no team can have it as its key.

If two admins create the same key, the first one wins. Every later attempt gets `keyTaken`, also when the name is the same. If two admins rename a team, the last name stays.

A search ignores the case of the letters. For letters outside A to Z that depends on the language setting of the database. `%`, `_` and `\` stand for themselves. The result is sorted by name and then by key. It does not say whether there are more teams, so type more of the name to narrow it. If more than 50 teams share a name, use the key with `teams.listMembers`.

`teams.listMembers` starts with `after` set to null. Pass the `next` of each reply as `after` to get the next page, until `next` is null. The order is by person ID. A person who joins while you read can land on a page you already have, so start again for a final check. Admins are listed only if they have a role in the team.

`teams.setMember` never invites anyone. Use [`people.invite`](#manage-people) first. It changes neither the installation role nor roles in other teams. `role` must be exactly `viewer`, `operator` or `remove`, in lower case and without spaces around it. Only `remove` takes a role away. Setting the same role again succeeds, and so does removing a role that the person does not have. If two admins change the same person in the same team, the last edit stays.

Removing a person takes all their team roles away. Inviting them again brings none of them back, so set each role again. If a person is being invited for the first time at the same moment, `teams.setMember` can answer `notFound`. Try again once the invitation has succeeded.

If the reply to a change is lost, read the team with `teams.listMembers`, all pages, before you send it again. Another admin may have changed it since.

A signed-in caller who is not an active admin gets a `PeopleException` with `notAdmin`, whatever values they sent. One case differs. A request without a required parameter, or with null for one, such as `role`, gets HTTP 400 with the text `Missing required query parameter: role`, also from an admin. `teams.setMember` also uses `PeopleException` for `invalidEmail` and for `notFound`, when no active person has the address. The other refusals are a `TeamException` with one of these reasons: `invalidKey`, `invalidName`, `invalidPrefix`, `invalidCursor`, `invalidRole`, `keyTaken` or `unknownTeam`. A refused call changes nothing.

### Create a team, step by step

Creating a team takes effect at the next read. From then on, an alert that already stores its key follows this team. Until you add the first member, only admins see such an alert. So prepare everything first.

The key does not decide for an alert that is or was in an incident of another team, once that incident has crossed its threshold. People in that team keep seeing it, and members of the new team do not see it because of its key. Stored simulation uses the same rule for an event whose alert still exists.

1. Check which keys your alerts store with the [query in the ingest guide](ingest-pipeline.md#check-the-stored-keys-before-you-create-a-team). To avoid any gap, create the team and add its people before a source or enrichment rule sets this label.
2. Write down the address and role of every member.
3. Start [`team_session.py`](../correlia_server/tool/team_session.py) on the server. It needs Python 3 and nothing else:

   ```sh
   python3 correlia_server/tool/team_session.py
   ```

   It asks for your address and the code from the mail, and signs in. Then it reads one call per line, sends it and prints the HTTP status and the reply. An empty line, Ctrl+C or the first refused call signs you out. Lines after a refused call are not sent. It never prints the session token. From another computer, forward port 18080 with `ssh -L 18080:127.0.0.1:18080 <server>` and run a copy of the file there. On Windows the command is `py team_session.py`.
4. Look at the teams you have, and invite everyone who is missing. An invitation sends no mail:

   ```text
   teams/search {"prefix":""}
   people/invite {"email":"sam@example.org","role":"viewer"}
   ```

   `alreadyInvited` means that the person is already active. The script then ends, so start it again before you go on.
5. Prepare these lines and paste them together:

   ```text
   teams/create {"key":"payments","name":"Payments"}
   teams/setMember {"key":"payments","email":"sam@example.org","role":"operator"}
   teams/setMember {"key":"payments","email":"ann@example.org","role":"viewer"}
   teams/listMembers {"key":"payments","after":null}
   ```

6. Compare the key, the name, the addresses and the roles in the last reply with your list. If `next` is not null, send `teams/listMembers` again with that value as `after`. Then ask a member and somebody outside the team what they see. Stay signed in to the console as an admin until they confirm it.
7. If a rule should open incidents for the team, [name the team in the rule](ingest-pipeline.md#define-correlation-rules) now.

If you get `keyTaken` or no answer, start a new session and read the team with `teams/listMembers` before you change anything. To take a role away later, send `"role":"remove"`. The script does not send a `teams/setMember` line that has another `role` or none. It signs you out without sending the later lines.

If you created a wrong key, run the query from step 1 for it:

- If no alert has the key, leave the team empty and create the right one. The wrong key stays registered, so also check the labels of later alerts.
- If alerts have the key, take away the roles that should not be there and give the team a name that warns others. Create the right team and correct the sources and rules. Old incidents keep the wrong key, so give the people who work them a role in that team. Keep an admin watching its alerts.

Do not delete or change a key with SQL. Nothing can take back what somebody has already read.

## Who may do what

| Calls | Nobody signed in | `viewer` | `incidentOperator` | `admin` |
|---|---|---|---|---|
| `firstAdmin`, `codeSignIn` | yes | yes | yes | yes |
| `me.get`, `status.signOutDevice` | no | yes | yes | yes |
| Alert and incident lists, live updates, incident filter choices and personal views | no | yes | yes | yes |
| `ruleSimulator`, `mappingPreview`, `icinga2Stream` | no | no | yes | yes |
| `incidentOperator`, all eight calls including `listNotes`, for incidents without a team | no | no | yes | yes |
| `deadLetter`, all four calls | no | no | no | yes |
| `people`, all three calls | no | no | no | yes |
| `teams`, all five calls | no | no | no | yes |

Correlia reads the role on every call, so a change applies from the person's next call, even if they repeat one that already worked. Without a valid session the answer is HTTP 401. A viewer without operator rights in a team gets `operator_access_denied` from `incidentOperator`, whatever they send. A viewer gets the same code from `deadLetter`, and `ConsoleAccessDeniedException` from the simulator, the mapping preview and the Icinga 2 status. An `incidentOperator` gets `operator_access_denied` from `deadLetter`. `people` and `teams` answer everyone but an admin with `notAdmin`, unless the request lacks a required parameter. All these refusals are HTTP 400.

An admin can [create teams and give people a role in them](#manage-teams). Do not add teams with SQL. The alert list, the incident list, their live updates, incident details and stored events in the simulator check team roles, as [What teams change](console-feed.md#what-teams-change) describes. Correlia's own notices in the alert feed, such as a failed rule or a lost plugin, go only to installation admins. If an incident does have a team, only the team's operators and installation admins can use the eight `incidentOperator` calls on it. A merge or link needs operator rights on both incidents. The table's other rows always use the installation role. Removing a person also deletes their team roles, and a new invitation does not bring them back.

An operator who names an incident that does not exist gets `not_found`, also when storage is full or the request reuses a saved key with different input. [Incident operator RPC](ingest-pipeline.md#incident-operator-rpc) lists the order of the answers.

A server answers only the calls in this table. Every other call, including the ones Serverpod and its modules add, is answered as if it did not exist, for admins too.

Alert sources use their own credentials. A source credential opens none of these calls, and a session cannot deliver alerts.

New history entries, owners and notes name the person as `person:` and their ID, which `me.get` returns. In the incident list Correlia replaces the ID with the person's email address. Everyone who is signed in sees that address, also after the person was removed. The list then says so. [Incident read API](console-feed.md#incident-read-api) describes the fields. Entries that a machine made before this rule keep the machine's name.

## Access in 0.1.0

For the current release, see [Who may do what](#who-may-do-what). The following limits
apply only to installations still running 0.1.0.

In the 0.1.0 release, every signed-in role can read both lists and receive live updates. Correlia
does not filter those reads or the simulator's stored events by team. There is no supported way
to create teams or assign incidents to them. Do not add teams with SQL.

Operators and admins use `incidentOperator` to change incidents without a team and to read
and add private notes. The release checks team roles for those calls if a team is present, but
that does not keep its incidents private. Only admins can manage people and replay failed
deliveries. See the [0.1.0 permissions table](https://github.com/sh1ny/correlia/blob/v0.1.0/docs/sign-in.md#who-may-do-what).

## Sign in from a tool

A tool signs in with a code too, so it needs an invited address and access to that mailbox. Nothing else opens the calls in the table above, and there is no permanent token yet. This Dart program asks for a code and prints how many alerts are waiting. The address must belong to an admin, because the program calls `deadLetter.status`:

```dart
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

final class SessionToken implements ClientAuthKeyProvider {
  SessionToken(this._token);

  final String _token;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';
}

Future<void> main() async {
  const email = 'admin@example.test';
  final client = Client('http://127.0.0.1:8080/'); // 18080 in production
  await client.codeSignIn.requestCode(email);
  stdout.write('Code from the mailbox: ');
  final code = stdin.readLineSync()!.trim();
  final session = await client.codeSignIn.signIn(email, code);
  client.authKeyProvider = SessionToken(session.token);
  try {
    print((await client.deadLetter.status()).pendingRows);
  } finally {
    await client.modules.serverpod_auth_core.status.signOutDevice();
    client.close();
  }
}
```

Keep the token in memory. Do not print it, save it or pass it as an argument. Sign out when the tool is done.

[`team_session.py`](../correlia_server/tool/team_session.py) does the same in Python, without packages. It sends JSON with POST to `http://127.0.0.1:18080/<endpoint>/<method>`, the token as `Authorization: Bearer <token>`.

## Upgrade from machine credentials

Earlier versions let machines call `incidentOperator` and `deadLetter` with tokens from two files. Correlia no longer reads those files. A setting or file that is still there has no effect, even if the file is damaged.

1. Set up [mail](#mail-settings) and test that messages arrive. Without mail no admin can sign in to replay failed work.
2. Pause the senders. Finish open work on the old version with its own instructions and credentials.
3. Stop every Correlia process and back up the database, the configuration and the private files.
4. Remove `CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE` and `CORRELIA_DEAD_LETTER_CREDENTIALS_FILE` from the settings. Keep the source credentials, the storage key and the [private values](#private-values).
5. Start the new version. If there is no admin yet, [become the first admin](#become-the-first-admin). Then invite the operators.
6. Sign in as an admin and call `deadLetter.status`. Send a test alert with its source credential.
7. Delete the old credential files. Keep the copy in the backup private.

Do not run both versions at the same time. There is no database change in this step.

## Check sign-in in real browsers

`tool/evaluation/test/console_sign_in.mjs` uses the built console in Chromium, Firefox and WebKit. For each browser it starts a new Compose installation with a mailbox under its own project name, corrects a refused setup token, becomes the first admin, invites a reader and signs in with the mailed codes. It then changes a role and reloads. It types and chooses names in the filter menus with the keyboard, repeats a lost request for names and checks on a phone-sized window that the choice has the focus and not the text field. It filters, orders and groups the incident list and follows those choices through Back, Forward, a reload and a broken link. With the clock fixed, it searches, corrects a wrong opening time by keyboard and opens the same link in three other time zones. It takes a team from the reader while a search is typed. After that it restarts the server, loses a sign-out reply, refuses a cookie, loses a cookie and removes the reader while a list is open. It checks that no list is read before a person is confirmed or after a session ends. Typing after an error corrects only the rejected field. It also checks that no session, code or token shows up where page scripts or logs can read it, and prints none of them. It removes each install when it ends.

You need Docker, Node.js 22 or newer and Playwright 1.66.1. Ports 18080 and 18082 must be free, so stop any other installation first. Run these commands from the repository root:

```sh
docker compose -f tool/evaluation/bundle/compose.yaml build correlia
npm install --prefix /tmp/correlia-playwright playwright@1.66.1
docker run -d --rm --name correlia-playwright --network host --user pwuser \
  mcr.microsoft.com/playwright:v1.66.1-noble \
  npx -y playwright@1.66.1 run-server --host 127.0.0.1 --port 13999
CORRELIA_EVAL_TEST_BUNDLE=$PWD/tool/evaluation/bundle \
  PLAYWRIGHT_DIR=/tmp/correlia-playwright \
  PLAYWRIGHT_SERVER=ws://127.0.0.1:13999/ \
  node tool/evaluation/test/console_sign_in.mjs
```

Add `chromium`, `firefox` or `webkit` to the last command to run one browser. To test an image under another tag, build and run with the same `CORRELIA_IMAGE`, for example `correlia:sign-in-check`. Afterwards stop the `correlia-playwright` container, delete `/tmp/correlia-playwright` and remove the image if you no longer need it.

CI does not run this check. Its evaluation tests cover the cookie in Chrome, and `https_access_test.dart` uses the real forms in Chrome behind the HTTPS site.
