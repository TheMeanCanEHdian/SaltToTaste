# Implementation Tracker

Living status of the approved rewrite plan (kept locally, not in the
repo). Statuses: `pending` / `in-progress` / `done` / `changed(reason)`.

Last updated: 2026-07-26

## P0 — Workspace + salt_shared — **done**

| Item | Status | Notes |
|---|---|---|
| Pub workspace root (`pubspec.yaml`, `analysis_options.yaml`) | done | Dart 3.12 native workspaces; strict lints |
| Branch `feat/dart-rewrite` | done | |
| `salt_shared` package + schema-v2 models (dart_mappable, snake_case) | done | `lib/src/model/recipe.dart`; codegen green |
| YAML emitter (block style, literal blocks, PyYAML-safe quoting) | done | `lib/src/yaml/yaml_emitter.dart` |
| Quantity/fraction utils + servings parser (corpus-vocabulary driven) | done | 100% of 200 distinct corpus servings values parse |
| Search DSL parser (scoped terms, and/or, calories ops) | done | tolerant parser w/ error recovery; no parentheses (matches old DSL) |
| Recipe YAML codec (decode/normalize/v1→v2 upgrade, canonical encode) | done | quantity/isbn/extracted_at string-coercion; subsection key omission preserved |
| Corpus golden test: 1,198 files decode + round-trip model-equal | done | verified: 1198/1198 decode, 1198/1198 round-trip, 0 unparseable servings; 89/89 tests, analyze clean |
| CLAUDE.md + this tracker | done | |
| Phase code review (high effort, adversarial verify) | done | see review record below |

Known limitations (documented by module authors): quantity parser rejects
range strings (`1–2`) by design; DSL has no parentheses grouping; smart quotes
not treated as phrase delimiters; `MAKES ... CUPS` yields use the leading
number (serving basis is editable later).

### P0 code review record (2026-07-14)

8 finder angles → 27 deduped candidates → adversarial panel (3 refuters per
finding, ≥2 kills) → 23 survivors, 5 killed. All survivors fixed and covered
by regression tests (suite grew 89 → 107 tests), except three deferred items:

**Fixed (correctness):** emitter now quotes PyYAML date/sexagesimal forms
(`'2026-06-30'`, `'1:30'`); C1 controls + U+2028/9 escaped double-quoted;
non-finite doubles emit `.inf`/`.nan`; codec reads `schema_version` tolerantly
(`'1'`/`1.0`/unrecognizable→warn+v1); `SERVES 4-6`/`4–6` ranges; DOZEN
multiplies before rounding (`1½ DOZEN` = 18); `ABOUT/YIELDS n SERVINGS` and
`n TO m SERVINGS` parse via token scan.

**Fixed (design/cleanup):** encode now derived from generated `toMap()` +
canonical transform — model fields can never be silently dropped (tripwire
test added); redundant scalar coercion removed (dart_mappable String-coercion
behavior pinned by regression test); fraction char class shared between
quantity and servings parsers; corpus path/scanners consolidated into
`test/corpus.dart` with a decode-once cache; And/Or nodes share a sealed
junction base; contradictory coverage assertions resolved; `formatQuantity`
regexes hoisted; emitter public-API branches now tested.

**Killed by panel (spot-checkable):** subsection key-order fidelity (encode is
canonical-v2 by contract, source files never rewritten); versioned migration
chain (no v3 on roadmap; YAGNI); structured warning objects (two producers,
job-log contract only); generalized numeric filter node (calories-only is the
documented old-DSL parity); serves/times optionality asymmetry (deliberate
per-plan shapes).

**Deferred to user/P4:** search semantics changes vs old app — scope binds one
term (old: whole block) and adjacent same-scope terms AND (old: OR) — product
decisions pending; `calories:` queries must default to calories-ascending
ordering in the P4 compiler (old-app contract not expressible in the AST).

## P1 — Server core + import — **done**

| Item | Status | Notes |
|---|---|---|
| Dart Frog scaffold (apps/server, workspace member) | done | |
| Logging + request-id + error-envelope middleware (first) | done | order: requestId → requestLogger → errorHandler → providers (deviation from plan's "errorHandler outermost": dart_frog's one-directional context means the envelope couldn't carry the request id otherwise; rationale in routes/_middleware.dart) |
| ServerConfig from env (DATA_DIR, LOG_LEVEL, TRUST_PROXY) | done | trustProxy stored, consumed in P3 (cookies) |
| SQLite DAL + migration 001 incl. FTS5 | done | migrations as Dart constants (not .sql files — asset-loading in compiled exe); prepared statements only |
| Import service + `dart run salt_server:import` CLI | done | canonical-v2 export written to library/, sha256 content hash, idempotent |
| Recipes list/detail/yaml endpoints + image serving | done | handler-refactor pattern (testable cores in lib/src/handlers); traversal guards |
| DTOs (RecipeCard, Paged, ApiError) in salt_shared | done | |
| End-to-end gate | done | verified by hand: 1198/1198 imported in 5.5s, 0 warnings; re-import 1198 skipped; list total=1198; detail by id+slug; yaml attachment; image 200 image/jpeg; 3 traversal probes rejected; error envelopes carry request_id |
| Phase code review (high effort, adversarial verify) | done | see review record below |

Known quirks: `dart_frog dev` crashes without a TTY (its hot-reload key
listener sets stdin echo mode) — use `dart_frog build` + `dart
build/bin/server.dart`, or run dev from a real terminal. `.data/` is
git-ignored dev state. Editing migration 001 is allowed only because P1 has
not shipped; once released, append a new migration instead (delete `.data`
to rebuild a dev DB after a 001 change).

### P1 code review record (2026-07-14)

8 finder angles → 25 deduped candidates → adversarial panel (3 refuters per
finding, ≥2 kills) → 21 survivors fixed, 4 killed. Full suite green
(salt_shared 107 + server 46) and re-verified end-to-end.

**Security fixed:** arbitrary file write via unvalidated `recipe.id`
(now `isSafeRecipeId`, rejected at import — verified a `../../` id is blocked
and writes nothing); `Content-Disposition` header injection (same id
validation); symlink-following on import image copy (source path now resolved
+ contained); unbounded reads (8 MB YAML cap on import, 25 MB image cap on
serve).

**Correctness fixed:** import side effects now run before the success count
and a hash-unchanged recipe still re-materializes a missing export/image
(verified: deleting a library file + image and re-importing restores both);
slug-collision suffix now written into the stored doc so card and detail
agree; config + logging initialize eagerly at startup so a bad `LOG_LEVEL`
fails fast (verified: server prints a fatal message and refuses to serve)
instead of silent 500s; image URL/served-name unified in one
`image_paths` module (flattens subdirs, URL-safe names, no basename
collisions); 404 rewrap keyed on status code, not dart_frog's fallback body.

**Efficiency fixed:** FTS rows keyed by rowid (was a full virtual-table scan
per upsert — the O(N²)); cached prepared statements; `synchronous=NORMAL`;
single IN-clause tags query for the card list (was N+1); image
`Last-Modified` + `304` revalidation (verified).

**Altitude/cleanup fixed:** `background`/`prep_notes` added to the FTS table
in migration 001 (FTS5 can't add columns later — verified body-prose words
like "bloomed" are now searchable, closing a P4 general-search parity gap);
list endpoint returns the shared `Paged<RecipeCard>` DTO; error codes
centralized in `ApiErrorCodes` (salt_shared); `MethodNotAllowedException` +
`requireGet` collapse five route guards and add the RFC `Allow` header
(verified); `yamlToPlain` promoted to a shared util; tests consolidated on
`test/support/corpus.dart` with `SALT_CORPUS_DIR` override.

**Killed by panel:** nosniff-missing (Dart's HttpServer sets it globally);
upsert-reads-outside-transaction race (correctly a P5 concern when the second
connection lands); slugify drift (no client consumer exists yet);
package:path duplication (not worth the dependency).

**Recorded deviation:** the plan's `recipes` table lists scalar
`background`/`prep_notes`/`notes` columns; migration 001 omits them
deliberately — nothing sorts or filters on them, the full values live in the
`doc` JSON, and search uses the FTS columns. Add scalar columns only if a
future query needs them.

## P2 — Flutter read-only app — **done**
Mockups (grid/card/detail, desktop+mobile) → approval → theme/router/grid/detail.

### P2 code review record (2026-07-15)

Lighter review (per usage constraints): 3 finder angles (Flutter correctness,
API-contract fidelity, cleanup/conventions) → ~15 candidates deduped to 12
distinct → triaged inline (no full refuter panel; findings were robustness/UX
with clear reasoning). All fixed:

- **Repository robustness**: decode/shape casts and `response.data!` ran
  outside the error handler, so a malformed 200 body threw uncaught and hung
  the spinner. Now every failure — Dio transport AND decode/shape — maps to a
  single `RepositoryException`; error messages are client-owned (no raw server
  strings), and the "unreachable" copy no longer fires for non-envelope error
  bodies.
- **Pagination**: `loadMore` now stops on a short/empty page (a stale `total`
  can't loop forever) and surfaces a retry footer instead of silently
  stalling when pinned at the bottom.
- **Navigation**: tiles use `context.push` (real back stack); the detail nav
  bar has a back control that pops or falls back to home (fixes mobile
  system-back exiting the app).
- **Prod base-URL footgun**: `apiBaseUrl` now defaults to empty (same-origin,
  production-safe); dev passes `--dart-define=SALT_API_BASE=http://localhost:8080`.
  Verified in-browser with the define.
- **YAML download**: awaited, error-handled (SnackBar), absolute URL via
  `Uri.base.resolve` so it works same-origin in production.
- **Dev CORS**: now answers preflight `OPTIONS` (204) and advertises
  methods/headers, so P3's authenticated requests won't be blocked in the
  split-port dev setup. Verified: `OPTIONS` → 204 with CORS headers.
- **Cleanup**: shared `PhotoFallback` widget; stray color literals folded into
  `SaltColors`; shared `Breakpoints` constants; slug URL-encoding in API paths.

Verified in-browser after fixes: grid loads real photos (fallback only for
hero-less recipes), detail renders with hero + prose + ingredients + steps,
mobile stacks, back button present. `flutter analyze` clean; tests pass.

Approved design (2026-07-15), reference `docs/mockups/p2-read-only.html`:
- **Cards**: full-bleed photo tile with title + tag chips overlaid on a
  bottom dark gradient; a servings badge top-left. Maroon `#960000` identity.
- **Detail header**: two-column on wide screens — title/tags/times-strip/
  description on the left, hero photo on the right; stacks (hero on top) on
  mobile. (Changed from the mockup's full-width-hero-on-top.)
- Ingredients two-column, numbered step cards, download-YAML + favorite
  actions. Real look is Forui components themed to this palette.

## P3 — Auth — **done** (review record below, 2026-07-16)

Flutter half (2026-07-15): shared Dio (cookie credentials on web via
conditional import, X-Requested-With on every request, 401 interceptor →
signed-out); AuthRepository (me/setup/login/logout/change_password, users,
sessions, tokens); AuthCubit state machine (unknown/setup-required/signed-out/
password-change-required/signed-in) driving go_router redirects
(refreshListenable); screens per approved mockup: login (error + lockout
banners, remember-me), first-run setup, forced password change, settings
shell (sidebar/chips; Account + sessions, Users w/ temp-password reveal,
API tokens w/ one-time reveal), role-aware avatar menu. `/healthz` gained
`setup_required`; `/` serves `public/index.html` when a web build is bundled
(production-shaped same-origin serving; `apps/server/public/` gitignored).
Dev note: cross-origin dev (dart-define SALT_API_BASE) hits a Flutter-web
limitation — image fetches don't send cookies, so photos 401 → placeholder;
preferred dev loop is same-origin: `flutter build web` → copy to
`apps/server/public/` → run the server. Verified in-browser end-to-end on a
fresh instance: setup screen (auto-detected) → admin created → authenticated
grid with photos → settings (Account/sessions, Users, tokens tabs render) →
sign out (notice) → sign in. All 130+ server tests and app tests green.

Server (2026-07-15): migration 002 (users/sessions/api_tokens, hashes only at
rest); Argon2id (OWASP m=19456,t=2,p=1; PHC format; RFC 9106 vector pinned;
timing-equal dummy verify); auth middleware (cookie+bearer, role∩scope,
CSRF, forced-password-change); rate-limited login (5 fails → 1→15 min);
first-boot setup code on stdout; endpoints auth/{setup,login,logout,me,
change_password}, users CRUD + reset_password, sessions, tokens; all prior
endpoints now require auth (images Cache-Control now `private`). 130 server
tests green. End-to-end verified by hand on a fresh instance: setup-code
flow, cookie+bearer, CSRF 403, member forbidden from /users, temp-password
login → password_change_required → change → access, PAT read scope, lockout
429 (even with the correct password). docs/API.md updated. Workflow note:
both endpoint agents stalled at their final step; agent C's work was complete
on disk, agent D's half (users/sessions/tokens routes + tests + API.md) was
written by hand afterward.
Setup flow, sessions (cookie+bearer), CSRF, rate limiting + lockout, roles
(admin full / member read+personal), PATs scoped read|full, users CRUD, login UI.

Approved design (2026-07-15), reference `docs/mockups/p3-auth.html`
(artifact: claude.ai/code/artifact/931e1635-48a0-4876-a257-2e3ddabb6990):
login card w/ lockout state; first-run setup via one-time code from server
logs; settings shell (left tabs: You = Account/Users*/API tokens, Server
(admin) = Tags/Import/Backups/Nutrition); token one-time reveal; role-based
avatar menu. User decisions: sessions 7d unchecked / 90d sliding when
remembered; new users get an autogenerated temp password (shown once) with
forced change at first sign-in.

### P3 code review record (2026-07-16)

Run at last — P3 was the only phase whose review had never happened, which is
how the security-sensitive surface ended up the least examined. 7 lenses ->
7 claims -> 6 survived, 1 killed by the panel. Evidence-gated adjudication (see
`.claude/REVIEW-PROCESS.md`): 6 findings carried reproductions and took the
verify path; the 1 argued claim escalated and all 3 refuters killed it.

**Three lenses found NOTHING, which is the good news and worth recording:**
`pat-scope` (the role INTERSECT scope invariant holds — every one of the 24
route files is guarded, a `read` PAT cannot mutate, a member cannot reach an
admin action), `secrets-and-logging` (no token, password, recovery code or FDC
key reaches a log line, an error envelope or a URL), and `recover-and-setup`
(single-use is enforced in fact, the expiry is server-side, setup cannot be
re-run to mint a second admin). The critics confirmed no false positives among
the survivors and that sessions/PATs have no IDOR.

**Killed by the panel:** "no rehash-on-login path". Correct on mechanism, but
the Argon2id parameters are compile-time constants with no writer that could
produce a weaker hash, so the input is unreachable. 3/3 refuted.

**Survivors — all open, none fixed yet (several need a policy decision):**

| sev | finding |
|---|---|
| MED | **Admin password reset does not revoke the target's PATs**, while its own doc says it "signs the user out everywhere". Reproduced end to end: an attacker PAT returns 200, then 403 during the `must_change_password` freeze, then **200 again** once the victim completes the forced change. `recoverAdmin` already revokes tokens on the neighbouring path for exactly this reason. |
| MED | **`TRUST_PROXY=true` trusts `X-Forwarded-For` from any peer**, with no check that the socket peer is the proxy — so login rate limiting is bypassable in the README's own documented deployment. |
| MED | **"Remember me" is a no-op on web**: the cookie carries no `Max-Age`/`Expires`, so the 90-day sliding session dies when the browser closes. |
| MED | **The recovery code is a ~40-bit admin-granting secret stored as unsalted SHA-256** (8 chars over a 31-symbol alphabet = 31^8), which its own docstring's guarantee does not survive. |
| LOW | **Login CSRF**: `/auth/login` accepts any Content-Type, so a cross-site form can sign a victim into the attacker's account. |
| LOW | **No test pins the real `middleware()` chain** — a reorder that strips CSP/X-Frame-Options from the app shell keeps all 296 tests green. The cause is mechanical: `middleware()` hard-binds process globals, so it cannot be imported by a test without a real `initServer()`. |
| MED | **Availability was never a lens** (found by a critic): no lens asked whether an unauthenticated attacker can stop the server serving. |
| LOW | The deliberate login/recovery rate-limit split is defeated by a **key-namespace collision** (`recover|<ip>` vs `<ip>|<username>` in one flat map, username unvalidated) — a rider on the XFF finding, closed by the same fix. |

**Five are now fixed** (`769920d`, `79b2476`) — the three policy calls after the
user made them (revoke PATs on reset; peer-check `X-Forwarded-For` via the new
`TRUSTED_PROXIES`; lengthen the recovery code to ~59 bits), plus the two that
needed no decision (`Max-Age` on the remember-me cookie; `application/json`
required on request bodies). Each is mutation-checked, and the XFF work also
closed the older shared-bucket entry and the key-collision rider.

**The first fix was wrong, and the second review caught it** (`d95a9d6`). The
peer check shipped inert: the binary binds `anyIPv6`, so an IPv4 peer arrives
as `::ffff:172.17.0.2` and never matched the `172.17.0.0/16` the code's own
comment offers as the example. It compounded — `isSecureRequest` shares that
check, so the cookie lost `Secure` while the new `Max-Age` made it persist 90
days: strictly worse than shipping nothing. The test asserted
`isTrustedProxy("127.0.0.1")`, a string the author invented, and passed
throughout.

**Reviewing that fix (`d95a9d6`) found six more, all verified, and three were
the same defect as the original**: a load-bearing security guard with no test.
Deleting the `::ffff:` prefix loop (a hostile `2001:db8::ffff:172.17.0.2`
becomes the trusted proxy), deleting the peer check, or replacing
`isSecureRequest` with `=> false` each left **320/320 green**. The only
assertion on `Secure` in the whole repo was a NEGATIVE one, which a
permanently-broken implementation satisfies. Now fixed and mutation-proven at
335 tests: `secure_cookie_http_test.dart` drives the real login route over a
real socket and pins both routes to a `Secure` cookie; `trusted_proxy_test.dart`
pins each unmapping guard against an address chosen so only that guard stands
between it and a false match. `_asIpv4` also now canonicalises IPv4 from the
BYTES — dart:io echoes the input back, so `010.0.0.5` never matched
`10.0.0.5`, correct config failing closed in silence.

**Boot now reports config that looks set up and is not** (`configWarnings`,
extracted from `_initAuthRuntime` so it is testable at all): an entry that can
never match (`fd00::/8` — an IPv6 CIDR is unsupported — or a Compose service
name) was previously silent, because the only warning was gated on the list
being EMPTY. This also closes the recorded mirror case, `TRUSTED_PROXIES` set
with `TRUST_PROXY` unset. Verified on the rebuilt binary, which named the two
bad entries and left the good one alone.

**Both call sites are now pinned** (`#44`): the chain build moved to
`lib/src/app_pipeline.dart` as `buildAppMiddleware(handler, {config, database,
authRuntime, nutritionProvider})`, and `_initAuthRuntime` became the public
`initAuthRuntime({config, database, warn, announceSetupCode})` — both take their
collaborators as parameters instead of reading process globals, so a test drives
the real code. `middleware_test.dart` now assembles the production chain over a
socket (a reorder putting `securityHeaders` inside `spaFallback` turns the
deep-link CSP test red), and `trusted_proxy_test.dart` drives `initAuthRuntime`
with a captured sink (deleting the `configWarnings(...).forEach(warn)` wiring
turns the boot-warning test red). Both mutation-checked. `routes/_middleware.dart`
is now a thin delegator holding only the fixed dart_frog entry point. The
rate-limit key collision is closed with the XFF peer check.

**Availability — first pass, 2026-07-17 (task #42), PARTIAL.** The workflow run
was VOID: its finder worktrees were provisioned at `9497e68` (the deleted
Python tree), so most agents had no `apps/` to test — the recurring
worktree-provisioning bug, not a code result. The top leads were instead
measured BY HAND against a rebuilt server:

- **REFUTED — Argon2 does not stall the event loop.** 100 concurrent bogus
  logins (each pays the full 19 MiB / t=2 hash via `dummyVerify`), and
  `/healthz` stayed 2-50 ms throughout. The argon2 binding runs off-isolate;
  the `await` is real. A whole class of "cheap login floods the CPU" finding is
  dead.
- **REFUTED — no unbounded body buffering.** `readJsonBody` rejects on
  `Content-Length` before reading and aborts the stream past 2 MiB, so a 200 MB
  POST to `/auth/login` returns 422 with RSS *falling* afterward (the +137 MB
  in a first measurement was Argon2 residue from a preceding burst — a
  confounded probe caught by re-measuring on a fresh server).
- **FIXED — MED: a member could mint personal access tokens without bound.**
  Session logins are always full-scope so `requireFullScope` does not gate on
  role; a token row is permanent (revocation is an UPDATE, never a DELETE); and
  the create path re-read the user's whole list. Reproduced live (200 rows, no
  rejection). Now capped at 20 live tokens/user, and the create does a
  single-row read. `maxActiveTokensPerUser` in `token_handlers.dart`,
  mutation-checked.

**Second pass, 2026-07-17 — the review tool fixed, then re-run.** Once the
preflight gate closed the worktree bug (`#46`), the workflow ran clean and
reached the questions the void run had not:

- **FIXED — MED: a member can stall the whole server with a handful of
  ~500-byte search queries.** `GET /recipes?q=` ranks with FTS5 `bm25`, which is
  superlinear in OR'd terms, run synchronously in the one serving isolate.
  Measured on the corpus (and reproduced independently): 20 terms → 19 ms, 80 →
  210 ms, 320 → 2.7 s — doubling terms ~quadruples time; dropping the `bm25`
  ORDER BY takes an 80-term query from 210 ms to 0.5 ms, so ranking is the whole
  lever. Uncapped, 3 looping connections drove `/healthz` from 4 ms to ~480 ms
  (effective denial). Fixed by a `maxSearchTerms = 24` cap in the shared DSL
  parser (`dsl_parser.dart`), enforced as a parse error → 422. Verified on a
  live server: the 73-term attack now 422s in 7 ms; a real query is untouched;
  the worst capped query is ~30 ms and 3 connections hold `/healthz` at ~89 ms
  (degraded, not denied). Mutation-checked.
- **Critic swept four more modes, all bounded** — sync image reads are
  admin-gated to write, the recipe list caps `limit` at 100, the login username
  regex is anchored, and the parser did not blow the stack on adversarial input.
  Zero new findings.

**Residual — search rate limit added (`#47`), root cause still open.** The cap
killed the *quadratic*; a member sending capped ~30 ms queries on many
connections still added latency for everyone (linear, not quadratic). A per-user
request-RATE limiter (`RequestRateLimiter` in `rate_limiter.dart` — sliding
window, distinct from the login lockout limiter) now gates `GET /recipes?q=`:
`SEARCH_RATE_LIMIT` searches/min per user (default 60; `0` disables), returning
`429 rate_limited` with a `Retry-After` past that. Keyed on the authenticated
user id (search is auth-only), so it bounds any single caller's isolate share;
plain listing (no `q`) is never limited. Wired via a `provider<RequestRateLimiter>`
through the `#44` `buildAppMiddleware`. Unit- and integration-tested over a real
socket, both mutation-checked (limiter off-by-one; handler gate removed). This
caps the single-abuser case but does NOT remove the single-isolate limit — many
distinct users, or the true cure of moving the DB off the serving isolate,
remain out of scope.

**The two untested vectors are now driven and both benign (`#48`, first half).**
`availability_vectors_test.dart` drives real half-open sockets and the real
drain against the production chain — the thing #42's critic could only reason
about:

- **Slowloris — REFUTED as an event-loop DoS.** 300 half-open connections
  (partial headers, never terminated) held open → `/healthz` still answered in
  ~7 ms (vs a ~40 ms cold baseline). `connectionsInfo` counts them **`idle`, not
  `active`**: the async single-isolate server parks half-open sockets cheaply, so
  they never touch the serving isolate. The only residual is FD/connection
  accumulation, which (a) is fronted by the deployment's TLS reverse proxy and
  (b) is now bounded at the origin too: `CONNECTION_IDLE_TIMEOUT_SECONDS`
  (default 75, below Dart's 120 s; `0` disables) sets `HttpServer.idleTimeout`,
  and it was **measured** to reap a socket stalled mid-headers. Test asserts the
  idle-not-active structural property + the reap.
- **SIGTERM-drain — CONFIRMED, and made testable.** The drain loop was extracted
  from `main.dart` into `drainConnections` (`lib/src/shutdown.dart`, the `#44`
  pattern) so a test drives the real code. Verified: an in-flight request
  **completes** (status 200, real body) rather than being killed, the drain
  **blocks** until it finishes (a no-op drain that returns instantly is
  mutation-checked red), an idle/half-open socket does **not** extend the drain
  (reaped by the initial `close()`), and a request outlasting the bound is
  **force-closed** near the bound, not after the full handler (also
  mutation-checked). New config parse unit-tested.

**The single-isolate DB root cure — a SURGICAL search isolate (`#48`, second
half).** The residual after `#47` was that every synchronous `sqlite3` FFI call
runs on the one serving isolate, so a ranked `bm25` search blocks the event loop
while it runs. The cure moves *only the FTS ranked search* — the measured lever,
the only attacker-reachable heavy query — onto dedicated background isolate(s),
each owning its own read-only WAL connection. Everything else (admin-only writes,
imports which already run in `Isolate.run`, cheap by-id reads) stays synchronous.

- **Shape.** A `SearchService` interface (`lib/src/search/search_service.dart`)
  with two impls: `InlineSearchService` (synchronous, the pre-#48 behavior, kept
  for tests and `SEARCH_WORKER_ISOLATES=0`) and `IsolateSearchService` (a pool of
  workers, round-robined). Each worker opens `SaltDatabase.openReadOnly` (a WAL
  reader, `PRAGMA query_only`) and runs the unchanged `searchCards`. `RecipeCard`
  and `CompiledSearch` cross the isolate boundary by copy (verified). The handler
  (`listRecipes`/`_resolve`) went async and takes the service; parse+compile stay
  on the serving isolate (cheap, capped by `#47`). Wired through a
  `provider<SearchService>` and `buildAppMiddleware`, sized by
  `SEARCH_WORKER_ISOLATES` (default 1). Workers spawn AFTER the writer migrates
  and are disposed BEFORE it closes (readers before the checkpoint).
- **Correctness.** `search_service_test.dart` proves the off-isolate path is
  behavior-preserving on the whole real corpus — same rows, order, totals, and
  favorite flags as inline across text/scoped/OR/AND/calorie/paged/no-hit
  queries — including favorites written on the writer and read through a worker's
  separate WAL connection. Plus: concurrent-burst parity, SQLite-error
  propagation (not a hang), and a disposed-service guard. The parity suite is
  mutation-checked (a worker that drops `favoritesOnly` reddens it). A crashed
  worker respawns lazily (`onExit`); a stuck one is bounded by a per-request
  timeout. Real-process smoke: boots "Search running on N background isolate(s)",
  serves, and drains+disposes cleanly on SIGTERM.
- **The high-effort review found the cure was INERT in production, now fixed
  (`#48` review, 2 survivors of 7).** The 6-lens evidence-gated panel caught a
  **HIGH** the smoke test missed: the dart_frog entrypoint builds the handler
  chain (reading the `searchService` getter → the `InlineSearchService` fallback,
  since `_searchService` is still null) BEFORE the custom `run()` calls
  `initSearchService()`, and `buildAppMiddleware` captured that value — so every
  request ran search *inline on the serving isolate*, the pool spawned-but-unused,
  while the reassuring log line still fired. The smoke test booted and drained but
  never issued a `?q=` search, so it proved nothing about the request path. Fix:
  the `SearchService` provider now takes a *thunk* (`() => searchService`) and
  resolves it **per request**, so the post-build swap is honoured (reproduced
  before + after; mutation-checked end-to-end HTTP test in
  `search_isolate_wiring_test.dart`). The panel also confirmed a **MED** isolate
  leak — `ensureSpawned` had no in-flight guard, so two concurrent requests after
  a worker death double-spawned and orphaned a reader (now shares one respawn) —
  and a completeness-critic **MED**: a wedged (not crashed) worker was never
  evicted, poisoning the single default worker (a timed-out request now evicts +
  respawns it). Both resilience paths, previously untested (the review's LOW), are
  now mutation-checked. 4 findings were killed by the refutation panel.
- **Why surgical, not the full cure — the reasons, recorded.** The mainstream
  best practice ("don't run a synchronous DB on the serving isolate") is honored
  where it is *measured to matter*, which is the correct scope, not a compromise.
  The alternatives were weighed and rejected:
  - *Full async DB isolate* (all ~60 methods async through one DB isolate):
    complete but a rewrite of the entire data path with high risk, and — to be
    real best practice — it would mean adopting a library (`drift`/`sqlite_async`)
    over the deliberately hand-written raw-SQL layer, discarding an architecture
    decision in `CLAUDE.md`. Poor ROI: writes are admin-only and imports already
    run off-isolate, so there is no measured problem there.
  - *Multi-isolate serving* (N serving isolates, `shared` socket): spreads CPU
    but each isolate gets its own copy of the in-memory guards — the login-lockout
    and search rate limiters, session/setup state — so a per-user limit enforced
    per-isolate becomes N× looser and login lockout is bypassable by hitting
    different isolates. A security regression; rejected.
  - *Accept the residual*: defensible (acute risk capped, search auth-only, small
    admin-created user base), but the user chose the surgical cure.

**The token-row residual is closed (`#45`).** The active cap bounds *usable*
tokens, but a mint+revoke loop still grew the table with permanent revoked rows.
The user chose a retention window: daily housekeeping (and every boot) now
deletes revoked rows older than `API_TOKEN_RETENTION_DAYS` (default 90; `0`
keeps them forever) via `deleteRevokedApiTokensBefore`. That bounds the table —
and with it the unpaginated `GET /tokens` list, whose size is now
active (≤ 20) + revoked-within-window — so no separate pagination change was
needed. DB prune + config parse are unit-tested, the comparison mutation-checked.

**The P3 `middleware()`-order residual is closed** (`#44`): the chain moved to a
parameterised `buildAppMiddleware` in `lib/`, the test now drives the real
production chain over a socket, and the reorder that strips the shell's CSP is
mutation-checked red. Same refactor made the boot-warning call site testable.

## P4 — Search + tags — **done** (core in `ffb833a`, 2026-07-15; the tag-style editor shipped against the approved `docs/mockups/p4-tags.html`)

Server: `fts_compiler.dart` compiles the parsed DSL AST to FTS5 MATCH —
user terms only ever become quoted string literals (injection-proof by
construction); scope→column map; calories constraints collected separately
(AND-only, 422 under `or`); `searchCards` orders by bm25;
`GET /api/v1/recipes?q=` runs it (parse errors → 422); `GET /api/v1/tags`
(counts + styles), `PUT /api/v1/tags/{name}/style` (admin/full/CSRF;
validated Lucide name + `#RRGGBB`); migration 003 `tag_styles`. Gate
`search_corpus_test.dart` seeds all 1,198 corpus recipes and checks
grep-derived counts (`tag:dessert` = 214 exact; stemming-aware bounds for
word searches). App: nav `_SearchField` → `/search?q=`, SearchPage on the
shared RecipeGrid ("N RESULTS · QUERY" eyebrow), syntax-help dialog
documenting the decided semantics, tappable detail-page tag chips.
Verified in-browser: `tag:dessert` → "214 RESULTS" grid. Remaining for P4
close-out: styled TagChip rendering + Settings → Tags editor — mockup
published for approval (2026-07-15):
`docs/mockups/p4-tags.html` (artifact
claude.ai/code/artifact/36b39bb6-c210-4987-97cb-1b1b1a6e3010 — icon +
text/bg colors, presets, live preview, real dessert tag).
Phase review: ran 2026-07-15 together with the P5 review (dedicated
finder over the `ffb833a` diff); findings recorded below with P5's.

Tag-style editor UI shipped 2026-07-15 (mockup approved same day):
styled `TagChip` everywhere (Lucide icon + text/bg colors from
`GET /api/v1/tags`, loaded app-wide on sign-in via `TagStylesCubit`,
default rose chip until styles arrive or when a tag has none);
Settings → Tags tab per the approved design — filter/sort, live chip
previews, inline editor (searchable icon grid over the full generated
Lucide catalog `lucide_catalog.g.dart` [1,991 icons, regenerated by
`apps/app/tool/gen_lucide_catalog.py`], 8 preset pairs, hex fields with
validation, page/photo-tile preview, save/clear). Package decision:
`lucide_icons_flutter` (the package lucide.dev points Flutter users at) +
`file_picker` for editor photo uploads. Browser-verified: styled `dessert`
(cake-slice + raspberry) in the editor → chips restyled on grid tiles,
search results, and the detail page. **P4 complete.**

## P5 — Editing + export + reconciliation + backups — **done** (2026-07-15)

Editor/library mockup `docs/mockups/p5-editor.html` (artifact
claude.ai/code/artifact/10b4f9c8-e983-46c3-86d0-19871b275d07) approved
2026-07-15; Flutter half shipped the same day:
- **Editor** (`/new`, `/r/:slug/edit`; admin-only route guard + hidden
  affordances): raw-first ingredient rows with debounced
  `parseIngredientLine` and parsed/check/no-amount/manual chips,
  expandable structured panel (amounts table with measure/quantity/unit/
  approx/primary, item/prep, re-parse + hand-edit lock), drag-reorder for
  rows/headers/steps, group headers, bulk **Paste a list…** dialog with
  live parse preview (`Header:` lines become groups), step cards with
  optional labels, photo upload (`file_picker`) + from-URL + credit
  (photos enabled after first save — a new recipe has no id yet), danger
  zone delete with confirm, dirty tracking (title-bar dot, save bar,
  discard-changes confirm on Cancel/back), save → detail navigation.
  Merge-semantics payload: the editor sends exactly the editable keys, so
  times/subsections/techniques survive untouched.
- **Favorites & notes**: heart toggle on detail (optimistic, SnackBar on
  failure), private My-notes card (view/edit, "only you" badge), heart
  badges on grid tiles (tap = unfavorite, optimistic), `/favorites` page,
  avatar-menu entries (Add recipe [admin], My favorites).
- **Settings → Library** (admin): rescan with report rendering (in-sync /
  updated/added/re-exported/skipped/conflict lines), backups table
  (create with include-photos option, download via browser, delete with
  confirm).
Browser-verified end-to-end on the real library: create via paste dialog
→ YAML appeared at `library/my-recipes/recipes/<id>.yaml`; edit (tag add)
→ export rewritten with `- celebration`, tag appeared in Settings → Tags;
favorite + note round-trips; favorites page; rescan clean over 1,198
files; manual backup; delete → row + YAML gone with an automatic
`before-delete` backup. Two real bugs found by the walkthrough and fixed:
unkeyed BlocProviders on parameterized routes (navigating detail→detail
kept showing the old recipe under the new URL — detail + editor now keyed
by slug, matching SearchPage), and the tag input dropping half-typed text
(now commits on blur, not just Enter). UI review record below.

### P4/P5 UI code review record (2026-07-15)

Three finder angles over the Flutter diff (state-management correctness /
API contract / UX-robustness+quality): 27 raw findings, 17 unique after
cross-angle dedup — the angles independently converged on the top two.
**All fixed except one documented deferral**:

- **Typing loss (HIGH, found by all three angles)**: ingredient raw text
  was committed to state only on a 350ms debounce, so a fast Save (or the
  leave-check) could silently drop the last keystrokes, and any other
  row's state emit could clobber a focused field via `didUpdateWidget`.
  Fixed structurally: raw text now commits to the cubit synchronously on
  every keystroke (only the *parse* is debounced), and `_BoundField` never
  syncs state into a focused field.
- **Note wipe (HIGH, all three angles)**: toggling Favorite emitted a
  detail copy whose `copyWith` cleared the private note by default — the
  note vanished from view and could be permanently overwritten. `copyWith`
  now preserves the note unless explicitly cleared.
- **Curated-data protection**: typing in a loaded line whose structured
  fields differ from parser output (human-curated corpus lines) no longer
  silently replaces them — such lines load locked (`manual` chip);
  re-parse is explicit.
- **Async hygiene**: `isClosed` guards after every await in Editor/Detail/
  List/TagStyles cubits (leaving a page mid-request threw StateError);
  list cubit now merges pages/reverts against the *latest* state instead
  of pre-await snapshots (interleaved unfavorite + pagination could
  resurrect cards or skip a page); favorite toggle has an in-flight guard.
- **Save/upload race**: Save is blocked (and disabled) during photo
  uploads, and the PUT only includes the `images` block when the credit
  actually changed — hero/gallery are owned by the image endpoints, so
  merge semantics can no longer unlink a just-uploaded photo.
- **Contract/UX**: per-request timeouts for backup (10 min) / rescan
  (5 min) / uploads (5 min) instead of the global 20s; browser/system back
  now gets the discard confirm (PopScope, best-effort on web); a failed
  note save keeps the editor open; first added amount defaults to primary;
  tag input keeps focus on Enter; confirm dialogs focus their safe action;
  favorites page has its own empty-state wording; group/step label width
  caps actually apply; the three copies of the Dio→RepositoryException
  mapping collapsed into one shared `apiGuard`; status ok/warn/err colors
  centralized in `SaltColors`.
- **Deferred**: every keystroke rebuilds the editor page (scaffold-level
  `context.watch`) — measured as imperceptible at this form size on
  desktop web; revisit if the editor grows column layouts or the form gets
  hundreds of rows.

Post-fix verification: analyzers clean, 357 tests green, web rebuilt, and
a live regression pass against the running server (raw-line edit → save →
YAML export; corpus file copied over the export → rescan → file won and
was normalized back to canonical v2).

Server (all tested against real corpus data; 216 server tests green):
- **Ingredient parser** (`salt_shared`): Dart port of the Recipe
  Extraction `ingredient_parser.py` + leading-quantity recovery, validated
  line-by-line against all 16,510 corpus ingredient lines — 99.79%
  primary-amount agreement, 99.1–99.4% item/prep; 98.6% of disagreements
  are self-flagged by the `parsed/check/none` confidence signal. Corpus
  agreement test enforces dated floors.
- **CRUD**: `POST/PUT/DELETE /api/v1/recipes` (admin ∩ full + CSRF).
  Create generates `manual-<date>-<slug>` ids under library source
  `my-recipes`; PUT has merge semantics (present keys replace, null
  clears, absent untouched) with stable slugs; server renumbers steps,
  derives `serves`, normalizes tags; caps guard against balloon documents.
  Every save exports canonical YAML atomically.
- **Reconciliation**: save-time conflicts keep the hand edit as
  `<id>.conflict-<ts>.yaml` (DB wins); `scanLibrary` (boot +
  `POST /api/v1/library/rescan`): clean hand edit wins + file normalized
  to canonical, malformed skipped with reason (DB stays), missing exports
  re-materialized, hand-dropped new files imported, conflict copies
  surfaced; report persisted (`GET /api/v1/library`).
- **Backups**: streamed tar.gz (library YAML + `VACUUM INTO` snapshot) via
  `package:archive`; images excluded by default (`include_images` for full
  copies); triggers: manual endpoint, before every recipe delete, daily
  timer (+boot catch-up); retention 14; strict name pattern doubles as
  path containment for download/delete.
- **Favorites & notes** (migration 004): per-user, DB-only;
  `PUT/DELETE .../favorite`, `GET/PUT/DELETE .../note`;
  `?favorites=true` filter; cards/detail carry the caller's flag+note.
  Read-scope PATs may write personal data (documented P3 exception).
- **Images**: `POST .../images` raw-body upload (magic-byte JPEG/PNG/WebP,
  25 MB cap enforced while streaming, server-generated names) and
  `POST .../images/from_url` (SSRF guards: scheme, public-address DNS
  validation incl. IPv4-mapped IPv6, per-hop redirect re-validation,
  content-type + magic bytes, size/time caps).
- **Legacy v0 importer**: `--legacy` (auto-detected `_recipes/` layout)
  maps the old Flask format to schema v2 (description→background,
  prep/cook/ready→times, flat ingredients→parser-structured lines,
  image/imagecredit, source URL; Edamam calories dropped loudly); tested
  against the real sample recipe in `saltToTaste/sample/`; idempotent.

### P4 + P5 code review record (2026-07-15)

Three finder angles over the P5 diff (security / correctness /
API-contracts+tests, 20 raw findings) plus a dedicated finder over the P4
commit `ffb833a` (11 findings — P4's own review had been skipped);
triaged inline, 3 cross-angle duplicates. **All confirmed findings fixed**,
221 server tests green after fixes:

- **Security**: backup *download* now requires full scope (the archive
  holds the DB snapshot — credential hashes/private notes — which no other
  endpoint returns; a leaked read PAT could have exfiltrated it);
  `readJsonBody` now enforces a 2 MB cap *while reading* (no JSON body
  could previously balloon memory before field-length checks); FTS terms
  with control characters (NUL crashed FTS5 into an opaque 500) are 422s;
  `q` capped at 512 chars (CPU DoS); SSRF fetch re-validates the socket's
  actual remote address after connect (narrows the DNS-rebinding TOCTOU to
  one side-effect-free GET; remaining sliver documented).
- **Correctness**: legacy-import ids now derive from the unique *file name*
  (duplicate titles silently overwrote each other — verified empirically by
  the reviewer) and `extracted_at` from the source file's mtime (a
  wall-clock date made every later-day re-run an "update" that clobbered
  in-app edits); the scan refuses duplicate ids across source dirs (copies
  fought over the DB row on every scan, churning forever); all three
  import/scan paths resolve slug collisions *before* encoding (DB doc,
  content hash, and exported YAML could disagree); conflict copies and
  backups uniquify same-second names (a preserved hand edit could still be
  overwritten); backup listing/pruning orders by real creation time (name
  sort misordered same-second `-N` archives, pruning newer before older);
  conflict-copy classification uses the exact generated shape (an id
  containing ".conflict-" was permanently misclassified);
  `attachRecipeImage` validates the merged document (40-image gallery cap
  was bypassable upload-by-upload, then bricking every later PUT) and both
  image routes validate `role` before writing bytes (no orphan files).
- **P4 search**: separator-only terms ("mac & cheese"'s `&`) are dropped as
  noise instead of AND-ing the whole query to zero results; bm25 ordering
  gained a title tiebreaker (equal scores are the norm for tag queries;
  OFFSET pagination needs a stable order); `PUT /tags/{name}/style` 404s
  for tags no recipe carries; detail-page chips escape quotes/backslashes
  when building `tag:` queries; resubmitting the same query on /search now
  refreshes in place (was a visible no-op); four committed `.DS_Store`
  files untracked + gitignored.
- **Tests strengthened** (reviewer-confirmed gaps): favorites filter now
  proven to *narrow* (second unfavorited recipe; per-user independence;
  `favorites=true&q=` covers the search-path SQL); 404/422/405-with-Allow
  negative paths for every new endpoint; backup test restores `salt.db`
  from the archive and queries it (was only checking the entry name);
  compiler tests pin the decided scope-binds-one-term semantic, noise-term
  dropping, control-char 422, and the handler-level parse-error → 422
  mapping.
- **Deferred with rationale**: `tag:` scope matches at token level via the
  space-joined FTS column, so a *multi-word* tag phrase could match across
  two adjacent tags — latent (corpus has only single-word `dessert`);
  proper fix is relational `tag:` compilation, scheduled with the tag
  editor. DNS-rebinding beyond the post-connect check: accepted risk for a
  self-hosted admin-only endpoint, documented in code.
- **Ingredient-parser follow-up** (from the contracts angle): the three
  drifted unit vocabularies became one `_unitVocabulary` table everything
  derives from; `fluid ounce`/`fl oz` parse as a real volume unit;
  unit-like-but-unknown tokens flag `check` instead of silently parsing as
  count; exact same-measure parentheticals (`1 cup (240 ml) milk`) become
  secondary amounts. Corpus floors re-verified (99.76% primary agreement;
  the only lines whose parse changed are seven champagne-cocktail
  fluid-ounce lines the Python extractor itself had misparsed — the Dart
  parser now reads them correctly). 121 salt_shared tests green.

## P6 — Nutrition (USDA FDC) — **done** (2026-07-15)

Nutrition mockup published for approval (2026-07-15):
`docs/mockups/p6-nutrition.html` (artifact
claude.ai/code/artifact/961cb020-f089-4d3d-8411-6b1db96f5cd0): classic FDA
label in the detail right rail with match-transparency badge + empty/stale
states, the per-ingredient review sheet (confirm / re-pick / set grams /
skip with gram-source provenance), Settings → Nutrition (write-only key,
bulk compute progress), and the `calories:` search strip.

Server (user's real api.data.gov key; 235 server tests green):
- Migration 005: `fdc_search_cache`/`fdc_food_cache` (the vocabulary
  repeats — a recipe re-compute is request-free), `ingredient_matches`,
  `recipe_nutrition` (calories denormalized + indexed for search),
  `nutrition_jobs`.
- `UsdaFdcProvider`: key read live from settings (write-only API,
  masked reads, sent as the `X-Api-Key` HEADER so it can never hit a log),
  token bucket 900 req/hr with FIFO waits, 429 backoff, timeouts.
- Matcher: normalization (stop-words, parentheticals, water/ice matched
  locally for free, FDC-vocabulary synonyms: unsalted→"without salt",
  confectioners→powdered, bittersweet/semisweet→dark), token-overlap
  ranking with Foundation/SR-Legacy bonuses and modified-form penalties
  (egg *white*, *decaf*, *drink mix*, *syrup* lose to the plain form
  unless asked for).
- Gram resolver in confidence order: printed weight direct (incl. the
  secondary of ATK's dual amounts — flour 8¾ oz → 248.06 g exactly),
  volume → the food's own portions → ~55-staple density table, count →
  piece weights; ranges take midpoints.
- Real-FDC quirks discovered by testing with the live API and handled:
  search returns superseded records whose detail endpoint 404s (the
  search payload's own nutrient list stands in — portions lost only);
  some records omit whole macros (Foundation butter has no energy or
  saturated fat!) — macro-complete candidates are preferred and missing
  energy derives via Atwater 4/9/4.
- Aggregation → the legacy app's ~30-nutrient panel with current FDA
  Daily Values; per-serving basis defaults to parsed serves-min, editable
  (instant recompute). Status complete/partial + read-time staleness via
  an ingredients hash. Overrides (confirm/re-pick/set-grams/skip) persist
  through re-matching.
- Endpoints: settings/fdc_key, nutrition GET/PUT, compute, matches
  GET/PUT, bulk job + progress (failures logged per recipe, never
  silent). `calories:` filter + ascending ordering LIVE in search.
- Tests against RECORDED REAL FDC responses
  (`test/fixtures/fdc/`, regenerated by `tool/record_fdc_fixtures.dart`
  with `SALT_FDC_KEY`): the P6 gates — Bundt flour/sugar matched by
  printed weights; review flow (12/13 → skip garnish → complete);
  overrides survive; cache eliminates repeat searches; serving-basis
  rescale; `calories:` filter/order incl. combined text query.
- Live acceptance on the dev instance with the real key: key stored via
  the API (masked round-trip), Bundt computed in 21 s cold — 466 kcal,
  sat fat 10.3 g (51% DV), cholesterol 127 mg (42% DV) — garnish skipped
  via the API → complete; `calories:<500` returns exactly the Bundt,
  `calories:<400` honestly empty.

P6 server review (3-angle, 2026-07-15): 19 findings, 13 unique, all
fixed (244 tests green):
- **HIGH — staleness laundering** (empirically confirmed): a serving-basis
  PUT or match override after an ingredient edit recomputed against the
  edited recipe and stamped its fresh hash, silently clearing `stale`
  with wrong totals (orphaned match rows could even yield "13/12
  matched"). Now only `matchAndCompute` stamps the current hash
  (`freshMatch`); plain recomputes keep the stored hash, filter match
  rows to live positions, and clamp `matched_count`. HTTP regression
  test: edit → basis change stays `stale` → compute clears it.
- Match rows whose stored `raw` no longer equals the line's text are
  treated as unreviewed by the matches GET and reset by overrides — a
  pre-edit decision (or its hand-set grams) never silently applies to
  new text.
- `GET …/matches` candidates are now cache-only: a member read can never
  spend the FDC budget or block on the rate limiter.
- Token bucket: interactive provider caps rate-limit waits at ~30s
  (`422` with an explanation) while the bulk provider waits unbounded —
  two `UsdaFdcProvider` instances sharing one bucket; the response body
  read got its own timeout; "FIFO" doc claim softened (poll-based, only
  approximately ordered).
- Bulk job: yields the event loop between recipes (fully-cached streaks
  starved interactive requests); jobs left `running` by a crash are
  marked `failed` at boot (they polled as running forever).
- `searchCards` always LEFT JOINs `recipe_nutrition`, so text-only
  search results carry `calories_per_serving` for the tile badge.
- Grams-only override on a line with no matched food → `422` (was a
  silent nothing-contributes no-op).
- Portion matching via free-text description now requires a parseable
  leading amount ("0.25 cup" scales; bare "cup, sifted" is rejected —
  gramWeight-per-unknown-amount quadrupled some estimates).
- Serving-basis PUT: permission checks before existence (joins the 403
  matrix), `NutritionProviderException` → 422, `serves: 0` basis guard.
- Tests: serving-basis PUT added to the permission matrix;
  `FixtureProvider` moved to `test/support/fdc_fixtures.dart`;
  success-path HTTP tests (compute → label → basis → review → stale
  lifecycle) over recorded real FDC data; TokenBucket wait-cap unit
  tests.

Flutter UI (mockup approved 2026-07-15; browser-verified same day on the
dev instance against the real computed Bundt data):
- `NutritionRepository` + `NutritionCubit` (keyed by slug next to the
  detail cubit; compute uses a 5-min receive timeout).
- `NutritionPanel`: classic black-on-white FDA label (deliberately
  theme-independent — the regulation label IS the design), match
  transparency badge (green complete / amber review), empty states
  (admin Compute button vs member notice), stale banner with Recompute.
  Wide: right rail under the hero. Narrow: after the content with the
  badge ABOVE the label (approved mobile layout).
- Review sheet dialog: per-line provenance (matched food, data-type
  chip, grams + source: weight ✓ direct / household portion / density
  est. / piece est. / set by hand), confidence pills, admin actions
  Confirm / Change… (ranked candidate picker) / Set grams… (hidden for
  rows with no matched food — the server 422s those) / Skip / Include
  again, and the per-serving basis stepper (live rescale verified:
  12→13 recomputed 466→430 kcal instantly).
- Settings → Nutrition (replaces the "soon" placeholder): write-only FDC
  key (masked pill + Replace flow, never re-read), bulk "Compute all
  missing" with 2s job polling, progress bar, failure log toggle, and
  the serving-basis explainer.
- Recipe tiles: dark card badge "466 kcal" beside the servings badge
  once computed — text-only searches carry it too (server LEFT JOIN
  fix).

P6 UI review (3-angle: correctness / mockup fidelity / robustness,
2026-07-15): 30 findings, all triaged; 20 fixed, the rest recorded below.
Fixed highlights:
- `copyWith(matches: null)` was a no-op (null means "keep"), so a
  recompute could never invalidate the cached review-sheet rows —
  actions could target lines the server had re-matched. Now an explicit
  `clearMatches` flag.
- An override whose follow-up label refresh failed threw away the
  server-persisted match list; now the fresh rows are emitted before the
  label GET, and its failure says "Saved, but refreshing failed".
- One transient poll failure permanently killed bulk-job progress
  tracking (and the job id with it); polling now rides out blips and the
  active job id survives settings-tab switches (module-level, re-attach
  on mount). The 409 "already running" message actually reaches the
  user now (`conflict` added to the apiGuard passthrough codes).
- Review sheet: a failed load showed an infinite spinner — now an error
  with Retry; per-open `TextEditingController` leak fixed; phones get
  the spec'd full-height bottom sheet; header gained the summary line
  ("13 lines · 12 matched · 1 skipped · computed …"); Foundation
  data-type chips highlight green.
- Label: Recompute hidden from members; badge is the mockup's bordered
  pill (alert triangle, chevron, full-width on mobile); the green state
  now also requires zero unreviewed low-confidence matches (new
  `low_confidence` field in the nutrition GET); FDA details ("Includes
  Xg Added Sugars", italic *Trans* only, bold Amount-per-serving, black
  rules); empty state matches the mockup copy without double-heading
  the narrow layout.
- `compute()` now carries a CancelToken cancelled on cubit close (was
  holding a browser connection up to 5 min after navigating away).
Deliberate deviations (recorded, not bugs): the review sheet keeps the
stacked row anatomy at all widths (the mockup's desktop 5-column grid
presents the same data; revisit if it grates), grams edit stays a
dialog, no free-text FDC search in the re-pick list (needs a new
endpoint — P7 candidate along with bulk Pause), no sheet footer
buttons (totals recompute on every action, Close is the header X).


## P7 — Settings + import UI + Docker — **done** (2026-07-15)

Server half (built, 254 tests green):
- SPA deep-link fallback middleware: non-API extension-less GET 404s serve
  `public/index.html` (API/`/healthz`/`/images` and asset misses keep
  their JSON 404); sits outside the error handler, inside the logger.
- Security headers on every response (`nosniff`,
  `Referrer-Policy: same-origin`) + CSP/`X-Frame-Options: DENY` on HTML.
- SIGTERM/SIGINT graceful shutdown: drain (5 s bound, then force —
  corrected 2026-11-13, v109 W17: this line said "8s"; the bound is 5 s in
  main.dart since the P7 commit 8844cc5 and no commit held 8), stop
  the backup timer, close SQLite (WAL checkpoints away — clean next
  boot). `isSecureRequest` (X-Forwarded-Proto behind TRUST_PROXY) already
  existed from P3.
- Import jobs API: `IMPORT_DIR` allowlist root (default
  `DATA_DIR/import`, auto-created), `GET /api/v1/import/candidates`
  (v1/legacy detection, depth ≤ 1), `POST /api/v1/import {path}` with
  canonical containment (traversal/symlink escapes 422; folder names
  with spaces — the real corpus — allowed), job runs in `Isolate.run`
  with its own DB connection + throttled per-file progress,
  `GET /api/v1/import/jobs/{id}`, orphaned `running` jobs failed at
  boot. Migration 006 extends the 001 `import_jobs` table (legacy /
  imported / updated columns). Permission matrix extended.
- Tests: real corpus files as the v1 root and the legacy app's shipped
  sample as the v0 root inside a temp import dir — candidates,
  containment negatives (incl. symlink escape), end-to-end job to done,
  idempotent re-run, legacy auto-detect + v2 mapping, failed-job
  visibility, boot reconciliation; SPA fallback + header tests in the
  middleware suite.
- `Dockerfile` (repo root): 3 stages (cirruslabs Flutter 3.44.0 web build →
  dart 3.12.2 dart_frog AOT via workspace resolve minus apps/app →
  bookworm-slim with libsqlite3-0/ca-certificates/tzdata, non-root
  `salt`, VOLUME /data, compiled `/app/healthcheck` probe — no curl in
  the image); `.dockerignore`. Three real-world fixes found by the
  container walkthrough: bookworm ships only `libsqlite3.so.0`
  (unversioned symlink added, arch-agnostic); dart_frog wires its
  static handler only when `public/` exists at BUILD time (`mkdir -p
  public` in the server stage); the Flutter engine defaults to Google
  CDNs for CanvasKit/Roboto, which the same-origin CSP rightly blocks —
  web builds now use `--no-web-resources-cdn` (fully offline app,
  matching the hard-local-copy goal; CLAUDE.md dev command updated).

Container walkthrough (real image, corpus mounted `:ro`): first-boot
setup code → admin created → `import/candidates` detects the 1,198-file
ATK root → `POST /import` runs to `done` (1,198 imported, 0 warnings) →
idempotent re-run → traversal `../etc` rejected → deep-link
`/r/rich-chocolate-bundt-cake` refresh boots the app under the CSP →
`docker stop` drains and logs "Shutdown complete" → volume holds only
`salt.db` (no `-wal`/`-shm`) → restart persists 1,198. Image 243 MB.

P7 server review (3-angle: correctness/concurrency, security,
robustness/ops; 2026-07-15): 262 tests green. Fixes applied:
- **Drain was a no-op** — `HttpServer.close(force:false)` completes when
  the listen socket closes, NOT when active requests finish, so `exit(0)`
  killed in-flight handlers (a committed save the client never learns
  about). Now polls `connectionsInfo().active` to a 5s bound before
  force-close.
- **Existence oracle** — `resolveImportPath` accepted absolute paths and
  resolved them on disk before the containment check, so distinct error
  strings for `/etc/passwd` vs `/etc/nonexistent` leaked host-path
  existence. Added a purely lexical `_lexicallyInside` gate BEFORE any
  filesystem access.
- **Dotted recipe slugs** — the SPA fallback's "dotted last segment = a
  missing asset" rule broke deep links to hand-edited slugs like
  `st.-louis-…`; `/r/` paths are now exempt.
- **Unreadable dirs bricked candidates** — a root-owned 700 child in a
  `:ro` mount threw `PathAccessException` → 500 for the whole listing;
  per-child and top-level `listSync` are now try/skip.
- **`.yml` count mismatch** — candidates counted `.yml` files the v1
  importer ignores (silent 0-import); v1 counts `.yaml` only now.
- **SPA read race** — the fallback (outside the error handler) read
  `index.html` unguarded; a mid-redeploy `rm`/`cp` window threw an
  unenveloped 500. Wrapped in try/catch → falls through to the 404.
- **Ops**: job log capped at 500 warnings (+ "N more" note) so the
  polling UI can't re-download an MB-scale array; Dockerfile restructured
  (pubspecs+lockfile before sources for cache; `--enforce-lockfile`;
  `dart_frog_cli` pinned to 1.2.14; `HEALTHCHECK --start-period=120s
  --retries=5` for big first-boot scans); `.dockerignore` adds
  `.claude`/`.DS_Store`.
- Tests added: HTTP-level import success paths (candidates shape, 202 +
  job poll to done, 409 single-flight race, 422 non-string/outside path,
  404 unknown/non-numeric job id) and SPA fallback with a query string +
  dotted slug.

Import wizard mockup approved 2026-07-15 (`docs/mockups/p7-import.html`)
and built as Settings → Import (`import_tab.dart` + `import_repository.dart`,
replacing the "Import — soon" placeholder):
- Detected source-folder rows (kind chips: Recipe Extraction teal /
  Legacy v0 amber), per-row Import button, one import at a time (others
  disable while a job runs), Refresh, empty state with the server's real
  import path, and the explainer. Terminal summary + expandable warning
  log (capped at 60 lines inline, plus a "N more" pointer). Job polling +
  cross-tab re-attach mirror the Nutrition tab's bulk-compute idiom.
- Mobile (< 720px): the Import button drops full-width under the name so
  long folder names aren't squeezed (approved section-4 layout).
- Browser-verified end to end against a real import dir (ATK corpus
  files + the legacy app's sample): candidates detected, import → live
  progress → terminal summary, the warning log renders, idempotent
  re-run skips, desktop + mobile.

**Font regression fixed (found during the Import walkthrough):**
`--no-web-resources-cdn` (added for the offline container) leaves
CanvasKit unable to resolve generic CSS font families, so every
`fontFamily: 'monospace'` and the FDA label's `'Helvetica'` rendered as
INVISIBLE text (the import log and mono paths were blank). Bundled
RobotoMono (Apache-2.0, from the Flutter cache) and repointed all
`monospace` usages (import_tab, nutrition_tab, secret_reveal,
search_page) to it; the FDA label drops `'Helvetica'` for the bundled
Open Sans. This was a latent regression across P4/P6 UI, not new to P7 —
it only surfaced because the offline build changed CanvasKit's font
fallback.

## P8 — Parity audit + cutover — **done** (2026-07-15)

- **Parity audit** (`docs/PARITY.md`): every user-facing feature of the
  legacy Flask app inventoried and verified against the v2 codebase by an
  independent multi-agent pass (parallel verifiers over feature groups +
  a completeness critic reading the whole old app). Result: full
  functional parity — all 19 features covered/improved, plus search
  (fully present, added to the matrix). Only intentional differences (no
  anonymous/no-auth mode, always-on backups with fixed retention 14,
  Edamam→FDC, API-key→PATs, Font Awesome→Lucide) and one minor known gap
  ("Save and add another" bulk-entry button — not carried over).
- **Cutover**: legacy `saltToTaste/` Python tree removed (git-recoverable;
  its one v0 recipe preserved as
  `apps/server/test/fixtures/legacy-v0/`, the two legacy-importer tests
  repointed there). Legacy `Dockerfile`/`saltToTaste.py`/`requirements.txt`
  deleted; the P7 `docker/Dockerfile` promoted to the repo root (built
  with `docker build .`). CLAUDE.md + tracker updated. All suites green
  after removal (server 262, salt_shared 121, app 2).
- **README** rewritten for v2 (quickstart, config, import, dev).
- **Forui upgrade pass**: 0.24.0 is still the latest published release;
  the exact pin is retained deliberately (pre-1.0, breaking changes can
  land in minor versions). No upgrade needed.

## Admin pages (post-P8 backlog) — **done** (2026-07-17)

Two admin-only pages beyond parity, both mockup-first:

- **Recipe review** (profile-dropdown, admin only): a recipe DATA-QUALITY
  report — NOT a security audit; the backlog's "audit" name was a misnomer.
  Six checks in an extensible registry (no instructions; unparsed ingredients =
  a quantity+unit line with no parsed amount; incomplete nutrition; no nutrition
  data (separate category); extraction warnings; no servings) run over the whole
  library. The server owns the check ids + labels + descriptions and ships them
  in the DTO, so the app documents itself. `GET /api/v1/admin/recipe_review`;
  422 on an unknown issue filter; whole-library counts, paginated item list.
- **Logs viewer** (Settings → Server → Logs, admin only): a persistent,
  file-backed store — one JSON line per record under `<dataDir>/logs/`, rotating
  to a single `.1` at `LOG_MAX_BYTES` (default 4 MiB). Chosen over the initial
  in-memory ring buffer (the user wanted comprehensive logs from a real store)
  and over a DB table (avoids mid-transaction write contention); it's the same
  stream stdout gets, persisted where the endpoint can read it. Secrets redacted
  on ingest (defence-in-depth — the setup + recovery codes go straight to
  stdout, never through the logger). `GET /api/v1/admin/logs` (+ `/export` text
  download). The request logger now skips `/healthz` + the viewer's own poll
  (self-referential flood) and stamps the proxy-aware client IP on the http line.

### Admin-pages code review record (2026-07-17)

Evidence-gated review (base `5cde892`, 4 lenses + 3 critics): the correctness,
security and test-quality lenses found nothing; the two availability findings
(one issue) and three critic gaps all traced to the #48 anti-pattern — heavy
synchronous work on the single serving isolate — plus two robustness holes. All
admin-only / post-auth. Fixed in `fc49517` + `596f7a3`:

| area | issue | fix (measured) |
|---|---|---|
| Logs poll | `query()` re-parsed both full files every 3s Live poll | tail bound (512 KiB): **86ms → 11ms** |
| Logs filter | a full-history search would reintroduce the block | off-isolate `queryFull` (`Isolate.run`): **86ms → 0.1ms** main-isolate; client sends `scan=full` only when a filter is active |
| Recipe review | whole-library decode re-run per page/filter | memoized behind a DB fingerprint (recipe+nutrition counts, `max(updated_at)`) |
| Log write | `add()` synced per record + no failure guard | dir created once; write wrapped (best-effort — never throws into the root zone) |
| Cubit | `filter()` left the new chip over the old items on error | reverts to the pre-filter state |

**Deferred:** the `/export` download still does a full *synchronous* read (a rare
one-off; off-isolating it cleanly needs format-in-isolate or a large copy-back).
See `.claude/DEFERRED.md`.

## Post-P8 continued (2026-07-18 → 2026-07-26)

Work past the parity cutover and the two admin pages, in five threads. All on
`feat/dart-rewrite`; each finish point reviewed (standing order — see the
Decision log), then deployed for the user to test.

### Editor: subsections & techniques (2026-07-18)

- **Variations & components** editable in the structured editor (`4f0a1a5`,
  mockup-first): prose-only variations with promote-to-full affordances, and
  full components with their own nested ingredient/step editors. Forui kind
  select; bordered-block corner rendering fixed (`1867e41`).
- **Techniques** — illustrated asides with captioned, photographed steps
  (`07f644d`): per-step photo upload / from-URL, source-rooted image URLs,
  rendered in the detail view (`6770e8e`). Review + a11y follow-ups (`580da04`,
  `54ff2ad`, `2402c36`, `d05adc4`, `edcde3c`).

### Nutrition matching quality (2026-07-23 → 2026-07-26)

The P6 matcher/grams matured against live FDC + the 1,198-recipe corpus, driven
by adversarial probing. Ranker (`matcher.dart`):

- FNDDS layer added via POST search + transient-error retry (`0885488`); query
  cleaned, all-words required, base-form changes penalized (`5581d87`).
- A ladder of query-gated, individually-measured penalties: reconstitutable
  concentrates — broth cubes / bouillon (`97b8e62`); meat analogs + prepared
  dishes (`c820cca`); added meat qualifiers turkey/deli (`8673605`); and the
  breakfast-sausage fix — split the meat-qualifier dock out to −0.12 so the
  wrong MEAT beats a raw/cooked tiebreak, plus "biscuit" as a dish marker
  (`c1ad124`).
- Low-confidence (<0.5) auto matches held OUT of the label totals until a human
  confirms (`5bf4fee`).

Grams (`grams.dart`):

- Weight printed in a raw parenthetical is used (`c0ba59e`); counted whole items
  resolve from FDC portions + a curated piece table (`d614c2e`).
- Rustic/country/crusty bread piece fallback (≈50 g/slice, 454 g/loaf), and
  fixed a TRAILING parenthetical total being over-scaled by the count — "5
  slices bread (9 ounces)" read as 5× (`858c30f`).
- Ground-spice / dried-herb densities, back-derived from FDC's own 1-tsp gram
  weight so a volume estimate reproduces FDC (`f504427`).

### Nutrition-match review queue (2026-07-24 → 2026-07-26)

A cross-recipe, line-level admin review, distinct from the recipe-level report:
a "Nutrition matches" tab on the Recipe Review page (master-detail, worst-first)
listing every flagged ingredient match across the library in one queue. Buckets
`no_match` / `no_grams` / `check` (<0.5 name conf) / `skipped`; a
confirmed/overridden line counts as resolved (keeps confirmed water out of the
queue). Server `GET /api/v1/admin/nutrition_review` (`d7192f9`); Flutter tab
reusing a fix panel extracted from the review sheet (`75a08bb`). Alongside it:
the per-recipe label got a collapsible facts panel (`4d49c14`) and the match-fix
modal was rebuilt with manual USDA search + verifiable amounts (`e6b25be`).

### UI / brand polish pass (2026-07-18 → 2026-07-22)

A broad Forui/brand sweep, mostly cosmetic: all action buttons → `FButton`, icon
affordances → `FButton.icon` xs (`9ebcfb1`, `e95359d`); vector brand-logo widgets
replacing raster PNGs (`b3dd14e`); sign-in / recover redesigned with the maroon
brand band (`27c9225`); a shared `SaltBadge` status pill + dismissible filter
chips (`64e18ff`, `afb4ead`); scoped search clauses rendered as dismissible chips
(`830547a`); recipe-list row layout + clearable filters (`fa0ee6d`). App routing
decisions (`48099cc`, `7a46b47`): pushes reflect the URL, the in-app web Back
button is dropped for the browser's, the splash gates above the router, and
editor-exit is guarded on browser Back.

### Editor drag-and-drop fixes (2026-07-26)

The editor's reorderable lists had a run of drag visual bugs, each fixed in turn
(`e56a0ce` → `08151ae`; see the Decision log for the scope trap and the
flicker): a grey `ErrorWidget` from the drag overlay rebuilding an item outside
its `InheritedWidget` scope; border-overflow from Flutter's default grey lift; a
white margin strip painted under lifted cards; and a one-frame flip back to the
pre-drag order on drop. Final state: ingredient rows lift opaque-white; bordered
cards (steps, variations, components) lift opaque-white **inset off their bottom
margin**; every scoped list re-provides its scope inside the `proxyDecorator`;
and an optimistic local list reorders synchronously so the drop frame already
shows the new order.

### Nutrition: decisions get a home, keys go singular (2026-09-02 → 2026-09-07)

A run of nutrition work, each commit dual-fleet reviewed (RUNLOG Runs 032–036):

- **Bulk scopes** (`7f6afc2`, `bbd4710`): `POST /nutrition/bulk` takes
  `missing` (default) / `stale` / `all`; `GET /nutrition/bulk/counts`. Staleness
  is DERIVED by hashing every computed recipe (~110–190 ms for 1,198) — the
  stored `status` column never holds `stale` and timestamps cannot be trusted
  (see the staleness-traps note in the decision log).
- **Cross-recipe reuse, R1** (`88101b1`, `753662d`, `7219e67`, `7cf9be9`):
  migration 009 adds `ingredient_matches.item_key` (backfilled at boot under
  the `backfill.item_key` marker); a new line inherits a decided sibling's food
  as `auto` at confidence 1 (an engine write, so a later decision on the line
  wins); `apply_to_all` on the match PUT lands a decision on every other
  undecided line of the item and answers `applied {recipes, lines, failed}`;
  the app offers it after a decision (approved mockup `r1-apply-to-all.html`).
- **Matcher** (`1e95f39`, `2f31130`): pepper is a spice and brand liqueurs are
  liqueur (a query-rewrite table keyed by normalized items — every key is
  pinned reachable); an amount-less salt/pepper line is confirmed as zero
  ("Seasoning to taste"); a weak match with no amount is `check`, not
  `no_grams`; the sheet explains a zeroed line.
- **Search-cache visibility** (`c8519df`, `6bd06d3`, `9646dbc`): every matches
  line carries `candidates_query` and `candidates_cached_at`; the admin search
  answers `query`/`cached`/`cached_at`; `fresh=true` bypasses and replaces the
  cache row — but a live answer with NO hits never evicts a stored one that had
  some (an empty row is a cache hit and the cache never expires).
- **Survey 2026-09-04** (9 read-only agents over the corpus + a DB copy): the
  library has never been swept (8 of 1,198 computed), decisions were keyed by
  position and lost on edit (reproduced), and a class of confident wrong-mass
  rows never reaches review (scallions as onions, frying oil, bone-in gross
  weights). Full backlog in memory; the user chose the order.
- **Design review D3 (2026-09-07)**: an "ingredient dictionary" proposal was
  attacked by 7 lenses and REJECTED for a smaller design — the one built here:
  - **Migration 010 `ingredient_decisions`**: a human food decision (a pick, or
    a confirm of a food — never a grams-only edit, never a skip) gets a row of
    its own keyed by the ingredient, written at the match PUT and consulted
    first by the compute. It outlives the recipe and the line it was made on
    (before, every other line BORROWED it from that row). Human-only, not
    seeded (test data only at the time); `item` keeps the parsed text so a
    matcher change re-keys the row at boot (`services/decision_rekey.dart`,
    marker `decisions.matcher_version`).
  - **Decisions follow their lines**: `matchAndCompute` re-attaches a decided
    row to the position whose line carries its text (a per-text LIST — 80
    corpus recipes repeat a line — nth line keeps the nth row); an amount edit
    on a decided line keeps the food and status and re-derives the grams (a
    hand-typed weight for the old amount is dropped); a skip stays a skip.
  - **`matcherVersion`** (`matcher.dart`) is part of `ingredientsHashOf`, so a
    bump makes every computed recipe `stale` and the stale sweep re-resolves
    engine rows (decisions kept). A bump spends FDC only on keys whose
    rewritten query text changed — pinned: a fully cached recompute makes 0
    provider calls. The CI-visible hash literal must be updated with each bump.
  - **Keys are singular, the query is not**: `itemKeyFor` (decision/reuse
    key: "onion"/"onions" are one ingredient — 66 pairs, 2,036 corpus lines)
    vs `normalizeItem` (the FDC query, the line's own words — so no cached
    answer is invalidated and ranking is unchanged). Accents fold
    (jalapeño → jalapeno, 65 lines); canned "crushed/diced tomatoes" keep their
    form word (51 canned lines had merged with 9 fresh under "tomatoes"). The
    item-key backfill re-runs whenever its marker is not the current version.
  - Measured on the corpus before building: 1,840 query forms → 1,778 keys;
    62 keys merge >1 form, all genuine plural pairs, 0 false merges.

### Ranker: the head noun, composites and brands (2026-09-08)

Driven by a DIAGNOSTIC SWEEP rather than the full library: 69 corpus recipes
chosen by greedy cover over the survey's 18 categories (≥8 each) plus 30 random
controls, computed against live FDC in 8.5 min (~600 requests). Every category
behaved as the survey predicted; the random control found two classes nobody
had listed — a modifier word outranking the ingredient ('dry sherry' →
"Lentils, dry" 0.53 COUNTED; 'ground cumin' → "Flaxseed, ground") and
prepared-dish/branded records outranking the raw food ('whole chicken' →
"School Lunch, chicken nuggets" 0.88 COUNTED; 'ice cream' → "Ice cream
sandwich"; 'bacon' → "Bacon bits"). Both produce confident WRONG foods that the
review queue never shows. The run, its caches and every artefact below live in
`.claude/diag/2026-09-08/` (gitignored; the API key removed).

Design review D4 (RUNLOG) attacked a written proposal with seven lenses that
could each implement a rule and recompute the 878 cached lines for free (a
provider that throws on any network call proves the recompute spent nothing).
Verdict: adopt with changes — R2 (a description-category dock) and IDF
weighting were rejected on measurement; the judge's own ablation grid showed
only the COMBINATION passes.

Shipped (`matcherVersion` 3):
- **Head-noun dock −0.30** (`headNounOf`): the word that names the food —
  after cutting a trailing " for …" clause and an "or … recipe …"
  cross-reference (never a plain "or"), dropping form/prep/stop words and
  count nouns in BOTH numbers, stepping back over identity tails (anchovy
  paste → anchovy), stemmed with the key stemmer on both sides (an -ies head
  also matches its -ie spelling), stepping back over a modified form to the
  food it modifies ('egg yolk' → egg; a lone 'yolks' names nothing) and with
  chile → pepper. A negated head ("Chili hot dog, no bun", "… no sugar
  added") is not carried. Docked uniformly even when no candidate carries it: that is
  what un-counts the lentils. Never excludes a candidate.
- **Composite dock −0.40** (was −0.25 for dishes/analogs): the nine marker
  families measured to change a chosen food, both numbers (sandwich, cake,
  roll, bun, nugget, mock, dressing, topping, candy) + 'school lunch' / 'with
  meat'; 'sandwich' never docks a cookie (FDC files Oreos as "Cookie, …
  sandwich" — recorded). Not 'bits' (Canadian bacon), not pie/cookie (the
  graham-cracker crust pin).
- **Brand dock −0.40** (a wrong food's worth; at −0.25 a McFlurry still
  counted for 'oreo cookies'): a token with three capitals in a row that the
  query does not name ('McFLURRY', "McDONALD'S" — a lowercase "Mc" defeated
  the all-caps rule), never "USDA's" programme note or NFS/NS. Safe only WITH
  the head-noun dock (alone it handed SWANSON's beef broth to a mushroom soup).
- **Rewrites** (all targets recorded from live FDC): ground cumin/coriander/
  fennel → their seeds, cinnamon (+stick) → ground cinnamon, whole cloves →
  ground cloves, frozen phyllo → phyllo, bay leaves → bay leaf, parsley leaves
  → parsley, vegetable oil for frying → vegetable oil, bacon → pork cured bacon
  unprepared, shrimp family → shrimp raw, (dry) sherry → wine dessert dry,
  (mild) lager → beer, dijon mustard → mustard prepared, 17 pasta shapes →
  pasta dry enriched. Curry paste has no FDC record and stays unmatched.
- **Normalizer**: "juice from 1 lemon" / "zest from 2 limes" → "lemon juice" /
  "lime zest" (the fruit leads, the count goes; 120 corpus lines).
- **`candidates_name_ingredient`** on every matches line: false when the
  answer holds no record naming the food (37 of 878 diagnostic lines); the fix
  panel then says "Nothing in the search names this ingredient — search by
  hand below" instead of offering the top junk record.

Measured on the diagnostic set (cache-only recompute, 0 provider calls): 70
lines changed; 26 of the 31 confidently wrong foods fixed or out of `counted`
(21 now on the right food and counting); 0 correct lines regressed; counted
601 → 622, check 136 → 118. The 5 that remain wrong (white sandwich bread,
frozen peas, clam juice, rice vermicelli, cremini, celery root) are variety
or normalizer items for a later round, as is the count-noun coverage cap
(right foods parked at 0.44–0.55 — the next design round, as a head-noun
WEIGHT). The recorded answers became test fixtures (46 queries, 52 foods).

Review fixes (Run 038 in the evidence repo's RUNLOG, both fleets on
`8ac8936`, same day): the head noun keeps a cut's own 'ribs' ('rib' is a
count noun only after 'celery' — 72 corpus lines count celery by the rib, 25
name a cut), skips a preposition and its object ('ham with skin'; 'thai with
salt preserved radish', which is how the normalizer spells "salted"), drops
measurement units left by "or ¼ teaspoon dried" and FDC's own form words on
the rewrite targets ('shrimp raw' → shrimp, 'wine dessert dry' → wine, 'pasta
dry enriched' → pasta, 'cumin seeds' → cumin) — so every rewrite target has an
identifying head instead of a null or a form word. A marker the query itself
names in any number ('buns' names bun, and bun ⇄ roll because FDC files buns
under "Roll, …") is the food, so FDC's own hamburger-bun records count again.
`candidates_name_ingredient` judges the WHOLE cached answer, not the eight the
sheet shows ("Peppers, hot chile, sun-dried" is 11th of 16 for 'thai chiles').
The fix panel now says a weak match is "held out of the totals until you
confirm it" — it was telling the admin the line "is counting now" while the
engine held it out. Pinned by name: an explicit rewrite table (a deleted entry
fails), the brand rules, the recorded bun answer, the 'with meat' phrase, the
negated head, and a corpus recipe's Thai-chile line read through the matches
body over the seeded answer; 14 mutants bite. Re-measured on the diagnostic
set: bucket counts unchanged (622 / 118 / 80 / 4 / 54), two weak check-bucket
lines re-ordered among wrong foods, 0 regressions. Deferred: 'fresh
fettuccine' counted at dry-pasta density (LOW), the normalizer's "trimmed to
bottom 6 inches" tail.

### Nutrition queue: grouped by ingredient (Batch B, 2026-09-09)

The admin queue's unit of work in the food buckets is now the INGREDIENT: a
wrong food is fixed once, library-wide, so 202 flagged lines on the
diagnostic copy read as 131 rows, 102 of them a single line drawn exactly as
before. Mockup-first: `docs/mockups/b1-grouped-queue.html` (a four-angle
design panel, three comparative judges, one synthesis, then a correct→verify
loop against the recomputed diagnostic copy — the judges had mistaken the
pre-fix sweep for the live data) was approved with all six recommendations.

- **`GET /api/v1/admin/nutrition_review?group=item`** — a mode on the existing
  endpoint (any other value is a 422). A group item is the LINE item flattened
  (recipe/position/raw/bucket/match = the group's example line, so the app's
  `slug#position` key, `select()`, the fix pane and `queueShouldAdvance` are
  unchanged) plus `item_key`, `item` (the example line's parsed ingredient,
  decoded per recipe and memoised within the request — the label the app
  prints through `itemLabel`, falling back to the key), `lines`, `recipes`,
  `decided` (an `ingredient_decisions` row exists) and `grams:{min,max,
  missing}`. One constant SQL text (`_reviewFlaggedCte` + a window function
  for the example: lowest confidence, then a member WITH grams, then title,
  then position); a NULL/'' key is a group of one keyed by its own row;
  group bucket = worst member; sort MIN(confidence), lines DESC, recipes DESC,
  key; paging counts groups. `groups` is reported at the top level and per
  bucket in BOTH modes; `total`/`count` stay line counts so the chips never
  change unit. The line view gained an `item_key` tie-break so an
  ingredient's lines sit together.
- **`others` is food-agnostic** (the one change the grouped queue could not
  ship without): undecided siblings already on this line's food as a
  low-confidence GUESS count, and `apply_to_all` rewrites them as `auto` at
  confidence 1 — which is what lifts a same-food group out of `check` after a
  Confirm as-is. A sibling already on the food at confidence 1 carries the
  decision (propagated or inherited) and is neither counted nor rewritten —
  without that exclusion every later confirm re-offered the rows the last
  apply had just written. `others_lines` joins `others` (recipes).
- **App**: `NutritionReviewCubit` keeps a per-bucket grouped flag for the
  session (default `bucket != 'no_grams' && bucket != 'skipped'`; Skipped
  never groups and hides the segment); the header reads "N ingredients, M
  lines" in grouped view; `hasMore` compares against groups there. The group
  row = today's row with the meta slot swapped for the label + a maroon-
  tinted reach pill ("5 lines · 5 recipes"), an "e.g." prefix on the raw
  line, a `decided` badge, and an amount slot ("amounts 14–63 g, one per
  line" / "no amount on any of the 6 lines — Confirm as-is is unavailable" /
  "264 g on both lines" / "… · 3 of 5 lines have no amount"). The strip
  says "N other lines of <item>, in M recipes, are still waiting on this
  decision" + "Apply to N lines" when the decision KEPT the line's food
  (a confirm, or re-picking the same food — judged app-side from the row
  before the PUT), today's wording when it changed.
- Contract goldens: `nutrition_review_grouped` added; `nutrition_review`
  and both matches goldens regenerated. Deliberately not built (user
  decisions): no group-scoped Skip, no inline member list (the Lines toggle
  is the member view), chips never count ingredients.

Review fixes (Run 039, both fleets on `c7d811e`): the reach stops at the
flagged threshold — a same-food sibling counts (and is rewritten) only while
it is a guess below `lowConfidence`; a counted 0.92 line is not "waiting" on
anything, and at corpus scale the old rule would have rewritten 302 flour
lines inside one PUT. A decided row (overridden without an amount, skipped)
is a group of one, never part of an ingredient's reach, so the pill is exact
in the food buckets. The strip has ONE sentence ("N other lines of X, in M
recipes, are still waiting on this decision") — the old "with a different
match" became false once the count was food-agnostic — and `keptFood` is
gone. A failed toggle restores the per-bucket memory and leaves the paging
cursor alone; the "Confirm as-is is unavailable" warning follows the EXAMPLE
line's grams, which is what gates the button. Five pins were missing (the
example rule's confidence/title/position clauses, the key tie-break in the
ORDER BY, the stale-line guard on `item`, grouped paging, the Skipped
guard); eleven mutants now die. The title tie-break is pinned on the corpus's
two "Chicken Francese" recipes, which share a title and differ only in
position.

### Library sweep, checkpoint audits and the efficiency batch (2026-09-26)

The first library-wide `missing` sweep ran on a scratch copy of the data
against live FDC (1,190 recipes, job 13, ~3 windows of the 900/hour
budget). Per the user's standing instruction the hourly budget pauses became
checkpoints: a key-stripped snapshot, a quick report, then an Opus 5.5 audit
workflow (accuracy of the food, accuracy of the mass, efficiency, the
normalizer and keys, a synthesizer ranking adjustments by impact × cost).

Checkpoint 1 (250 recipes, 2,969 lines): 76.7% of lines counted; 3.7 FDC
requests per recipe with ~27% of the window spent on the `requireAllWords`
fallback pass and ~20% of searches on junk queries (quantities leaked into
keys, equipment, "A or B"); 93 counted lines carried a wrong food (11 whole
turkeys as "Bologna, turkey", +48,058 kcal; beef broth as condensed soup in
14 recipes; romaine as the organ "Heart"); 42 bone-in/whole-bird lines at
gross weight; 20 brine-salt and 3 frying-oil lines counted in full;
scallions at 110 g; 106 check lines held the right food (the count-noun
cap). Checkpoint 2 (585 recipes): 2.7 requests per recipe, fallback share
34% (the "or" and digit-leak shapes doubled), and a class bigger than any
in checkpoint 1 — two Foundation records publish no energy (extra-virgin
olive oil keeps its fat only under NLEA nutrient 298; whole-grain spaghetti
has no macros) so 144 counted lines added 0 kcal (~53,600 kcal missing);
frying oil was undercounted by the "for frying" rule (19 counted oil lines
≥ 400 g, 26.6 kg).

The efficiency batch (cache-safe, built from checkpoint 1's plan):
- **FDC request counters** on the provider (strict search, loose/fallback
  search, food fetch, food 404, retry), logged at each rate-limit wait and
  at the end of a bulk job — the accounting the audits had to infer.
- **Quantity leaks out of the keys** (`normalizeItem`): a leading "N [N]
  unit" left by the `plus` stopword, a mid-item "N unit", " or N unit";
  "N percent" kept. `matcherVersion` 4 (the boot re-key covers every row).
- **Equipment is a confirmed zero, never searched**: cheesecloth, skewers,
  twine, parchment, toothpicks, wood chips/chunks, charcoal, disposable
  aluminum pans ("pan" alone stays food-neutral).
- **Sibling cache lookup**: a line whose own words were never searched
  reads the answer stored under its key's words before FDC is asked.
- **Lazy food detail**: the food is built from the search hit's nutrients
  when they are macro-complete; `/food/{id}` is fetched only when the grams
  need FDC portions; no stand-in is written to `fdc_food_cache`. A decision
  (pick, confirm, apply-to-all) on such a line spends no request; a target
  that needs portions fetches once and a failure counts in `applied.failed`.
- **"A or B" split**, narrow form: the left alternative is searched when it
  is itself a known query or rewrite key, never an adjective.

Measured on the checkpoint-1 snapshot before shipping: only the 361
regex-matched library lines change key or query; 56/56 sibling pairs rank
the same top food; grams and gram_source identical for all 2,969 lines under
the lazy path; 64 lines / 54 phrases split, every left side a noun food.
Projected saving at checkpoint 1: ~540 of ~2,170 remaining requests. The
accuracy batch (whole-bird and species rewrites, the energy fallback, the
dish-record cut, the count-noun cap, grams from cached portions, discarded
media and edible yields) follows, replayed cache-only with a `stale` sweep.

Review fixes (Run 040, both fleets on `13030d0`): the " or N unit" cut
dropped the whole alternate food ("masa harina or 3 tablespoons cornstarch"
→ "masa harina"; Sonnet HIGH) — it now drops only the amount and the
or-split decides what is searched; the fruit move ran before the amount cut,
so "plus 1 tablespoon juice from 2 to 3 lemons" became "lemon" (now "lemon
juice"); the or-split treated an EMPTY cached answer as a known query
("pancetta or bacon" lost its 25 candidates); a decision on a lazily matched
superseded (detail-404) food was reverted by the next compute because the
prior-decision and edited-orphan paths still fetched (now cache-first via
knownFood, one 404 remembered); knownFood scanned the whole search cache
before reading the line's own answer (164 ms → 1 ms at 13k rows); retries
rode an already-spent budget grant (each attempt now acquires one, so the
tally equals the grants); the bulk job's closing tally is the job's delta,
not the process total; a rewrite-keyed line no longer falls back to the raw
sibling phrase; the "563 of 563 equal" comment was false — a search hit is
the detail rounded (54 of 70 fixture foods differ, all under 1%), which the
lazy path accepts and a test now documents. Fourteen missing pins added
(sibling precedence and own-query ranking, every equipment word, the cut
connectors and unit words, the detail's portions in gramsFor, cache-first,
the apply-to-all portion fetch and its `failed`, the pick path, macro
completeness, the or-split branches, the 404 stand-in write, the tally log).
`matcherVersion` 5. The library-wide sweep itself finished the same evening:
1,190 recipes in 3 h 04 min, 0 failures, 13,615 lines — counted 76.4%, check
11.9%, no grams 11.1%, no match 0.6%; 142 recipes complete; 1,802 searches
and 961 foods cached (archive `.claude/diag/2026-09-26/`).

### The accuracy batch (2026-09-26 → 27, matcherVersion 6)

Built from checkpoints 1–3 of the library sweep (the whole library replayed
cache-only on the efficiency batch: counted 76.4% → 77.5%, 154 recipes
complete) by an Opus 5.5 builder/verifier loop in two passes, each validated
by replaying the cached answers and foods over a copy of the 13,615-line
snapshot with a provider that throws on any network call.

- **Energy-less records (A1)**: the Atwater fallback reads fat from nutrient
  204, then 298 (FDC files extra-virgin olive oil's fat only under 298 —
  240 counted lines added 0 kcal); a food with no energy and a missing
  macro is held out of the totals with `hold: no_nutrients`; 'spaghetti'
  joins the dry-pasta rewrite.
- **A `hold` reason on match rows** (`no_nutrients`, `discarded_medium`,
  `second_food`, `dried_for_fresh`): the engine's reason for keeping an
  `auto` row whose name score passes out of the totals. `matchBucketFor`
  treats a held row as `check`; the matches body and the review sheet's
  WhyLine say why. Documented in API.md.
- **Whole birds and species (A2)**: rewrites for turkey, whole chicken,
  chicken, standing rib roast, sirloin tips; a species-mismatch dock (−0.30
  when the query names an animal the record does not).
- **Dish and product records (A3, N3, N10)**: `_carriesHead` cuts the
  description at the first " with " / " on " (34 lines on snap1: beef broth
  → "Soup, vegetable with beef broth" no more); markers toddler / babyfood /
  tots / puffs / julep; identity tails heart(s), meat; "N percent" → "N%";
  ~30 rewrites (sandwich bread, buns, sweet potatoes, frozen peas, clam
  juice, tomato sauce, orange juice, pork butt, cottage cheese, masa harina,
  cream of coconut, gelatin, fresh peas, butter beans, celeriac, mustard
  seed …). Targets whose answer is not recorded sit in
  `_pendingLiveVerification` until one live search confirms them.
- **The count-noun cap (A4)**: count nouns (leaf, wedge, sprig, clove,
  fillet, rib after celery …) leave the query tokens when another token
  remains — 217 right lines move check → counted on the library (lemon,
  basil, thyme, anchovy, lime …); kosher salt → 'salt table' (108 lines).
  `allowDriedForFresh` (user answer #5, default false): a fresh-herb line
  the engine put on a dried or ground spice record is held
  `dried_for_fresh` (55 lines) rather than counted at the fresh amount.
- **Grams from what is cached (A5)**: volume portions from SR/FNDDS records
  after the density table (798 no-grams lines resolve), unicode fractions in
  parenthetical weights, scallions and green onions at 15 g a piece (87
  lines were 110 g), package nouns (sleeve, box, bag, loaf), piece keys
  matched on whole tokens (pineapple ≠ apple, garlic head ≠ clove), amount
  ranges keep the upper bound unless `rangeWeightsMidpoint` (user answer
  #7) is on.
- **Variety dock (A6, user answer #6, on)**: −0.03 for red / baby / brown /
  roma / beech the query does not name — 251 onion lines leave "Onions,
  red", 94 carrot lines leave "baby", 19 cremini leave "beech".
- **Macro fallback (A7)**: a fallback candidate is accepted only when its
  extra words are form words (the token-subset rule); `RankedCandidate.
  docked` records the head-noun, wrong-food, species and brand docks.
- **Discarded media (A8, user answer #2)**: oil / shortening / lard of
  400 g or more, or any "for (deep-)frying" line, brine salt of 3 tbsp or
  more dissolved in a brine, soaks → `gram_source: discarded` at 0 g under
  the zero policy (29 frying lines / 41 kg / 368,000 kcal; 35 brine-salt
  lines / 2.6 M mg sodium); brine sugar, salt baths and cheese-making milk
  are held for review with their grams. Rubs and cures are kept.
- **Edible yield (A9, user answer #4, on)**: FDC's own "excluding refuse
  (yield from …)" portion scales a bone-in / whole-bird / shell-on weight
  (pork rib chops ×0.57); boneless and meat-only records are docked when
  the line says bone-in or skin-on (12 lines). Records without a refuse
  portion keep the printed weight — 17 cuts need one live fetch each.
- **Or-split guard (A10)**: the left alternative is searched only when its
  answer names it AND its top confidence is at least the whole phrase's
  (the vermouth lines are back on white wine); vermouth → the dessert-wine
  target.
- **Second-food lines (A11, N5, user answer #10)**: "zest plus juice",
  "eggs plus yolks" and the like are held `second_food` under their own key
  (`lemon zest plus juice`) so a decision on the zest never reaches them;
  same-food "plus" amounts are summed (120 lines); leaked jar / can / #N
  amounts leave the keys.
- **Canned legumes (N1, user answer #9)**: a can or jar in the amount sends
  the query to the canned record; the drained weight is a switch (default
  drained). **Cook-state dock (N2)**, **lone-adjective items (N4)**,
  **participles after a cut (N8)**, **the 0.52–0.54 review band (N9, off)**.

Simulated on the whole library (a rewrite target answered by the union of
its sources' cached answers): counted 10,548 → 11,789, check 1,527 → 1,336,
no grams 1,463 → 413; the real numbers come from the replay on the scratch
copy, which spends one live search per pending target.

Measured on the real replay (75 live requests): counted 10,548 → 11,896
(87%), check 1,527 → 1,276, no grams 1,463 → 366, recipes complete 154 →
334, recipes over 1,500 kcal a serving 62 → 44, over 4,000 mg sodium 57 →
15; of 916 food changes 854 improved, 57 neutral, 5 regressed.

Review fixes (Run 041, both fleets on `d60bcd1`, matcherVersion 7): the
apply-to-all reach and `others` now include a held sibling, and a decision
(pick, confirm, skip, un-skip) clears the hold; a discarded or unmeasured
0 g row counts whatever its confidence (bucket rule, totals and queue SQL
agree); `lineItemOf` walks comma segments until one names a food; a "plus"
line is one food only when both parts name the same food (brown sugar plus
granulated sugar is `second_food`); "(3½- to 4-pound)" is a range; the
edible yield fetches the detail it needs once and a stand-in never claims a
factor; a re-pick on a discarded medium keeps 0 g; the eaten part of a
"plus" line is counted; the count-noun cap keeps "half" and never leaves only
a dish marker ("curry leaves"); the volume-portion fallback prefers the
portion whose words match the item, else the median; a parenthetical
restatement is not summed twice; second-food keys come from the normalized
parts. From checkpoint 4: "bone-in (skin-on) chicken pieces" → the whole
chicken record, "instant or rapid-rise yeast" → instant yeast (+21 complete
recipes), Cornish hens → the raw record with FNDDS "cooked" as a cook-state
token, "imported"/"australian" as variety words, cherry tomatoes, packed
qualifiers, "oven bag", pink curing salt, a pinch or dash as the food's
teaspoon portion ÷ 16 and a sprig at 0 g (switch), no detail fetch for an
engine pick below the gate. Sixteen pins added, three of them on synthesized
frying/soaking lines the corpus lacks (a stated exception, the user's call).
Cache-only replay: counted 11,896 → 11,999, check 1,276 → 1,154, no grams
366 → 237, with 149 lines waiting on unrecorded answers.
Real replay on the scratch copy (27 live requests, 24 s), counted with the
queue's own bucket SQL: counted 11,929 → 12,133 (89%; snap6 re-bucketed
under the v7 rule), check 1,243 → 1,164, no grams 366 → 242, no match 76;
recipes complete 334 → 414;
over 1,500 kcal a serving 44 → 39; over 4,000 mg sodium 15 → 14. The
review's critics found three gaps outside every lens: a reached or
inherited decision re-holding `second_food` siblings (closed by M1's
`decided` flag), an amount edit on a confirmed discarded frying-oil line
re-deriving the full oil through the orphan re-attach path (fixed after the
batch: that path now takes `engineOutcome` with `decided: true`; pinned on
0116 typed over to 3 cups), and `_macroComplete` without the NLEA-298 fat
fallback (not shipped: no record among 33,708 cached candidates publishes
energy, carbohydrate and protein with fat only as 298).

### Checkpoint-5 batch (matcher v8)

Checkpoint 5 (five Opus 5.5 auditors over snapshot 7 vs 6) found two real
regressions in v7 (the comma walk built a key the coconut rewrite never
saw, so a macaroon line counted 720 g of coconut water; pink curing salt
counted inside a discarded brine), that 12 of 15 detail fetches bought
nothing (Foundation and FNDDS records publish no refuse or drained
portions), that the 0.45–0.50 band holds 395 lines whose score is capped
whenever one query word has no FDC counterpart (47% right, 27% wrong, so
the gate stays at 0.5), and that a group decision RELEASED `second_food`
siblings at first-part grams (about 4,846 g of juice, yolk and white over
108 lines would vanish on the first click). The batch, built by a fixer
with three verify/refix rounds and measured cache-only on a copy of
snapshot 7: holds are split into FOOD holds (cleared by a decision that
reaches the line) and LINE holds (`second_food`, `discarded_medium`, never
cleared by key; the reach SQL skips them and `applied` counts only rows
whose bucket changed); the coconut rewrite, the same-sentence brine rule
and prep-only comma segments dropped from keys; coverage-only synonyms
(chile → pepper, zest → peel), "Spices," qualifiers and a no-credit word
set with a head guard (+52 complete, 0 wrong band lines counted);
second-food resolution behind two switches on by default — a zest of at
most a tablespoon plus the same fruit's juice counts the juice on the
fruit's juice record, eggs plus yolks or whites count the parts' summed
piece weights on the whole-egg record (100 of 125 held lines released, 25
stay held); volume grams from a cached SR sibling for portion-less
Foundation records; rewrites to cached targets (pancetta → bacon is a
flagged approximation); normalizer leaks (a leading or/and, pinch, very,
torn, tightly) and the pinch basis; yield and drained-can fetches only for
SR Legacy records, the whole-bird "yield from 1 lb ready-to-cook" read on
171447 for whole-bird lines (switch), Cornish hens sized by the record's
bird portion; connector tokens dropped from ranker scoring (switch,
measured apart: 69 lean-only picks flip to lean-and-fat); ranker tidy-ups
(imported docked only against a domestic record of the same cut, the white
dock only on egg records, the volume fallback prefers the line's own unit
then a default form, `cured_for_fresh` as its own hold). Removed as
unobservable on the recorded answers: cremini → crimini, the chili/chily
synonyms, the hungarian/spanish qualifiers, the basmati/jasmine rule.
Cache-only replay on snapshot 7 (queue SQL): counted 12,133 → 12,514,
check 1,164 → 840, no grams 242 → 210, no match 76 → 51, recipes complete
414 → 540; three recipes and 24 lean-and-fat lines wait on unrecorded
answers (about 16 live requests).

Review fixes (Run 042, both fleets on `f72094f`, matcherVersion 9). The
one root both fleets found four ways: the apply-to-all offer (`others`,
`others_lines`, the reach SQL) counted siblings the citrus and egg rules
had already resolved, which the writer skipped — "Apply to 43 lines" then
applied 0. One Dart-side reach (`decisionReach`) now feeds the offer and
the writer, leaves out rule-resolved and line-held lines, and counts a row
as applied only when its bucket changed or it took the decided food; a
line-held row is a group of one in the queue and never `decided`. Un-skip
of a person's row is never re-held `second_food`, and un-skip of an
engine row the rule covers moves it to the rule record like a fresh
compute. "Juice from 3 or 4 limes" keys `lime zest plus juice` (the fruit
taken from the raw line when the item has none). A no-credit word leaves
the denominator only on a record that carries the head (Tofu no longer
overtakes "Apple, raw" on the McIntosh line), the chile → pepper credit
applies only to hot-pepper records ("Thai red chiles" → the hot chile),
and mcintosh/english/littleneck are credited only on plain records. One
whole-bird regex with the part-word exclusion on both branches, pinned on
0452 (1,104 g, not 1,814). Identity participles (sweetened, smoked, dried,
salted, cooked, canned, pickled, …) stay with their food in a comma list.
"¼ teaspoon ground cloves or allspice" counts cloves. Among same-unit
portions a chopped/minced/grated line reads the matching portion first
(¼ cup grated onion 40 g, the same per mL as 2 tablespoons). A failed
yield, drained-can, sibling or rule-record fetch now fails the compute
like the search path (the sweep retries; the line is never stored counted
at gross weight with the hash current — 12 bone-in pork lines were). Egg
part keys are food-first (`egg plus white`, `egg plus yolk`, `egg yolk
plus white`). API.md documents the PUT override's rule-grams special case
and the fetch-failure rule. The fixture provider throws `UnrecordedAnswer`
for any answer not recorded (a miss is never a silent 404); 7 foods and
39 searches were recorded from the snapshot cache. Boot now re-keys
DECISIONS BEFORE ROWS in one shared step (`rekeyAfterMatcherChange`): a
decision's old-key row is the only reliable example once a line's
prep-kept reading changes too (Key Lime Pie's v8 pick, pinned). Cache-only
replay on snapshot 7: counted 12,514 → 12,509, check 840 → 843, no grams
210 → 212, complete 540 → 536 — the four lost are recipes whose required
detail fetch now fails instead of storing gross weight; 27 recipes wait
on 11 food details and 1 search the live replay will make.

### Checkpoint-6 batch under the user's rulings (matcher v10)

Checkpoint 6 (five Opus 5.5 auditors over snapshot 8 vs 7) found 3
regressions in 712 changed rows (two lines that lost their grams on a
better record, one tuna light → white), 318 upward gate crossings all
right or acceptable, and one new hole: a confirm on a line with no grams
left the queue while the recipe stayed partial. The user then ruled on
every open question (2026-09-27): variations and "(recipe follows)"
sub-recipes stay OUT of the main totals (revisited later); everything
else went with the recommendations. The batch, built by a fixer with
three verify/refix rounds plus a fourth pass for three pin-vacuity
leftovers: a `confirmed` row with a food and no grams is `no_grams` in
Dart, SQL and the totals alike; the two lost-grams regressions
(blueberries via the frozen sibling's cup, hamburger rolls via the
record's roll portion); raw country-style ribs (rewrite to the raw record
with its 0.65 yield — the general cook-state dock moved no line); cached
band rewrites (gorgonzola, arborio, 90 percent lean sirloin, andouille,
kielbasa; asiago → Parmesan and allspice berries → ground allspice as
FLAGGED approximations); a cooking-water medium — salt or baking soda in
water that boils and is later drained is held for review, and "dissolve …
in N … submerge" is brine at any volume; shellfish bought in the shell are
held (`in_shell`, 18 lines); every counted gross-weight meat or bird on a
record without a refuse portion carries an "approximate" basis and the
whole-bird basis names the ready-to-cook yield; a nutrient sibling for the
energy-less Foundation napa record; the second-food tail (mixed-number
ranges, zest strips with a juice volume, a bare zest keyed by its fruit);
the "skinless" credit only on records carrying the head with "lomi" and
"<head> salad" as dish markers; a 0.5 − 1e-9 gate floor; the lime zest →
"lime peel raw" rewrite (one approved live search, pending); and a
`basis_kind` flag ("per_batch" when the serving basis is exactly 1 — the
fixer's first cut, basis ≤ 2 with no serves count, mislabelled 29 two-yield
recipes and was refixed) shown as a small "per batch" label. Cache-only replay on snapshot 8:
counted 12,513 → 12,540, check 841 → 819, no grams 210 → 206, no match
51 → 50, complete 540 → 553 (23 gained; 9 dropped on purpose because a
line is now held for review, plus the carbonara pasta-water salt); 5
recipes wait on the lime search. Three guards the corpus cannot exercise
(the dissolve verb's own-sentence scope, the water-before-the-salt bound)
are pinned on synthesized lines, stated as an exception in the test.

Review fixes (Run 043, both fleets on `b405a52`, matcherVersion 11). An
un-skip re-derives the row's holds and keeps every LINE hold (in_shell,
second_food, discarded_medium) — toggling an inherited-decision shellfish
line off and on had counted its shell weight; only a person's own confirm
or pick clears in_shell. An amount-less bought-in-shell line ("1 dozen
mussels", "24 oysters") is held on a fresh match too, never counted at
0 g. A shell-on shrimp line the recipe peels is still bought in the shell
and stays held (0429, weighed with its shells — the fixer's first cut had
counted it at gross weight and the last verify round reverted that to the
ruling); "debearded" went (every such line also says scrubbed); the rule
holds 18 lines. A dissolve is brine only when the salt's own mention
follows the verb, the "in <amount>" follows in the same sentence, and the
step says "submerge" (a dough's yeast water and a sugar dissolved beside a
stirred-in salt are pinned as synthesized negatives). A held medium's
eaten "plus" part is shown as the row's grams and is what a confirm
counts (0300 Classic Macaroni and Cheese: 6 g of the 24 g line). With
several salt lines, a bare "salt" in a drained pot belongs to the one line
no step names with its amount (0358, 0461 now held). Every media rule
reads only the recipe's own steps — a variation's pot never touches a main
line. The "approximate" basis comes from the line and the cached search
hit, never from whether the detail was fetched, and an in-shell line
reads it too. An exact ranker tie breaks toward the plainer record: the
lean-and-fat sibling over "lean only", the unheated or unbaked record over
a cooked one (kielbasa 3 lines, pie dough 12, shrimp 5; 14 cached answers
change top pick, every one a tie). Lime zest is a FLAGGED approximation
on "Lemon peel, raw" (the live search settled that FDC has no lime peel
record; the answer is recorded). The napa nutrient sibling is pinned and
named in a hand-entered row's basis. The staleness hash now covers the
recipe title and its own step texts, since the media rules read them: a
drain added or removed makes the recipe stale (every recipe goes stale
once at this bump). The changelog no longer claims a bare "peel" is
handled. Live replay on the scratch copy (0 requests — every recipe
recomputed from cache after the hash change): counted 12,544 → 12,542,
check 816 → 818, complete 553 → 552 (0358 lost to the cooking-water
hold; 0461's pasta-water salt held too). Checkpoint 7 (five Opus 5.5
auditors) confirmed those numbers and found that the fixer's cache-only
replay had run on an intermediate build (the first paragraph's 17 lines
/ 553 figures were from it). Its two counted wrong-food regressions since
v9: the "skinless" credit lifts both skinless-halibut lines onto FNDDS
"Fish, halibut", a cooked record at 175 kcal/100 g (0273 complete about
190 kcal a serving over) — needs one live search for the raw record.

### Checkpoint-7 zero-request batch (matcher v12)

Only the checkpoint-7 items that need neither a ruling nor a live answer.
`_singular` strips "-es" only after s, x, z, ch, sh or o and otherwise the
"s" alone ("whites" → "white", not "whit"; "tomatoes" still → "tomato"):
26 egg-white lines leave the check bucket at 0.95 and 14 recipes complete
on them alone; four wrong foods the stem let through got guards (FDC's
"Spices," and "Beverages," class segments cover nothing and take no
ready-to-drink dock unless the query names the class; a puree base form;
a tapenade composite; the "Alaska Native" phrase). Zero-request rewrites,
each ranking its record first on a recorded answer: medium-large,
colossal and shell-on jumbo shrimp → the raw shrimp answer; skin-on
salmon fillets → the raw salmon record (10 lines off a kippered record);
pepperoncini → "Peppers, hot, pickled"; chen pi → orange peel (flagged
approximation); juice oranges → navel oranges. The normalizer cuts a
dangling trailing "and"/"or" ("lime zest and"), and lineItemOf reads on
past a lone size or firmness segment ("2 medium, firm, ripe tomatoes":
four no-match lines now count). "N dozen" is a count of N × 12 (0105's
mussels 15 g → 180 g, still held); a `_varietyHosts` record that files the
head after a different food noun ("Mushroom, oyster") is docked when
another record files the head first, so 1184's oysters rank "Oysters,
raw". The three halibut keys rewrite to a query for the raw record that
stays PENDING (no recorded answer; the user decides the live search).
matcherVersion 12; decisions re-key before rows. Cache-only replay on
snapshot 10: counted 12,542 → 12,594, check 818 → 773, no grams
206 → 208, no match 49 → 40, complete 552 → 573 (20 gained, 0 lost); the
next live sweep would ask about five answers (the halibut search, "ripe
avocado", "ripe bananas", the prune and oyster details).
(Live replay of v12: only two of those were asked — the halibut search,
which put all three halibut lines on the raw record at 0.98, and the
prune detail; the avocado and banana lines resolved from cache; the
oysters line stayed on the mushroom record because the dock described in
the v12 commit message had never been written — see Run 044.)

### Review fixes and the 2026-09-28 rulings (matcher v13)

Run 044 (both fleets on `0697d8d`) found that the "host-record dock for
oyster mushrooms" in the v12 commit message did not exist: the fixer had
reported it, the workflow's verifier had signed it off, and the commit was
written from the report. It exists now (`_varietyHosts`: a record that
files the head only after a different food noun is docked when another
record in the answer files the head first; "oysters" ranks "Oysters, raw"),
and every batch is now committed only after the orchestrator greps the
tree for each named symbol and runs its pin and a mutant; the verifier
confirms mechanisms by symbol grep and diff, never from the report. Also
from the fleets: the stem strips "-es" after x too ("cake mixes"; a "-zes"
word loses only its "s") and the connector cut drops a trailing "or";
"center-cut skin-on salmon fillets" takes the salmon rewrite; the prune
detail is recorded; the "dozen" branch applies to the amount the leading
number belongs to; a below-gate pick that moved to an uncached twin keeps
the grams path; "⅔ cup crushed saltines" reads the line's own count; API.md
names chen pi (dried peel on a raw-peel record, about 3× short per gram —
a ruling item) and pepperoncini. From the Opus critic: "(recipe follows)"
and "(this page)" reference lines are never counted on a food — of the
119 such lines, 116 had been matched to a food and 11 counted with grams,
up to 2,082 g of frosting — except a bare COUNT of the food itself (four
hard-cooked-egg lines count their eggs; taco shells stay at 0 g because
their record's "shell" portion is written in a form the grams code does
not yet read — checkpoint 8). The user's rulings of 2026-09-28:
poured-away media the rules could not see (a poaching liquid's soy, salt
rinsed off in a colander, salt or acid in a cheese milk, a pot emptied
with a skimmer, the written pot share of a divided salt line) are held
(18 lines in 12 recipes; the eaten part is stored as grams only on the
"plus" lines — checkpoint 8 found the other held rows still carry the
whole poured-away amount, a fix for the next batch); sugar and aromatics
dissolved in a dissolve-and-submerge brine go to zero like the salt (a
dunk that leaves liquid on the food stays held); fresh herbs with no fresh
FDC record count on "Spices, X, dried" as a flagged approximation and a
line offering the dried form is never held (the 57 dried-for-fresh holds
are gone; cured-for-fresh meat stays held). matcherVersion 13. Cache-only
replay on snapshot 11 (the v12 live replay): counted 12,596 → 12,755
(93.7%), check 772 → 654, no grams 207 → 169, no match 40 → 37, complete
573 → 660; the next live sweep needs two approved details (oysters, white
chocolate).

### The review-UI build (the checkpoint-8 mockup, 2026-09-28)

The approved mockup `docs/mockups/c1-review-ui.html` (artifact
DZk4sNM5XLCtt4Ft1vB6hN; the user's 2026-09-28 rulings 5-9 with my
recommendations) built as six units, matcherVersion unchanged at 13. U1:
a zero-gram row below the gate hides the food ("Counts as zero (no
amount)"; the engine's guess sits in a collapsed admin-only disclosure and
the fix sheet offers no confirm-as-is). U2: "Finishes recipes" is the
queue's default order (`sort=finishes`), every group carrying how many
recipes one decision on it completes (`finishes`, `finishes_recipes`,
`last_open`; the body's `finishable` / `open_recipes`), and the apply
receipt carries `applied.completed` / `completed_recipes` so the strip can
say "N recipes are now complete, as promised" or name the shortfall (a
pick of another food may finish MORE than promised - accepted). Measured
on snapshot 11: the finishes order completes 46 recipes in its first 10
groups against 12 worst-first (85 against 17 in the first 25); the
mockup's 53 / 96 reproduce exactly on snapshot 8. U3: grams on confirm -
the matches body carries `line_amount`, `kcal_per_100g` and a cache-only
`portions` list (each with the grams the line's amount weighs on it, never
a fetch); the sheet prefills the amount when the line's unit names exactly
one USDA portion and offers the others as tap-to-fill chips. U4: the
review card on a held medium or an in-shell row defaults to "Skip, poured
away" / "Enter edible grams", Confirm only where an eaten "plus" part
exists. U5: a flagged-approximation row's basis ends with " · approximation
(counted as <record>)". U6: `basis_kind` - a serving basis of 1 is
`per_batch` ("per loaf", from the MAKES yield) unless the yield's head noun
is a single portion (omelet, cocktail, sandwich, egg, drink - the only such
nouns among the corpus's MAKES-1 yields). A no-grams group keeps the pane
on the same ingredient. Closing the build's own review: the seven mutants
its verifier could not kill are pinned (the queue's promise to the strip on
a real snapshot-11 group; the in-shell row never offering Confirm; the
route's receipt over HTTP; the yield head noun, the first-clause split and
the 4-kcal carbohydrate factor on synthesized inputs stated as exceptions),
the totals' duplicated 4/9/4 now calls `kcalPer100g`, and the Lines view
also defaults to the finishes order (finishes-1 lines first, then worst) -
the mockup's open question 5 as recommended (ruled by the user 2026-09-30:
keep it — on the v15 replay the first 50 lines finish 50 recipes against 12
worst-first); a
consumer that relied on worst-first lines passes `sort=worst`. Wire changes
in API.md.

### The v14 engine batch: Run 045's union, checkpoint 8's fixes and the rulings (matcher v14)

Zero live requests. From Run 045 (both fleets): the sub-recipe rule now
gates EVERY write path (the fresh match, the orphan re-attach and the
prior-decision reuse — an edited marked line no longer keeps its stale
eggs at 408 g), a marked bare count whose pick sits below the gate is held
in check rather than confirmed as a 0 g sub-recipe, 0091's cheesecloth
bundle is not eaten (the v13 pin was wrong), the skimmer rule needs the
liquid left behind (water that evaporates or a served broth no longer
holds its salt), 0306's crushed saltines read their own count (48 g on
"Crackers, saltine", not 192 g of bread crumbs), the "-es"-after-z
docstring matches the code, a pick or un-skip landing on an unsearchable
line in a brining recipe no longer crashes (an empty head reaches
`_names`), and the docs stop calling brine sugar held. From checkpoint 8:
the engine may rewrite its OWN rule rows (`engineRuleNotes` /
`isEngineRuleRow`: a confirmed row with no food and one of the engine's
four notes — sub-recipe, seasoning, equipment, water — is the engine's,
not a person's), which unblocked everything that follows; the unread SR
portions (an amount-1 bare noun such as "shell" or "leaf", the "medium"
of several, a bare "stick", a "(750-ml)" volume, a "5-pound" weight in
the item, the chile as FDC's "pepper") lift 0478's taco shells to 103.2 g
and 23 no_grams lines; the poured-away detectors cover the 13 rows the
rulings could not see (soda rinsed off a velveted meat, a later "Drain
chickpeas", a court-bouillon, a milk-salt dip, a drained pickle, a poach
before a brine, a dunk sugar) and one the brief did not name (0063's
drained broth, garlic and bay); a fresh herb on its dried record counts
ONE THIRD of the fresh volume, the written "or 1 teaspoon dried" amount
when offered, and leaf counts 0 g, with the basis "· approximate (dried
herb record for a fresh herb)"; held media rows store only the eaten part
(51 rows now carry no grams, 7 an eaten "plus" part — none the whole
poured-away line) and a Confirm on such a row writes 0 g "poured away"
unless grams are typed; 0711 counts its 3 tablespoons of reserved oil,
"1 recipe … pie dough" lines are references, and 0249's fresh half ham
moves off the cured rump (`freshOverCured`). The rulings: 0731's "1
recipe Easy-Peel Hard-Cooked Eggs" counts the subsection's six eggs (300
g) — the only single-food subsection in the corpus; 0407's wiped-off
degorging salt is held; a marinade's food stays counted; a store-bought
alternative stays 0 g. The cached-rewrite batch took 22 of checkpoint 8's
first 30 keys (thick-cut bacon, whole-grain mustard off Buckwheat, Thai
chiles, elbow macaroni, no-boil lasagna noodles, 80% chuck off bison,
Shaoxing off dessert wine, filet mignon and chateaubriand off pork chops
and Denver cut, kale, baby back ribs off beef, sea salt off wheat flakes,
white baking chips off potato chips …) — 72 counted rows changed food,
each judged against its head noun; the other 8 keys (baguette, broccoli
rabe, instant/minute tapioca, St. Louis spareribs, whole farro, bone-in
turkey breast, pomegranate seeds) sit on their right record BELOW the gate
in every cached answer and need one search each (not spent — approval
pending), so the batch's own gate of 744 complete was not met. The
verifier's replay caught one wrong-mass crossing: the chile-as-pepper
rule sized New Mexican, guajillo and chipotle chiles by 168570's 0.5 g
"pepper" (a bird chile; a pod is ~7 g by the corpus's own parens), three
recipes completing on 1–5 g of chiles — a sub-gram pepper portion now
weighs only a chile the line calls small (arbol, Thai, japonés), the rest
wait for a dried-chile piece table. Cache-only replay on snapshot 12 (the
v13 live replay): counted 12,755 → 12,860 (94.5%), check 654 → 563, no
grams 169 → 155, no match 37, complete 660 → 712 (+56, −4 by the rulings:
shrimp salad, eggplant Parmesan, hummus, calamari); holds discarded_medium
41 → 58, cured_for_fresh 1 → 0. matcherVersion 14. Known limits: the 4
no-boil lasagna lines are on the right food with no per-noodle weight;
0286's whole peppercorns are still counted (head "pepper" does not match
"peppercorns"); Shaoxing sits exactly at the 0.50 gate; "thai chile"
resolves through the cached "jarred hot cherry peppers" answer; 0711's
plus-line substitution lives in the compute path only (a later pick
re-derives from "1 recipe" and stores no grams).

### Review fixes for the UI build and the v14 engine (Runs 046 and 047; matcher v15)

Run 046 (both fleets on the review-UI commit; the first with the Sonnet
fleet on Sonnet 5.5 — 22 claims, no empty lens) and Run 047 (both fleets
on v14) were fixed in one batch. The UI: the amount-first Confirm and the
field's Enter now write the STAGED pick (they had confirmed the food the
person just rejected at the typed grams — the worst defect of either run,
Opus alone); an untouched prefill is not sent after a pick of another food
and the old record's portion chips hide; "finishes" now promises only what
a confirm can count — a Check example or line with no grams, or a No match
line, never counts its recipe (snapshot 11: finishable 326 → 281, line
promises 372 → 303; the finishes order's payoff held at 46 / 85 while
worst-first fell to 11 / 15); the receipt reconciles by id, an unpromised
completed recipe is a bonus and a missing one "was not completed by this
apply"; a bare count is a line amount ("8" for the scallops — a quarter of
the no-grams lines with a count had read "no amount"), and a one-word unit
("dash") stays a unit; `kcal_per_100g` follows the nutrient sibling the
totals use (napa 4 → 16); a bare confirm on a below-gate zero row is a 422
`zero_row`; the approximation suffix follows the record whoever chose it
but never a skipped row (invariant 7 as first written was too strong);
`basis_kind` reads per_serving for "SERVES 1" and per_batch for "MAKES 1
TO 16 EGGS" (a singular head noun only, a trailing parenthetical dropped);
a stale page-two reply no longer overwrites a later sort switch (request
tickets); the pane stays on any line left waiting on an amount; a skipped
zero row keeps its guess hidden; the single-portion prefill appears when
the portions first arrive; the label's fold controller is built in
initState. The engine (v15): a repeated line takes the nth row of its OWN
text from a list of all rows by text — a kept engine rule row is re-derived
in place and never pops a later twin line's decision (0405's second "Salt
and pepper" override had been copied onto the first by any recompute; 21
library recipes repeat a rule line), which also fixed a pre-existing case
where an auto first copy took the second copy's skip; the orphan re-attach
path carries the discarded_medium hold and a Confirm writes 0 g whenever
the engine's own detector holds the line (a confirmed 0 g salt, edited,
had come back with no hold and the next Confirm counted the whole line);
ONE weighed line (`weighedLine`: the sub-recipe's eaten plus part) and ONE
sub-recipe gate (`subRecipeRowFor`) now serve compute, pick, confirm,
un-skip, apply_to_all, the candidates and the matches body (0711's re-pick
had stored one onion's weight as oil; apply_to_all had bypassed the rule);
un-skipping a 0 g held medium restores the engine's row instead of counting
it as resolved; the second-"or" guard keeps the animal/adjective exemption
("chicken or beef or vegetable broth" had matched raw chicken at 1.0); the
staleness hash covers the referenced subsection; flake and coarse sea salt
take the kosher density (0.72; table salt had been 2–3× heavy); a sub-gram
"pepper" portion weighs only a small DRIED chile (arbol, bird, "small …
dried" — a fresh Thai chile had read 0.5 g); a bare count with a printed
paren volume is weighed at that volume (the chard's "4–6 leaves (about 2
cups)" 240 → 72 g); no herb suffix on typed grams or 0 g sprigs; API.md
corrected (the taco shells count 103.2 g, `freshOverCured`, the chile
guard, the poured-away wording). Cache-only replay on snapshot 12 is
unchanged in every bucket (counted 12,860 / check 563 / no grams 155 / no
match 37 / complete 712); eight rows re-massed, none re-matched, one recipe
−8 kcal. Deploy note: the 26 v14 rewrites resolve through search answers
cached in the scratch copy — the live database must carry those
`fdc_search_cache` rows before a live recompute, or it will spend requests
or keep the old matches.

### Review fixes for v15 (Run 048; matcher v16)

Run 048 (both fleets on the v15 commit) found that v15's twin-line pairing
was worse than v14's: pairing rows by their stored text meant editing the
FIRST copy of a repeated line dropped the person's decision on the SECOND
copy, which never moved (Opus, HIGH); a line inserted above two decided
twins lost one decision and duplicated the other (both fleets); and the new
"demotion" of a decided row was the engine's only unguarded write, so a
provider failure or a person's write during the compute's wait erased a
decision (both critics). The pairing is rebuilt (`pairRowsToLines`): rows
are aligned to lines by the longest common subsequence of their text, so
every line nothing moved keeps its row and a shifted run keeps its rows;
only the leftovers are re-paired (same position first, then nth order of
the same text). The whole layout is computed in memory and written in ONE
transaction before any wait (`relayoutIngredientMatches`: drop the rows
whose line was deleted, park movers at negative positions, place them) —
a person's row is moved, never rewritten, and the engine has no unguarded
write left. Held media keep a person's resolution through an amount edit,
a re-confirm and an un-skip (0 g poured away or their typed grams, never
grams-less), the review sheet never prefills a poured-away amount, and the
app treats a held line as held whatever its status. The pin batch's
"unobservable" reverts and deletions were undone where they protected real
lines: the pick and apply-to-all weigh the eaten plus part again; the SR
portion noun must lead its description ("cup, sliced" is no slice); "Do
not drain" is not a drain; the in-item ounces and "(1-liter)" readers are
back; a paren volume that says "each" is per item; only flake/flaky/coarse
sea salt takes the kosher density (fine sea salt stays table salt). In the
app, portions arriving while another food is staged no longer prefill the
rejected food's grams, a superseded failed reload no longer rewinds the
order or paints the error screen, and a mixed number ("1 1/2") is never
read as a unit. matcherVersion 16: every v16 rule change is invisible on
the ATK corpus — the cache-only replay on snapshot 12 is byte-identical to
v15 (12,860 / 563 / 155 / 37 / 712, zero provider calls) — but they change
what the engine writes for other libraries' lines, so recipes go stale.
Eight surviving mutants are argued equivalent in comments at their sites.
The user ruled on 2026-09-30 that the Lines view keeps the finishes order,
and approved any further live requests the analyzer work needs.

### The live-request batch, built dry (matcher v17)

The user approved the requests the analyzer needs (2026-09-30). A planner
measured every candidate on the v16 replay and kept only requests that
move lines: 13 searches — the eight stalled rewrite keys that sit on
their right record below the gate (baguette → "french bread", broccoli
rabe → "broccoli raab", instant/minute tapioca → "tapioca pearl dry", St.
Louis and full-rack spareribs → "pork spareribs raw", pomegranate seeds →
"pomegranate raw"), milk chocolate → "milk chocolate candy" (off the
chocolate-MILK drink), and seven new ones (swordfish, tuna, nonfat dry
milk, pumpkin purée, Nutella, water chestnuts, dried buttermilk) — plus
eight SR sibling details for portion-less Foundation records (pecans,
garlic, cabbage, carrots, celery, spinach, iceberg, napa). It dropped the
Thai chile repoint and the fresh-ham detail (they move no line), farro
(no volume sibling exists), the chocolate details (weight lines need
none) and the four no-match details (36 of 37 no-match rows have empty
cached answers). Zero-request additions reuse cached answers: the whole
bone-in turkey breasts, the boneless country-style spareribs, granulated
garlic on garlic powder, and a "liquid" dock scoped to a record whose own
form is liquid (the unsweetened chocolate moves to the solid squares; the
canned "solids and liquids" wording is untouched). A bare count of an
item whose record NAMES it in a numbered portion over 250 g now takes it
("1 baguette (about 22 in. long)" 324 g, where it had counted a 64 g
slice); an unnamed heavy portion stays capped. The proof is a dry run:
the cache-only replay of snapshot 12 asks the provider for exactly the 21
planned calls and nothing else (a first build had missed seven searches
because the plan was cut when handed on — a process lesson recorded).
matcherVersion 17; the live spend follows, the answers are recorded into
the fixtures from the resulting snapshot, and the pins move off pending.

### The live spend, checkpoint 9, the pairing design panel (matcher v18)

The v17 live run spent 25 requests (the 13 planned searches and 12
details: the 8 SR siblings and four follow-ons) and delivered the plan's
upper bound exactly: counted 12,860 → 12,957, check 563 → 512, no grams
155 → 109, complete 712 → 761; all 112 changed rows were planned lines, no
person's row moved, and a cache-only replay of the live snapshot
reproduces it row for row (the answers are recorded as fixtures, c7bad9d).
Checkpoint 9 found one miss: the density table matched keys as bare
substrings before a record's own volume portion, so "milk", "buttermilk"
and "water" weighed dry milk, buttermilk powder and water chestnuts as
liquids — three of the 25 details were fetched for portions the engine
never read, and 27 counted lines library-wide were mis-sized.

The row-to-line pairing had failed review in v14, v15 and v16, so it went
to a design panel instead of a fourth point fix. An oracle agent wrote an
identity-tracking fuzz (random edits over real corpus line lists — insert,
delete, amount edit, text edit, edit-to-equal, swap, cross-group move —
with a person's skips and picks carried by hidden identities, a write in
the stale window between a save and the next compute, and FoodData Central
failing mid-compute), proven on v16: 1,781 violations in 1,180 of 2,000
fresh seeds. Three designers in isolated worktrees (a weighted alignment, a
line diff, edit-time line identity carried from the editor) each reached
zero violations on 24,000 fresh edits. The judge chose the line diff:
`pairRowsToLines` is an order-preserving alignment scored, in strict
priority, by same text, then a pair at all (the fewest edits: a changed
line is one substitution, never a delete plus an insert), then a person's
decision kept, then a row at its own position; leftover rows then pair by
text and by ingredient key. `layoutMatchRows` writes that layout in one
transaction before any wait, at the top of the compute AND of a person's
match PUT (closing the stale window); a compute stops writing once the
recipe has been saved over (`contentHashOf` checked on every write); the
review sheet pairs in memory and writes nothing. Server only — no wire or
app change; the engine has no unguarded write left. Also in v18 (the rest
of Run 049 and checkpoint 9's fix 1): the density guard (short keys as
whole words or plurals, "with(out) salt" stripped, "ice cream" at 0.558,
dry milk / milk powder / buttermilk powder / water chestnut / ricotta /
cream cheese / oil-packed fall through to the record's own portion — 31
rows re-massed, all right, no bucket moved); the flake/coarse sea-salt
density only when that salt is the line's own food, the same decision for
its "plus" part and a held medium's eaten part, and the common spellings;
the per-item "each" volume paren when the parser kept it; a re-attach clears
a stale medium hold; an un-skip restores a person's typed grams as their
row; the approximation label and the held-medium filter read the weighed
line; the queue's failure tickets restore the order and grouping the screen
shows; the finishes paragraph rewritten. matcherVersion 18. Known limits
(marked in code): apply-to-all into another recipe during that recipe's
save, and a PUT whose own waits span a save, predate this batch.

### Run 050's fixes: the multi-edit oracle and the exact pairing (matcher v19)

Run 050 (both fleets on v18) showed the panel's pairing held on every
single edit and broke on a save that combines edits: its "fewest edits"
level credited a substitution across ingredients above keeping a person's
decision, so a move plus a delete or an amount edit in one save lost a
pick or swapped typed grams between two same-ingredient lines. The oracle
had generated single edits only. So the oracle came first: each fuzz save
now applies one to three edits, its explanation enumerator computes the
fewest-op scripts over insert / delete / substitute / move with a
cross-ingredient substitution costing a delete plus an insert (a flat cost
would have endorsed half the swap), and on v18 the shipped oracle finds
103 violations in 90 of 1,000 seeds (the "83" first written here was an
intermediate oracle's count — Run 051), every one on a multi-edit save. The pairing then went through
a heuristic search (candidate alignments and a local climb over the
engine's own layout cost) that reached zero but left thirteen of its pieces
unkillable and two seeds broken — and was replaced by the principled form:
`pairRowsToLines` is now an exact depth-first branch-and-bound that
minimises `_layoutCost` (the script's cost, then its edits, then the
decisions it drops, then the rows off their positions — the oracle's own
ranking), each line taking an unused row of its exact text or its
ingredient or none, with an admissible bound and a 10,000-expansion budget
that falls back to the best layout found from the plain alignment. It is
smaller than the heuristic search it replaced (that intermediate never
shipped; against the committed v18 the pairing section grew from 133 to 295
lines and engine.dart by 222 — Run 051 corrected the "−220" first written
here), every cost term
and the bound, budget and fallback die under a named seed or scenario,
and the oracle finds zero violations on more than 11,000 fresh multi-edit
seeds including the two residual ones. A 60-line list shuffled whole with
a quarter rewritten pairs in 76 ms (1.35 s before); an unedited library
pairs in one alignment and writes nothing. Also in v19: the compute's
version gate compares the ingredient-lines hash (a tags-only save no
longer blocks a compute) and a tripped compute stamps its totals stale;
the match PUT reads its body before loading the recipe, lays out the
STORED recipe, re-reads it after its own waits, and accepts the line's
text (`raw`) — a moved line answers 409 `line_moved` and writes nothing;
the sheet, the fix panel and the queue send it and refresh on 409; the
review GET's apply-to-all offer reads the paired rows; a skipped line
whose amount was edited re-derives its grams (typed or derived) so an
un-skip never counts the old weight; un-skip keeps a person's food and
typed grams on a sub-recipe line; a re-attach keeps typed grams on any
discarded medium. Grams: the density compound guard is general ("cream of
tartar", "cream of coconut", "mustard/cumin/coriander/cardamom seeds",
almond and apple butter fall through to the record's own portion), a named
nut takes its record's cup over the generic "nuts" density, a powder never
takes a "prepared with" record's drink cup, "small" is read only from the
item's own words, quantity words may precede a flake salt, and a shredded
or grated line takes the record's shredded/grated cup. Replay on snapshot
13: 58 rows re-massed (all judged right), one recipe complete → partial
(malted milk powder with no honest portion left): counted 12,956 / check
512 / no grams 110 / no match 37 / complete 760.

### Run 051's fixes: guards fed from the right place, the layout sequence, the gap mode (matcher v20)

Run 051 (both fleets on v19, 2026-09-30) found that v19's guards were sound
and fed from the wrong place: the apply-to-all RETRY after a 409 re-read the
line's text from whatever row now sat at the offer's position, so the raw
guard passed and the food was written — and broadcast library-wide — onto
another ingredient (HIGH, both fleets); the review queue sent a fallback row's
text; the sheet's fix panel was keyed by position. The gate compared hashes
for EQUALITY, which a save-and-revert (ABA) around a compute's or a PUT's
awaits defeats. And v19's skipped-orphan re-derive had re-implemented half
of the compute's outcome without the discard policy, so an un-skip counted a
frying oil's poured-away 672 g (Opus only; a regression from v18). v20, built
2026-10-01 after a usage-limit kill and a relaunch: (A) the app — an offer
carries the text of the line it was raised on and every send uses it; every
reload relocates the offer by that text or withdraws it and says why; the
queue sends the line's own text (no fallback row); the panel drops its
staged pick when the row's text changes; the app matches `ApiErrorCodes`,
never string literals. (B) one function, `editedDecisionRow`, decides what a
decided row becomes when its line is edited to the same ingredient — used by
the compute's orphan branches AND the PUT: it runs the compute's real outcome
(the discard policy, with grams), keeps typed grams when the amount is
unchanged or the line is a medium by that outcome, re-derives otherwise, and
keeps the status; a skip or a pick stands ahead of the sub-recipe rule; a
never-computed recipe written by a PUT is stamped `''` (stale) instead of
fresh; a compute whose gate tripped re-runs on the stored recipe (the
single-flight job no longer swallows a request); a recipe deleted during a
compute stops cleanly and during a PUT answers 404; the serving basis is read
from the stored recipe at stamp time. (C) migration 012 adds `recipe_layout`
(a per-recipe sequence bumped inside every relayout's transaction, and the
texts of the lines the rows were laid out on); the compute's writes, the
PUT's post-await write and each apply-to-all target write check the sequence
INSIDE their own transaction — equality of hashes is no longer the question.
(D) the oracle's op model: a cross-ingredient substitution is a delete plus
an insert (two ops), in the oracle and in `_layoutCost` alike — the "edits"
term became redundant and went; the LIS cost replaced a per-leaf n·m table
(400 lines: 730 ms → 95 ms, so the budget is not scaled); a last tie-break
on drift; a row's ingredient key is its stored key OR its own text's key
under the current matcher; a "gaps" oracle mode (two saves with the rows
left incomplete between them: a person's stale-window write, a save at the
compute's first provider call, a failed compute) found 224 violations per
1,000 seeds on the batch's pre-fix tree (Run 052 noted that figure was
measured on an unshipped intermediate, not on the committed v19) — the
pairing now reads a row-less position as a line of unknown text (→ 120)
and, with the laid-out texts from `recipe_layout`, 0 in 1,000
(22 seeds added to the regression list; the mode runs 60 seeds by default);
`pairingExpansions` pins the budget's magnitude. (E) grams: the sub-gram
dried-chile guard reads 'small' from the item's own words; the density table
yields to the record's own volume portion when the key is not the item's
head noun ("vanilla extract", "cayenne pepper", "cocoa powder": 272 counted
rows re-weighed on snapshot 13, every one judged by the record's portions,
cocoa 7.69 → 5.40 g per tablespoon; a variant that also moved Parmesan and
panko was measured and rejected); the apply-to-all writes an undecided row
the layout paired by ingredient key, so the offer equals the receipt; the
reach into other recipes is documented as an upper bound. Pins and mutants
for every term named by the two pin-vacuity lenses. Replay on snapshot 13:
calls 0, buckets unchanged (12,956 / 512 / 110 / 37, complete 760), the 272
rows above. matcherVersion 20. The verifier's one defect (the DB's own
stale-sequence refusal had no direct pin) was closed by hand before the
commit.

### Checkpoint 9's zero-request items: right picks, wrong-food rewrites, portions and aliases (matcher v21)

Checkpoint 9 had ranked, after the density guard, three zero-request fixes:
the right records already cached but ranked below the gate or under the
wrong query (#2), the wrong foods still counted (#3) and the unread
portions and aliases (#4). A read-only planner (2026-10-01) turned them
into an exact plan: for every line the rule, the cached target record and
the expected grams, dry-run through the real engine on a snapshot-13 copy
with zero calls, every moved row attributed. It also found that six of the
checkpoint's "right picks" were wrong (quick oats on the cooked record,
pickling cucumbers on dill pickles, fingerlings on potato bread, Calasparra
on rice crackers, white American cheese on a cheese sandwich, firm tart
apples on a candied apple) and left them alone. v21 builds the plan: 82
`_queryRewrites` entries to cached queries; a new mechanism, `_rankAs`
(51 entries) — a line reads a CACHED answer re-ranked under the record's
own words, consulted first in `lineSearchFor`, because 31 right records led
no cached answer under any query's own words (crab lump, collards, gai lan,
raw snapper, the raw dry legumes, raw pork tenderloin); a one-word item key
is always a rank-as entry and never a rewrite key, since a rewrite key is
also a `leftAlternative` food noun (the planner's 'thai' sent "Thai or
Italian basil leaves" to 225 g of hot peppers before it was moved);
'filtered water' water-like and 'banana leaf' a non-food; grams: jelly
densities scoped to the exact compound (apple / currant / jalapeño jelly
from 169642's 21 g tablespoon — a bare 'jelly' key reached "apricot
preserves or hot pepper jelly"), piece aliases (green pepper, fuji, yolk),
approximate densities (Aleppo on paprika, pecorino 0.42, ghee on oil) and
the other stand-ins the user approved as flagged approximations (dried
pinto / unspecified / small white beans on navy raw, spicy greens on
arugula, All-Bran on bran flakes, seven-grain on whole-wheat hot cereal,
fingerling on red potato, tapioca starch on the tapioca-pearl cup), pints
and quarts in a parenthesised volume, and the whole-item cap exemption for a
bare 'fruit' portion or the item's own noun up to 350 g (a mango 672 g,
chicken legs 1,060 g; the 625 g roast still capped). The build's verifier
caught two things the plan had carried faithfully: the pins asserted only
the record and the grams, so the 94 rows that move by confidence alone
pinned nothing (the table now carries each row's bucket and gate class, and
every rule's own-query answer is recorded from the snapshot so a dropped
rule fails by assertion, not by the unrecorded-fixture guard — 170 answers
added, each deep-equal to the snapshot); and "1 cup lightly salted
popcorn" counted at 193 g, the record's "1 cup, unpopped, yields" portion
— a portion whose description says yields, unpopped or makes now never
sizes a line unless the line itself says unpopped, dry or uncooked (14 g).
Replay on snapshot 13: calls 0; 198 rows moved on top of v20's 272 (the
plan's 197 + tapioca), 0 regressions among the 41 counted-to-counted
corrections (dried legumes to raw records, fresh Chinese noodles off the
fried record, pork tenderloin to the raw SR record, mixed berries off the
snack bar, coleslaw mix to cabbage, a banana leaf to 0 g): counted 12,956 →
13,099, check 512 → 375, no grams 110 → 104, no match 37, complete 760 →
839, partial 438 → 359; 0 recipes complete → partial; 0 person rows
touched. matcherVersion 21. Left for the live step, under the user's
standing approval of needed requests: 7 details + 3 searches the plan
named (+12 counted / +7 complete) — built dry first, as v17 was.

### The checkpoint 9 rulings and Run 052's fixes, each as the whole class (matcher v22)

Run 052 (both fleets on v20, 2026-10-01; no HIGH, six MED each) found that
v20 had fixed one SITE of each class rather than the class: the row writes
had left hash equality but the freshness stamp had not (a save, a person's
PUT that drops a deleted line's row, and a revert left a recipe fresh and
complete with a line that had no row); the offer's provenance had moved
one hop (the response's row at the position) instead of to the `raw` the
person sent; the compute re-run lived in one of two job loops; the
apply-to-all's acceptance had widened without narrowing its write (a
decided twin the layout carried onto the reached position was overwritten,
a sibling a save only shifted was skipped and the receipt could not say
why); `sameAmount` read the parser's first amount, so an edit of a line's
eaten "plus" part kept the old typed grams; and the key union let a pick
follow a line rewritten to another ingredient when the editor's parse gave
a generic key. v22 (2026-10-01) closes each at every site: migration 013
adds `recipe_nutrition.layout_seq` and a global `layout_counter`; a stamp
names the layout it was computed on and `nutritionIsFresh` — the one
predicate behind the body, the bulk stale scope and the job re-run —
requires the hash AND the layout to match, and a layout with a row-less
line never stamps fresh; the guarded upsert can no longer replace a decided
row on a raw difference, the compute's orphan row goes through
`replaceIngredientMatchIfUnchanged`, and the apply-to-all finds each target
by row identity (`sameMatchRow`, shared with the PUT) after the layout and
writes only an undecided row, its receipt now counting every offered line
as written, decided meanwhile, gone, moved or failed (the app parses and
shows all of it); the offer is built from the sent `raw` and the row that
reads it, and the app's `rowReading` is the one way it names the line a
person acted on; `computeUntilFresh` (three passes) serves both job loops;
the stored key is the key, the own-text key only when the stored key is
absent or shares its head noun (51 corpus lines parse differently, 15
without the head noun); `sameAmount` compares the weighed line's amounts
including the plus part; a decision an amount edit carried is shown with
its status, the new line's cache-only grams and `carried_from`, labelled in
the app; a deleted target counts as gone; the sequence survives a delete
and re-create. The user's checkpoint 9 rulings (decision log 2026-10-01)
land as three new discard kinds with their own hold codes, listed once
(`mediumHolds`) and used at every server and app site: `starter_discard`
(0799's two flour lines), `coating` (eleven dredging lines in ten fried
recipes — 0116, 0148, 0233, 0255, 0279, 0304, 0525, 0527, 1084, 1133 — with
a null `coatingFraction` hook for a future user-set share; a batter stays
counted; Chicken Kiev, which bakes, and the sautéed dredges await the
user's word), `partial_pour_away` (0129's braise and its sister Indoor
Pulled Chicken, the kept amount in the GET's `hold_note`; Enchiladas
Verdes awaits the user's word), and a rinsed dry cure at 0 g discarded
(0090; 0091, a rub only partly rinsed and a barbecue rub stay as they
were). Also: "1 sugar cube" off the beef-steak record onto granulated
sugar (no cube portion, so no grams); one density path per record for the
head-noun rule. Replay on snapshot 13: calls 0; 26 rows differ from v21,
every one a named hold, the cure, the sugar cube or the coffee row; eight recipes go from complete to review (seven fried ones — 1133,
0304, 0116, 0148, 0527, 0525, 0233 — and the starter 0799; Run 053
corrected this sentence's first wording), as the rulings intend: counted
13,077, check 396, no grams 105, no match 37, complete 831, partial 367.
The oracle: 0 violations in 1,000 plain and 1,000 gap seeds.
matcherVersion 22.

### Run 053's fixes: proxies replaced by signals, the backfill matched to the first write, the stamp from one read (matcher v23)

Run 053 (both fleets on v21+v22, 2026-10-01; no HIGH) found three kinds
of slip: a rule keyed on a proxy instead of the signal (R2's "fries" read
the oil's mass, ≥ 400 g, so Easier Fried Chicken at 381 g and Pan-Fried
Pork Chops escaped the hold while Francese, with less oil, was held;
`_asPrepared` read the literal word 'unpopped' for "measured unpopped"; the
grated-cheese density came from a table while ATK prints its own pair —
"1 ounce … grated (½ cup)" — the verbatim form on 32 corpus lines, 5 of
them Pecorino; the "twenty" first written here was Run 053's count of the
Pecorino-only pairs by a narrower regex); a backfill that did not
behave like the first real write (migration 013 stamped pre-012 recipes at
layout 0 while the first layout bumped the counter with nothing moved, so
an unedited recipe read stale after its first PUT or apply-to-all turn —
masked in the v22 deploy only by the matcher bump); and a stamp taken from
one read with the totals from another (a plain recompute built totals from
a stale `Recipe` object and stamped a newer compute's fresh hash). v23
(2026-10-01): a first layout that moves nothing writes its texts without
bumping the sequence; a plain recompute computes on the STORED recipe at
stamp time; R2 and the frying-oil rule read the same signal — a dredged
food fried by the directions, deep, shallow or pan — so the five recipes
newly recognised as fried (0042, 0114, 0149, 0198, 0288) hold their dredge
AND discard their oil (a smaller first part a step names — 0114's egg-wash
tablespoon — stays eaten; 0116's tablespoon and a sauté's four stay
counted; 400 g or "for frying" remains the fallback with no dredge); grated
Parmesan and Pecorino Romano weigh at the corpus's printed 0.24 g/mL — ATK
prints the ounce-to-cup pair for both; a bare "Romano" line is NOT covered
and still weighs at the generic cheese 0.47 with no flag (Runs 054 and 055
corrected this sentence twice: the first wording claimed Romano, the second
claimed a flagged stand-in) — 24 counted rows, a ¼ cup 24.8 → 14.2 g, and
shredded at its printed 0.36; a
"plus" part that prints its own weight uses it; a pick that kept an
eaten-in-part hold keeps it through an amount edit on the compute path as
on the PUT; the divided lines (1133's teaspoon of flour, Indoor Pulled
Chicken's teaspoon of liquid smoke, the shrimp's cornstarch toss) carry
their eaten part in the hold note and count it on a confirm, as the
existing plus-part design does for any held medium; `_asPrepared` applies
only to a line naming the prepared form; the apply-to-all's reach excludes
line-held targets by re-running the detector, its receipt files a decided
twin as decided and a changed ingredient as gone, and both job loops log
and count a recipe still stale after the three-pass cap; the app keeps an
apply-to-all receipt whose line a concurrent save removed, unanchored with
a note; the one-word-key test asserts over every rewrite key. Pins and
mutants for every mechanism the two pin-vacuity lenses named, including
the stamp-time re-check the v22 verifier had called equivalent. Replay on
snapshot 13: calls 0; 39 rows differ from v22 (24 grated cheese, 5 dredges,
5 frying oils, 3 divided parts, the shredded row, the plus part), two more
fried recipes to review (0042, 0114): counted 13,072, check 401, no grams
105, no match 37, complete 829, partial 369; 0 person rows touched. The
oracle: 0 violations in 1,000 plain and 1,000 gap seeds. matcherVersion
23. Left pending: the singular "portobello mushroom cap" needs one FDC
detail (the live step); 0042's eaten two tablespoons of oil (~28 g) and
0288's quarter cup of pan-fry oil are the user's call alongside the open
sautéed/baked question.

### Run 054's fixes: the oil signal on both sides, a real backfill, the detector memoised, linear regexes (matcher v24)

Run 054 (both fleets on v23, 2026-10-02; no HIGH) found five shapes: a
class fixed on one side of a conjunction (the frying-oil signal was wired
only for recipes that also had a dredge, so Crispy Tempeh's cup of oil,
heated to 375° and poured off, still counted 224 g and the Tostadas' ¾ cup
168 g; and v23 had narrowed `_fries` so "for deep frying" passed the oil
rule but no longer the dredge rule); a special case standing in for a
backfill (v23's first layout "staying at seq 0" re-opened the delete-and-
re-create ABA the global counter existed to close, and recorded an edited
line list under the stamp's sequence so a pick plus a revert read fresh
with a reverted line's food in the totals); the right computation in the
wrong place (the hold detector ran per matched row per GET line — the
matches GET on the busiest recipe 1.1 s, the library 4× slower, every PUT
and apply response too); derived state stored on a person's decision (a
pick's engine hold stayed frozen across a steps edit that stopped the
frying; a pick alone on a divided line counted its eaten part at once so
the hold it kept did nothing); and — from Sonnet's critic — an unbounded
regex over member-supplied text: the new divided-line reader and its v22
sibling backtracked quadratically on a period-free run of "1 1 1 …",
reachable by any member through the matches GET on an internet-facing
server (the 2 MB request cap would have meant hours). v24 (2026-10-02): the
oil rule reads the oil's OWN sentence — heated to a frying temperature, or
discarded / poured off — with or without a dredge, and "pour off all but 2
tablespoons" is a partial pour-away with the kept part counted (Crispy
Tempeh 224 → 28 g, Tostadas 168 → 0 g; the fritters' shallow oil stays
counted and is noted for the user); `_fries` matches frying verbs only
(not stir-fry, bacon, oven fries, a thermometer) and "for (deep) frying"
serves both rules; the no-bump branch is deleted and a Dart-side boot
backfill seeds a real layout row — counter sequence plus the recipe's
current line texts — for every stamped recipe (1,198 on the snapshot; no
stamp at 0, none off its layout; idempotent), so every layout bumps and a
stamp always names a layout whose texts are known; a plain recompute keeps
the stored hash only while the stored recipe still hashes to it; a target
deleted during the apply's await files as gone; one hold-state memo per
request plus a process-wide cache keyed by content hash (the busiest GET
0.8 s → 30 ms warm, ~0.4 s cold; the library 64 s → 12 s, under v22's 16 s;
pinned by detector-run and decode counts, never a clock); every regex over
step or line text made linear — the amount run bounded, the whitespace
collapsed once at the parser's and the gram resolver's entry, scanned
sentences capped at 1,000 characters, 186 regex sites audited on twelve
hostile shapes (worst 0.36 ms; the old `_parsedUnit` lead was 4.1 s) and
the parser's own normalisation pinned by hand; a decided row's hold is
re-derived on every compute through the guarded write; a pick on a divided
line counts the eaten part and resolves the hold ("eaten part counted after
your pick"), a pick on a non-divided held line keeps the hold with no
grams; the app shows a hold's reason in every bucket; `_asPrepared` reads
the measured head (popped popcorn with a "kernels" paren gets the popped
portion); the plus-part restatement only for the plus part's own food; a
divided line's eaten part read only from a step naming its ingredient; the
app's Dismiss no longer drops a pending offer, the queue advances past a
gone line, an anchored receipt on a different twin is shown. Replay on
snapshot 13: calls 0; exactly two rows differ from v23 (the two oils);
buckets unchanged — counted 13,072, check 401, no grams 105, no match 37,
complete 829, partial 369; 0 person rows touched. The oracle: 0 violations
in 1,000 plain and 1,000 gap seeds. matcherVersion 24. Left to the user:
the fritters' shallow oil (0674/0675), whether "air-fry" is a frying verb,
and the plus-part cheese sentence in API.md (true for a typed line; no
corpus line reaches it — kept).

### Run 055's fixes as three design rules (matcher v25)

Run 055 (both fleets on v24, 2026-10-02; no HIGH) found the SAME classes
as Run 054 in new places — a fix applied to one field of a class (the hold
on a decided row re-derived, its grams not; a pick rule covering three
holds of four), "linear" proven per regex while the detectors stayed
quadratic per mention (a salt line on forty legal steps: 39 s), and an oil
rule keyed on the noun "oil" rather than on the line that owns the
sentence (a typed "brush with the oil and bake at 375 degrees" zeroed a
quarter cup of olive oil; a second oil line was zeroed and given the kept
part). So v25 (2026-10-02) was briefed as three design rules, each one
mechanism proven at every site by diff. RULE A — a decided row stores only
the decision: `derivedFor(recipe, line, decision)` returns every derived
field (hold, grams unless typed, gram source, note) from the CURRENT
recipe, and the compute, the PUT and the GET all read it; the compute
writes only those fields through the guarded write and never a status, a
food or typed grams; a confirm means "this food, the engine's current
weight" and counts a known eaten part on both paths (0129's liquid smoke
4.73 g, no longer undone by the next compute); a pick resolves a hold by
one rule per kind (divided → the eaten part counted and said; wholly
poured away → 0 g and said; other eaten-in-part → the hold kept, no
grams). RULE B — a sentence belongs to a line, not a noun: `_oilOwnersOf`
binds a frying, discard or pour-off sentence to the oil line whose own
amount or distinguishing kind word it names, the oil noun phrase following
directly (only "of", "the" and the recipe's own kind words between — the
verifier's "2 tablespoons butter to the oil" and "lime juice into the oil"
bind nothing; the owner closed that last gap by hand and the window mutant
dies); frying heat is the oil heated to a temperature, never an oven's
"bake/roast at"; with two or more quarter-cup candidates and no binding
word each is HELD under a new `ambiguous_medium` reason with the sentence
as its note, never zeroed; `_fryVerb` excludes the unhyphened and negated
forms (stir fry, air fry, dry fry, don't fry). RULE C — a detector costs
O(text) per recipe, measured end to end: a per-recipe `_StepIndex` (steps
windowed, sentences split once, sentence ends indexed for binary search,
each pattern's matches located once, per-line mentions memoised) that every
detector reads; the per-mention rescans in `_sentenceAt`'s five callers,
`_drainedMention`'s later-steps scan, the oil lines' step re-split and
`normalizeItem`'s digit-run rescan are gone; the 1,000-character cap is a
scan window that logs the step it truncates instead of silently disabling
a rule; the matches GET memoises its reach per key and its text reads per
raw (160 identical legal lines: 16 s → 0.2 s). Measured: a salt line on
forty legal 10,000-character steps 38 s → 44 ms; a 10,000-character
period-free step 3 s → 1 ms; the library's matches GETs 13.6 s → 11.8 s.
Also: `_asPrepared` parses the measured head (a leading count-paren
dropped, a qualifying paren read as a modifier); a plus part's cheese form
read from its own words; one shared whitespace normaliser for the parser
and the editor's hand-curated check (a stored quantity-less line with a
double space no longer reads as hand-edited); the dead Skipped-arm label
deleted; the apply strip's "Not now" wired; corpus-free pins un-gated so
CI runs them; the time pins carry count pins beside them. Replay on
snapshot 13: calls 0; one row differs from v24 — a person's pick of
"Bread, Italian" for ten slices of country bread had its grams frozen at
null before the rustic-bread rule existed and now reads 500 g under RULE A
(the decision itself untouched); counted 13,073, check 401, no grams 104,
no match 37, complete 830, partial 368. The oracle: 0 violations in 1,000
plain and 1,000 gap seeds. matcherVersion 25. Left to the user: whether
"shimmering/smoking" counts as frying heat (it would zero 81 counted
quarter-cup oil lines — not adopted), the fritters' shallow oil, air-fry.

### Run 056's fixes: the three rules at the granularity the review measured (matcher v26)

Run 056 (both fleets on v25, 2026-10-02; no HIGH) found each v25 design
rule met at the granularity its proof had measured rather than the one the
invariant stated. RULE C's step index made every sentence O(1) to reach,
but the per-line loops around it still walked the recipe's text — a legal
400-line dredge recipe cost about two minutes per member matches GET
(`_eatenOutsideMedium` parsing every written mention per line and
rescanning the lines for each), 400 salt lines about 25 s (`_ownMentionsOf`
iterating every mention per line), and `layoutOf` decoded the whole layout
JSON on every row write. RULE A's decided branch wrote the re-derived
fields at the row's PRE-layout position, so a decided row that a save moved
kept stale grams while the recipe was stamped fresh (Sonnet alone), and its
failure arms each stored a different partial state: a confirm during an FDC
outage stored with null grams and no hold, the compute throwing for a row
whose detail it fetched but never used, the PUT no longer answering the 422
API.md promised, a decided food FDC could no longer resolve clearing a
confirm's grams (0857's flour, 248 g from its own written weight). RULE B
had been scoped to the one noun it was written for: shortening or lard
heated to a frying temperature no longer counted as frying fat (a v25
regression, Opus alone), an amount two oil lines shared bound both (both
zeroed, never held), a frying oil written by weight was never a candidate,
and the oven exclusion read only the words between the noun and the
temperature. So v26 (2026-10-02) restates each rule where Run 056 measured
it. RULE A: the decided and orphan branches derive and write at the row's
CURRENT position (S1's 0129 confirm: 4.73 g stale → 14.2 g `portion`,
fresh); a derivation that cannot run — the provider failing, or a food in
no cache that FDC answers null for, through the existing superseded-food
path — is ONE outcome on every path: the decision is stored, the derived
fields stay as the last successful derivation left them, the recipe is left
stale so the next sweep retries, the compute never throws for one row (the
totals' own fetch given the same outcome), and a food is read only where a
path needs it (typed grams or a skip on the line's own amount read none);
an amount-less line derives no weight on a pick, a resolved medium is
always `discarded`, and "eaten part counted" is said only when a part was
(0318's "Kosher salt": "poured away after your pick"). RULE B: one `_Fat`
mechanism per frying head (oil, shortening, lard), each signal reading its
own noun; a binding key two candidates share binds neither and lines are
counted by position (two identical raws are two candidates); a candidate is
any line the mass rule could zero — a quarter cup by volume or 400 g by
written weight (0690's 24 ounces: the aioli held); frying heat is positive
evidence from the whole sentence (the fat as the object of heat/bring/warm
… to/until/registers a 300–399 °F or 160–200 °C temperature in every
spelling — "350°F", "350 °F", "350F", "180°C") with any oven, bake, roast,
broil, grill, air-fryer, smoker, slow-cooker, pizza-stone, toaster or
convection word anywhere in the sentence ruling it out; every corpus oil,
dredge and fries row byte-identical, the 67 corpus oil-with-temperature
sentences still frying. RULE C at the loop level: mentions grouped by
owning line once per recipe (`_sharesOf`/`_firstOwn`), written parts
parsed once per head and the amount-writers map built once
(`_amountWritersOf`), per-head memos for the dredge, cure, brine and
dissolve readers (the last a site the digests had not named: >120 s →
144 ms), the oil owners' unbound sentences attached once and the kept oil
memoised per line, `layoutSeqOf` reading only the sequence on a row write,
`laterOf` keyed by step and offset (0572's soda keeps `cookingWater` with a
prepended step), the window notice logged once per recipe and content;
every memo family counted through `stepIndexCounts` and pinned by COUNT at
the editor's caps (400 lines × 120 steps × 10,000 characters) on the
compute, the matches GET, the PUT and the apply-to-all, so deleting any of
the eighteen steps-only memos fails a count, not a clock; every clock-only
pin in the suite now carries a count pin with a generous backstop (the v24
pins had timed an already-warm index). Measured at the caps, before →
after: a salt-written recipe's compute 21.5 s → 0.69 s and its member GET
24.5 s → 0.51 s; the dredge-written compute 114 s → 0.65 s; the dissolve
shape 274 s → 0.62 s; every path at or under about one second. The
verifier's first pass then found RULE B's new whole-sentence heat check
itself running unfiltered on every sentence naming the fat — a cap-sized
frying recipe's member GET 0.74 s → 1.2 s, a regression — closed by a
cheap prefilter (a sentence with no digit run that could be a temperature
is never frying heat) with its own count pin; what remains on that shape
is 30–75 ms over v25 on paths of 0.1–0.8 s, the constant cost of building
the loop-level index for a recipe whose loops never fired before, accepted
against the 159 s → 0.6 s it bounds. Also: a plus part's cheese
form read after its comma ("plus 2 cups, shredded": 128 → 184 g); a popcorn
paren of one word qualifies the head and a longer one is a note ("(unpopped
kernels discarded)" no longer restores the kernel cup); one
`normalizeLineFields` normaliser over the whole stored line for the editor's
hand-curated check (a quantity's double space no longer locks a line; a
pre-v24 paren the old parser read differently still does, by design — the
re-parse button); the app's hold copy per kind says which decisions finish
it and that a pick keeps an eaten-in-part hold, and the ambiguous hold
asks its own question ("Two lines could be the frying medium — which?").
Replay on snapshot 13: calls 0; zero rows differ from v25; counted 13,073,
check 401, no grams 104, no match 37, complete 830, partial 368; every
hold note identical. The oracle: 0 violations in 1,000 plain and 1,000 gap
seeds. matcherVersion 26. Noted for the user: a superseded food that no
cache holds leaves its recipe stale for good, one retry request per sweep;
a pick during an outage records the person's food library-wide, as a
successful pick does.

### Run 057's fixes: the state as a row fact, the evidence as one reading, the index paid by its amortiser (matcher v27)

Run 057 (both fleets on v26, 2026-10-02; no HIGH) found the opposite of
Run 056's lesson: v26 had stated RULE A's "derivation unavailable" outcome
for ONE function, and five other writers and readers of the same state
kept their old semantics — an in-flight compute re-stamped a recipe fresh
over a PUT's underived decision (the sweep never retried it); the old
`computeUntilFresh` loop, built for a concurrent save, re-ran such a
recipe three passes per sweep (six requests per row, a StateError masking
the provider's reason, the bad-key stop lost); the apply-to-all wrote its
earlier targets then threw (old totals under a fresh stamp); FDC's 404
null arm left `recomputeTotals`' flag false (a typed decision dropped
under a fresh stamp); the serving-basis route's catch could no longer fire
(a divisor change dropped a food and turned a fresh stamp stale). RULE B
had regressed v25 (an exclusion word anywhere in the sentence with no
boundary — "drain on a baking sheet" — vetoed a real fry; the closed lead
list missed "to between 350 and 375"); candidacy read parsed amounts
while the mass rule read resolved grams; every medium rule was gated on
volume, so "8 ounces vegetable oil" bypassed them all. RULE C still had
one quadratic site (`_dissolvedWithBrineSalt`, 100 s per member GET at the
caps) and the new whole-recipe naming inversion was paid by every ONE-LINE
reader (a cold GET over a 20-recipe reach 2 s → 14 s). So v27 (2026-10-02)
restates each rule as the fact every reader reads. RULE A: "derived" is a
fact on the row — migration 014 adds `derived_seq` (the layout sequence
and ingredients hash the row's derived fields were computed for), a
one-shot boot backfill marks the decided rows of every current recipe and
leaves a stale one's null, and ONE SQL predicate (`underivedSql`) behind
`nutritionIsFresh`, the stale scope and the recipe page says a recipe is
fresh only when its stamp is current AND no decided row is underived — the
compute's own snapshot (`derivedAll`) is deleted, so no writer can stamp
over a row it never saw. A food FDC answers 404 for that no cache holds
becomes a `food_gone` hold the person revisits in the queue (a pick or
skip finishes it; the row counts as derived), never a forever-stale
recipe; an outage leaves the row underived and costs the sweep ONE request
per underived row per pass (0148's thirteen decided rows: 13 requests in
one pass, not 42 in three), and both job loops stop on a provider-class
failure with FDC's own message. `recomputeTotals` is cache-only and
synchronous (its provider parameter deleted; the compute prefetches the
one nutrient sibling the totals read); migration 015 stores the unrounded
per-recipe totals, so the serving-basis route (`rebaseNutrition`) is pure
arithmetic over them — it reads and touches no row, no food, no
`derived_seq` and no stamp (the closer's fix after the verifier re-ran
Opus's critic: the first cut still recomputed from rows and caches) — and
its dead catch is gone; an un-skip whose derivation cannot run keeps no
grams of an edited-away amount; the apply-to-all weighs each target inside
the same outcome (a target it
cannot weigh is not written and is counted under a new receipt key,
`unavailable`, never `failed`); the unavailable arm keeps line holds only;
the test fixture's `UnrecordedAnswer` is an Error again, not a provider
exception, so a missing fixture fails loudly (its first run exposed one
test that had passed only because a fixture miss read as an outage). The
pairing oracle gained an outage mode (ORACLE_OUTAGE=1) and an UNDERIVED
invariant on every save. RULE B: one heat reading in `_Fat.heatsToFry` —
the lead is read in the 72 characters before the temperature's digits; the
sentence fries when "<fat> temperature" precedes it, or the fat's noun
precedes a lead (to, until, reaches, registers, reads, is, at, a
temperature of, between … and, NNN–NNN, NNN to NNN, each with
about/around/approximately/roughly) opened by a heat or fry verb in the
lead's own verb phrase; an appliance or method word excludes only the
temperature it GOVERNS (its own clause, bounded by ; , — ( ) or a heat
verb — "baking sheet/powder/soda/dish/pan", "roasted peppers" never
exclude); every spelling reads (° º ˚, deg, degree, F, Fahrenheit, C,
Celsius 160–200); pinned on the 67 corpus sentences AND every typed
positive Run 057 listed, every v26 negative still false. One quantity reading,
`_mediumMl` (the written volume, else the written or paren weight at the
ingredient's table density; a fat without an entry at oil's 0.92), under
both the candidacy `_couldZero(line)` (a "for (pan-/deep-)frying" label
with any amount, or a quarter cup) and the mass rule `_massZeroes` (the
label, or 400 g of the line's own amount read with no food) — the owner
accepted the two predicates over one reading in place of the brief's
single function, since every line the mass rule zeroes is a candidate by
containment (the next review is asked to pin that) — and the same
`_mediumMl` makes every medium threshold both-family (the dredge's quarter
cup, the brine salt's 44 mL, the four-cup soak): "8 ounces vegetable oil"
fries like "1 cup", "20 ounces flour" is held like "4 cups", "1 (48-ounce)
bottle vegetable oil" is zeroed and never held. A method word followed by
a vessel noun (sheet, dish, pan, rack, tray) never governs a temperature
and the words-after scan stops at a heat verb — "heat 1 inch of oil in a
roasting pan to 350 degrees" fries; a "broiler pan" or "grill pan" still
does not (pre-existing, left for the next round). Grams: a popcorn paren or comma
part is a qualifier when every word is in the qualifier vocabulary
(unpopped, popped, air-popped, kernel(s), raw, dry, plain, yellow, white)
— "(unpopped kernels)" keeps the kernel cup, "(unpopped kernels
discarded)" is a note. RULE C: the naming inversion (`namingAll`) is built
only when a SECOND distinct word head is asked, so a one-line reader — the
reach's `heldMediumLine`, a single-line PUT — pays O(its head) (the
20-recipe reach GET 7.1 s → 1.8 s, its apply-to-all 13.9 s → 3.0 s); one
inverted name → sentence index (`_occurrences`, Aho–Corasick, O(text +
patterns + pairs)) serves `_dissolvedWithBrineSalt` (the pair loop gone:
the 200 × 199 shape 70 s → 0.39 s) and the plus-part scan (a shape with
real plus parts 1.6 s → 0.85 s); every record-keyed memo carries a "Key:"
comment enumerating its coordinates, and a `memoOffForTest` oracle plus a
drop-one-coordinate mutant per memo pins them. The first verifier measured
the oil-shape PUTs 25 % slower than v26; the closer isolated it to RULE B's
new heat reading (7.3 µs per frying sentence against 3.4 at v26 — the
heat-verb alternation, the lead regex and the clause read to the sentence
end) and to the plus index built eagerly for a one-line read with the
recipe hashed twice per PUT; with a word scan and a set lookup, one
lookbehind at the digits, the clause read only up to the temperature, the
plus index built on the second distinct line and the hash reused only
while the stored recipe still equals the one hashed (a racing-save pin
caught the first version of that reuse), every oil-shape path now runs
below v26 (the PUT pick 387 → 257 ms, the shortening compute 626 → 518). Replay on snapshot 13:
calls 0; zero rows differ from v26; counted 13,073, check 401, no grams
104, no match 37, complete 830, partial 368; every hold note identical.
The oracle: 0 violations in 1,000 plain seeds and 300 outage seeds; the
gap mode found ONE pre-existing violation (seed 41487: a copied Pecorino
line inserted, a salt line deleted and a cross-group move in one save —
fails identically on v26; a pairing defect briefed separately, not a v27
regression). matcherVersion 27.

### Run 058's fixes: every input named, one action table, boundaries at marks, readers that declare their reach (matcher v28)

Run 058 (both fleets on v27, 2026-10-02; no HIGH) found each v27 rule
right but stopped one entity short. The `food_gone` shortcut was keyed on
the recipe's inputs while the derivation also read the caches, so once a
cache held the food again the GET showed the line counted, the row and
totals said gone, and the recipe read fresh with nothing to heal it. A
persistent per-food provider error on one decided row stopped every stale
sweep at that recipe (a liveness regression: recipes after it were never
computed). The new hold had reached the buckets but not the action table —
the sheet and queue still offered Confirm, the queue's `finishes` SQL
promised it, and a confirm wrote the gone food as the ingredient's
library-wide decision. The 404-versus-outage distinction covered a row's
own food but not its nutrient sibling (a retired sibling never converged),
and an engine-line throw after a decided row was derived left the recipe
fresh with totals computed before that derivation. RULE B's clause began
at the lead's own heat verb, which cut the governing appliance out ("heat
grill until lid thermometer registers 350" fried), and the heat reading
rescanned the clause once per temperature (quadratic per sentence, hidden
behind a count pin that counted checks, not their size). The second-head
gate did not cover an oil line in a dredge-fry recipe, and v27's typed-row
read doubled the whole-search-cache scan per typed row on the member GET.
Both fleets also characterised the pre-existing gap-oracle violation (seed
41487): the pairing's 10,000-expansion budget exhausted by eleven
identical-text rows in a three-edit save, a decision moved between twins
and never lost. So v28 (2026-10-02) states each rule with its consumers
enumerated by grep before any code. RULE A: "derived for" names every
input — a `food_gone` or `food_unavailable` row is re-read from the caches
on every compute (no request) and re-derived the moment a cache holds its
food; the nutrient sibling is resolved where the food is, on every path
(a 404'd sibling is the row's own `food_gone`, an outage leaves it
underived, and the totals never meet a missing sibling — a plain
recompute resolves before it reads); a provider failure has two classes
set by the provider (`FailureScope.global` — a rejected key, a spent
budget, a failed search — stops the job with its reason; `.food` — a
detail failing for one id — is that row's state: underived with a
`retry_count`, held `food_unavailable` for the person after three
computes, and the sweep moves on, so no recipe ever blocks the ones after
it; three consecutive food failures on distinct ids within one pass
escalate to global, so a detail-wide outage stops the pass with the
provider's reason instead of counting against every row — per pass only,
so a library-wide outage can still hold a recipe's one or two uncached
decisions after three sweeps, noted); a pass that throws clears the keys it marked before rethrowing;
`markDerivedIfUnchanged` is one guarded single-row UPDATE. One action
table (`holdActions` in salt_shared) says for every hold family which
decisions finish it, which buttons are offered, which the PUT accepts and
whether the decision may go library-wide — read by the server's PUT gates
(a confirm on `food_gone` is a 422 before any request and never reaches
`putDecision`), by the queue's `finishes` SQL, and by the app's sheet,
queue and copy, with a parity pin on each side; the nutrition body names
why it is stale (`stale_reason`: inputs changed, or a decision waiting on
USDA). Migration 016 adds `retry_count` and an `fdc_search_cache_foods`
index kept by triggers, so the search-cache lookup is indexed (a member
GET of 400 typed rows 3.3 s → under 0.1 s); the matches GET resolves each
row's food once; one FDC request per food per pass (100 napa rows with a
missing sibling: 401 requests and 3.2 s → 1 request and 50 ms). RULE B: a
frying temperature's clause starts at the last clause mark, never at a
heat verb (a mark followed directly by a heat participle opens no clause —
"in the smoker, holding it at 300" stays an oven's heat); the governing
words are located once per sentence and each temperature answered by
forward pointers, with a `heatClauseChars` pin bounding the characters
scanned (the quadratic shapes 2.5 s → 0.37 s, below v26); vessel compounds
(Dutch and French ovens, oven-safe and -proof in every spelling, broiler
and grill pans and -safe vessels) never exclude; the fry range stays
300–399 °F — exactly six corpus sentences name a fat at 400–450 °F, and
widening would have held 0672's eaten quarter cup of coconut oil as an
ambiguous medium; a food-free density table serves the threshold readers
only (bread crumbs 0.45, starch 0.54, shortening and lard 0.87 from the
FDC records — putting the keys in the shared table would have moved ten
replay rows). RULE C: the naming inversion is gated by
measured cost, not by a proxy — the first cut declared a one-line reader
and built the inversion on a second declared line, which the verifier
found still built 22 inversions on the oil-reach GET (the viewed recipe
shares ten keys with each reached recipe); the closer deleted the proxy
and `_naming` now scans one head at a time, counting the step characters
each scan reads (`namingPaid`), and builds the inversion only when the
scans already paid would have paid for it (30 × the step characters, the
constants measured), so the reach builds none, the GET exactly two (its
own recipe and the reach's copy of it), the apply-to-all none (the
21-recipe oil reach GET 6.3 s → 1.5 s, its apply-to-all 6.4 s → 1.5 s; the
oil GET stays 4–6 % over a garlic-line GET because each reached recipe is
asked about eight foods, accepted); `_wordsOf` confirms each word where
it stands instead of rescanning the sentence per head; the pairing lays out a run of identical-text rows in its
own order and swaps twins back onto their own lines afterwards, so seed
41487's save pairs in 4,916 expansions (39,789 before) and the gap oracle
runs 1,000 seeds clean — twins separated by other lines can still exhaust
the budget (once in 2,000 twin-heavy saves; grouping them would change the
cost model and is left for a decision). Replay on snapshot 13: calls 0;
zero rows differ from v27; counted 13,073, check 401, no grams 104, no
match 37, complete 830, partial 368. The oracle: 0 violations in 1,000
plain, 1,000 gap and 300 outage seeds. matcherVersion 28.

### Run 059's fixes: a hold re-read before it is enforced, every line kind, the job's units, a boundary moved not removed, a cost that is the cost (matcher v29)

Run 059 (both fleets on v28, 2026-10-03; no HIGH) found each v28 rule
right where it was applied and wrong one step over. The `food_unavailable`
shortcut read only `fdc_food_cache` and the PUT's gate read the stored
hold, while the GET derived from every cache — so a recovered row stayed
held forever with the GET showing it counted and a confirm refused with a
false "USDA has no record". The engine's own lines had no food-failure
handling: a failure on an undecided line threw the pass, dropped the
recipe's counts and was never held, so a detail outage never escalated
(the sweep ground all 1,198 recipes at four requests and 18 s each and
ended "done", where v27 stopped after one), while three broken records in
one recipe tripped the per-pass escalation into a permanent stop. RULE B's
mark-only clause had removed the heat-verb boundary without replacing it,
so an earlier oven in the same clause governed the fat's own temperature
("Heat the oven to 200 degrees and heat the oil to 350" zeroed nothing).
The amortiser charged characters while the regex charged pattern-dependent
work (a crafted step 10–20× under-counted); consecutive twins with one
edit still exhausted the pairing budget; a PUT made one sequential request
per uncached food with no stop on a global failure. The critics added a
pass that dies mid-await keeping its marks (fresh with uncounted totals)
and `{skipped: true, grams}` carrying typed grams past the no-record gate.
So v29 (2026-10-03) states each rule with its unit and its consumers. RULE
A: a hold is re-read before it is enforced — one cache-only derivation
(`cacheOnly` → `derivedFor` → `knownFood`, the detail cache then the search
index) is the only reader for the compute's shortcut, the PUT's gate and
the GET, and a cache write that regains a food re-opens the rows held on
it (`unholdOn`, migration 017's partial index) so the next sweep re-reads
them; an engine line whose candidate, prior decision or sibling fails gets
its own row, counted by the same closure as a decided row and held
`food_unavailable` after three failures while the pass goes on; the
escalation is counted across the job (`_JobWatch`: consecutive food
failures on distinct ids, reset by any answered detail; a food that
failed once is not asked again in that job) under three rulings the two
close rounds settled — every food failure is always counted on its row,
including the one that tips an outage; the run must span two recipes, so
three broken records in one recipe are that recipe's held rows and never
an outage; and within one pass, three consecutive distinct failures
suspend that recipe's remaining details (its failed rows counted, the
rest left underived) so a detail outage costs at most four requests per
sweep whatever the recipe size, where v28 spent one per recipe over the
whole library; a pass is visible as in progress until its totals are
written (migration 017's `computing`, an owned count each writer takes
before its first row write and releases with its own totals in one
transaction — a pass that throws or dies leaves the recipe stale, the
boot clears the stamp of every recipe still counted as computing and the
banner says a compute is in progress or was interrupted); the
PUT gate reads every verb in the body (`skipped` with anything else is a
422 "one decision per request"); a PUT resolves only its own line's food
and sibling (at most two requests, stopping on the first global failure —
400 underived rows: one request and 54 ms where v28 made four hundred);
the held write keeps its retry count and only an `all`-scope sweep re-asks
a held row, once; every hold family's membership lives on its `holdActions`
entry (`HoldKind`) and the hand-copied lists are gone. RULE B: a
temperature's clause starts at the latest of a clause mark, an "and/then"
opener or the fat's own mention, and never at the evidence verb (a mark
or opener whose phrase opens on a non-fry heat verb — "holding it", "heat
it" — is no cut, which keeps "in the smoker, holding it at 300" the
smoker's); the participle exception is deleted (the fat's mention inside
the participle phrase is the boundary that keeps the oven out); the
hyphenated vessels never exclude; the heat reading is built once per
sentence per index (`_HeatReading`, every pass lazy and counted — the
heat shapes 35–45 % below v27); the failure classification is a table
pinned arm by arm (a malformed, empty or wrong-shaped 200 on a detail is a
food failure — the detail is parsed defensively, where v28 threw a type
error — a search failure of any kind global, a connect error or timeout
global — argued: nothing in it names a food). RULE C: the per-head scan is an
exact-cost lookup over a per-step word index (`_Words`, every word's start
and key in one pass), the head confirmed at the word, `namingPaid`
counting words visited and the inversion built at twelve lookups per word
measured on those units — the `\b<lead>` regex pass, whose cost per
character varied seventy-fold with the text, is gone (the crafted-step
read 430 → 78 ms); the first verifier measured the PUT paths 8–15 % over
v28 and the closer profiled it to a one-time JIT compile on the first
call plus a twin table copied when there were no twins and the word
index built in growable lists — both fixed, and under the production AOT
build every PUT path is at v28 within noise, the cold oil reach 2 % over
(the exact-cost index, stated); the pairing treats a run of identical-text rows as one
item (the search branches per run, the bound reads a run's untaken rows
as one block, a surplus settled once by a DP — fewest decisions lost, then
fewest rows moved, ties from the end): 400 twins with one edit 10,000 →
~800 expansions and 1–4 s → 20–44 ms. Replay on snapshot 13: calls 0;
zero rows differ from v28; counted 13,073, check 401, no grams 104, no
match 37, complete 830, partial 368. The oracle: 0 violations in 1,000
plain, 1,000 gap, 300 outage and 2,000 twin-fuzz seeds. The owner's
gate on the final tree: every named symbol grepped present or deleted,
the server suite with the corpus (1,954) and the nutrition suite without
it (717) green, and two mutants anchored on code and restored from a
snapshot copy — the two-recipe span rule weakened to one recipe
(`_run.values.toSet().length > 0`) fails the O11 one-recipe pin, and the
freshness predicate without its `computing > 0` term fails the
interrupted-pass pin. matcherVersion 29.
Deferred, stated: twins separated by other lines (one budget hit in 30,000
two-text saves); the queue's SQL reads the stored row and catches up at
the next stale sweep; a held engine row (no food on it) is re-asked only
by an `all` sweep; a skip carried by an amount edit can be held
`food_unavailable` on its old text.

### The accuracy track, part 1: the rulings already made, built (matcher v30)

After Run 060 (the exit review of the engine loop, 2026-10-03) the owner
chose to stop the engine loop at v29 and spend the effort on accuracy, which
is gated on the open rulings. While mapping those rulings it turned out
that nothing from checkpoint 9's Q6 and Q7 had ever shipped: v22 built the
four hold rulings only, and the bone-in group that was marked "build now"
was never built. So v30 (2026-10-03) builds exactly what was already ruled
and needed no new answer. Q7's bone-in parts: 18 rank-as items read their
raw record under the meats-and-birds ruling (gross weight, labelled
approximate, unless the record publishes a refuse yield — the Boston butt
reads USDA's 0.76), three of them flagged approximations (flap meat on top
sirloin; turkey drumsticks-and-thighs and leg quarters on the thigh record),
and "rib slabs" buys bone; the fresh ham waits for its detail in the live
step. Q6's two chile figures printed BY WEIGHT in the corpus — a dried New
Mexican and a dried guajillo pod at 7.1 g (ATK's "3 medium New Mexican pods
(about ¾ ounce)", "4 large dried guajillo chiles … (about 1 ounce)") —
join the piece table keyed on the dried item, flagged approximate with the
source in the label (a new `_approximatePieces` label map; `_pieceLookup`
returns its key); the volume-printed and proposed figures wait for the
rulings the owner gave the same evening (part 2). The live step's rules are
built dry: every entry commented with the detail it waits on, and an
enable experiment asked exactly ten details and no search (the plan's pear
item is already landed, its weight-in-text item is a mechanism and is
dropped, item 10 is a detail not a search). Replay on snapshot 13: calls 0;
24 rows differ from v29 — the 20 bone-in rows check → counted and the 4
chile rows no grams → counted, every other row byte-identical; counted
13,073 → 13,097, check 401 → 381, no grams 104 → 100; complete 830 → 847
(fish-and-chips, which the planner counted, is now blocked by the v22
coating hold on its flour). Six older pins the ruling superseded moved to
other real corpus lines (0249, 0002, 0651) or were strengthened from "no
grams" to the printed 7.1 g pod. The owner's gate: every fixture addition
byte-equal to a snapshot cache row, the re-pins read and judged, two
code-anchored mutants (the guajillo figure 7.1 → 7.0; the rib-slab refuse
term removed) killed and restored, the fresh-copy replay identical to the
fixer's, the server suite with the corpus 1,958 green. matcherVersion 30.

### The accuracy track, part 2: the checkpoint 10 rulings, built (matcher v31)

The owner's rulings of 2026-10-03 (the decision log's entry of that date)
are built as v31 (2026-10-03, afternoon), from the planners' tables and four read-only
preparation reports (the lasagna figures sourced from manufacturers' box
specifications, the chorizo record check, the forty misc mappings read one
by one, the dredge-reach survey). Q6: every approved piece figure, each
flagged approximate with its source in the basis text — ginger 8 g an inch
of a "(N-inch) piece", a dried chipotle 4.6 g, orange and lemon zest strips
0.8 g an inch, the six whole spices per piece (reference figures), star
anise lines on the anise-seed record, a no-boil lasagna sheet 17 g
(Barilla's 9 oz box of at least 15 sheets; the label's 3 sheets = 51 g
agrees), a curly-edged noodle 25 g (Ronzoni's label), a lemongrass stalk
10 g, a bunch of scallions 7 × FDC's 15 g; dried jujubes and the per-inch
mild chile stay at no grams as ruled. Q7: the eight small groups exactly as
the planner wrote them (72 rank-as items, 49 flagged approximations),
anchovy paste at 6.7 g a teaspoon, the misc group's 35 kept mappings with
the prep report's modifications (a Cubanelle pepper 99 g by ATK's "3 to 4
ounces each", instant espresso at its siblings' 0.43 density) and its two
companions (the one-word fat head in the frying-medium test, so the
confit's 1,230 g of duck fat is discarded; a cornichon 3.2 g by ATK's "6
cornichons (about 2 tablespoons)"); Spanish chorizo stays on the cached
record until the live step fetches the real dry-cured one (the cached
2706179 is fresh Mexican chorizo); the light sour cream and brioche
rules are built dry for the live step. The dredge rule's one unambiguous
gap: the bread a held breading processes into its crumbs is held with its
flour (0114, 0233); the sautéed and baked classes wait for the owner's
ruling on the survey. The held-media rulings, each the narrowest reading
pinned on its recipe with the corpus's non-trips listed: 0488's poach
("remove ¼ cup liquid … discard the remaining liquid") holds its broth,
oil, onion, garlic and cumin as a part-kept medium; 0042's two tablespoons
of dressing oil count (the fat's amounts written after its last discard);
0288's pan-fry oil and the two fritters' oil are held ambiguous (a frying
verb with no heat, discard or pour-off sentence and no line of the fat
zeroed by the mass rule — the guard that keeps 0672's eaten coconut oil
counted). A flagged piece figure under 10 g prints one decimal ("3.2 g
each", "4.6 g each", "7.1 g each"). Replay on snapshot 13: calls 0; 191
rows differ from v30, every one traced to a ruling, none a person's row;
counted 13,097 → 13,260, check 381 → 269, no grams 100 → 54, no match 37 →
32; complete 847 → 939 (95 recipes complete, 3 go to review by the rulings:
0488 and the two fritter recipes). Twenty-two existing pins the rulings
superseded moved to the ruled value or to another real corpus line; the
contract goldens changed on their black-vinegar line only (now balsamic
with its portions). Four close rounds in all: the verifier's two unpinned
guards (the per-inch record gate; where the eaten parts start after the
pour-away step) pinned on corpus lines with stated-exception edits. The
owner's gate: every one of the 73 fixture additions byte-equal to a snapshot
cache row, the re-pins read and judged, two code-anchored mutants (the
lasagna figure 17 → 16; the fat companion dropped) killed and restored, the
fresh-copy replay identical to the verifier's, the server suite with the
corpus and the shared suite green. The live step after v31: 12 food details
and one search (`scratchpad/fix31/live_step.md` archived under
`.claude/diag/2026-10-01/fix31/`). matcherVersion 31.

### The accuracy track, part 3: the live step, spent and enabled (matcher v32)

The live step was spent on 2026-10-03 by the owner on a scratch copy of
snapshot 13 with the deployment's key attached read-only for the run and
deleted after: 14 requests, every one named in advance by the dry rules
v30 and v31 had built — 12 food details (the chicken leg quarters, the
oil-packed tuna, tamarinds, the whole egg, cranberry juice cocktail,
dehydrated onions, the fresh ham, khorasan wheat, canned pimento, the
portobello, light sour cream, brioche) and two searches for the Spanish
chorizo. The searches showed that FoodData Central has no dry-cured
Spanish chorizo record at all (its SR chorizo is the fresh Mexican link at
296 kcal), so the five Spanish-chorizo lines count on "Salami, Italian,
pork" (174603, 425 kcal; sodium about half high against a Spanish label)
as a flagged approximation at no further cost — the preparation report's
recommendation. v32 (2026-10-03) then enabled each dry rule only after
its stated check against the real record: nine checks passed (the
tamarind and egg volume siblings publish a cup portion, the juice, onions
and pimento a cup or tablespoon, the tuna its can, the leg quarters and
the fresh ham no refuse yield — so the gross weight, labelled approximate,
under the meats ruling); the portobello stays dry (its record publishes a
serving, no per-cap portion); the brioche enables through a `brioche bun`
piece figure of 77 g read from the record's own "1 piece" portion and
flagged approximate because the piece is read as one bun. Replay on the
fetched copy: calls 0; 20 rows differ from v31, every one attributed to an
enabled item, none a person's row; counted 13,260 → 13,275, check 269 →
258, no grams 54 → 50; complete 939 → 949. Fixtures: the 12 details and 4
searches added as byte-equal copies of the fetched copy's rows; the
superseded pins (the fresh ham "waits for its detail", the leg quarters
below the gate, the tamarind lines at no grams) re-pinned; the contract
goldens changed on the ham entry only. Four verifier rounds (two close
rounds; the last pass with observations only). The owner's gate: the
fixtures checked against the fetched copy, the re-pins read, two
code-anchored mutants (the tamarind sibling removed; the chorizo flag
removed) killed and restored, the replay re-run on a fresh copy, the
suites green; the owner added the brioche flag the verifier observed was
missing. The fetched copy, key-stripped, is snapshot 14 — the replay
reference from here on (`.claude/diag/2026-10-01/snap14.db`). The
portobello singular (2003598) remains the one live-step item not enabled.
matcherVersion 32.

### The accuracy track, part 4: the dredge-reach ruling (matcher v33)

The owner ruled on the dredge survey (2026-10-03, evening): a reachable
coating line is held whenever the directions leave an excess of the coat
behind, in every cooking class, and counted whenever the coat is wholly
eaten; a blanket coating fraction stays ruled out. v33 (2026-10-03) builds
it as the narrowest text signal the survey's deciding sentences support:
a step sentence in which a removal verb (shake, remove, pat) reaches the
word "excess" followed by the coat, a conjunction, punctuation or the end
("dredge in the flour, shaking off the excess", "using a pastry brush,
remove excess cornstarch", "thoroughly pat off the excess cornstarch
mixture"), never a liquid's excess and never in a step that names a dough
(rustic dinner rolls and pita are dusted and shaken off and are not
dredges). A coat set out in a shallow dish is not a signal on its own: that
reading would have held katsu, chicken parmesan, the salmon cakes, the crab
cakes and chicken marsala against the survey. The frying ruling of
checkpoint 9 stands as a sufficient condition, so no held dredge is
un-held; the bread a newly held breading processes into its crumbs, and a
crumb or panko line the steps call by another name, are held with the
flour of the same coat; a divided "plus" line whose first part is set out
in a pie plate for the dredge keeps its eaten part counted. The engine's
reading reproduces the survey's judgment on all 47 coating recipes (32
leave an excess, 15 do not). The review screen's wording for the hold no
longer says "fried": a dredge whose excess is discarded, and how much the
food keeps is not written. Replay on snapshot 14: calls 0; 25 rows differ
from v32 — 18 flour or cornstarch lines in the sautéed, baked and shallow
classes, 5 bread lines and 2 crumb lines of the same coats — every one an
auto row with no hold that is now held `coating`, no person's row, no held
row un-held; counted 13,275 → 13,250, check 258 → 283; complete 949 → 932
(17 recipes to review: the two piccatas, chicken francese, saltimbocca,
meunière, skillet chicken and rice, better chicken marsala, parmesan-
crusted cutlets, pan-seared salmon steaks, maple-glazed pork tenderloin,
Kiev, nut-crusted chicken, crunchy baked pork chops, crunchy oven-fried
fish, lighter chicken parmesan, oven-fried onion rings, stuffed chicken
cutlets). Follow-up questions recorded for the owner, not decided: the
four fried dredges the survey reads as leaving no excess but the frying
ruling holds (0288, 0149, 0525, 0042); the coat components outside the head
set that stay counted (0117's almonds, 0150's Melba toast, 0315's saltines
and potato chips, 0419's Parmesan). Two verifier rounds (one close round
added the crumb-by-another-name arm). The owner's gate: the re-pins read,
two code-anchored mutants (the excess condition dropped from the dredge
gate; the "pat" verb dropped from the signal) killed and restored, the
fresh-copy replay identical to the verifier's, the three analyzers and the
suites green. matcherVersion 33.

### The accuracy track, part 5: the coat's other layers (matcher v34)

v33 left two questions for the owner, who ruled on both (2026-10-03,
night: "the narrow version for both lists"). The four fried dredges the
survey reads as leaving no excess sentence (crab cakes, easier fried
chicken, orange chicken, almond-crusted chicken) stay held by the frying
ruling — no change. The coat layers outside the flour and crumb head set
are held only narrowly, and v34 (2026-10-04) builds that: a line whose head
is a nut, cheese, cracker, chip, cornflake or Melba toast, sized above the
quarter-cup guard and the first of its head in the recipe, is held
`coating` when the steps name it in the sentence that sets the coat out in
its shallow dish or mixes it with the crumbs, and the recipe either holds a
dredge already (the v33 gate as it stands) or leaves an excess of the coat
(the Melba toast of oven-fried chicken, whose coat has no flour line).
Cheese in a filling or a sauce, nuts in a strudel, chips on the side and
a crust no step leaves an excess of stay counted, each pinned as a
non-trip; a row with no food gets no hold (the cornflakes stay no match).
The rule reached eight rows, not the six the brief enumerated: the
Parmesan stirred into the already held crumbs of eggplant parmesan and
lighter chicken parmesan is a layer mixed evenly through a held coat, left
in the dish in the same share, and the two verifier rounds and the owner
agreed the enumeration was short, not the rule wide. Replay on snapshot
14: calls 0; 8 rows differ from v33 — the almonds of two recipes, the
saltines and potato chips of the onion rings, three Parmesan lines and the
Melba toast — every one an unheld auto row now held `coating`, no person's
row, no held row un-held, no no-match row touched; counted 13,250 →
13,242, check 283 → 291; complete 932 → 931 (oven-fried chicken alone
enters the review queue; the others were already there). The review
screen's wording now reads "part of a coating whose excess is discarded"
so a nut or cheese layer reads true. Two verifier rounds found the
enumeration question only; the third verifier's agent wrote its report
and stalled on its return (the app analyzer took fifteen minutes on this
machine), so the owner's gate stood in for its verdict: the two search
fixtures byte-equal to snapshot rows, the re-pins read, two code-anchored
mutants (the held-dredge-or-excess condition dropped; the almond head
dropped) killed and restored, the fresh-copy replay identical to that
verifier's, the analyzers and the suites green. matcherVersion 34.

### The accuracy track, part 6: the portobello caps (matcher v35)

The one live-step item v32 could not enable — the portobello cap, whose
Foundation record publishes a serving marker and no per-piece weight — went
to the owner, who chose to spend two more requests for FoodData Central's
own figure (2026-10-04). The search "mushrooms portabella raw" returned the
SR Legacy record 169255 "Mushrooms, portabella, raw", and its detail
publishes "1 piece whole" 84 g and "cup diced" 86 g. v35 (2026-10-04) points
both count lines at it — the stew's "1 large portobello mushroom cap",
which had sat on a pork leg steak at low confidence, and the stir-fry's
"6 to 8 portobello mushrooms", which had sat on crimini with no grams —
through rank-as items reading that answer, and sizes them by an 84 g piece
figure read from the record (the engine's whole-item reader skips a
"piece" portion with no unit, so the figure is a table entry), flagged
approximate because a whole mushroom's weight is read for a stemmed cap.
"Large" is not a size word, so the cap reads 84 g; the bare range reads its
midpoint, 7 × 84 = 588 g. The ragu's weight line stays on the Foundation
record, pinned. Replay on the fetched copy (snapshot 15): calls 0; exactly 2
rows differ from v34, both engine rows, no person row; counted 13,242 →
13,244, check 291 → 290, no grams 50 → 49; complete 931 → 932 (the stir-fry;
the stew still waits on four parsnips with no weight). Fixtures: the search
and the detail copied byte for byte from the fetched copy. Live requests on
the accuracy track: 16. One verifier round, no defects; the owner's gate:
the fixtures checked, the re-pins read, one code-anchored mutant (84 → 80)
killed and restored, the fresh-copy replay identical to the verifier's, the
suite green. The fetched copy, key-stripped, is snapshot 15 — the replay
reference from here on. matcherVersion 35.

### Before the first run: an engine line keeps what it had (v36, matcher version unchanged)

Of the exit review's deferred findings, one was reachable on an ordinary
admin sweep and the owner chose to fix it before the first real run
(2026-10-04): v29's engine-line failure handling built a fresh unmatched
row whenever an undecided line's food failed and the line had no
already-unavailable row, and wrote it over the line's current engine row —
so one transient failure on an `all` or stale sweep destroyed a previously
correct auto match (0857 complete 13/13 at 464.8 kcal → one 500 on the
butter's detail → "unmatched / FoodData Central could not serve this
food", 12/13 at 363 kcal, until a later sweep). v36 completes RULE A's
"every line kind" with "keep what was there": an engine line that already
has an auto row with a food is treated on a food failure exactly like a
decided row — the row kept with its food, description, grams and status,
left underived with its retry count incremented, the recipe stale
(`stale_reason` underived), the pass continuing; held `food_unavailable`
after three failures with the food kept so a reviewer sees what it was;
re-read from the caches only on a stale sweep and asked of FDC once per
`all` sweep like any held row; a kept row whose food is not cached is left
out of the totals the way a decided row is (the first cut set the
`unavailable:` stamp and ran three passes in one sweep, counting the row
three times — caught by the v29 O4-shape pin and fixed). The unmatched
note row is written only when the line has no row with a food (v29's
behaviour there, pinned). The freshness predicate's engine half now also
reads an auto or unmatched row with a retry count and no hold as underived.
The job watch, the per-pass suspension and the GLOBAL classes are untouched
and their suites green; the oracle's outage mode clean. The matcher version
stays 35: failure-path handling only, and a cache-only replay of snapshot
15 moves no row. Pins on 0857 end to end (fail once → kept and stale;
recover → one request, 464.8 kcal; fail three times → held with the food;
the `all` re-ask recovers), the no-prior-row case, and a job-driven shape;
v28's A12 re-pinned (its last assertion had pinned the overwrite itself).
Three verifier rounds (two close rounds). The owner's gate: the re-pin
read, one code-anchored mutant (the kept-row arm made unreachable) killed
and restored, the fresh-copy replay with zero rows differing, the suites
and the outage oracle green.

### The queue sweep, part 1: every zero-request group the owner approved (matcher v37)

With the engine loop closed and the first run live, the owner's third
decision (2026-10-04) was to work the review queue's engine side rather
than leave 393 lines for a person: a read-only planning pass over the 131
lines below the confidence gate, the 49 matched lines with no weight and
the 32 lines with no match produced an approval table (every proposal a
named record or a sourced figure; a sample audit of the ten largest
proposals found no wrong food), and the owner approved it with my
recommendations on the six judgment calls. v37 (2026-10-04) builds every
zero-request group: right records that cached answers already named
(pears, a whole side of salmon by ATK's printed "about 3½ pounds", raisins,
cheddar, orange juice, raw cashews …), density keys from weights ATK prints
in the corpus (pearl onions, lentils, strawberries, grape tomatoes, cooked
chicken, shredded apple), ATK's own equivalences (a yeast envelope, "about
8 fillets", a trimmed weight, a sugar cube from the recipe's own yield),
FDC's own portions for olives, jalapeños and a baguette by the inch, two
parse fixes; flagged stand-ins on precedents the owner had set (mirin on
the sweet-wine record, gochujang and chipotle in adobo on sriracha,
doenjang on miso, galangal on ginger, culantro on cilantro, alcaparrado on
green olives, five-spice on pumpkin pie spice, garam masala on curry
powder, Sichuan and pink peppercorns on black pepper, white fish on cod,
mixed herbs on parsley, roasted red pepper at the pimento density, gyoza
wrappers at the wonton figure, crème fraîche on heavy cream at a 1.01
density, nonpareils at sugar's density); the owner's answers (canning salt
counted on table salt, a sea scallop 34 g flagged); food-only fixes on
lines already accounted as zero; and a class rule for zero-nutrient
flavourings (an explicit list — liquid smoke, red and green food
colouring, a pickling crisp, bitters, a vanilla bean — each counting 0 g
on no food with the basis "flavouring, no nutrients", reaching exactly its
14 library lines). The request groups (30 requests: bulgur, pectin, barley
malt, canned sour cherries, a per-cookie portion, nine same-food records
for portions, nori, frisée, cremini, ya cai, and three speculative
searches) are built dry for the live step. Deviations from the planners,
each pinned: the pear's rank words tie an FNDDS record ahead of the SR one
and were replaced; the cheddar line lands on the record the library's
other eight cheddar lines use; the francese olive oil reads the
extra-virgin answer; a density figure applies only where the record has
no volume figure of its own; the fragment rule is narrowed to parenthesised
or continuation lines; two held second-food chipotle lines gain the
sriracha food while staying held. Replay on snapshot 15: calls 0; 113 rows
differ from v36, every one attributed to the planners' row table or the
flavourings list, none a person's row, no hold changed; counted 13,244 →
13,343, check 290 → 232, no grams 49 → 23, no match 32 → 17; complete 932 →
1,004 (72 recipes complete, none back). Fixtures: 17 details and 20
searches copied byte for byte from snapshot 15. Sixteen older pins moved
to other real lines (the Sichuan peppercorns they used now lift). Two
verifier rounds (one close round). The owner's gate: the fixtures checked,
the re-pins read, two code-anchored mutants (a flavouring dropped from the
class; the lentil density changed) killed and restored, the fresh-copy
replay identical to the verifier's, the suite green; three engine comments
that pointed at a scratch file repointed at API.md. matcherVersion 37.

### The queue sweep, part 2: the request groups, enabled (matcher v38)

The owner spent v37's live step on 2026-10-04: 26 requests on a scratch
copy of snapshot 15 (21 details and 5 searches; one detail skipped because
its rule could not rank the record first, one already cached), the key
attached read-only for the run and deleted after, the result snapshot 16.
Two searches found no food at all — FoodData Central has no freekeh and no
candied ginger (the 25 candidates for "candied ginger" are teas, pickled
root, ginger ale and candy bars) — so those lines stay a person's, as the
plan said they would; the farro search found only pearled farro with a
serving marker, so the whole-farro line stays as it was. v38 (2026-10-04)
enabled twelve groups whose stated check passed on the real portions —
bulgur (cup 140 g), diastatic malt (cup 162 g), roasted pepitas, Oreos (a
12 g cookie read from FDC's "3 cookie" 36 g), turnip (one whole 120 g),
romaine (the inner leaf 6 g; the outer is 28 g — the owner's call if a
recipe means whole outer leaves), frisée on the endive record, cremini (a
20 g whole mushroom, flagged), ya cai on salted mustard cabbage (flagged),
and three volume siblings (radicchio, cauliflower, canned chickpeas) — and
left nine dry with the portions FDC actually published (pectin by the
package only, fennel bulb only, Morello cherries with no reader for the
jar weight, xanthan by the ounce, parsnips by the cup of slices, no large
kiwi, malted milk powder by the heaping teaspoon only, no nori sheet,
cashews by the ounce). Replay on snapshot 16: calls 0; 36 rows differ from
v37, every one attributed to an enabled item (eighteen cremini rows change
food only), no person's row, no hold changed; counted 13,343 → 13,361,
check 232 → 223, no grams 23 → 17, no match 17 → 14; complete 1,004 →
1,016. Fixtures: 22 details and 13 searches byte-equal to snapshot 16.
Two verifier rounds (one close round). The owner's gate: the fixtures
checked, the re-pins read, two code-anchored mutants (the Oreo figure; the
frisée item removed) killed and restored, the fresh-copy replay identical
to the verifier's, the suite green; a misplaced colon in API.md that v37
had introduced put right. The accuracy track's live requests: 42 in all.
matcherVersion 38.

### Edible yields, part 1: the bone-in class yields, skin, shell, size and two prep losses (matcher v39)

The blind accuracy audit (2026-10-05; `.claude/diag/2026-10-05/audit1/`)
graded 230 blind lines and recomputed 25 recipes by hand: the engine's
food choice was wrong on one of 200 counted lines, and the mass ran high where
a line's weight is what was bought rather than what is eaten — bone-in
cuts at gross weight alone were 83 % of the sample's calorie error. The
owner ruled on the planners' nine items the same day ("go with your
recommendations"; the decision-log entry below), and v39 (2026-10-05)
builds everything that needs no request. Y1, the bone-in class yields,
REVISES checkpoint 6's #11 and #5: a line that buys refuse, weighed from
a printed weight, on a record that publishes no refuse portion of its
own, reads its class figure — every one an FDC portion (pork bone-in
chops 0.662 from 168242's own refuse; ribs 0.653 from country-style ribs;
bone-in pork roasts and hams 0.758 from the Boston butt; beef standing rib
0.758 on the same figure; chicken and turkey parts 0.608 from the whole
chicken's ready-to-cook yield; a whole turkey 0.608 as an interim; bony
beef, lamb and veal 0.657, the median; oxtails 0.564 from the record's
own "1 oz yields 16 g"); the either-bone steaks and ham hocks stay gross;
a record's own refuse portion and the whole chicken's ready-to-cook yield
keep precedence. Y2 un-holds five shellfish lines whose grams need no
shell yield (a dozen mussels and two dozen oysters at FNDDS's 15 g of
meat; shell-on shrimp the prep note says are eaten whole; two live
lobsters at the record's own 200 g) and keeps thirteen held. Y3 moves a
bone-in, skin-on thigh or leg quarter whose recipe discards the skin to
the cached meat-only record at the bone yield × FDC's meat share (0.795,
0.770), on a narrow signal (the line's "skin removed", or a step that
removes or discards the skin with no sentence reserving, laying back,
stretching or trimming it); the breast and whole-bird shares are built
dry for the live step. D1 reads canned coconut milk on the SR canned
record (197 kcal) instead of the FNDDS drink (31 kcal), unflagged. C1 and
C3 read "small" and "large" on a counted onion, carrot or round tomato
from the SR records' own size portions, and a plum tomato at 62 g. A3 and
T1 are the two prep losses with a printed figure: a peeled banana at
FDC's 115 g "Peeled" portion and drained canned tomatoes at × 0.54 (ATK's
own "3 cups juice" from two 28-ounce cans), each only when the grams come
from a printed weight and the word sits in the line's tail after its
first top-level comma. The first verifier round found the batch's one
real defect before it shipped: the skin share was keyed on the meat-only
record, and a routine Confirm of a moved row wrote that record for the
item key — so Chicken Provençal's thighs, confirmed, would have put the
share on Chicken Teriyaki's skin-eaten thighs across the library. Closed
at the root: the share is read only where the line's own recipe trips the
signal, the move applies to every auto row on the skin-on record (the
engine's pick or a carried decision) and never to a person's own row, and
a decision written from a moved row records the skin-on record bought.
Replay on snapshot 16: calls 0; 271 rows differ from v38, every one
attributed (Y1 96, Y3 13, Y2 5, D1 9, C1 114, C3 4, A3 2, T1 28), no
person's row, no status change, the only hold changes Y2's five; counted
13,361 → 13,366, check 223 → 218, no grams 17, no match 14; complete
1,016 → 1,019. Recipes moving by more than 10 % a serving: Y1 100 of 103,
Y3 12, Y2 4, D1 9, the rest none — the plan's counts. Two figures differ
from the plan's and are kept: the two coconut-milk volume lines read the
`milk` density (182.76 g, 121.84 g) as the library's three canned lines
already do, not 170173's cup; C1 reaches 114 rows, not 102, because the
rule sizes an onion of any colour (eleven small red onions) and reads "1
small carrot, chopped medium" by its head. Fixtures: 12 details and 9
searches, each equal to its snapshot-16 row; the two contract goldens
regenerated (a 3½-pound chicken 1,587.6 → 966.0 g; a bone-in ham 3,628.7
→ 2,750.2 g). Re-pins: v7–v11, v17, v21, v30, v32, the sweep audit
398/299, the seasoning hash. The owner's gate: every named mechanism
grepped, the fixtures compared to the snapshot rows, every re-pinned
bound read (none widened), two code-anchored mutants (the poultry figure;
the "small" term of the size read) killed and restored, a fresh-copy
replay byte-identical to the verifier's, the analyzer and the full suite
green. matcherVersion 39.

### Edible yields, part 2: the live step, spent and enabled (matcher v40)

The owner spent the plan's live step on 2026-10-05: 13 requests (3
searches, 10 details) on a scratch copy of snapshot 16, the key attached
read-only for each stage and deleted after it, the result snapshot 17
(`.claude/diag/2026-10-05/snap17.db`; the log `live39_record.log`). The
plan's own conditions decided every item from what FDC answered. Enabled
as v40 (2026-10-05): a whole bird or pieces on 171447 whose recipe
discards the skin moves, by v39's move semantics, to SR 171052 "Chicken,
broilers or fryers, meat only, raw" — the search's first record, whose
own portion gives 197 g of meat a ready-to-cook pound against 171447's
276 g of meat and skin — a whole bird read by the existing ready-to-cook
reader, unflagged where the whole skin goes and flagged where the
recipe keeps part of it (Grilled Lemon Chicken's "leaving skin on wings",
which the plan said the flag must name — a second closer round added it),
pieces at the same per-pound figure flagged (the whole bird's part mix
assumed); and the six clam lines bought by weight rank as SR
174214, whose detail publishes "lb (with shell), yield after shell
removed" 68 g, read by a reader for that one portion shape, so they count
at 0.15 of the weight bought and the `in_shell` hold lifts. Not enabled,
each recorded in API.md with FDC's answer: the breast share (the skinless
breast record publishes no half-breast portion; its "piece" is 272 g
against a 145 g half), the whole-turkey yield (no raw meat-and-skin back
or neck record exists and the meat-only ones publish no share, so the
three parts' 0.626 is a partial sum and the interim 0.608 stays), the
mussels (no with-shell portion; five lines stay held), the canned beans
(the chickpea pair names no can size, so the same-can condition is
undetermined and the other pairs were not fetched — the owner's open
question). The verifier's first round found that v39's skin signal, inert
for a whole bird until now, tripped Classic Chicken Noodle Soup's bird on
a step that discards the skin "from the breast pieces" only; the closer
narrowed the shared predicate at its root — a skin-off sentence that
names a part trips only a line whose item names that part — which moves
no v39 row and changes only that recipe, and pinned the pieces arm's trip
gate. Replay on snapshot 17: calls 0; 11 rows differ from v39, every one
attributed (E1 5, E2 6), no person's row, no status change, the only hold
changes the six clam un-holds; counted 13,366 → 13,372, check 218 → 212,
no grams 17, no match 14; complete 1,019 → 1,022 (cataplana, New England
clam chowder and paella on the grill finish). Fixtures: 3 details and 1
search, each equal to its snapshot-17 row. Re-pins: v7, v10, v11, v16, the
v39 meat suite's two clam rows, the sweep audit 401/301, the seasoning
hash. The accuracy track's planned live requests now total 55 (API.md's
record); the v38 server sweep's 14 requests, spent before its caches were
seeded and equal to snapshot 16's answers, bring the requests actually
sent to 69. matcherVersion 40. The composite-row batch the approved mockup
calls v40 ships as matcher v41.

### The composite row: sub-recipe routing phase 1, the rendered-bacon row, the partial-label rule (matcher v41)

The owner approved the composite-row mockup on 2026-10-05 ("go with the
recommendations" on its five open questions) and, after a read-only
design pass — four planners, a synthesis, a completeness critic whose
three HIGH findings and twelve others were folded into a second and third
draft, each rechecked — ruled on the design's ten questions as recommended
(the decision-log entry). v41 (2026-10-05) builds it in two commits. The
SERVER commit: migration 018 adds four nullable columns to the matches
table (the child recipe, its share, the child's stamp, the parts JSON) —
still one row per line, nothing in YAML. A reference line ("1 recipe X",
"(this page)", "(recipes follow)") resolves, first hit wins: no amount →
a marinade (held `discarded_recipe`, poured away) → one own section (the
0 g rule row until phase 2) → the first library title the prep note names
(flagged as a default when it names two or more) → the exact library title
(unless the parent is made FOR it — Herb Sauce's steaks) → other recipes'
sections listed, never routed → held `choose_recipe`. A routed row counts
the child's stored totals at the line's share (a written "½ recipe", "N
recipe", or the amount over the child's MAKES measure), its grams live,
accounted only while the child is complete; a child's recompute, rebase or
delete turns its parents stale and the sweep recomputes them parents last.
Rule B1 reads a bacon row whose recipe fries the bacon out and pours the
fat down to N tablespoons as cooked bacon at FDC's protein retention
(0.403) plus the kept fat as bacon grease, one row, flagged. R3: every
reference line not routed leaves the label partial and the matched count,
out of the queue. A recipe pick never enters the item-key decisions; it
travels only by an explicit apply-to-all, whose targets become the
person's own rows. The three recipe holds are line holds. The verifier's
rounds found: a share-less recipe pick stored as a counted 0 g row (now a
422 asking for the share) and two pin gaps; the fixers' own deviations,
kept: a food pick WITH typed grams on a reference line stays accepted as
shipped since Run 051 (only the bare pick is refused), and the appended
pour-off step renders the sample's pancetta row in the rules golden.
Replay on snapshot 17 through the new harness (rp41: the engine's own
sweep order, parents last; staleAfter 0; 1,198 fresh): calls 0; exactly 64
rows differ from v40 — 13 routed (the four double-crust pies on All-Butter,
flagged; peach tarte tatin unflagged; the three graham-crust pies; the
three tart-dough parents; the chocolate cream pie; the nachos' guacamole),
35 held `choose_recipe`, 3 marinades, 13 bacon rows — every one
attributed, no person's row; counted 13,372 → 13,334, check 212 → 215,
no grams 17, no match 14, choose_recipe 35; complete 1,022 → 935 (the 87
exactly the design's list; 51 of them with nothing to review until phase
2); R1 +25,702 kcal per batch (Blueberry Pie 189 → 571 kcal a serving),
R2 −891 (Wilted Spinach Salad 360 → 302). Two deviations from the approved
plan, each a ruling: 13 routes not 16 (the un-noted single-crust pies name
a section) and 87 recipes partial not "about 60" (the plan read stale
stored labels). Fixtures: 10 details and 23 searches, each equal to its
snapshot-17 row; the contract goldens regenerated and five new corpus-free
goldens through the real routes. The owner's gate: the replay reproduced
row for row, the two reserved mutants (the default = the first named
title; the kept-fat minimum) killed, analyzers clean, salt_shared 214 and
the server 2,088 green; deployed locally — migration 018 on the live
database after a key-stripped backup, the stale sweep at zero requests,
the live buckets equal to the replay. matcherVersion 41.
The APP commit, per the approved mockup (now
`docs/mockups/v41-composite-rows.html`, renamed to the matcher version that
ships it): the review sheet's row grows a routed branch (the Recipe chip,
the share and the "from the recipe" basis, the flag on its own line, Change
and "Open the recipe's matches" — members see the link only), a held
branch (the "choose recipe" badge, Choose a recipe or Skip), a two-part
branch (one row, two records with their grams, "kept in the pan", Change
as the undo) and a "not counted" badge for the rule rows R3 leaves; a
recipe fix panel with the five candidate groups in resolution order,
sections listed but not pickable, the library search, a share field
offering only the child's yield units and one following primary button;
the label's "Includes N recipe" and Partial lines, shown to members too;
the queue's fifth chip "Choose recipe" with its slots and line-hold notes;
the apply strip's recipe footer. Every string is the copy sheet's, four
disclosed where the sheet was silent. Five verifier rounds: the first
three closed string and pin gaps, the fourth pinned four rules a mutant
had shown unpinned (one named mutant equivalent — a redundant argument on
a shared table lookup), the fifth the apply footer the mockup draws but
the copy sheet omitted. flutter analyze clean, the app suite green;
theme_test untouched, no package added. Two notes left for the owner: a
"served with" reference row carries only the "not counted" badge, its
words appearing in the label's Partial line; and the queue's headers now
read in lower case throughout, as the mockup draws them.

The blind re-calibration after v39–v41 (the audit's 25 recipes; the
hand figures reused, being independent of the engine;
`.claude/diag/2026-10-05/recal_v41.md`): mean absolute error 11.3 % →
5.8 %, median 4.4 % → 4.0 %, the engine-high bias +3.4 % → +0.8 %; Blueberry
Pie +0.2 % (the dough routed), the buffalo wings −18.2 % against a hand
figure that counts the dressing the engine holds for a recipe choice, the
known person's lines unchanged. At line level, counted lines within 15 %
of the auditors' grams rose from 161 to 171 of 197 (within 25 %: 166 →
180) and the engine's gram total over the auditors' fell from 1.20 to
1.01; every bone-in line is inside 25 % but the beef back ribs (1.19×, as
the plan said). Two ceilings stand: a whole bird that keeps its wing skin
now reads 13 % under (the meat-only yield removes all skin; flagged), and
the SR meat-only thigh share runs about 17 % under the auditors' estimate
on two recipes. The remaining outliers are a person's lines, small herb
and aromatic amounts, and produce yields for a later batch.

### Canned beans by their drained share; the not-routed row note (matcher v42)

The owner's rulings on the questions left open after v41 (2026-10-06; the
decision-log entry). Canned beans: 22 lines counted a can's printed weight
on Foundation "drained and rinsed" records, so the can's liquid was counted
as beans — about 7,400 kcal across the library. The owner chose to fetch
FDC's remaining can pairs (five details on a scratch copy of snapshot 17,
the result snapshot 18) rather than apply the chickpea share to every bean,
and the pairs differ by up to six points: chickpeas 0.565, kidney 0.610,
pinto 0.627 (each drained ÷ total can from the two records' own portions);
black, cannellini and navy beans, with no cached pair, take the three
pairs' median 0.610, flagged as such; the rinsed kidney record publishes a
cup only, so rinsing adds no factor. A line that keeps the liquid
("undrained", "do not drain", "liquid reserved") keeps the can whole;
"1 can drained, 1 can undrained" takes the share on half the cans. Replay
on snapshot 19 (snapshot 18 plus the four chicken details of the skin step,
below): calls 0; exactly 19 rows differ from v41, every one a bean row
(three keep the liquid), no status, hold or bucket change; 19 recipes move,
10 by more than 10 % a serving (ultracreamy hummus −22 %, pasta e fagioli
−22 %). The review sheet: a reference row the engine does not route now
carries a one-line note under its "not counted" badge with the label's own
reason (its section has no totals yet; served with this recipe, not made
from it; no amount on the line; no share the yield can read). The queue
header keeps the lower-cased bucket inside its sentence, as the mockup drew
it. One verifier round, no defect; the owner's gate: the replay reproduced,
two mutants (the half-can rule; the served-with note) killed, analyzers and
suites green. matcherVersion 42.

The skin live step (the owner's option (b), four details, the result
snapshot 19) settled one question and reframed another: the SR "thigh with
skin" portions are boneless (the thigh pair reads 193 g with skin and 149 g
without, within 2 g of the leg record's "bone and skin removed" 147 g), so
v39's bone-then-skin stacking does not double-count the bone; the SR skin
shares agree at 21–23 % skin (0.772 thigh pair, 0.795 the leg record's
thigh, 0.770 leg) against the Foundation nutrient balance's 15–17 %. FDC
publishes no bone figure for a thigh and no wing-skin figure (the wing's
skin share by nutrient balance falls anywhere between 0.21 and 0.36, two to
four points of Grilled Lemon Chicken's 13 %). The remaining under-read on
thigh and leg lines, and on the whole bird, therefore sits in the
whole-bird bone share applied to meatier parts, which FDC does not publish
for parts; the USDA yield handbook the owner approved as a source is the
route, in phase 2's design pass. Which thigh share ships is the owner's open
choice.

The phase-2 dry run (the owner's option (a); read-only, zero requests;
`.claude/diag/2026-10-06/prep42/`): 403 sections with ingredients in 241
recipes, 2,895 lines, all stored with the `variation` tag (the 32
`component` sections carry no lines); the referenced sections are 140 with
936 lines. Against snapshot 19's caches, 2,541 section lines have a cached
answer and 146 do not — 132 distinct missing searches (16 of them
normaliser defects to fix by rule, 116 genuine), no missing detail in the
first wave, up to 113 details in a second; for the referenced sections
alone, 42 searches and up to 33 details. 259 sections would be complete at
zero requests; of the 51 recipes partial with nothing to review, 27 finish
at zero requests, 15 more need 13 genuine requests, 9 never finish through
sections (six with no amount on the reference, one served with, two whose
section has no lines). An independent checker re-derived every count.

- **2026-10-06 — after v41, the owner's answers one at a time:** (Q2) every
  not-routed reference row gets a one-line note under its badge with the
  label's reason, option (a). (Q3) the queue header keeps the lower-cased
  bucket in its sentence, option (a). (Q4) phase 2 starts with a zero-request
  dry run, then a design pass with the real request count, option (a) — done
  the same day (the v42 section). (Q5) spend requests for the wing skin and
  an SR thigh refuse figure before changing the shares, option (b) — spent
  the same day (four details; snapshot 19): the SR portions proved boneless
  and no bone or wing-skin figure exists, so the choice of thigh share (keep
  0.795; the thigh pair's 0.772; the Foundation-derived 0.84) was put back to
  the owner, who kept 0.795 ("go with your recommendation"): a published FDC
  portion stays until the part bone share is sourced from the USDA yield
  handbook in phase 2's design pass; the wing flag stands.

### The handbook yields: parts, prep losses and named cuts from USDA Agriculture Handbook 102 (matcher v43)

The question the re-calibration left open — why bone-in thighs read 17 %
under independent hand estimates — was a bone share, not a skin share: the
engine applied the whole bird's edible share (0.608) to every part. FDC
publishes no part yields, so the owner's approved source, USDA Agriculture
Handbook 102 (Food Yields Summarized by Different Stages of Preparation,
revised 1975), was fetched as a 139-page scan, rendered page by page with a
small CoreGraphics program and transcribed into two extracts with an
item-number index (`.claude/diag/2026-10-06/ah102_poultry.md`,
`ah102_produce_meat.md`). A design pass (five planners, a synthesis, a
critic with eighteen findings folded in, a recheck) produced the package
the owner ruled on the same day: two batches, the yields first (B1), and
Y1–Y13 as recommended, with Y12 reversing the morning's "keep 0.795" once
the handbook's own thigh figure was in hand. v43 (2026-10-06) builds the
yields. Poultry: a bone-in chicken or turkey part weighed from a printed
weight reads the handbook's raw boning figure for the part the line names,
the record deciding meat or meat and skin in one step (breast 74 / 65,
thigh 70 / 59, drumstick 63 / 55, wing 50 / 31; a leg and mixed pieces
derived from those by the carcass shares and flagged derived, since no
leg-quarter row exists; turkey thigh 82, leg 75, leg quarter 71, wing 61,
fryer-roaster class flagged); a whole turkey reads the handbook's "12 lb
and over" dressing step times its carcass yield (0.652) in place of the
chicken interim; skin-discarded breasts move to the Foundation skinless
record at 65; a skin-discarded thigh reads 59 from the printed weight and
the SR skin stack is retired. Kept: whole chickens at FDC's own 0.608 and
0.434 (inside the handbook's ranges) and the bone-in turkey breast at
0.608, deferred because the handbook's breast is a breast without the back
ATK's carries. Produce: a weight printed in the line's head with the prep
word in its tail reads the paring yield (potatoes 81, apples 78 or cored
90, sweet potatoes 80, pears 78, carrots 82, onions 90, leeks 44, savoy by
head cabbage 93, cauliflower 92, butternut 84, zucchini 93, summer squash
95, strawberries 94), never a count read, a trailing prepared weight,
"unpeeled", "peels reserved", or a line that also uses the part the word
would discard (the verifier's catch on a pasta whose leeks are used whole);
scallion part words on a piece read (white 37, green 59 derived). Meats
where the handbook names the cut: spareribs 0.58, standing rib 0.82, fore
shank 0.61, lamb rack 0.73 (flagged as measured unfrenched), lamb foreshank
0.70, cured spiral ham 0.70, fresh ham shank half 0.78 derived; FDC's own
refuse portions stay; bacon keeps 0.403. Replay on snapshot 19: calls 0;
198 rows differ from v42 (poultry 74, produce 103,
scallions 6, meats 15), grams and basis only except five breast rows that
change record; no bucket, status, hold or person row moves. The 25-recipe
re-calibration: mean error 5.80 → 6.13 %, median 4.00, the signed mean
+0.80 → −0.32 % — the design's predicted figures: the engine now sits a
little below the hand estimates where it sat above them, and Chicken
Provençal's thighs read 1.02× the auditors where they read 0.83×. Three
verifier rounds (a fifth breast line vetoed by its own "reserved cooked
chicken"; a savoy citation; three printed ranges; then the leek line), the
owner's gate (replay reproduced, two mutants killed, analyzers and suites
green). matcherVersion 43.

### Sections as children: a titled subsection is a recipe of its own (matcher v44)

Phase 2 of sub-recipe routing. v41 routed a reference line to a LIBRARY
recipe; the 51 recipes left partial with nothing to review all referenced a
section of their own document ("1 tablespoon tabil (recipe follows)") or of
another's ("1 recipe Basic Single-Crust Pie Dough (this page)"). The owner's
rulings S1–S15 (2026-10-06, as recommended) make such a section a recipe of
its own when a main reference line needs it — only the referenced ones (140
on snapshot 19, 936 lines), never the dry run's 403. Storage (migration 019,
user_version 18 → 19): the three nutrition tables are rebuilt so `recipe_id`
may hold a section key `<host id>#<exact title>` and a VIRTUAL generated
`host_id` carries the FK to `recipes` with its cascade (accepted by this
Mac's SQLite 3.54.0; Debian bookworm's 3.40.1 is unverified and the trigger
fallback unbuilt — the migration test runs on the deploy image before the
first deploy). The key is storage only: on the wire a section is always its
host's slug plus a `section` title. One resolver (`nutritionRecipeOf`)
serves every nutrition path — a key loads its host and the section as a
recipe with the section's own lines, yield and steps — and every per-recipe
gate (layout, the write race, the held-medium cache) binds the HOST's
content hash. The bulk order is [child section keys, recipes that read
none, parents]; a stale key appends its parents; a sweep collects keys no
main line needs any more (never a person's decided row); a host saved with
a section retitled or removed drops that key's rows, stamp and layout, and
a parent's pick of it then holds `choose_recipe` missing, naming the old
title (S15, one-way). Engine: the own-section and other-host branches build
the key and share the library tail — the share read on the SECTION's yield
(Tabil ⅛ of ½ cup; the gluten-free blend 16 of 42 oz), a section with no
ingredient lines the 0 g rule row `no_ingredients`, a section holding a
reference `nested_recipe`; another host's section routes only when exactly
one host carries the title (N8). Rule PO lists, for a "(recipes follow)"
line held generic or marinade, the recipe's own sections no other reference
routes to — listed for a person, never routed (the glazed ham's two
glazes); A9 reads an unmarked line naming an own titled section as a
reference (kibbeh's harissa), S11 its bare count of one as one recipe; S10
refuses a marinade pick without a typed eaten share. The 16 normaliser
defects the dry run exposed became rules at zero requests ("for <purpose>"
salt, "back pepper", "warm tap water", a lone "boneless", the leaked "fluid
ounce(s)", a section line naming the parent's reserved part — two new rule
notes —, "green thai"), S7 counts a bare orange count beside its zest, and
23 reads land on cached answers. API: `child` and `candidates` gain
`section`, `host_title`, `state` and `pickable` (a section candidate carries
its totals; `other_section` lists only stored children); `?section=` on the
nutrition GET, the matches GET and the PUT; the PUT body's `section`; nine
422 texts from the approved copy delta; a section's totals per batch (basis
1); a section pick is line-local; the queue joins the host, lists a section
line as "{host} · {section}", and credits a section group to the parents it
would finish, the banner reading the same CTE (279 groups, Σ finishes 72 =
finishable 72). Replay (rp43, cache-only on snapshot 19; `scratchpad/v43/`):
the only calls are option A's 12 searches and 4 read details, to be spent by
the owner; 63 main rows differ from v43 (57 rule rows routed to a section,
3 A9 routes, 3 salt rows), no person's row; buckets 13,336 / 214 / 17 / 13
/ 35; complete 935 → 976, partial 263 → 222; the 51 → 12 (3 wait on option
A, 9 never); +76,418.6 kcal per batch; sections 121 complete / 19 partial
(13 waiting on option A). The app (the approved copy delta
`docs/mockups/v44-sections-copy.html`, a delta to the v41 mockup): section
candidates pickable by (slug, section) — two own sections share one slug —
with their state in the right column ("no totals yet" / "no ingredients
listed" / "made from another recipe"); the routed row's " · a section of
{host title}" suffix for another host's section; "Open the recipe's
matches" opening the section's own sheet (the basis row hidden there: the
basis PUT takes no section); the label's "{title} (a section of {host
title})" and the `no_ingredients` partial line and row note; the retitle
note naming the old title and its host; the queue row "{host} · {section}"
and a section-aware queue key; the marinade share gate. Fixtures: 30
searches and 14 details copied from snapshot 19. Pins: the three server
files (storage, sections, api) and the app's `nutrition_sections_test`;
verifier rounds server 3 (two closers), app 4 (three closers: every defect
a missing pin over correct code). The delta's §5 example draws the section
before its host, against its own rule; the app follows the rule and the
golden. Server a18da27, app (this commit). Not swept live until option A is
spent on a scratch copy (snapshot 20) and its answers seeded.

## Decision log (deviations & clarifications)

- **2026-12-22 — DEPLOYED: Matcher v153, v154 and v155 (the live build b06228d → 4232aa3, eight commits: a08f091, d22338f, e979091, 0076269 and cc8f182 docs only, and 72e115a, 9bc1adc and 4232aa3; matcherVersion 129 → 131, so every label was recomputed; the server AND the app, which compiles salt_shared's ingredient_parser.dart and servings_parser.dart, both changed — no file under apps/app differs between the two builds, nor the lock file; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-22, for this one deploy: the dialog answer "All three (Recommended)" (the entry below, answer 1) to the deploy question, which said that a deploy rebuilds the server and the app with the local Flutter 3.50.1 where CI pins 3.44.3, starts the server, recomputes every label and fetches one USDA detail and one search; the answer takes v155's frying-oil wording from its side branch along. BEFORE: the side branch v155 was merged fast-forward into feat/dart-rewrite and pushed, and CI run 51075751371 of 4232aa3 was green on both jobs; nothing listened on :8080 (the server was not running); the live library equalled the v151 reference set, the hash of every column of its ingredient rows and labels unchanged since that deploy's look; the tip was replayed on a copy of the live library stripped of its USDA key and its sessions, with only the detail 174527 and the search `coffee beans` added from the batches' own cache, and equalled the v155 reference set (the v155 gate's replay of the library) in both orders with no USDA request. THE STEPS: a backup (`apps/server/.data/backups/salt-pre-v155-20261222T090351.db`, 63,594,496 B, integrity ok, the same hash of those two tables as the live library); the app built and staged (`build_and_stage.sh`; main.dart.js 5,758,798 → 5,776,737 B; the build rewrote pubspec.lock and apps/app/analysis_options.yaml, and both were put back with `git checkout` after the server build); `dart_frog build` (its sources equal to the tree's, `matcherVersion = 131`, engine.dart the tip's and the v155 gate's by md5); the server started; then the bulk recompute of the stale labels: job 89, 1,198 recipes done, 0 failed, 2 USDA requests (one search and one food's details: `coffee beans` and 174527), in 26 seconds. AFTER: the live library equals the v155 set on all 14,567 ingredient rows in the food, the confidence, the grams and their source, the status and the item key, and on all 1,342 labels (digest 767784.98 | 1881874.9 | 1342; panel md5 860c025e…; line sums and buckets equal); that comparison does not read the shown basis, the one thing v155 changes, which was compared for every row on the rehearsal copy and read live on its one row (below); 113 labels incomplete (113 before); the food cache holds 1,159 foods (1,158 before) and the search cache 1,920 searches (1,919 before), the two new responses byte-equal to the batches' cache's; no log line above INFO; the 32 checks of the served bundle pass, and four searches answer 200. WHAT MOVED, the backup against the live library: 71 ingredient rows on 63 labels in the food, the confidence, the grams, their source or the item key (one more row, the duck-fat row below, changed only in its shown words, which are not stored: they are written when the row is read); and the stored figures of 54 labels (44 recipes and 10 sections) — calories a serving on 51 of them, by 10 kcal or more on 4 (two recipes, potatoes-lyonnaise 189.82 → 208.35 and daube-provencal 1,006.28 → 1,024.13, and two sections, a sauce and a glaze, whose "serving" is the whole batch); sodium a serving on 43, by 100 mg or more on 9: four recipes (rhode-islandstyle-fried-calamari 85.27 → 883.60 mg, buffalo-cauliflower-bites 768.97 → 1,388.50, buffalo-wings 698.38 → 1,065.51, spicy-fried-chicken-sandwiches 765.26 → 971.77) and five sections, whose "serving" is likewise the whole batch (three sauces, a glaze and a flavored butter); no label moved between complete and incomplete. WHAT A PERSON SEES, read from the live app: the duck-fat row of turkey-thigh-confit-with-citrus-mustard-sauce reads "discarded in cooking — counted as 0 g · approximate (frying oil: what the fried food absorbs is not counted — no USDA figure for it) · approximation (counted as Fat, goose)", whole on two lines at 780 px wide and on three at phone width, its label 440 kcal and complete; 30 rows now sit on USDA's 174527 "Sauce, ready-to-serve, pepper or hot". The look's throwaway session is deleted. The record: .claude/diag/2026-12-22/deploy155 (not in the repo).
- **2026-12-22 — The owner's ten answers after Matcher v155 (the question dialog, one question at a time; the four about a rule or a mark, 2 to 5, gave its reach; the two mockups that answers 5 to 9 are about are committed with this entry; no code changes).** Each answer is quoted as picked. (1) THE DEPLOY: "All three (Recommended)" — v153, v154 and v155's frying-oil wording in one deploy (the entry above). (2) A SALT AMOUNT PRINTED AS A PERCENT of another food's weight: "Drop it (Recommended)" — it stays a known limit (docs/KNOWN-GAPS.md, the v154 line on a salt line that gives its amount only as a share of another food's weight); the change built for the line's own text (.claude/diag/2026-12-18/v155/build/salt) is not shipped, and a reading of the steps is not built. As the question put it: 1 line by the line's own text, 4 lines in 4 recipes of two sources with a reading of the steps, all 4 labels already incomplete, no number changes. This replaces the answer of 2026-12-18 "Show 'no amount found' (Recommended)". (3) THE SENTENCE FOR A LINE THAT NAMES ITS RECIPE'S OWN INGREDIENT GROUP: "Don't ship it (Recommended)" — the row keeps "not counted" with no extra sentence (docs/KNOWN-GAPS.md, the v155 line); the built change (.claude/diag/2026-12-18/v155/build/sentence) is not shipped. This replaces the answer of 2026-12-18 "Add the sentence (Recommended)". (4) OIL SEALED IN A SOUS-VIDE BAG: "Keep "Don't build it" (Recommended)" — asked again because the library's sous-vide-perfect-seared-steaks has such a line too, which makes 4 lines in 4 recipes of two sources; the oil keeps counting whole, and a person can type the grams eaten (docs/KNOWN-GAPS.md, the v155 line). (5) THE "PLEASE CHECK" MARK as drawn in docs/mockups/please-check.html: "Don't build it (Recommended)" — no app work; the mockup stays in the repo as a record (what was measured: docs/NUTRITION-MATCHER-PLAN.md, Progress, 2026-12-18). (6) TYPED-IN NUTRITION (docs/mockups/typed-nutrition.html): the owner wrote "So I agree A looks good. What happens if a new recipe in the future is added with old bay seasoning? Will there be a way to select from previously manually created entries?" (told: the same ingredient in a later recipe takes the typed food by itself; another spelling would have to be typed again) and then picked "A + pick earlier ones (Recommended)" — design A, the form inside the fix panel, and the panel's search also lists the foods typed before, above USDA's, so any line can reuse one; no new tab; a typed food is edited from any line that uses it. (7) A LINE THE PACKAGE DOES NOT PRINT, its box left empty in that form: "Unknown (Recommended)" — it counts as unknown, like a USDA food that lists no figure (the serving size and Calories must be filled); "not a significant source" is typed as 0. (8) THE SOURCE LINE under a label that includes a typed food: "Yes, say it (Recommended)" — "Computed from USDA FoodData Central and figures typed from package labels"; a label with no typed food keeps today's line. (9) A SERVING THE PACKAGE PRINTS BY VOLUME ONLY ("1 Tbsp (15 mL)"): "Accept, 1 mL = 1 g (Recommended)" — accepted, 1 mL read as 1 g, and said so: "mL read as grams" (the mockup draws the words in the form, under the serving size). (10) THE WAY OF WORKING: "Adopt both (Recommended)" — a rule's reach is counted on the 84 exam recipes before it is built and is held to the plan's bar, and every finished batch is scored on freshly drawn recipes; after typed-in nutrition the next mockup is a way for a person to say how much of a line is eaten, ahead of more rules for names and records. WHAT FOLLOWS: typed-in nutrition is built next, as answers 6 to 9 say; any sentence on screen that is not in the mockup's lists goes to the owner first. The library today has 18 lines with no USDA food, in 16 recipes (old bay seasoning 3, red curry paste 3, thai red curry paste 2, and ten foods on one line each).
- **2026-12-18 — Matcher v155: the frying-oil wording — the one of three small changes from the owner's answers of 2026-12-18 that reaches more than one recipe (matcherVersion 131, unchanged: the words are written when a row is read, so no stored row and no label moves and no label reads stale for it; the server's engine.dart only; one new sentence on screen, the one the owner approved; no app file, no migration, no shared contract golden, no new package; no USDA request; NOT deployed).** WHY: the owner's answers 3, 7 and 8 of 2026-12-18 (quoted under "Matcher v154" below) each asked for a small change. REACH FIRST: each was counted, before any code, on what Matcher v154 computes for the five stored sets (the ATK library's 1,198 recipes, the 207 of Claire Saffitz's two books, the 74 of the studied set, and the 54 and 57 recipes imported for the first and the second exam), by the lane that built it and again by a second agent. Answer 8, frying oil the matcher cannot size: 4 rows in 4 recipes of four sources (the library's turkey-thigh-confit-with-citrus-mustard-sauce|6, and one Saffitz, one ChefSteps and one Lagerstrom line). Answer 3, a salt amount printed as a percent: 1 row in 1 recipe, ChefSteps' ultimate-roast-porchetta|1 "0 as needed Kosher salt (1.6% of pork weight, after trimming)", whose label is already incomplete for another line. Answer 7, the sentence for a line that names its recipe's own ingredient group: 1 row in 1 recipe, Brian Lagerstrom's italian-deli-pasta-salad|9. BUILT AND IN THIS COMMIT: O (engine.dart `_unsizedOilFlag`; docs/API.md, "Matcher v155"): such an oil row still counts 0 g and its label does not change; its amount line reads "discarded in cooking — counted as 0 g · approximate (frying oil: what the fried food absorbs is not counted — no USDA figure for it)". The mark is those words alone: nothing is stored, no label gains a note or a badge. The library's one such row is a confit fat, which the engine has read as a frying oil since v31: the sentence fits it loosely (docs/KNOWN-GAPS.md). BUILT, CHECKED AND HELD OUT OF THIS COMMIT (the patches and both agents' reports are under .claude/diag/2026-12-18/v155/build/salt and build/sentence): the salt line, which would turn the porchetta's salt from "Seasoning to taste — no measurable amount" into a matched line with no grams ("Matched, but no amount found — not counted yet") and would need matcherVersion 132; and the app's sentence "Made from this recipe's own lines — counted there", which on its one row would sit under the badge "not counted" and above "Sub-recipe — made from its own recipe, not counted in these totals · counts as zero". Each reaches one recipe of one source, which is under the plan's bar for a new rule (it helps recipes from at least two sources, or is a plain fact about a food; neither is, and like the frying-oil words neither moves a label's number), so the orchestrator recommends to the owner not to ship them; the owner ruled for both before their reach was counted, and decides. Not built: a salt percent printed only in the steps (2 ChefSteps lines, soul-soothing-braised-spareribs|3 and ultimate-grilled-chuck-steak|1; with the library's fresh bulk sausage, fresh-bulk-sausage|1, whose steps say "Multiply weight of pork by 0.015", 3 lines in 3 recipes of 2 sources), which would need a new reading of the steps. THE GATE: The cache-only replay of the whole library, both orders, moves the shown basis of one row against the v154 reference set, turkey-thigh-confit-with-citrus-mustard-sauce|6, and nothing else (its labels, sections, calls, notes, buckets, the line sums of all 1,342 labels and the label panel are equal); the 7 changed Dart files format clean; the server's lib, routes and tool and the 6 changed test files analyze with 22 infos, none of them on a changed line, and no warning; the full server suite with the corpus passes (4,902, 6 skipped — two of them only because the side tree the gate ran in has no diagnostics archive: their two files, run there with the archive linked in, pass with nothing skipped, 58 tests); the 6 changed test files load without the corpus (46 pass, 45 skipped). The same replay on the four other sets, by the lane and again by its verifier, moves the shown basis of the three other rows and nothing else. docs/KNOWN-GAPS.md: 3 lines added to section 1, 3 to section 2 and 1 to section 3; section 1 is 75 lines, section 2 is 103, section 3 is 92.
- **2026-12-18 — Matcher v154: the right words that found the wrong USDA record, a serving count printed after "for", and small foods by the piece — the second batch of docs/NUTRITION-MATCHER-PLAN.md (matcherVersion 130 → 131: in the library 2 stored rows move, a confidence and an item key, and no label; every label reads stale at the deploy; the server's engine.dart, grams.dart and matcher.dart, and salt_shared's servings_parser.dart, so the deploy builds the server AND the app; no new sentence form on screen; no app file, no migration, no shared contract golden, no new package; no USDA request to build it, and none to fetch at the deploy beyond v153's detail 174527 and search `coffee beans`; NOT deployed).** WHY: the exam of v153 (docs/NUTRITION-MATCHER-PLAN.md, Progress) put 24 of 42 unseen recipes within 15 % of blind readers' energy and named what was still wrong by cause; this batch takes the causes a general rule can settle without a new sentence on screen. Built, each as a rule for any recipe: a name core that keeps its food ("Salt, Maldon flake" is no longer counted as wheat-flake cereal: it is left in doubt again, at 0.32, and flagged); "un-X" covered by USDA's "not X" (unsweetened dried coconut is not coconut water); a food the matcher already maps beats a weaker answer of the line's own words (canned coconut milk, not the drink), with "full-fat" as a qualifier; "European-style" as a word the search ignores (butter in any word order, not peanut butter); unsweetened coconut flakes and plain "yogurt" on their records; rhubarb stalks with the nutrients of "Rhubarb, raw" (USDA's stalk record lists no energy); a serving count printed after "for" ("Party for 2"); a sweet potato by the piece at 130 g; and no full-size piece weight for a fingerling, baby, pearl or grape variety. TRIED AND LEFT OUT, each measured: raw meat and fish off the FNDDS records of the food as eaten (2 of 4 moves took a wrong record), a poaching-liquid rule (it reached one library recipe; of 18 cases a checker made by editing real recipes, 7 read worse, e.g. a poaching liquid boiled down into a sauce counted as 0 g), chile-flake rewrite keys (under 2 kcal a serving), "flake(s)" as a count noun (harmful), a cacao-percent cut, a guard on the name cut's first word (no line reads better), percent-of-weight salt (left for the owner, who has since answered: below). IN THE LIBRARY: The cache-only replay of the whole library moves 2 stored rows against the v153 reference set and no label: cherry-tomato-salad-with-feta-and-olives|0 "2 pints ripe cherry tomatoes, quartered (about 4 cups)", its confidence alone (0.53 → 0.85, the same record and grams: its core 'cherry tomatoes' is a rewrite key, so a known food, rule K), and croissants|0 "24 tablespoons European-style unsalted butter, very cold, plus 3 tablespoons unsalted butter at room temperature", its item key alone ('european-style without salt butter' → 'without salt butter', rule E; the same record, grams and confidence). The label panel and the library digest are those of v153 (767,784.98 kcal a serving summed, 1,881,874.9 g, 1,342 labels; 1,229 complete, 113 partial). OTHER SOURCES (studied sets, not a score): the label's energy is within 15 % of the readers' figure on 36 of the 50 studied recipes (v153: 34) and on 26 of the 42 recipes of the first exam (v153: 24; v151: 22); complete labels 18 of 42 (v153: 17); sodium within 25 % on 24 of 41 (v153: 25: the fingerling potatoes' label lost a pass that rested on a wrong weight). The exam that counts — 42 recipes nobody has studied, drawn and keyed before this build — is run on v151, v153 and this build after this commit. LEFT: that exam; then the edible shares of pared produce, the owner's rulings still to build, better flags and typed-in nutrition (docs/NUTRITION-MATCHER-PLAN.md); a raw-meat rule that takes the right raw record (the one tried here took a wrong one on 2 of 4 lines). THE OWNER'S ANSWERS of 2026-12-18, to build in the next batch: a salt amount printed as a percent of another food's weight is no longer seasoning to taste and shows the existing "Matched, but no amount found — not counted yet", the label incomplete and the grams open to typing ("Show 'no amount found' (Recommended)"); frying oil the matcher cannot size stays at 0 g and its line says "approximate (frying oil: what the fried food absorbs is not counted — no USDA figure for it)", the label still complete ("Mark it approximate (Recommended)"); a line that names one of the recipe's own ingredient groups reads "Made from this recipe's own lines — counted there" in the review sheet ("Add the sentence (Recommended)"); and three stay as they are, each a known gap (its docs/KNOWN-GAPS.md line comes with the next batch): yams on USDA's yam ("Keep USDA's yam"), glucose syrup in doubt ("Leave it flagged"), oil sealed in a sous-vide bag counted whole ("Don't build it (Recommended)"). One deploy carries v153 and v154, after the exam ("Once, after v154 (Recommended)"; the go is asked then). Mockups for typed-in nutrition and for a mark on lines that are counted but deserve a look are drawn while the next rules are built ("Mockups now, rules alongside (Recommended)"). THE GATE: The cache-only replay of the whole library, both orders, moves exactly those 2 rows against the v153 reference set (its label panel, line sums, buckets, calls and notes equal); the person path on the 2 rows gives the engine's figures; 46 changed Dart files format clean, the server and salt_shared analyze as before; server 4,901 passed and 4 skipped, salt_shared 390, app 778; the 41 changed server test files and the changed salt_shared test file load without the corpus (server 245 passed and 822 skipped, salt_shared 127 passed and 2 skipped). Rules: docs/API.md "Matcher v154". docs/KNOWN-GAPS.md: section 1 is 72 lines, section 2 is 100, section 3 is 91.
- **2026-12-17 — Matcher v153: a matcher for any recipe, not one book's — the first batch of docs/NUTRITION-MATCHER-PLAN.md, with v152's two records and five piece weights (matcherVersion 129 → 130, one bump for both: 69 stored rows and the figures of 54 labels move; every label reads stale at the deploy; the server's engine.dart, grams.dart, matcher.dart, nutrition_handlers.dart, nutrition_composite.dart and salt_database.dart, and salt_shared's ingredient_parser.dart and servings_parser.dart, so the deploy builds the server AND the app; no new sentence form on screen; no app file, no migration, no shared contract golden, no new package; USDA requests to build it: the details 174527, 170108 and 170427 and the search `coffee beans` for the library, and 34 requests on scratch copies for the other sources' recipes; to fetch at the deploy: the detail 174527 and the search `coffee beans` (170108 and 170427, read for the bell pepper's sizes, are on no row); NOT deployed).** WHY: the owner, 2026-12-17: "The goal is a focus on a matcher that can process any recipes to the best of it's ability." The matcher had been built and checked on the ATK book alone; the plan's baseline put the deployed v151 within 15 % of blind readers' energy on 11 of 12 library recipes and on 23 of 50 recipes of three other sources (ChefSteps, Claire Saffitz's two books, Brian Lagerstrom's web cards). Built, each as a rule for any recipe: the name core (a line in doubt under its own words is read under its food's name with brand, variety, size and cut words removed, behind three guards); lines that name a recipe by "recipe below" or "(this page)", by the opening of a library title, or one of the recipe's own ingredient groups (counted where its lines stand, never twice); a count share ("8 pieces" of a recipe that makes eight); a yield printed with no MAKES ("About 20 cookies"); frying oil printed with no amount; grams read from brackets, a second parenthesis and steps; and `canonicalPrint`, one function that respells the amounts other sites print ("200g", "1 tbsp", "Flour - 200 g", "2 x 400g tins", "two to three") the way the book prints them, read by the parser and, through `line.read`, by every reader of a line's text. From v152: hot sauce on SR 174527 (four times the sodium of the record it was on), jarred banana peppers on pickled peppers, and the weights of a cut onion or carrot that prints its cups, a garlic paste, a small shallot, a spoon of yeast and a sized bell pepper. DECISION: the importer is not changed (the owner, 2026-12-17: the matcher first); what the rules do not read is noted, not built (the rulings of 2026-12-03). ENERGY, kcal a serving, of the labels that move by 10 or more: pan-seared-oven-roasted-pork-tenderloin § "Garlicky Lime Sauce with Cilantro" 602.96 → 621.69; potatoes-lyonnaise 189.82 → 208.35; daube-provencal 1,006.28 → 1,024.13; grilled-glazed-bone-in-chicken-breasts § "Orange-Chipotle Glaze" 192.03 → 177.63. SODIUM, mg a serving, of those that move by 100 or more: rhode-islandstyle-fried-calamari 85.27 → 883.60; buffalo-cauliflower-bites 768.97 → 1,388.50; indoor-pulled-chicken § "South Carolina Mustard Barbecue Sauce" 6,176.27 → 6,726.97; grilled-glazed-baby-back-ribs § "Spicy Marmalade Glaze" 2,073.98 → 2,624.68; buffalo-wings 698.38 → 1,065.51; indoor-pulled-chicken § "Sweet and Tangy Barbecue Sauce" 5,525.92 → 5,801.27; barbecued-pulled-pork § "Eastern North Carolina Barbecue Sauce" 119.72 → 395.07; grilled-corn-with-flavored-butter § "Spicy Old Bay Butter" 112.86 → 388.21; spicy-fried-chicken-sandwiches 765.26 → 971.77. OTHER SOURCES: on the 50 studied recipes the label's energy is within 15 % of the readers' figure on 34 (v151: 23), the 12 library recipes of the sample on 11 as before; these 50 were studied while building, so the score that counts is the held-out exam of 42 recipes, run on v151 and on this build after this commit. LEFT: the exam; then recipes from new sources, the trim of rules that change nothing, better flags, typed-in nutrition (docs/NUTRITION-MATCHER-PLAN.md); two on-screen wordings wait for the owner (the own-group row, the frying-oil flag). THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v151 reference set; the person path on 68 moved rows gives the engine's figures but on the 8 the docs/API.md block names; server 4,883 passed and 4 skipped, salt_shared 388, app 778; five rounds of readers and mutants and a text check, their corrections applied (docs/API.md "Matcher v153", THE CHECKS). Rules: docs/API.md "Matcher v153". docs/KNOWN-GAPS.md: section 1 is 70 lines, section 2 is 91, section 3 is 90.
- **2026-12-17 — DEPLOYED: Matcher v146, v147, v148, v149, v150 and v151 (the live build ddb6c4a → b06228d, seven commits: 09e4bf8 docs only, then 78b94b6, 0a63f23, 0ce5408, dab6c5b, 99351c3 and b06228d; matcherVersion 123 → 129, so every label was recomputed; the server alone — no app file, salt_shared lib file or lock-file line differs between the two; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-17 (the dialog answer "Deploy v146–v151 now (Recommended)" to a question that names the backup, the eight USDA records, the restart and the recalculation), for this one deploy; CI run 50078617076 of b06228d was green on both jobs. BEFORE: the tip was replayed on a stripped copy of the live library, with the eight USDA details added from the batches' own cache, equal to the v151 reference set with no USDA request; the live library equalled the v145 set, its every-column hash unchanged since that deploy's look. THE STEPS: the server stopped, a backup (`apps/server/.data/backups/salt-pre-v151-20261217T085430.db`, integrity ok, the same hash), `dart_frog build` (its sources equal to the tree's, whose pubspec.lock the build rewrote and `git checkout` put back after the recompute; the staged web app untouched), the server started, then the bulk recompute of the stale labels: job 88, 1,198 recipes done, 0 failed, 8 USDA requests, each a food's details (2708453, 170571, 171538, 170187, 2705388, 175156, 175067, 172870), under a minute. AFTER: the live library equals the v151 set on every one of the 14,567 ingredient rows and 1,342 labels (digest 767749.69 | 1881226.6 | 1342; panel md5 12c3eca5…), 113 labels incomplete (133 before); the food cache equals the batches' own, 1,158 foods; the search cache is unchanged and four searches answer 200. WHAT A PERSON SEES, kcal a serving, read from the live app: platanos-maduros-fried-sweet-plantains 225 (was 346), fettuccine-alfredo 578 (631), pastelon-puerto-rican-sweet-plantain-and-picadillo-casserole 584 (732), grilled-steak-with-new-mexican-chile-rub 392 (522), quesadillas 268 (192), galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese 415 (627); the first two were also read on screen. The look's throwaway session is deleted.
- **2026-12-17 — Matcher v151: the right record of a few foods, the peel of plantains, and a syrup the steps discard (matcherVersion 128 → 129: 83 stored rows (and the shown note of 1 more) and the figures of 65 labels move; every label reads stale at the deploy; the server's engine.dart, grams.dart, matcher.dart and panel_fills.g.dart; no new sentence in the app (the two plantain notes are an existing sentence with a new source in it, USDA AH-102 item 1880); no app file, no migration, no salt_shared lib file, the figures of one recipe in two shared contract goldens, no new package, no USDA request to build it; the deploy needs no USDA detail or search beyond those the batches v147 to v150 name (the new records whose details the cache lacks, 170846, 170272, 173435 and 169727, are on lines that print their weight); NOT deployed).** WHY: the fourth check of the labels under the owner's order of 2026-12-16 to go on with what needs no answer of theirs, and the mozzarella v150 left. Built: low-moisture mozzarella for every plain or whole-milk mozzarella line that does not say fresh or name part-skim; bittersweet chocolate on the 60–69 % cacao bar; soft goat cheese; wings without their skin; fresh fettuccine; canola oil for frying; stick butter for salted butter; the peel of plantains; the syrup a cranberry topping discards. ENERGY, kcal a serving, of the labels that move by 10 or more: pavlova-with-fruit-and-whipped-cream § "Orange, Cranberry, and Mint Topping" 1,545.50 → 781.48; pastelon-puerto-rican-sweet-plantain-and-picadillo-casserole 731.71 → 583.55; platanos-maduros-fried-sweet-plantains 345.98 → 224.88; salad-with-herbed-baked-goat-cheese-and-vinaigrette 441.98 → 385.28; bittersweet-chocolate-roulade § "Dark Chocolate Ganache" 1,766.39 → 1,822.52; fettuccine-alfredo 630.87 → 577.93; chicago-style-deep-dish-pizza 2,639.08 → 2,682.17; lighter-chicken-and-dumplings 560.34 → 524.55; thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil 1,640.27 → 1,661.81; the-best-gluten-free-pizza 1,736.06 → 1,757.60; campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto 812.71 → 791.45; one-hour-pizza 1,027.12 → 1,043.28; lasagna-with-hearty-tomato-meat-sauce 823.64 → 838.01; caramelized-onion-pear-and-bacon-tart 381.64 → 367.47; bittersweet-chocolate-roulade 743.54 → 757.57; dark-chocolate-mousse 399.36 → 411.84; make-ahead-chocolate-souffles 464.35 → 476.83; flourless-chocolate-cake 391.28 → 403.75; chocolate-pots-de-creme 498.68 → 510.37; triple-chocolate-mousse-cake 562.82 → 573.74; new-yorkstyle-thin-crust-pizza 713.37 → 724.14; thick-crust-sicilian-style-pizza 858.48 → 869.25; chocolate-raspberry-torte 503.62 → 513.76. SODIUM, mg a serving, of those that move by 100 or more: chicago-style-deep-dish-pizza 4,092.19 → 4,600.22; thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil 3,183.26 → 3,437.27; the-best-gluten-free-pizza 4,186.39 → 4,440.40; one-hour-pizza 3,375.25 → 3,565.76; lasagna-with-hearty-tomato-meat-sauce 1,151.41 → 1,320.75; new-yorkstyle-thin-crust-pizza 1,938.02 → 2,065.02; thick-crust-sicilian-style-pizza 1,514.81 → 1,641.81; cast-iron-pan-pizza 1,274.09 → 1,385.22. LEFT: five findings of the fourth check need the owner and are in the questions list (a misprinted weight of bread, a trimmed tenderloin's weight, the trans fat of shortening, Nutella's saturated fat, "fresh or dried" pasta). THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v150 reference set; 24 own mutants each killed; the person path on 83 rows gives the engine's figures; 12,950 skips on 1,342 recipes and sections: 12 move another line, each under the exception; server 4,820 passed and 4 skipped, salt_shared 317, app 778; the text check: ten sentences corrected, then two more, none of them a figure of a row or a label. Rules: docs/API.md "Matcher v151". docs/KNOWN-GAPS.md: section 1 is 67 lines, section 2 is 56, section 3 is 84.
- **2026-12-17 — Matcher v150: the right record and the right weight of a few foods (matcherVersion 127 → 128: 29 stored rows and the figures of 29 labels move; every label reads stale at the deploy; the server's engine.dart, grams.dart and matcher.dart; the new notes are existing sentences with a new source in them; no app file, no migration, no salt_shared lib file, one line of one shared contract golden by less than 0.000001 g, no new package, the USDA details 175067, 172870 and (raw, for its cup) 169726 and three Branded label searches (steel-cut oats, orzo, phyllo) fetched, and two details (172870, 175067) to fetch at the deploy; NOT deployed).** WHY: the third check of the labels under the owner's order of 2026-12-16 to go on with what needs no answer of theirs: it set the food and the grams of counted lines against the other lines of the library, the book's own prints and USDA's records, and a second reader tried to refute each finding. Built: the turkey with added solution, strip steak for unnamed boneless steaks, reduced-fat cheddar, dry split peas for channa dal, whole-milk mozzarella, unsalted taco shells; the weight of bread cubes, thin prosciutto slices, a cup of leeks, phyllo sheets, steel-cut oats, ditalini, orzo, wild rice and flour tortillas by their diameter; two known gaps that needed no ruling, narrowed. ENERGY, kcal a serving, of the labels that move by 10 or more: carrot-ginger-soup § "Buttery Croutons" 617.22 → 732.66; quesadillas 191.55 → 268.05; sous-vide-perfect-seared-steaks 605.06 → 665.03; ten-minute-steel-cut-oatmeal 91.96 → 151.68; apple-strudel 356.56 → 303.54; light-macaroni-and-cheese 547.80 → 495.64; indian-curry 568.37 → 614.05; roast-turkey-for-a-crowd 463.39 → 507.72; easy-apple-strudel 441.91 → 404.03; italian-wedding-soup 289.54 → 326.76; harira-moroccan-lentil-and-chickpea-soup 383.84 → 415.68; cod-baked-in-foil-with-leeks-and-carrots 307.59 → 282.89; wild-rice-and-mushroom-soup 338.57 → 314.01; wild-rice-pilaf-with-pecans-and-dried-cranberries 541.26 → 516.70; skillet-chicken-fajitas 722.25 → 742.80; grilled-chicken-fajitas 625.36 → 645.91; broccoli-cheese-soup 292.82 → 312.06; grilled-stuffed-chicken-breasts-with-prosciutto-and-fontina 470.03 → 487.28; french-style-stuffed-chicken-breasts 452.47 → 440.11; chicken-bouillabaisse 1,315.68 → 1,303.33; steak-fajitas 331.78 → 342.06. SODIUM, mg a serving, of those that move by 100 or more: grilled-stuffed-chicken-breasts-with-prosciutto-and-fontina 236.36 → 475.31; carrot-ginger-soup § "Buttery Croutons" 347.96 → 560.61; roast-turkey-for-a-crowd 461.92 → 662.88; pasta-caprese 900.89 → 719.73; quesadillas 403.29 → 578.29; roast-beef-tenderloin § "Chipotle and Garlic Butter with Lime and Cilantro" 1,493.05 → 1,631.11; pizza-al-taglio-with-arugula-and-fresh-mozzarella 1,703.86 → 1,583.09. LEFT: low-moisture mozzarella for the shredded lines (the book's notes ask for it) is the next batch's; which food a line with "whole-milk or low-fat" counts is in the questions list for the owner. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v149 reference set; 27 own mutants each killed; the person path on 28 rows gives the engine's figures; 12,950 skips on 1,342 recipes and sections: 12 move another line, each under the exception; server 4,804 passed and 4 skipped, salt_shared 317, app 778; the text check: fifteen sentences corrected, then six more, none of them a figure of a row or a label, and one wrong weight on a person's pick fixed. Rules: docs/API.md "Matcher v150". docs/KNOWN-GAPS.md: section 1 is 65 lines, section 2 is 55, section 3 is 84.
- **2026-12-17 — Matcher v149: second amounts a line prints, and food the steps throw away or keep for another meal (matcherVersion 126 → 127: 49 stored rows and 38 labels move; every label reads stale at the deploy; the server's engine.dart, grams.dart and matcher.dart; every note an existing wording; no app file, no migration, no salt_shared lib file, the figures of one recipe in two shared contract fixtures, no new package, no USDA request; NOT deployed).** WHY: the second check of the labels under the owner's order of 2026-12-16 to go on with what needs no answer of theirs: four readers took 1,153 lines of 587 recipes (78 of them held) and asked of each whether the steps throw it away, keep it for another use or use only a part of it, and four more tried to refute what they found. Built: a "plus" amount that says what it is for, a counted one too; sliced and slivered almonds by their own cup; the white part of a leek whose greens only flavour a broth; chocolate chips by the book's cup; the reserved half cup of a poaching oil; the 4 of 10 crepes a recipe needs; peppercorn oil the steps discard; bacon lifted out of its fat in two more recipes; milk pressed out of soaked crab. ENERGY, kcal a serving, of the labels that move by 10 or more: galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese 627.30 → 416.66; poached-fish-fillets-with-crispy-artichokes-and-sherry-tomato-vinaigrette 530.36 → 404.36; foolproof-spaghetti-carbonara 783.71 → 679.05; irish-soda-bread 2,426.94 → 2,528.62; pepper-crusted-beef-tenderloin-roast 539.91 → 464.31; coq-au-vin 1,059.16 → 986.64; best-almond-cake 562.17 → 490.51; chocolate-chip-cookie-ice-cream-sandwiches 365.64 → 433.77; spring-vegetable-pasta 857.14 → 799.03; spaghetti-with-pecorino-romano-and-black-pepper 577.44 → 632.30; chocolate-espresso-dacquoise 681.68 → 626.96; french-toast 410.21 → 461.05; best-crab-cakes 461.62 → 424.41; crepes-with-sugar-and-lemon 297.97 → 328.77; pollo-en-pepitoria-spanish-braised-chicken-with-sherry-and-saffron 527.32 → 500.03; chocolate-cookies 234.09 → 256.71; sauteed-baby-spinach-with-almonds-and-golden-raisins 197.27 → 217.03; strawberry-rhubarb-pie 618.85 → 636.76; spanish-chilled-almond-and-garlic-soup 530.71 → 513.34; sour-cream-coffee-cake-with-brown-sugarpecan-streusel 556.78 → 573.73; best-drop-biscuits 162.77 → 179.72; pissaladiere 338.80 → 355.60; molasses-spice-cookies 156.59 → 173.04; chocolate-hazelnut-slow-cooker-bread-pudding 822.37 → 805.97; lemon-pound-cake 489.66 → 505.45; old-fashioned-pot-roast 595.93 → 607.28; lemon-bundt-cake 514.01 → 525.12; chewy-sugar-cookies 161.59 → 171.64. SODIUM, mg a serving, of those that move by 100 or more: pissaladiere 864.94 → 1,158.54; galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese 979.85 → 698.50; old-fashioned-pot-roast 990.97 → 1,211.39; spaghetti-with-pecorino-romano-and-black-pepper 578.68 → 781.81; foolproof-spaghetti-carbonara 805.01 → 699.76. LEFT: what needs a new sentence on the label or a share nobody prints is in the questions list for the owner; a third check, of foods and weights, is under way. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v148 reference set; 22 own mutants each killed; the person path on 49 rows gives the engine's figures (but a pick on the 2 bacon rows counts the raw bacon); 12,950 skips on 1,342 recipes and sections: 12 move another line, each under the exception; server 4,792 passed and 4 skipped, salt_shared 317, app 778; the text check: ten false sentences corrected, then six of the corrections, none of them a figure; one wrong weight on a person's pick left for the next batch. Rules: docs/API.md "Matcher v149". docs/KNOWN-GAPS.md: section 1 is 63 lines, section 2 is 55, section 3 is 84.
- **2026-12-17 — Matcher v148: wrong records and wrong fates found by a check of the labels, and a skip that removes only its own line also when that line is the food (matcherVersion 125 → 126: 67 stored rows (and the shown note of 1 more) and 61 labels move; every label reads stale at the deploy; the server's engine.dart, grams.dart and matcher.dart; every note an existing wording; no app file, no migration, no salt_shared lib file, no contract golden, no new package; four more USDA details to fetch at the deploy; NOT deployed).** WHY: the owner's order of 2026-12-16 to go on with what needs no answer of theirs. Four readers compared counted lines of the library's labels with the recipes and four more tried to refute what they found; what a source or the recipe's own words settle was built in lane R: the regular beef broth (the labels counted a reduced-sodium one), the milks a line names, skim milk, the shell sirloin steaks, peanut butter, part-skim mozzarella for the low-fat one, katsuobushi as the tuna it is, walnuts by their own cup, the beer left in the can, and beef-burgundy's pouch. Lane K finished the owner's ruling of 2026-12-16 that a skip removes only its own line: until now a skipped food took the size of its coat, oil or pan fat with it. ENERGY, kcal a serving, of the labels that move by 10 or more: chocolate-toffee-bark 4,351.03 → 4,129.36; grilled-steak-with-new-mexican-chile-rub 521.81 → 392.00; classic-banana-bread 3,852.43 → 3,741.10; zucchini-bread 3,519.80 → 3,453.00; glazed-roast-chicken 1,277.38 → 1,228.62; multicooker-hawaiian-oxtail-soup 692.62 → 647.26; ultimate-banana-bread 3,568.76 → 3,524.23; pumpkin-bread 2,855.12 → 2,810.59; beef-burgundy 1,034.96 → 991.55; pear-walnut-upside-down-cake 517.23 → 491.68; pepperoni-pan-pizza 2,065.50 → 2,042.09; pinto-beanbeet-burgers 470.23 → 451.07; best-vegetarian-chili 599.86 → 582.82; chocolate-cream-pie-with-all-butter-crust 562.90 → 579.37; dark-chocolate-fudge-sauce 1,002.43 → 1,017.07; campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto 825.49 → 812.71. SODIUM, mg a serving, of those that move by 100 or more: restaurant-style-herb-sauce-for-pan-seared-steaks § "Sauce Base" 2,192.70 → 3,583.84; vietnamese-beef-pho 4,400.98 → 5,444.34; quick-beef-and-vegetable-soup 1,152.20 → 1,499.99; weeknight-tagliatelle-with-bolognese-sauce 1,158.15 → 1,505.94; weeknight-pasta-bolognese 1,130.90 → 1,478.68; modern-beef-burgundy 1,243.70 → 1,475.56; savoy-cabbage-soup-with-ham-rye-bread-and-fontina 1,214.80 → 1,446.65; beef-top-loin-roast-with-potatoes 1,640.28 → 1,857.64; hearty-beef-and-vegetable-stew 990.68 → 1,164.57; restaurant-style-herb-sauce-for-pan-seared-steaks 276.57 → 450.46; ground-beef-and-cheese-enchiladas 1,160.93 → 1,334.82; skillet-beef-stroganoff 637.62 → 768.03; italian-wedding-soup 1,168.78 → 1,284.71; classic-french-onion-soup 1,235.37 → 1,351.30; braciole 1,440.90 → 1,556.83; shepherds-pie 1,402.80 → 1,511.48; beef-short-rib-ragu 828.98 → 933.31; streamlined-french-onion-soup 699.52 → 800.96. LEFT: a second check of the labels is the next batch (a second amount a line prints, food the steps throw away or keep for another meal); the lines that need the owner are in the questions list. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v147 reference set; 26 own mutants each killed; the person path on 67 rows gives the engine's figures; 12,950 skips on 1,342 recipes and sections: 12 move another line, each under the exception; server 4,775 passed and 4 skipped, salt_shared 317, app 778; the text check: 14 errors corrected, 2 of them in code comments, none in a figure the app shows; a second read found none. Rules: docs/API.md "Matcher v148". docs/KNOWN-GAPS.md: section 1 is 62 lines, section 2 is 53, section 3 is 83.
- **2026-12-16 — Matcher v147: incomplete labels that had a source (matcherVersion 124 → 125: 33 stored rows and 24 labels move, 19 labels turn complete, 133 → 114 partial of 1,342; every label reads stale at the deploy; the server's engine.dart, grams.dart and matcher.dart; every note an existing wording; no app file, no migration, no salt_shared lib file, no contract golden, no new package; two USDA details to fetch at the deploy; NOT deployed).** WHY: a label reads partial when one line counts nothing, and the owner asked on 2026-12-16 for the work that needs no answer of theirs to go first. Of the 59 lines that kept a label partial and that no ruling on thrown-away media and no recipe to choose holds, the ones with a USDA record, a USDA portion, a maker's label or a print of the book were built in three lanes, each on research that a second reader had refuted first: G, the right food with no weight (vital wheat gluten, malted milk powder, whole farro, xanthan gum, nori and gim, raw cashews, parsnips, leaf lettuce, a head of bok choy, grated chocolate, a canela stick); M, no food or a wrong one (cornflakes, ajwain, the misprint "ounds", the shaved chocolate with no amount, and five items that now read "No FoodData Central match" instead of a wrong food); S, a second food on the line (the canned chipotle and its sauce, the Parmesan rind, the parsley stems). ENERGY, kcal a serving, of the labels that move by 5 or more: simple-farro 0.00 → 970.09; braised-chicken-with-mustard-and-herbs 351.33 → 546.40; parmesan-farrotto 117.21 → 278.90; hearty-beef-and-vegetable-stew 670.60 → 757.68; italian-chicken-soup-with-parmesan-dumplings 306.04 → 389.39; ultimate-veggie-burgers 314.48 → 375.39; stir-fried-chicken-with-bok-choy-and-crispy-noodle-cake 636.74 → 672.44; deluxe-blueberry-pancakes 518.09 → 540.56; pan-roasted-halibut-steaks § "Chipotle-Garlic Butter with Lime and Cilantro" 433.07 → 453.07; roast-beef-tenderloin § "Chipotle and Garlic Butter with Lime and Cilantro" 534.82 → 548.77; tinga-de-pollo-shredded-chicken-tacos 497.46 → 505.52; tiramisu 555.80 → 563.54; goi-cuo-n-vietnamese-summer-rolls 652.65 → 660.14; new-york-bagels 222.92 → 228.47. LEFT: the katsuobushi (its record's details are not in the cache); four lines whose print gives no unit or size, or that need a source or the rework of the ingredient lines (chicken noodle soup's thyme, fennel fronds, a lemon twist, mechouia's juice); and the lines that need the owner (which recipe a line means, lines a ruling holds, stand-ins for foods USDA lacks). THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v146 reference set; 34 own mutants each killed; the person path on 28 rows shows the engine's row (but for a pick on triple-chocolate-mousse-cake|17, a line that prints no amount, which stores no grams); 1,491 skips on 138 recipes, each undone to the same figures; server 4,750 passed and 4 skipped, salt_shared 317, app 778; three verifiers and three text readers found no wrong row or label; their corrections are in. Rules: docs/API.md "Matcher v147". docs/KNOWN-GAPS.md: section 1 is 63 lines, section 2 is 53, section 3 is 82.
- **2026-12-16 — Matcher v146: oil beaten into the eggs counts as the eggs do, and a skip removes only its own line — four of the owner's rulings of 2026-12-16, by dialog (matcherVersion 123 → 124: 6 stored rows and 3 labels move, and every label reads stale at the deploy; the server's engine.dart, and matcher.dart for the version; one new note, worded by the owner's choice; no app file, no migration, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE QUESTIONS, after v145 went live: how the tablespoon of oil three cutlet recipes beat into their eggs should count ("Same as the eggs (Recommended)"); what a skip of the eggs should do to the rest of the mixture ("Only remove the eggs (Recommended)"); what the oil line should say ("Name the dip (Recommended)"); and whether a skip of the flour or crumbs should also remove only that line ("Only remove that line (Recommended)"). The full account is docs/API.md "Matcher v146". WHAT A PERSON SEES. On three recipes the oil in the eggs counts at the part that stays on the food, and the eggs' own part falls a little, because the oil is now part of the same mixture. Energy, kcal a serving: breaded-chicken-cutlets 361.42 → 339.61; stuffed-chicken-cutlets-with-ham-and-cheddar 651.86 → 640.84; pork-schnitzel-breaded-pork-cutlets 368.16 → 345.48. Sodium, mg a serving: breaded-chicken-cutlets 157.36 → 155.70; stuffed-chicken-cutlets-with-ham-and-cheddar 741.10 → 737.59; pork-schnitzel-breaded-pork-cutlets 250.02 → 248.51. The estimates the owner saw (340, 641, 345) were met within 1 kcal. A person who skips one line of a breading, an egg mixture or a batter now sees the rest keep what it counted: the fish with its eggs skipped reads 210.85 kcal instead of 279.16, and none of the 1,190 skips tried across the library raises a label. What is mixed into a skipped flour or crumb line still drops to 0 g, as ruled the same day. The same was then built for the oils and fats of a pan, skipped or with grams typed on them (the orchestrator's decision): typing on the fries' peanut oil the very grams the app shows took classic-french-fries from 444.41 to 552.70 kcal a serving, because the bacon fat took over the oil's whole share; now no other line moves. WHAT IS LEFT (three lines of docs/KNOWN-GAPS.md): a skipped row still shows the grams it had when it was skipped; plus one of wordings no library recipe has and one test gap. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v145 reference set; 12 own mutants each killed by a value; the person path on the 6 rows shows the engine's row; 1,190 skips on the 112 recipes with a line counted in part, each undone to the same figures; server 4,734 passed and 4 skipped, salt_shared 317, app 778; two rounds of refuting readers corrected twelve sentences and found no figure or code wrong. docs/KNOWN-GAPS.md: section 1 is 61 lines, section 2 is 53, section 3 is 80.
- **2026-12-16 — DEPLOYED: Matcher v145 (the live build 6cbbc7d → ddb6c4a, two commits: 7dd87f4 docs only and ddb6c4a; matcherVersion 122 → 123, so every label was recomputed; the server alone — no app file, shared-library file or lock-file line differs between the two; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-16 (the chat answer "Yes, go ahead with the deploy" to "Should I put v145 live on your Mac's server, including the restart and the recalculation of every label?"), for this one deploy; the deploy waited, as the question had said it would ("I'd start only once GitHub's checks pass."), for CI run 49956428608 of ddb6c4a, green on both jobs. BEFORE: the tip was replayed on a stripped copy of the live library, equal to the v145 reference set with no USDA request; the live library equalled the v144 set, its every-column hash unchanged since that deploy's look. THE STEPS: the server stopped, a backup (`apps/server/.data/backups/salt-pre-v145-20261216T201327.db`, integrity ok, the same hash), `dart_frog build` (its sources equal to the tree's, which differs from the commit only by the uncommitted pubspec.lock; the staged web app untouched), the server started, then the bulk recompute of the stale labels: job 87, 1,198 recipes done, 0 failed, 0 USDA requests, under a minute. AFTER: the live library equals the v145 set on every one of the 14,567 ingredient rows and 1,342 labels (digest 767678.90 | 1881459.2 | 1342; panel md5 a9f6b306…), both USDA caches are unchanged and four searches answer 200. WHAT A PERSON SEES, kcal a serving, read from the live app: oven-fried-chicken 411 (was 440), crunchy-oven-fried-fish 223 (324), crunchy-baked-pork-chops 419 (447), chicken-francese-2 363 (387), orange-flavored-chicken 567 (574); the first two were also read on screen. The matches panel's "computed" date was seen to be the viewer's local day ("Matcher v144", C): oven-fried-chicken's label, computed at 02:14 UTC on 2026-12-17, reads 2026-12-16 in its matches panel. The look's throwaway session is deleted.
- **2026-12-16 — Matcher v145: the egg mixture of a breaded food counts at the part of it that sticks, also where no step says "excess" — the owner's go of 2026-12-16, "Yes, go ahead and build v145" (matcherVersion 122 → 123: 17 stored rows and 5 labels move, and every label reads stale at the deploy; the server's engine.dart, and matcher.dart for the version; no app file, no new note, no migration, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE QUESTIONS. The owner was asked in chat whether the egg mixtures v144 had left whole in four recipes should count only the part that sticks, with an estimate for each; and by dialog, the same day, whether crunchy-baked-pork-chops, whose steps whisk flour into an egg mixture that already counted at its share, should move with them ("Include them (Recommended)"). A second dialog question settled a person's skip of a breading's flour or crumbs: what is mixed into it drops to 0 g too ("Drop to 0 too (Recommended)"), as since v144, with nothing to build. The full account is docs/API.md "Matcher v145". WHAT A PERSON SEES. On 5 breaded recipes the eggs, and the lines whisked into them, count at the part that stays on the food (crunchy-oven-fried-fish's ¼ teaspoon of pepper, from a salt-and-pepper line read as salt, counts nothing), under the notes the app already shows. Energy, kcal a serving: oven-fried-chicken 440.07 → 411.06; crunchy-baked-pork-chops 446.77 → 419.31; crunchy-oven-fried-fish 324.05 → 222.77; orange-flavored-chicken 574.36 → 567.45; chicken-francese-2 387.03 → 363.19. Sodium, mg a serving: oven-fried-chicken 830.85 → 477.62; crunchy-oven-fried-fish 667.66 → 593.66; orange-flavored-chicken 1,175.68 → 1,154.80; chicken-francese-2 1,118.55 → 1,097.77 (and by less than 1 on crunchy-baked-pork-chops). The estimates the owner saw were met within 1 kcal on three of the four recipes (oven-fried-chicken 411, chicken-francese-2 364, orange-flavored-chicken 568); crunchy-oven-fried-fish's was 277: about 27 kcal of the gap to 223 is the 5 tablespoons of flour whisked into its eggs, and the estimate was about 27 kcal high even without them (249.63 with the egg mixture alone at its share, the flour whole). Two more rows change only the note the matches list shows, which is not stored, to wordings the app already has (oven-fried-onion-rings' flour, spicy-fried-chicken-sandwiches' garlic powder). WHAT IS LEFT (lines of docs/KNOWN-GAPS.md): the tablespoon of oil beaten into the eggs of three breaded cutlets counts whole — to be asked; two recipes with no coat budget keep their egg mixture whole; a person's skip of one line of an egg dip gives its part of the film to the others, so a label can rise. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v144 reference set; 8 own mutants each killed by a value; the person path on the 19 rows shows the engine's row; grams typed on every library line that reads a coat or dip note move only its own mixture; server 4,712 passed and 4 skipped, salt_shared 317, app 778; six readers told to refute the texts and the code found no fault in the code and 23 in sentences, each corrected. docs/KNOWN-GAPS.md: section 1 is 63 lines, section 2 is 52, section 3 is 79.
- **2026-12-16 — DEPLOYED: Matcher v142, Matcher v143 and Matcher v144 (the live build cd0fc89 → 6cbbc7d, four commits: a27b4c5 docs only, 30e0ccb, 3464212 and 6cbbc7d; matcherVersion 119 → 122, so every label was recomputed; server and app; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-16 (the chat answer "Yes, go ahead with the deploy"), for this one deploy, as the owner ruled that day ("One deploy after v144 (Recommended)"). The question it answered said that CI's Docker build job was red: on 6cbbc7d (run 49900763443) "Analyze & test" passed and "Docker build" failed twice in its setup-buildx step while it pulled its own build tool from Docker Hub (first "429 Too Many Requests", then "authentication required - incorrect username or password"; `ci.yml` has no Docker login), after checking out the repo but before its "Build image" step used any file of it; this deploy does not use Docker. It also said that the web app is built on the local Flutter 3.50.1 while CI tests on 3.44.3. THE REHEARSAL (`deploy144/rehearse144.sh`, 14:46 CST, before the go), on a `.backup` copy of the live database with its key row and its session deleted first: a replay of the tip equal to the v144 set in both orders (rows, recs, sections, calls 0, notes), and its buckets, line sums, panel and digest equal to the set's. THE DEPLOY (the kit `deploy133/`; times CST): the server was already off (nothing on port 8080 at 14:46, not stopped by this session; its last log lines are the scheduled backup of 2026-12-15 21:01 and the prune that followed it), and the library still read as the deploy of 2026-12-11 left it (`compare_live.py --ref v141`: 0 differing; the every-column hash of `ingredient_matches` and `recipe_nutrition` fefed465…, that deploy's; decisions 0). (1) The backup, 15:23: `apps/server/.data/backups/salt-pre-v144-20261216T152326.db` (63,590,400 B; integrity ok; the every-column hash equal to the live file's). (2) The app, by `build_and_stage.sh`: the uncommitted `pubspec.lock` was copied aside and the committed one restored, because the kit refuses a changed bundle input; the build's own dependency resolution ("Changed 14 dependencies") left a lock byte-equal to the copy, so the bundle is built on the working lock's versions while the marker's `inputs_hash` (8e79bf3e…) is the committed tree's; `main.dart.js` is 5,758,798 B (5,758,784 before); the previous bundle is kept (`deploy144/public.prev`, 60 files). Then the server, by `dart_frog build`: its sources byte-equal to the tree's, `matcherVersion = 122`. (3) The start, 15:24: every label read stale (recipes 1,198 of 1,198, sections 144 of 144); the stale sweep, job 86: 1,198 of 1,198 done, 0 failed, in 24 s, 0 FDC requests by its log line; after it stale 0 and 0. (4) Compared with the reference (`compare_live.py --ref v144`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the digest 767867.40 | 1881855.9 | 1342; the line sums, the panel dump (md5 304cc2d5d9aec031ae7d2f83ec4e2cd4) and the buckets equal to the v144 set's; both cache dumps still SNAPW2's. (5) `bundle_check.sh` ALL OK (32 checks), before the look and after it; `search_probe.sh` OK. THE LOOK (one throwaway admin session, opened 15:26 and closed 15:27; one session left after it, as before; the every-column hash the same before and after it, 1696df69…; no line above INFO in the server log). Through the live API, a serving: oven-fried-chicken 440.07 kcal, its oil line 16.95 g under its Melba toast line's coat note; nut-crusted-chicken-breasts-with-lemon-and-thyme 471.93 kcal; easier-fried-chicken 383.22 mg of sodium; rhode-islandstyle-fried-calamari 85.27 mg; lighter-chicken-parmesan 879.71 mg; chicken-fried-steaks 922.29 mg; easier-roast-turkey-and-gravy 1,867.41 mg; porchetta 1,541.13 mg; chicken-katsu-crispy-pan-fried-chicken-cutlets 574.35 mg; hearty-tuscan-bean-stew 490.52 kcal. On screen: oven-fried-chicken's label reads Calories 440 and its matches panel "computed 2026-12-16", with the oil line at 17 g; porchetta's reads Calories 717 and, opened, Sodium 1541mg, 67%; chicken-fried-steaks renders at phone width. NOT seen on the live library: the compute date's fix itself, because the UTC day and the local day were the same at that hour (the app test proves it), and a pick, a typed amount, a skip or a Recompute, each a write to the owner's data and proved on copies at the gates. WHAT MOVED FOR A READER: 76 stored ingredient rows and 41 labels differ from the build of 2026-12-11 (the v141 set against the v144 set, line by line: v142's 35 rows and 27 labels, v143's 10 and 10, v144's 31 and 12 — no row moves twice).
- **2026-12-16 — Matcher v144: what is mixed into a breading counts at the part of it that sticks, and follows the grams a person types — two of the owner's rulings of 2026-12-16, "Same share (Recommended)" and "Follow my grams (Recommended)", built in two lanes, with the matches panel's "computed" date in local time (matcherVersion 121 → 122: 31 stored rows and 12 labels move, and every label reads stale at the deploy; the server's engine.dart, and matcher.dart for the version; the app's review_sheet.dart; no new note, no migration, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE QUESTIONS were put to the owner by dialog on 2026-12-16, one at a time: how the butter, oil, baking powder, garlic powder and herbs mixed into a breading's flour or crumbs should count now that the flour, the crumbs and (since v143) the salt count at the part that sticks; what should happen to them when a person types the flour's grams; and whether the "computed" date should show the viewer's local day ("Fix it with v144 (Recommended)"). The owner also chose one deploy of v142, v143 and v144 together, server and web app, to be asked for once they have seen v144's figures. The full account is docs/API.md "Matcher v144". WHAT A PERSON SEES. On 12 breaded or battered recipes everything the steps mix into the coating flour or crumbs counts at the same part the label already counts of that flour or those crumbs, under the note the coat already shows; what the steps put elsewhere still counts in full (easier fried chicken's marinade). Energy, kcal a serving: nut-crusted-chicken-breasts-with-lemon-and-thyme 529.40 → 471.93; chicken-kiev 686.99 → 675.20; easier-fried-chicken 681.81 → 670.17; oven-fried-chicken 527.93 → 440.07; crunchy-baked-pork-chops 488.02 → 446.77; crunchy-oven-fried-fish 357.98 → 324.05; lighter-chicken-parmesan 295.22 → 286.39; rhode-islandstyle-fried-calamari 194.58 → 192.40 (and by less than 1 on fish-and-chips, chicken-fried-steaks, orange-flavored-chicken). Sodium, mg a serving: nut-crusted-chicken-breasts-with-lemon-and-thyme 451.26 → 449.90; easier-fried-chicken 544.18 → 383.22; crunchy-baked-pork-chops 339.51 → 327.21; crunchy-oven-fried-fish 669.02 → 667.66; orange-flavored-chicken 1,269.54 → 1,175.68; crispy-fish-sandwiches-with-tartar-sauce 1,400.26 → 1,332.76; rhode-islandstyle-fried-calamari 324.55 → 85.27 (and by less than 1 on fish-and-chips, chicken-fried-steaks, lighter-chicken-parmesan). When a person types grams on a breading's flour or crumbs, or on the eggs of a dip, everything mixed with them counts at the typed grams ÷ the line's full grams, and nothing else moves; before, the salt fell to 0 g (chicken-fried-steaks with 50 g of flour typed: 455.56 mg of sodium a serving before, 684.22 now). Grams typed on a spice or a liquid stay that line's alone. A person who picks another flour record (USDA's "Wheat flours, bread, unenriched") keeps the flour's share for it and for what is mixed into it; before, the salt fell to 0 g. WHAT IS LEFT (lines of docs/KNOWN-GAPS.md): the egg mixtures of four recipes whose steps never let the excess drip off count whole (the most sodium on oven-fried-chicken, the most energy on crunchy-oven-fried-fish), so nothing follows grams typed on their eggs — to be asked; a person's skip of a breading's only flour or crumb line takes what is mixed into it to 0 g, since v144 the butter, oil and spices too (crunchy-baked-pork-chops' bread skipped: 327.21 → 150.39 mg of sodium and 446.77 → 375.03 kcal a serving, the bread's own part in it) — the orchestrator's call, not asked; parmesan-crusted-chicken-cutlets' ¼ cup of Parmesan whisked into its flour counts whole with its crust. THE GATE: the cache-only replay of the whole library, both orders, moves exactly these rows and labels against the v143 reference set; 10 own mutants each killed by a value; the person path on the 31 rows shows the engine's row; grams typed on every library line that reads a coat or dip note move only its own mixture; server 4,701 passed and 4 skipped, salt_shared 317, app 778; six refuting readers of the docs and the corrections found one fault of the code (a flour line picked to a record not named "Flour,…" was filed with the crumbs: grams typed on it moved the crumbs, and its salt fell to 0 g), corrected with a test before the last run. docs/KNOWN-GAPS.md: section 1 is 60 lines, section 2 is 52, section 3 is 78.
- **2026-12-16 — Matcher v143: the salt mixed into a breading's flour or crumbs counts at the part of them that sticks — the owner's ruling of 2026-12-15, "The flour's share (Recommended)", built in two lanes (matcherVersion 120 → 121: 10 stored rows and 10 labels move, sodium up on all 10, no energy figure, and every label reads stale at the deploy; the server's engine.dart, and matcher.dart for the version; no new note, no app file, no migration, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE QUESTION was the one "Matcher v142" left unasked. It was measured by prototype replays on 2026-12-12 (wf_f3e030e5-16b: a triager, then a skeptic) and ruled by the owner by dialog on 2026-12-15, with the replayed figures of eight recipes: "The salt goes where its flour or crumbs go: it counts at the share of them that sticks, under the coat's existing note (no new note)." The owner also kept v142's repeated-step note as written (asked on 2026-12-12, answered by 2026-12-15) and on 2026-12-15 chose one deploy of v142 and v143 together, after seeing v143's figures. The full account is docs/API.md "Matcher v143". WHAT A PERSON SEES. On ten breaded or battered recipes the salt line that prints no amount now shows the salt its steps mix into the coating flour or crumbs, at the same part the label already counts of that flour or those crumbs, under the note the coat's flour already shows. Sodium, mg a serving: lighter-chicken-parmesan 371.61 → 879.99; chicken-fried-steaks 455.91 → 922.30; chicken-kiev 592.15 → 930.31; crispy-pan-fried-pork-chops 123.56 → 315.42; easier-fried-chicken 445.35 → 544.18; nut-crusted-chicken-breasts-with-lemon-and-thyme 383.44 → 451.26; crunchy-oven-fried-fish 615.72 → 669.02; chicken-francese 154.57 → 266.00; fish-and-chips 561.39 → 1,111.75; crunchy-baked-pork-chops 273.62 → 339.51. Salt the same steps put on the food itself still counts in full beside it (nut-crusted chicken's ½ teaspoon), and a brine's or soak's salt still counts none (easier fried chicken's tablespoon, crunchy baked pork chops' ¼ cup). The last two of the ten were shown to the owner as estimates ("about 561 -> 1,112 mg", "about 274 -> 340 mg") and built under the same rule. WHAT IS LEFT (lines of docs/KNOWN-GAPS.md): eggplant-parmesan's ¼ teaspoon in its crumbs still counts nothing (another salt line is in its ingredient group); grams a person types on a coat's flour, crumb or dip line drop the salt mixed into it to 0 g where that line is the only one of its kind (found by the lanes' verifier; not built — the orchestrator's call); the other things mixed into a station (garlic powder, baking powder, spices) count whole outside a bowl batter — not asked; crispy-pan-fried-pork-chops' figure is an upper bound (its cornflakes have no USDA record). THE GATE: the cache-only replay of the whole library, both orders, moves exactly these ten rows and labels against the v142 reference set; 6 own mutants each killed by a value; the person path on the ten rows shows the engine's row; server 4,672 passed and 4 skipped, salt_shared 317, app 777; two rounds of readers told to refute the texts before the commit. docs/KNOWN-GAPS.md: section 1 is 58 lines, section 2 is 52, section 3 is 77.
- **2026-12-12 — Matcher v142: the wrong-number lines of docs/KNOWN-GAPS.md, measured and built — the owner's five rulings of 2026-12-11 and nine fixes that needed none, in five lanes (matcherVersion 119 → 120: 35 stored rows and 27 labels move — sodium up on 24, down on 1 by ruling, energy on 5 — and every label reads stale at the deploy; the server's engine.dart, grams.dart, nutrition_handlers.dart and bulk_job.dart; three new basis notes — two in the wordings the owner saw, the third in the same shape and shown with the gate's report; no app file, no migration, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE TRIAGE (wf_3b78ba32-589, the evening of 2026-12-11): the 29 lines of section 1 whose effect was a silent wrong number or a loud failure, each measured on a copy of the library and then by a skeptic; it gave nine fixes that need no ruling, five questions, and the lines to leave. THE RULINGS: the owner's, by dialog on 2026-12-11, one question at a time — "Count the part used", "Count the plain salt", "Yes, count 4", "The same share as the eggs", "The app's rustic slice, 50 g" (the last not the orchestrator's recommendation). The full account, with each ruling's words, is docs/API.md "Matcher v142". WHAT A PERSON SEES. (1) A SEASONING MIX — a rub or salt mixture the steps make and put only part of on the food counts that part on every line of it, marked "approximate (counted at 6 of 12 teaspoons, the part of the seasoning mix the steps use)": barbecued-baby-back-ribs 727.37 → 492.54 mg of sodium a serving (the chosen answer said 509, the salt's part alone; the rub's other lines fall too), roast-rack-of-lamb-with-roasted-red-pepper-relish 185.42 → 683.10; a mix used whole counts once: easier-roast-turkey-and-gravy 472.12 → 1,867.41, italian-style-grilled-chicken 182.77 → 1,056.76; american-potato-salad-with-hard-cooked-eggs-and-sweet-pickles 312.35 → 603.68 ("the remaining ingredients and salt"). (2) SALT PER PIECE — a count made by a printed cut multiplies (perfect-pan-seared-pork-tenderloin-steaks 117.93 → 699.30, porchetta 233.05 → 1,541.13); where the number of pieces is not printed the plain salt beside it now counts, marked "approximate (the salt printed for each piece is not counted: the recipe does not print how many)": roast-chicken-with-warm-bread-salad 648.27 → 1,084.29, roast-whole-turkey-breast-with-gravy 179.84 → 567.42, simple-grill-roasted-turkey 466.08 → 1,047.45, pollo-en-pepitoria-spanish-braised-chicken-with-sherry-and-saffron 446.18 → 591.84, and pommes-anna 6.34 → 200.56 with "approximate (the salt of the repeated step is not counted: the recipe does not print how many times)". (3) SALT NO LINE READ — a salt amount printed in a step outside its line's group, beside another salt line (roast-beef-tenderloin-with-caramelized-onion-and-mushroom-stuffing 401.53 → 1,275.52, potato-gnocchi-with-browned-butter-and-sage-sauce 168.89 → 751.55, four more); the sauce's salt beside a pasta pot's own line (classic-spaghetti-and-meatballs-for-a-crowd 1,547.79 → 1,839.11); salt in a crust or batter that is counted whole (vegan-baja-style-cauliflower-tacos 562.27 → 1,144.92, horseradish-crusted-beef-tenderloin 728.43 → 776.88); salt whisked into a coat's egg dip, at the eggs' share (chicken-katsu-crispy-pan-fried-chicken-cutlets 263.32 → 574.35, almond-crusted-chicken-with-wilted-spinach-salad 213.62 → 473.30). (4) THREE WEIGHTS — pasta-with-pesto-potatoes-and-green-beans 257.45 → 378.84 (its pot's salt at the 1¼ cups the steps keep); the steak-sauce base's browning oil 14.00 → 3.45 g (restaurant-style-herb-sauce-for-pan-seared-steaks 107.46 → 95.59 kcal a serving); hearty-tuscan-bean-stew's 8 thick slices 344.00 → 400.00 g (471.83 → 490.52 kcal a serving). (5) TWO PERSON PATHS, no stored figure moves — un-skipping a line whose picked food could not weigh it gives the engine's row and its label at once (the pick is lost, as before); and a recipe that uses another library recipe whole (a pie and its dough: 14 recipes, 6 sub-recipes) reads "Ingredients changed since this was computed." as soon as that recipe is saved, and its Recompute computes the sub-recipe first — before, it kept old figures under a fresh label. The side effect: a save of the sub-recipe that moves no figure stales them too. HOW IT WAS BUILT: wf_3b78ba32-589 (the triage, 10 agents) and wf_83d874d3-ffb (five lanes, each a fixer in a worktree of its own on a27b4c5 and a refuting verifier, then a merge agent and a merge verifier; 12 agents); six PASS, no defect on a real recipe. THE GATE (the orchestrator's): one fix of its own (an FDC failure inside the un-skip's compute no longer turns a saved un-skip into an error answer); the bump and four re-pinned staleness hashes; the cache-only replay in both orders against the v141 reference — exactly 35 rows and 27 labels, digest 768222.78 | 1881883.5 → 768122.76 | 1882070.6; the person path (a pick, a Confirm, a recompute, a skip, a pick back) on each of the 34 moved food rows — 0 divergent, 0 requests; six own mutants, each killed. THE SUITES, with the corpus, run whole after the last change to a lib or test file: server 4,655 passed and 4 skipped, salt_shared 317 passed, app 777 passed (the local Flutter 3.50.1; CI pins 3.44.3). The corpus-free load of the 57 changed or new server test files passes (308 passed, 1,155 skipped); dart format changes none of the 63 changed Dart files and dart analyze reports no error and no warning. The replay, the person path, the six mutants, the suites, the corpus-free load, dart format and dart analyze were all run on the tree as committed. docs/KNOWN-GAPS.md: four real-recipe lines closed, two moved to section 2 as what is left of them, eight reworded and four added; three more wording lines and four test gaps added — section 1 is 54 lines, section 2 is 49, section 3 is 75. NEXT: the owner's deploy go (server only: no app file changed).
- **2026-12-11 — DEPLOYED: Matcher v140 and Matcher v141, with the Logs tab's clear-button wrapper (the live build f799fbb → cd0fc89, four commits: 318711c docs only, 4d16f2f, 6746107 and cd0fc89; matcherVersion 117 → 119, so every label was recomputed; server and app — the first web build since 2026-12-05; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-11 (the chat answer "Yes, go ahead with the deploy", asked after CI was green on cd0fc89, run 48919062166), for this one deploy, which carries v140 and v141 together as the owner ruled that day ("Ship with v141"). THE REHEARSAL (`rehearse141.sh`, 2026-12-11 20:25 CST, before the go), on a `.backup` copy of the live database with its key row and its session deleted first (key rows 1 → 0, sessions 1 → 0, API tokens 0): the copy's foods dump and search dump equal SNAPW2's (md5 93e1034f651704c66a1623780ad4c794 and debd9f258d13f8ce2b43c92bb9f8d9dd); a replay of the tip on it — rows, recs, sections, calls and notes each equal to the v141 set and equal in both orders, calls 0, the buckets equal, the line sums of both orders equal to `v141_sums.tsv` (1,342 ids), the panel dump 38,612 lines, md5 7e5b4e005b092223caf7e1304e6190cb, the digest 768222.78 | 1881883.5 | 1342. At the go, 21:00 CST, the live library still read as the deploy of 2026-12-10 left it (`compare_live.py --ref v139`: 0 differing; the every-column hash of `ingredient_matches` and `recipe_nutrition` 15dc1052cd1062193738918c58bf13bd, that deploy's; decisions 0), so it was not rehearsed again. THE DEPLOY (the v133 kit `deploy133/`; stopped by `preview_stop` between 21:00:10 and 21:00:21 CST — the old server's log has "SIGTERM received; draining requests" at 21:00:13 — and the new build's first log line is 21:01:42): (1) the backup `apps/server/.data/backups/salt-pre-v141-20261211T210021.db` (63,590,400 B; integrity ok; the every-column hash equal to the live file's, 15dc1052…); (2) the app, by `build_and_stage.sh` (`flutter build web --release --no-web-resources-cdn`, staged to `apps/server/public`), on the local Flutter 3.50.1 / Dart 3.14.0 — CI pins Flutter 3.44.3, so the bundle comes from a Flutter CI did not run. The owner was told so on 2026-12-11 at 14:08 CST, in the report that asked for the v140 deploy ("I build with Flutter 3.50.1 locally while CI pins 3.44.3"; its plan `deploy140/plan.md`) — before the ruling "Ship with v141" (answered about 16:22 CST, `v141/owner/rulings_v141.md`) folded v140 into this deploy; the question the go answered did not repeat it. The app suite passed on the local 3.50.1 at the v141 gate (777 tests, the Matcher v141 entry below). The previous web build, of 2026-12-05 09:18 CST, predates that SDK (its Homebrew directory was created 2026-12-05 23:44). The kit refuses to build while a bundle input has an uncommitted change, and the root `pubspec.lock` has one (the local Dart re-resolves it; it is never committed): the working lock was copied aside and the committed one restored, and the build's own dependency resolution ("Changed 14 dependencies") left a lock byte-equal to the copy kept aside — so the bundle was built on the working lock's versions, which differ from the committed lock on 14 packages, while the marker's `inputs_hash` (30026cd4…) is the committed tree's. `apps/app/analysis_options.yaml`, which the build rewrote, was restored. `main.dart.js` is 5,758,784 B (5,679,213 in the previous bundle); the staged bundle hashes equal to its marker (4250c543…); the previous bundle is kept beside the records (`deploy141/public.prev`, 55 files). Then the server, by `dart_frog build`: its sources byte-equal to the tree's, `matcherVersion = 119` in the build, the build's engine.dart md5 902ff956e3a2d1112be9b038243db4fa, the gate's final engine; `apps/server/public` hashed equal to the marker before that build and after it, and `build/public` did after it; (3) at the start every label read stale (recipes 1,198 of 1,198, sections 144 of 144); the stale sweep, job 85: 1,198 of 1,198 done, 0 failed, in 22 s; after it stale 0 and 0; the job's log line counts 0 FDC requests (search_strict 0, search_loose 0, food 0, food_404 0, retry 0; the process total the same); (4) compared with the reference (`compare_live.py --ref v141`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the live digest 768222.78 | 1881883.5 | 1342, the rehearsal's; the line sums equal to `v141_sums.tsv` on 1,342 ids; the panel dump 38,612 lines, md5 7e5b4e005b092223caf7e1304e6190cb, `v141_panel.tsv`'s; the buckets equal to `v141_bucket.out`; both cache dumps still SNAPW2's; the every-column hash fefed465114a1b545e6446174b2a7a26 after the sweep and the same after the look (it differs from before the stop: the version moved every label's stamp); `user_version` 24; foods 1,150, searches 1,919; decisions 0; match rows (read after the look) auto 13,765, confirmed 778, overridden 5, unmatched 19; (5) `bundle_check.sh` ALL OK (32 checks), before the look and after it; `search_probe.sh` OK (four searches, each 200); `HEAD /` and `HEAD /healthz` answer 200; one line above INFO in the server log from the start to the end of the look, and it is the look's own: WARN, logger auth, "Server log read by denis (id 1); repeats within 10 minutes are not recorded again." — the look opened the Logs tab. THE LOOK (one throwaway admin session, opened 21:03 and closed 21:07 CST by `look_session.sh`; one session left after it, as before the stop, the script that `look_session.sh` served answering 404 (200 while the look was open) and no file of the look left; then the pane's cookie was cleared from the page and its `/api/v1/auth/me` answered 401). Through the live API, of v141: chunky-guacamole reads sodium 587.56 mg (26 % DV), its salt line 1.50 g "from step 1: ¼ teaspoon (no amount on the line)"; pasta-allamatriciana 2,094.66 mg (91 %), its "1 tablespoon salt" line 1.13 g, status auto with no hold, "1 tablespoon ≈ 15 mL · approximate (1 tablespoon counted at 1 cup of 4 quarts, the part of its cooking liquid the steps keep)"; pan-seared-thick-cut-pork-chops 1,291.37 mg (56 %), its salt line 12.03 g "from step 1: ½ teaspoon × 4 (no amount on the line)"; rosemary-focaccia 1,754.59 mg (76 %), its salt line 9.00 g "from steps 3, 4: 2 teaspoons + ½ teaspoon × 2 (no amount on the line)"; easier-fried-chicken 445.35 mg, unchanged, its salt line the 0 g rule row "Seasoning to taste — no measurable amount"; grilled-chicken-fajitas 1,789.17 mg (78 %), its "Salt and pepper" line 12.03 g "from step 1: 1 teaspoon + 1 teaspoon (no amount on the line) · approximate (lifted out of its marinade — how much clings is not written)". Of v140: spaghetti-with-pecorino-romano-and-black-pepper 578.68 mg, its salt line 1.69 g "from step 2: 1½ teaspoons (no amount on the line) · approximate (1½ teaspoons counted at 1½ cups of 2 quarts, the part of its cooking liquid the steps keep)"; cuban-style-black-beans-and-rice 1,374.23 mg, its salt line 9.02 g with "approximate (1 teaspoon counted in full: the steps keep its cooking liquid and add water if it runs short)"; chinese-pork-dumplings 103.55 mg, its salt line 6.01 g with "step 2's ½ teaspoon approximate (salted, then drained without a rinse — how much salt drains off is not written)"; vitamin D reads 0.17 µg on pan-seared-shrimp and 0.09 µg on shrimp-cocktail. The review queue (`GET /api/v1/admin/nutrition_review`, all nine pages): 174 lines in 166 groups, and none of v141's six pot-salt lines among them. On screen (the recipe page at 780 × 900): chunky-guacamole's label reads Calories 955 "Per batch" and Sodium 588mg, 26%; pan-seared-shrimp's reads Vitamin D 0.2µg and keeps "Some amounts use a similar food's figures."; popovers' reads "Computed from USDA FoodData Central" with that sentence gone (v140 L, the app's change — so the new bundle is the one served). The Logs tab: the list renders, typing shows the search box's clear button, Enter filters to the sweep job's two lines, and a click on the clear button empties the box — no assertion and no blank frame from the 4d16f2f wrapper on a 3.50.1 build. At phone width (375 × 812) pan-seared-thick-cut-pork-chops: the label under the recipe reads Calories 466 and, opened, Sodium 1291mg, 56%; its matches sheet shows the salt line "matched to Salt, table · 12 g · volume estimate" and "amount: from step 1: ½ teaspoon × 4 (no amount on the line)". The sheet was closed without a press that saves; the pane's console shows no error from the app (the sign-in page's 401s and three requests of the look's own: one 404 on a mistyped route, two 422 on an unsupported `limit`). SEEN AT THE LOOK AND NOT CHANGED HERE: the matches sheet's header prints the compute date as the first ten characters of the stored UTC time (`review_sheet.dart`, `computedAt.substring(0, 10)`), so a label computed at 21:02 CST on 2026-12-11 reads "computed 2026-12-12". NOT exercised on the live library, each being a write to the owner's data and proved on copies at the gates: a pick, a Confirm, a Recompute. WHAT MOVED FOR A READER: 115 stored ingredient rows and 152 labels differ from the build of 2026-12-10 (the v139 set against the v141 set, line by line: v140's 41 rows and 81 labels, v141's 75 and 74 — one row and three labels move in both).
- **2026-12-11 — Matcher v141: the salt line with no amount reads the salt's own words, and the owner's three rulings of 2026-12-11 — a salt line in a pot the steps keep a part of counts that part, salt printed for "each" piece counts × the printed number of pieces, a salted soak the food is lifted out of is a brine (matcherVersion 118 → 119: 75 stored rows and 74 labels move, sodium up on every one, and every label reads stale at the deploy; the server's engine.dart and one guard in nutrition_handlers.dart; no app file, no migration, no new string, no USDA request, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE RULINGS: the owner's, by dialog on 2026-12-11 — "Ship with v141" (v140 and v141 deploy together; the go is asked again), "Count the share", "Multiply when printed", "Brine: count none". The full account, with each ruling's words, is docs/API.md "Matcher v141". WHAT A PERSON SEES. (1) "SALT AND PEPPER" LINES — a salt line with no amount of its own now reads the amounts its steps print unless its sentence multiplies the salt — "each" or "per" in the clause that prints the salt amount ((3) below counts an "each" whose number of pieces is printed), a "remaining" that names the salt, or a "portion" or a "repeat" anywhere in the sentence (a "repeat with …" that prints its own salt amount apart; a counted repeat and "each portion | serving | bowl with <amount>" refuse nothing, as before) — or the print's own words hedge it; before, a "remaining", "each" or "per" in a sentence that names salt, another food's included, left the whole line at 0 g (those two exceptions apart), and any "to taste" or "if using" in a sentence dropped that sentence's salt. 58 recipes and two variations of fresh pasta gain 72.83 to 1,165.31 mg of sodium a serving: chunky-guacamole 4.91 → 587.56, huevos-rancheros 174.97 → 1,340.28, classic-gazpacho 376.53 → 959.18, fettuccine-alfredo 148.03 → 466.67, ground-beef-tacos 426.17 → 717.50. (2) SALT IN THE PASTA OR POTATO POT, ON ITS OWN LINE — six recipes list the pot's salt on a line of its own ("1 tablespoon salt" for 4 quarts of water of which the steps keep 1 cup); these lines no longer wait in the review queue and count the kept part, marked approximate: pasta-allamatriciana 1,985.41 → 2,094.66, fresh-pasta-without-a-machine 46.05 → 155.30, french-potato-salad 36.70 → 182.36, boiled-potatoes-with-black-olive-tapenade 173.66 → 246.49, classic-spaghetti-and-meatballs-for-a-crowd 1,533.22 → 1,547.79, foolproof-spaghetti-carbonara 732.18 → 805.01; five of the six labels become complete. (3) SALT ON EACH PIECE — "sprinkle each chop with ½ teaspoon salt" counts × the 4 chops the ingredient line prints: pan-seared-thick-cut-pork-chops 126.06 → 1,291.37, french-style-pork-chops-with-apples-and-calvados 419.95 → 1,364.68, and six more (the focaccia's two pans, the pork belly's three strips, a brisket's and a steak's printed totals, four fish fillets, two chicken breasts). Where the number is only implied or unclear (a bird's breasts, "each with"), as ruled, or made by a cut that no sentence counts in the salted piece's own word (porchetta's two roasts, the tenderloin steaks), nothing is counted: seven lines. (4) THE BUTTERMILK SOAK — easier-fried-chicken keeps 445.35 mg a serving: its tablespoon whisked into the buttermilk the chicken is lifted out of counts as a brine's. (5) grilled-chicken-fajitas counts the two teaspoons of its marinade (623.86 → 1,789.17), marked "approximate (lifted out of its marinade — how much clings is not written)" like the marinade's other lines — the standing marinade ruling. One energy figure moves: pasta-with-hearty-italian-meat-sauce-sunday-gravy 970.47 → 970.53 kcal a serving. HOW IT WAS BUILT: three Workflows — wf_8dcc25b9-75c (a measurement of every amount-less salt line and of the held salt lines, each probe with a skeptic; its figures became the dialog's questions), wf_45e75578-33b (lane M and two verifiers) and wf_397dbe3a-fda (lanes B, C and S on top of M, a verifier each, a merge agent and a merge verifier) — each agent in a worktree of its own on 6746107; six PASS, no defect on a real recipe. THE GATE (the orchestrator's): one fix of its own (the marinade note on the fajitas' salt row); the bump and four re-pinned staleness hashes; the cache-only replay in both orders against the v140 reference — exactly 75 rows and 74 labels, digest 768222.72 | 1881494.3 → 768222.78 | 1881883.5; the person path (a pick, a Confirm, a recompute, a skip, a pick back) on each of the 74 moved food rows — 0 divergent, 0 requests; five own mutants, each killed by a value. THE SUITES, with the corpus, run whole after the last change to a lib or test file: server 4,589 passed and 4 skipped, salt_shared 317 passed, app 777 passed (the local Flutter 3.50.1; CI pins 3.44.3). The corpus-free load of the 50 changed or new test files passes (182 passed, 1,092 skipped); dart format changes none of the 54 changed files and dart analyze reports no error and no warning. The replay, the person path, the five mutants, the suites, the corpus-free load, dart format and dart analyze were all run on the tree as committed, after the text check's code-comment fixes. docs/KNOWN-GAPS.md: one real-recipe line closed by ruling 2 and two reworded; seven real-recipe lines, four wording lines and four test gaps added — section 1 is 56 lines, section 2 is 44, section 3 is 71. NEXT: the owner's deploy go — one deploy carries v140 and v141 (server and app build).
- **2026-12-11 — Matcher v140: the owner's five rulings of 2026-12-11, built in four lanes — K "a kept part of a salted cooking liquid counts", S "salt the food keeps counts", L "the similar-food sentence only where a number borrows", D "raw shrimp's vitamin D" (matcherVersion 117 → 118: 41 stored rows and 81 labels move, and every label reads stale at the deploy; the server's engine.dart, the regenerated panel-fill table and its TSV, one app file (nutrition_label.dart); five basis notes whose wordings the owner approved; one USDA request (L60, one record); no migration, no salt_shared lib file, no contract golden, no new package; NOT deployed).** THE RULINGS: the owner's, by dialog on 2026-12-11 — five answers ("Kept share", "Count the salt", "Count both", "Drop it there", "Shrimp only") and three follow-ups on the first, asked with measured figures ("Apply everywhere", "Count in full", "Full notes"). The full account, with each ruling's words, is docs/API.md "Matcher v140". WHAT A PERSON SEES. (1) KEPT COOKING LIQUID — where a recipe salts a pot and prints both the pot's volume and the part of its liquid the steps keep, that part of the salt is counted and the line says so: "approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)". 33 recipes gain 14 to 218 mg of sodium a serving this way (the usual pasta pot + 55): the tostadas 662.32 → 759.43, chicken biryani 109.42 → 164.04, spaghetti with pecorino 414.81 → 578.68, and 30 pots a pasta or a vegetable boils in. Two recipes tell the cook to top the kept liquid up with water, so their salt counts in full: cuban-style-black-beans-and-rice 985.80 → 1,374.23 and austrian-style-potato-salad 104.54 → 687.20. spicy-pork-tacos-al-pastor (its kept sauce has no printed volume), smashed-potatoes (no pot volume) and pasta-with-pesto-potatoes-and-green-beans (the kept amount printed only where it is used) stay as they were; so do salt lines that carry their own amount (held for a person, as before). (2) SALT THE FOOD KEEPS — crispy-salt-and-pepper-shrimp counts its marinade's teaspoon (355.54 → 646.22); salt on vegetables salted dry, drained and not rinsed counts, marked approximate (mediterranean-chopped-salad 584.86 → 1,167.51, crispy-potato-latkes 39.02 → 621.68, chinese-pork-dumplings 74.41 → 103.55 a dumpling); salt on chicken whose skin is discarded counts, marked approximate (lighter-chicken-and-dumplings 731.98 → 1,120.42, french-style-chicken-and-stuffing-in-a-pot 1,352.66 → 1,643.99). (3) THE LABEL'S SOURCE LINE — "Some amounts use a similar food's figures." no longer shows under seven labels whose only borrowed line reads "not known". (4) SHRIMP — raw shrimp has a vitamin D figure: the mark leaves 27 labels (57 → 30 marked in the library), e.g. pan-seared-shrimp "not known" → 0.2 µg. No energy figure moves anywhere. HOW IT WAS BUILT: two Workflows — wf_fdfd5216-6a4 (lanes S, L, D and a probe that measured ruling 1's class before it was built: it found the 30 pasta and vegetable pots and the two top-up sentences, which became the follow-up questions) and wf_cdebc579-021 (lane K on top of S, and four verifiers: the salt lanes, the label, the fill, the merge) — each agent in a worktree of its own on 4d16f2f; four PASS, no defect on a real recipe. THE GATE (the orchestrator's): the bump and four re-pinned staleness hashes; the cache-only replay in both orders against the v139 reference — exactly 41 rows and 81 labels, digest 768222.72 | 1881429.8 → 768222.72 | 1881494.3; a probe of the lanes together through the shipped write paths, and a pick, a Confirm, a recompute, a skip and a pick back on each of the 41 moved rows — 0 divergent, 0 requests; ten own mutants, nine killed by a value and one measured harmless on the whole library; the five approved wordings pinned as literal text. THE SUITES, with the corpus, run whole after the last change to a lib or test file: server 4,551 passed and 4 skipped, salt_shared 317 passed, app 777 passed (the local Flutter 3.50.1; CI pins 3.44.3). The corpus-free load of the 44 changed server test files: 193 passed, 918 skipped, none failed. Not run: the person sweeps (no plan or pick code changes). FOUND AND LEFT: the salt lanes' verifier named four pasta recipes whose amount-less "Table salt" line reads no step-printed amount at all, eaten salt included — the step reader's guard (ii) of "Matcher v121" (a sentence that names salt holds "remaining"), a stated limit since then, 66 lines in that batch's census; it is now a line of docs/KNOWN-GAPS.md section 1 and, with the held salt lines above, the next batch's first candidate. docs/KNOWN-GAPS.md: three real-recipe lines closed by the rulings, one split in two and two reworded; three real-recipe lines, two wording lines and three test gaps added — section 1 is 50 lines, section 2 is 40, section 3 is 67. NEXT: the owner's deploy go (this deploy carries an app build). (Later that day the owner ruled that v140 ships with Matcher v141 in one deploy — the bullet above.)
- **2026-12-10 — DEPLOYED: Matcher v138 and Matcher v139 (the live build c046158 → f799fbb, four commits: 3a60210 and f773ec6 docs only, 7818af6 and f799fbb; matcherVersion 115 → 117, so every label was recomputed; server only — the app bundle staged on 2026-12-05 stays; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-10 (the dialog answer "Deploy now", asked after CI was green on f799fbb, run 48523438844), for this deploy only. THE REHEARSAL (`rehearse139.sh`, 2026-12-10 04:18 CST, before the go), on a `.backup` copy of the live database with its key row and its session deleted first (key rows 1 → 0, sessions 1 → 0, API tokens 0): the copy's foods dump and search dump equal SNAPW2's (md5 93e1034f651704c66a1623780ad4c794 and debd9f258d13f8ce2b43c92bb9f8d9dd); a replay of the tip on it — rows, recs, sections, calls and notes each equal to the v139 set and equal in both orders, calls 0, the buckets equal, the line sums of both orders equal to `v139_sums.tsv` (1,342 ids), the panel dump 38,611 lines, md5 9437b3bba48d5e79c85df8bb84d166a0, the digest 768222.72 | 1881429.8 | 1342. At the go, 23:35 CST, the live library still read as the deploy of 2026-12-05 left it (`compare_live.py --ref v134`: 0 differing; the every-column hash of `ingredient_matches` and `recipe_nutrition` 5f85a9b4a1ac7d8ee57e05d002fc8bc4, that deploy's; decisions 0), so it was not rehearsed again. THE DEPLOY (the v133 kit `deploy133/`; the server stopped 23:35:56 and started 23:37:29 CST): (1) the backup `apps/server/.data/backups/salt-pre-v139-20261210T233604.db` (63,590,400 B; integrity ok; the every-column hash equal to the live file's, 5f85a9b4…); (2) the server alone built by `dart_frog build` (its sources byte-equal to the tree's); no web build — `apps/server/public` hashed equal to its marker of 2026-12-05 before the build and after it, and `build/public` did after it. The dart_frog CLI recompiled its own snapshot first ("Invalid kernel binary format version (expected 141, found 130)": the local Dart SDK, now 3.14.0, moved since the build of 2026-12-05, whose log has no such line), then built; every version in the build's lock file (62 packages) equals the working tree's `pubspec.lock` (last written 2026-12-09 22:27, before the v139 gate's suites ran), and on those packages it differs from the committed lock on eight (`_fe_analyzer_shared`, `analyzer`, `matcher`, `meta`, `stack_trace`, `test`, `test_api`, `test_core`); the working tree's lock differs from the committed one on 14 packages in all; (3) at the start every label read stale (recipes 1,198 of 1,198, sections 144 of 144); the stale sweep, job 84: 1,198 of 1,198 done, 0 failed, in 22 s; after it stale 0 and 0; the job's log line counts 0 FDC requests (search_strict 0, search_loose 0, food 0, food_404 0, retry 0; the process total the same); (4) compared with the reference (`compare_live.py --ref v139`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the live digest 768222.72 | 1881429.8 | 1342, the rehearsal's; the line sums equal to `v139_sums.tsv` on 1,342 ids; the panel dump 38,611 lines, md5 9437b3bba48d5e79c85df8bb84d166a0, `v139_panel.tsv`'s; the buckets equal to `v139_bucket.out`; both cache dumps still SNAPW2's; the every-column hash 15dc1052cd1062193738918c58bf13bd after the sweep and the same after the look (it differs from before the stop: the version moved every label's stamp); `user_version` 24; foods 1,150, searches 1,919; decisions 0; match rows (read after the looks) auto 13,682, confirmed 861, overridden 5, unmatched 19; (5) `bundle_check.sh` ALL OK (32 checks), before the look and after it; `search_probe.sh` OK (four searches, each 200); `HEAD /` and `HEAD /healthz` answer 200 (v138 B); no line above INFO in the server log from the start to the end of the second look. THE LOOK (two throwaway admin sessions, each opened and closed by `look_session.sh`; one session left after each, as before the stop). Through the live API: panzanella-italian-bread-salad reads sodium 1,140.99 mg a serving (50 % DV) and 574.33 kcal, its salt line 4.51 g "from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line)"; pan-bagnat-provencal-tuna-sandwich reads 742.96 kcal, vitamin D 6.47 µg (32 % DV) and sodium 1,567.68 mg, its tuna line on 173708 "Fish, tuna, light, canned in oil, drained solids", 333.84 g, "2 × 184 g (printed weight) · drained (USDA can portion)"; tamales' "1½ cups boiling water" and "20 large dried corn husks" report `candidates_query`, `candidates_name_ingredient` and `candidates_cached_at` null with no candidates, while its "quick grits" line keeps all three; of v138, shepherds-pie reads sodium 1,402.8 mg and its salt line 9.02 g, the fava line of fava-beans-with-artichokes-asparagus-and-peas weighs 154.22 g and modern-succotash's butter beans 259.40 g. On screen (the recipe page, two screenshots): panzanella's label reads Calories 574 and Sodium 1141mg, 50%; the pan bagnat's folded label reads Calories 743. The fix panel, on screen (the second look, tamales' review sheet): the corn-husk line reads "Equipment — not food, counts as zero" and its Adjust panel shows "No other cached matches for this line." and the search box, with no cached-search line and no "Search live"; the masa harina line's panel, a food, shows "FDC asked for "corn flour masa harina" · cached 2 mo ago" and "Search live". Both panels were closed without a press that saves. No app test pins the panel of a line with no fetch time: a line of docs/KNOWN-GAPS.md, section 3, added with this entry (section 3 is 64 lines). NOT exercised on the live library, each being a write to the owner's data and proved on copies at the gates: a pick, a Confirm, a Recompute. WHAT MOVED FOR A READER: 17 labels differ from the build of 2026-12-05 (the v134 set against the v139 set: v138's 15 and v139's 2). WAITING ON THE OWNER: the five rulings listed in the Matcher v139 entry below.
- **2026-12-10 — Matcher v139: three leftovers of the 2026-12-09 triage that need no ruling — S "the last eaten step salt", T "oil-packed tuna is light tuna", H "no dead Search live" (matcherVersion 116 → 117: 2 stored rows and 2 labels move; the server's engine.dart, matcher.dart and handlers/nutrition_handlers.dart, and seven shared contract goldens; no app file, no migration, no new string, no FDC request, no salt_shared lib file, no new package; NOT deployed).** THE RULINGS: by the orchestrator under the standing matcher authorization of 2026-10-07. The full account is docs/API.md "Matcher v139". WHAT A PERSON SEES. (1) SALT — panzanella-italian-bread-salad counts the ½ teaspoon tossed with the tomatoes (they drain over a bowl and the dressing is whisked into those juices): sodium 849.66 → 1,140.99 mg a serving; with it all twelve eaten step-printed salts of the v138 triage are counted. (2) TUNA — pan-bagnat-provencal-tuna-sandwich's jarred oil-packed tuna sits on the light-tuna record (the recipe was developed with Tonnino's fillets — yellowfin by the retailer listings the orchestrator read on 2026-12-10, and "white" tuna is albacore alone): 732.94 → 742.96 kcal a serving and vitamin D 0.88 → 6.47 µg, the same 333.84 g. (3) SEARCH — on a line that is not a food or is water (61 lines in 50 recipes showed it: wood chips, disposable pans, cheesecloth, skewers) the fix panel no longer offers a "Search live" that could only answer nothing; the search box stays. HOW IT WAS BUILT: one Workflow (wf_e0bb7706-fdc), three lanes each in its own worktree on f773ec6 — a fixer, then a verifier that applied the patch to a tree of its own and measured it with a replay, a probe and a mutant of its own; three PASS, their seven low notes corrected in the texts or written as lines of docs/KNOWN-GAPS.md. THE GATE (the orchestrator's): the bump and four re-pinned staleness hashes; the cache-only replay in both orders against the v138 reference — exactly the 2 rows and 2 labels; a probe of the three fixes together through the shipped write paths (0 requests); six own mutants, each killed by a value; The three suites on the merged tree: server 4,513 passed and 4 skipped, salt_shared 317 passed, app 773 passed and 2 failed — the two tests of logs_tab_narrow_test.dart that fail under the local Flutter 3.50.1 (CI, on Flutter 3.44.3, was green on f773ec6; the batch changes no app file). The corpus-free load of the 41 changed server test files: 166 passed, 833 skipped, none failed. Not run: the person sweeps (no plan or pick code changes). docs/KNOWN-GAPS.md: section 1 is 49 lines (the panzanella line and the "Search live" line deleted, the vitamin D line reworded), section 2 is 38 (other wordings of a caught drain), section 3 is 63 (the tuna line's confidence is unpinned). WAITING ON THE OWNER: the deploy go — one deploy now carries v138 and v139 (the live build is at matcherVersion 115; the sweep recomputes all 1,342 labels; a server rebuild and restart, no app change) — and five rulings: a salted liquid the steps keep a stated part of; a drained marinade's salt; salt that draws water from vegetables drained but not rinsed, and salt on skin discarded later; the borrowed-figure sentence on eight labels whose only borrowed line reads "not known"; and whether a near record (another preparation or another sausage) may fill a missing vitamin D figure.
- **2026-12-09 — Matcher v138: seven real-recipe lines of docs/KNOWN-GAPS.md built in four lanes — S "the step reader's salt", G "fava shelled, butter beans drained", P "a pick keeps the plan", B "a Recompute refreshes the readers; `HEAD /` answers" (matcherVersion 115 → 116: 15 stored rows and 15 labels move; the server's engine.dart, grams.dart, bulk_job.dart, matcher.dart and the two routes `/` and `/healthz`; no app file, no migration, no new string, no FDC request, no salt_shared lib file, no new package, no contract golden moves; NOT deployed).** THE RULINGS: all by the orchestrator under the standing matcher authorization of 2026-10-07 — the owner's "You can continue" of 2026-12-09 resumed the backlog, whose next item was the real-recipe lines of docs/KNOWN-GAPS.md. The full account is docs/API.md "Matcher v138". WHAT A PERSON SEES. (1) SALT — twelve recipes whose steps print a salt amount the recipe eats now count it; before, the step reader read it as drained away and the sodium was too low: vietnamese-beef-pho 3,235.67 → 4,400.98 mg a serving, mushroom-bisque 528.05 → 1,109.42, shepherds-pie 820.14 → 1,402.80, mujaddara 319.23 → 901.89, carne adovada 386.16 → 967.53, pinto-beanbeet-burgers 468.19 → 905.18 and six more (the lane's replay on the deployed library's copy; no kcal moves). On three of them a person's pick of the salt and its Confirm now store that amount where they stored none and 0 g. (2) WEIGHTS — "1 pound fava beans, shelled (1 cup)" weighs 154.22 g, not the 453.59 g of the pods (the label 165.65 → 121.74 kcal a serving); a can of butter beans weighs drained, 259.40 g for 425.24, on modern-succotash and the vegetable paella (316.84 → 266.25 and 467.23 → 416.65). (3) A PICK ON A FRYING-OIL OR COATING LINE — choosing another food on a line the engine weighs by its frying or coating plan keeps the plan's share on the chosen food. Before, the share was dropped: fish-and-chips' oil picked to 172336 read 0 g and the label read complete at 475.25 kcal a serving where the engine read 1,011.24 (the lane's measurement on the base, on the recorded answers); now that pick reads 242.53 g, 1,011.24 (the lane's pin), and on the replayed library a pick of 171410 reads 242.53 g, 1,011.07 where the engine's own match reads 1,020.77 (the gate's probe). On the deployed library's copy 216 rows in 107 recipes are stored `discarded` with no hold and grams above 0 (the lane's verifier's count): the plan's rows are among them, with the divided salt lines and other kept parts no plan weighs — a plan-only count was not measured. A coat the engine holds for review keeps its hold under a pick, as before. (4) RECOMPUTE — pressing Recompute on a recipe other recipes use whole, or whose section they read, now re-reads those recipes in the same job (a reader stale on its own inputs — or, until the deploy's sweep, on the matcher version — stays stale): the four pies made with all-butter-double-crust-pie-dough end fresh at 556.21 / 593.23 / 559.41 / 549.41 kcal a serving where they read stale with no kcal on their cards. (5) `HEAD /` and `HEAD /healthz` answer 200 with no body (they were 405: a proxy's health check or `curl -I` read the app as down). HOW IT WAS BUILT: two Workflows on claude-opus-5-5. The TRIAGE (wf_0dcf7670-10b, 12 agents, 2,275,729 tokens, 0 errors): the 52 real-recipe lines in six clusters, each a triager measuring on a copy of the deployed library and a skeptic rebuilding the proposal on its own; the skeptics changed five proposals (which salt prints the first rule moves; the second rule's scope; a third operand of the pick rule; the reach of the vitamin D fills, widened to unmarked lines that read low today; the stop-using fix, refused as written). The BUILD (wf_cad1ad7b-9e6, 8 agents, 1,565,495 tokens, 0 errors): four lanes in their own worktrees on 3a60210, each a fixer and a verifier aimed at real use; all four PASS in round 1 with 0 MED — S 0 LOW, G 1 LOW, P 5 LOW, B 1 LOW (false or stale sentences and formatting, each corrected at the gate; the verifiers' surviving mutants — S four and P one, measured as moving nothing a library recipe shows, and B two, test gaps with the app right — are written to docs/KNOWN-GAPS.md section 3; G two, a reserve worded in teaspoons or cups that no library line prints, are not). Lane P reported one operand beyond the ruling — a picked plan row whose fried food is skipped is re-read, without which the PUT and the GET disagreed — and re-pinned nine test files beyond the brief's list (a pick on a BUDGETED coat reads the budget); both are the ruled rule and are stated. THE GATE (the orchestrator's): the four patches merged with no conflict; the whole-library replay (cache-only, both orders, on the replay base) differs from the v134 reference set by exactly those 15 rows and 15 labels (digest 768357.78 | 1881992.0 | 1342 → 768212.7 | 1881426.8 | 1342; the new reference set is `.claude/diag/2026-10-09/v138_*`); a probe of the four lanes together on copies of the deployed and of the replayed library, 0 requests; the pick sweeps on the tip — sw8 59,346 combos and sw7 1,950 with 0 divergent, sw11 41,044 with 200 no-network artefacts and 14 real divergences on 3 recipes that are the same 14 on the tree before this batch (a pick of a food that cannot weigh the line, then a skip and an un-skip: a new line of docs/KNOWN-GAPS.md); 17 own mutants on the merged tree, each killed by a value; the suites with the corpus — apps/server 4,501 passed, 4 skipped (a first run failed only on the four staleness-hash literals that carry the version, re-pinned), packages/salt_shared 317 passed, apps/app 773 passed and 2 FAILED: two Logs-tab widget tests on a framework semantics assertion under the local Flutter 3.50.1, installed 2026-12-05 (CI pins 3.44.3 and was green on 3a60210); this batch touches no app file and the cause is not established — a separate task. NOT COMMITTED with the batch: the root pubspec.lock, which the newer local SDK re-resolved. docs/KNOWN-GAPS.md: section 1 is 51 lines (5 deleted — three closed, two no longer true; 9 reworded; 4 added, one of them found by the gate's pick sweep and the same before this batch), section 3 is 62 (4 test gaps added). WAITING ON THE OWNER: the deploy go (a version bump: the deploy's sweep recomputes all 1,342 labels), and four rulings the triage raised — a salted liquid the steps keep a stated part of (six recipes read 0 g of that salt today); a drained marinade's salt; salt that draws water from vegetables drained but not rinsed, and salt on skin discarded later; and the borrowed-figure sentence on eight labels whose only borrowed line reads "not known". NEXT: the panzanella print rides with the batch the rulings make. CORRECTED 2026-12-10, after the commit: the vitamin D fills are NOT the orchestrator's alone, as this entry first said — the v125 fill table left each of those records without a fill (`.claude/diag/2026-11-20/pb2/final/none.tsv`): the raw shrimp's only raw sibling publishing vitamin D "may contain additives" and the oil-packed white tuna's is the water pack, each another preparation (its rule P2, and the orchestrator's ruling of 2026-11-20 "no P2 exception for shrimp"); for the Italian sausage it refused the pork chorizo as another sausage and the cooked Italian sausage as another state (the triage's pork sausage 172934 was not weighed there); no tri-tip, bottom-sirloin or domestic lamb record on disk publishes vitamin D. Admitting a near record is a fifth question for the owner. The dead "Search live" on 61 non-food lines is an app change and needs a mockup first. (2026-12-10, later: wrong about the mockup — it needed no app change. Matcher v139, the entry above, removed it on the server, counted the panzanella print, and moved the pan bagnat's tuna to a record that publishes vitamin D.)
- **2026-12-05 — DEPLOYED: Matcher v135, the Logs tab's day rows, Matcher v136, Matcher v137 and the Recipe review detail line (the live build 487d706 → c046158, six commits: 0bb167f docs only, a27520a, 8123556, 3e758bd, a021446 and c046158; matcherVersion STAYS 115; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-05 ("Deploy now then pause"), for this deploy only, after CI was green on c046158 (run 47475377793). THE REHEARSAL (`rehearse137.sh`, 2026-12-04 21:53 CST, before the go), on a `.backup` copy of the live database with its key row and its session deleted first (key rows 1 → 0, sessions 1 → 0, API tokens 0): the copy's foods dump and search dump equal SNAPW2's (md5 93e1034f651704c66a1623780ad4c794 and debd9f258d13f8ce2b43c92bb9f8d9dd); a replay of the tip on it — rows, recs, sections, calls and notes each equal to the v134 set and equal in both orders, calls 0, the buckets equal, the line sums of both orders equal to `v134_sums.tsv` (1,342 ids), the panel dump 38,611 lines, md5 3ac7d35fd37d26af865ed8d912e0dcf6, the digest 768357.78 | 1881992.0 | 1342. At the go, 09:16 CST, the live library read as at the rehearsal (the newest recipe change 2026-07-27, the newest label and match row 2026-12-04 13:56:37Z = the v134 sweep, decisions 0, both cache dumps unchanged), so it was not rehearsed again. THE DEPLOY (the v133 kit `deploy133/`; the server stopped 09:17:01 and started 09:18:39 CST): (1) the backup `apps/server/.data/backups/salt-pre-v137-20261205T091709.db` (63,590,400 B; integrity ok; one hash over every column of `ingredient_matches` and `recipe_nutrition` equal to the live file's, 5f85a9b4a1ac7d8ee57e05d002fc8bc4); (2) the web build staged by the kit's `build_and_stage.sh` (its marker: head c046158, built 15:18:12Z) and the server then built by `dart_frog build` (its sources byte-equal to the tree's); (3) the stale sweep, job 83: nothing was stale or missing (recipes 0 of 1,198, sections 0 of 144), total 0 — the version did not move, so no label was recomputed; (4) compared with the reference (`compare_live.py --ref v134`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the live digest 768357.78 | 1881992.0 | 1342, the rehearsal's; the line sums equal to `v134_sums.tsv` on 1,342 ids; the panel dump 38,611 lines, md5 3ac7d35fd37d26af865ed8d912e0dcf6, `v134_panel.tsv`'s; the buckets equal to `v134_bucket.out`; the every-column hash of the rows the SAME before the stop, after the sweep and after the look (5f85a9b4…): the deploy moved no stored row and no stamp; `user_version` 24; foods 1,150, searches 1,919; decisions 0; match rows auto 13,674, confirmed 869, overridden 5, unmatched 19; (5) `bundle_check.sh` ALL OK (36 checks), before the look and after it (a first run failed on one line only: the orchestrator had given it a string, 'of the newest', that the app does not hold as a literal — re-run with 'The newest '); `search_probe.sh` OK (four queries, each 200); the server log from the restart to the look's end: 73 records, no error (one WARN, the audit line of the look's own read of the Logs tab, recorded under the owner's user as the throwaway session is theirs). THE LOOK in the live app through a throwaway admin session (its row and its cookie script removed after; sessions 1 as before): Recipe review — 314 recipes, each problem's detail beside its chip ("No servings" + "no serving count — per-serving nutrition can’t be computed"; mechouia's two rows, “2 tablespoons juice” and "18 / 19 matched"; the four "Nothing to count" recipes with theirs), and at a 375 px phone width the long detail on two lines under its own first word; "Search live" on quick-roasted-acorn-squash-with-brown-sugar's squash line (the only line that reads the 'acorn squash' answer) sent `GET /api/v1/nutrition/search?recipe=…&position=0&fresh=true`, 200, and the panel read "FDC asked for “acorn squash” · live, just now" with the sheet's own list — ONE USDA request, named in the go; USDA's answer was byte-equal to the stored one (6 foods), so only that row's fetch time moved (2026-09-26 → 2026-12-05 15:22:05Z) and the search dump's md5 is unchanged; best-baked-potatoes draws the "Nothing to count" note and the grey "0/0 ingredients matched" badge; the Logs tab heads its page "TODAY · 2026-12-05". NOT EXERCISED on the live library, because each would write to it: R132's re-read (a skip and an un-skip — proved at the gate on copies of this library), "Stop using it" (the library holds no decision) and the card's kcal after a compute. STILL OPEN: `HEAD /` answers 405 (`GET /` 200). NOTHING is undeployed after it. The kit and its outputs: `.claude/diag/2026-12-04/deploy137/` (plan.md, rehearse137.sh, rehearse.out, live_before.out, live_backup.out, stage.log, build_server.log, sweep.log, live_compare.out, bundle_check.out, search_probe.out, look_search_live.out).
- **2026-12-04 — Recipe review: each problem's detail beside its chip (the mockup `docs/mockups/review-detail-line.html`, Option A, approved by the owner on 2026-12-04 — "all recommended": Option A; every category shows its detail, the two that repeat their chip included; a long detail wraps on a phone and is never cut; app only — recipe_review_page.dart, new recipe_review_detail_test.dart; no server, salt_shared or docs/API.md change; no new words: the text is the API's `detail`; NOT deployed).** This closes the deviation the v136 entry below left open with the owner (the owner's answer of 2026-12-04: show the detail for ALL categories, a before/after first). WHAT A PERSON SEES: a recipe's row on the Recipe review page listed its problems as chips only ("Incomplete nutrition"); now each problem is its own row — the chip, then in grey what the server found: "18 / 19 matched", "“2 tablespoons juice”", "5 lines, nothing counted", "no serving count — per-serving nutrition can’t be computed". The library today (the server's report on a copy): 314 recipes listed — No servings 174, Incomplete nutrition 133, No instructions 27, Nothing to count 4, Unparsed ingredients 1, the other three categories none; 292 with one problem, 19 with two, 3 with three. THE MOCKUP: one Workflow (wf_6253e9bf-029 on claude-opus-5-5: 9 agents, 1,184,686 tokens, with the check of the older branch's lines of the v137 entry) — a designer drawing real rows of the server's report before and after in two options, a fidelity critic (one HIGH: the filtered frames drew grey "rows not drawn" strips between the four rows, which a four-row list never has) and a fixer. THE BUILD: one Workflow (wf_eb8ae3c3-29f on claude-opus-5-5: 4 agents, 675,176 tokens) — builder; verifier, FAIL: with the real fonts the first build ran past the tile at 320 px and text scale 2 and 3 and at 375 px and scale 3 (the chip, no longer in a wrapping strip, pushed its detail out; the page before the change did not); closer: a chip is given the row less the gap and its detail's longest word, never under half of the row less the gap, and wraps inside its pill (a fixed 1 : 3 split, the verifier's candidate, was dropped without a run: by the measured chip widths it would make every chip wrap at 375 px and text scale 1); verifier round 2: the overflow closed in 16 frames (320, 375, 768 and 1,200 px at text scale 1, 1.5, 2 and 3, 12 real rows), nine mutants killed by values, and one MED — no test failed when the longest word was measured at the wrong text scale. THE GATE: that proof added by the orchestrator (test only): no detail word breaks at text scale 1 and 1.5 at 320, 375 and 1,200 px, and the broken measure dies by a value (Expected 0, Actual 1 at 320 px and scale 1.5, "4 / 5 matched" on Barbecued Pulled Pork; the run's output is `out/gate_m7.out` in the kit). The lib diff read whole; analyze and format clean; the test file loads without the corpus; the app suite +775 (the v137 entry's run: one tree held both). No browser check: the build is deployed with the next deploy. LIMITS (docs/KNOWN-GAPS.md, seven lines "Recipe review (2026-12-04)"; the v136 line this closes is deleted): from text scale 2 at phone width a long detail word breaks inside the word; from 1.5 a chip wraps inside its pill; a long title is still cut to one line; the heading overflow at phone width from scale 2 was there before; chip colours, the empty detail and the three categories no library recipe has are not pinned by a test. The kit: `.claude/diag/2026-12-04/detail/` (briefs, patches, reports, the server's report) and `.claude/diag/2026-12-04/mockups/`.
- **2026-12-04 — Matcher v137: two builds that followed the review of everything since v111 (Run 095/096) — U19 + U20 "Search live asks as the line itself", R132 "a person's act re-reads the recipes that use the recipe whole" (matcherVersion STAYS 115: no matcher rule, and a compute moves no stored match row and no label total; the app's nutrition_repository.dart and match_fix_panel.dart; the server's engine.dart, salt_database.dart, nutrition_handlers.dart and the search route; no migration, no new string, no FDC request, no salt_shared lib file, no new package, no contract golden moves; NOT deployed).** THE RULINGS: all three by the orchestrator under the standing matcher authorization of 2026-10-07; the owner's order of 2026-12-04 is ONE deploy after these two builds, on their go. The full account is docs/API.md "Matcher v137". WHAT A PERSON SEES. (1) U19 + U20 — in the Fix editor, "Search live" under a line's list of foods now asks USDA again for THAT line and shows the list the sheet shows. Before, it sent the line's search words as if typed: on 25 lines it asked and replaced a different stored answer than the one the line reads (a mirin line reads the "sherry" answer; the press refreshed another), so the press cost a request and changed nothing the line uses; and on 530 of the 13,890 lines with a non-empty list, the list it showed led with another food than the sheet's (172 "unbleached" flour lines led by the bleached record) — both counts the lane's data verifier's, on a copy of the deployed library. Words typed in the search box work as before. New server surface: `GET /api/v1/nutrition/search` takes `recipe` + `position` (+ `section`) in place of `q`. (2) R132 — six library recipes are used whole by 14 others ("1 recipe Chunky Guacamole"). A skip, a pick, a Confirm or an amount on a line of one of the six, and an apply-to-all or a "Stop using it" that reaches one, now refreshes, in the same request, the labels of the recipes that use that one (14 readers across the six); before, they read stale and their cards showed no kcal until their own compute (5 labels after the butter withdrawal of v136; now 0). A compute alone (a sweep, a save) re-reads no reader, as before. HOW IT WAS BUILT: two Workflows on claude-opus-5-5, each a builder in its own worktree, a code verifier, a data verifier on a copy of the deployed library, a closer and a second round — U19/U20 wf_306d2397-a92 (6 agents, 1,176,350 tokens): round 1 code FAIL (2 MED, 3 LOW, no wrong list: the weighed-line rule had no proof; a sentence of the term search claimed more than the code does), closed, round 2 PASS; R132 wf_8f22b545-050 (6 agents, 1,227,688 tokens): round 1 code FAIL (3 MED: the apply and withdrawal report of a reached recipe's readers had no proof; two docs/API.md sentences stated the old limit as true), closed, round 2 PASS; both data verifiers PASS in both rounds. Run beside each other, merged by the orchestrator with no conflict. THE GATE (the lanes together, on the merged tree and the deployed library's copy — 1,342 labels, 14,567 lines, a provider that counts and refuses): the line search of every line against the sheet's own list — 14,340 the same, 0 differ, 227 never fetched (each would spend one request: a docs/KNOWN-GAPS.md line), the library afterwards equal to the copy; on each of the six recipes read whole, a fresh line search served the same answer asks the line's own key once, and a skip then an un-skip leaves every reader fresh after each, the card property whole over all 1,342 labels (no stale label with a figure, no fresh label with another figure than its stored energy), the line search equal to the sheet on the 169 lines of the children and their readers, 0 requests, and the library equal to the copy after the un-skip. Eleven gate mutants, one per rule, each killed by a value. The replay of the tree on the reference snapshot equals the v134 set in both orders (rows, records, sections, calls, notes, buckets, the line sums of 1,342 ids, the panel dump 38,611 lines md5 3ac7d35fd37d26af865ed8d912e0dcf6). The gate changed no lib file, so no verifier round followed it. THE SUITES (run once, on the tree that also holds the next entry's Recipe review change): server +4,456 ~4, salt_shared +317, app +775 (5 of them the next entry's own file). MEASURED BY THE LANES (each on its own copies; the reports are in the kit): R132 — 30 acts on the six children leave all 14 readers fresh; the Confirm of the butter of carrot-ginger-soup's Buttery Croutons and its withdrawal (553 lines in 471 recipes) leave 0 labels stale (5 before), 0 requests, 22.5 to 34.7 s at background priority as the machine's load allowed; a sweep moves nothing and re-reads no reader; the grouped queue is byte-equal (172 groups). U19/U20 — the 13,967 lines with a stored answer equal the sheet's list. WHAT IT COSTS: the re-read looks up a recipe's readers by `child_recipe_id`, which has no index — 2.8 ms a recipe on 14,567 rows, about 1.3 s of the butter withdrawal (the data verifier's measure); an index at the next migration. CARRIED FROM THE REVIEW OF v133 (Run 093/094): the older branch `claude/pensive-gauss-e0a320` held five lines of that review that never reached this branch; the owner's answer of 2026-12-04 was to check each and fold in the true ones (one Workflow with the mockup below it, wf_6253e9bf-029). One was fixed by v134 (the pepper pick, U21) and is dropped; two stale sentences of the "Matcher v121" block of docs/API.md carry dated notes; three are lines of docs/KNOWN-GAPS.md — one of them a test gap measured again by the gate (with the pick rule and the kosher gate both broken, the server suite without the corpus still passes: +1,743 ~2,618). The branch and its worktree are removed once this is committed. LIMITS (docs/KNOWN-GAPS.md, ten lines marked "v137" — nine since Matcher v139, 2026-12-10: the dead "Search live" line is closed; the "v132" readers line reworded): one level only (no library recipe reads a reader); a compute, a save or an import of the child re-reads no reader; "Search live" does nothing on 61 lines the matcher never searches that still hold an old stored answer (since Matcher v139, 2026-12-10: the panel no longer offers it on those lines); words typed in the box are still ranked as typed. A LESSON FOR THE GATE: a full suite must not run at background priority — 11 tests failed in one such run (limits of 10 s and 500 ms, the 30 s test timeout) and the same tree passed whole at normal priority; single files and probes are fine. NEXT: the deploy (v135, the Logs tab, v136, v137 and the Recipe review detail line, on the owner's go); then the remaining real-recipe lines of docs/KNOWN-GAPS.md. The kit: `.claude/diag/2026-12-04/u19/` and `.claude/diag/2026-12-04/r132/` (briefs, patches, reports; `u19/owner/` is the gate).
- **2026-12-04 — Matcher v136: three builds that followed the review of everything since v111 (Run 095/096) — U1 "Nothing to count", U30 "stop using a decided food", S2 "the card's kcal after any compute" (matcherVersion STAYS 115: no matcher rule, no stored match row and no label total moves; the app's nutrition_repository.dart, nutrition_cubit.dart, nutrition_label.dart, apply_to_all_strip.dart, match_fix_panel.dart, review_sheet.dart and nutrition_review_queue.dart; the server's engine.dart, salt_database.dart, nutrition_handlers.dart, recipe_edit_service.dart, recipe_health.dart and the two matches routes; no migration, no FDC request, no salt_shared lib file, no new package; four shared contract goldens gain the admin `decision` field; NOT deployed).** THE RULINGS: the owner's "all recommended, C for number 2" of 2026-12-04 on the three mockups — U1 option A (`docs/mockups/u1-nothing-counted.html`), U30 option C (`docs/mockups/u30-withdraw-decision.html`: the note and "Stop using it for every line…" in the Fix editor AND "Undo" on the apply receipt), and the Logs tab (already shipped, 8123556); S2 and the gate's own changes by the orchestrator under the standing matcher authorization of 2026-10-07. The full account is docs/API.md "Matcher v136". WHAT A PERSON SEES. (1) U1 — a recipe whose label counted nothing (complete, 0 g, no per-serving figure) no longer draws a nutrition label full of zeros: the panel shows a "Nothing to count" note (members see it too; an admin also reads what to do), its badge is grey, and Recipe review lists the recipe under a new category "Nothing to count" — four library recipes (tacos-dorados-crispy-tacos, thai-style-grilled-chicken-with-spicy-sweet-and-sour-dipping-sauce, best-baked-potatoes, latin-flan; the report's `total` 311 → 314 recipes: latin-flan was already listed). THIS REVERSES v128 Q1 FOR THE COMPLETE 0 g LABELS (the entry of 2026-11-22 below records "1 batch (0g)" for a 0 g total: the page no longer draws that row for these four). (2) U30 — when a food was decided for an ingredient (a pick applied to all, or a Confirm), an admin opening any line that follows it reads a note naming the food and how many lines in how many recipes use it, with "Stop using it for every line…"; the receipt of an apply-to-all offers "Undo". Either one asks first, then puts every following line back on the engine's own match and recomputes those recipes; the line the person picked on keeps its pick. New server surface: the match PUT takes `{raw, withdraw: true}` (no new route) and an admin's matches body carries `decision` on such lines; a member's body is unchanged byte for byte. (3) S2 — a recipe card no longer shows a kcal figure while its label reads stale after ANY compute or person's write (step 3 did this for saves): a sub-recipe recomputed, a Confirm on an edited recipe, a deleted sub-recipe; the next compute brings the figure back. NEW STRINGS: exactly the approved mockups' "New words on screen" (the verifier round compared each, code point by code point) — U1 option A: the heading "Nothing to count", its sentence, the admin's line, and in Recipe review the category, its explanation and three `detail` texts; U30 option C: the note ("A person's decision: N lines in R recipes use …") and "Stop using it for every line…", the question ("Stop using <food> for <ingredient> lines?"), its sentence and the button "Stop using it on N lines", the running "Re-matching N lines…", the receipt "Back on the engine's own match: …" with "not re-matched (USDA unavailable; left for the next compute)", and "Undo"; two 422 messages on the PUT; one line or one recipe reads in the singular ("1 line in 1 recipe uses", "goes back"), which the mockup does not list. HOW IT WAS BUILT: one Workflow (wf_87f64949-822 on claude-opus-5-5: 15 agents, 3,091,529 tokens), three builders apart in their own worktrees on 8123556, verifiers per lane (code, look against the mockup's frames, data on a copy of the deployed library), a closer and a second round for U1; the orchestrator merged the three patches (no conflict) and gated them. THE GATE'S OWN FINDINGS, each from a check a lane built apart could not make: (G1) U30, a decision's lines on SIBLING records — a meat cut's decision is stored as the record bought and each line takes its own trim record, so the brisket decision made on the corned-beef recipe put onion-braised-beef-brisket's line on a record that is not the decided one: no note, no Undo, and a withdrawal left it there under a fresh label. Found by a probe of 96 pick / confirm + apply + withdraw cases over the 16 ingredient keys with three or more lines on more than one record (the verifier round ran the two keys left, bone-in turkey thigh and chicken leg quarter, as 12 cases: none left behind). The gate's FIRST fix (recompute every recipe holding any engine line of the ingredient) was measured on the library and dropped: the onion withdrawal then recomputed two lines rule N1 had kept on their own record, moved nothing, and left peruvian-roast-chicken and cheesy-nachos stale. The FINAL fix is one definition of a follower — a line on the decided record OR on the sibling record the decision's moves land on (`_leftOnItsRecord`, the predicate the apply's reach already uses) — read by the field, the note, Undo and the withdrawal alike: the brisket line now has its note and Undo (3 lines in 3 recipes), the probe leaves no line of another recipe behind, and salt / onion / butter read as the lane measured them. (G2) U30, the app's wait — the client gave the withdrawal 20 s; unsalted butter takes 26.4 s at background priority (29.1 s in the verifier round) and onion 17.2 s (20.5 s and 23.9 s in the two verifier runs), so the app would have read "took too long" while the server finished: that one request now waits five minutes. (G3) S2, the outage — the lane left "a pass that fails" as a stated limit, yet that was the class S2 was ruled for (step 3: after a sweep USDA stopped answering, 99 stale labels kept their figure, 88 on a card): a label stamped `interrupted` now loses its figure in the same statement; the same outage re-run on the gated tree leaves 104 stale labels, none with a figure, and a healthy sweep restores every row and label. (G4) tests — the label's own layout clause (it survived every lane test) and the boot reset are pinned; nutrition_v91_test.dart P1, which the S2 lane's single-file runs never reached, is re-pinned (the full suite found it: its setUp recomputes a shared section alone, so the card rightly reads none). THE LANES TOGETHER (measured on the gated tree): a withdrawal or an apply that recomputes a library sub-recipe leaves the recipes reading it stale until their own compute — the v132 limit — and since S2 their cards show no kcal meanwhile (5 labels after the butter withdrawal). PROOF: the replay of the tree on the reference snapshot equals the v134 set in both orders (rows, records, sections, calls, notes, buckets, the line sums of 1,342 ids, the panel dump 38,611 lines md5 3ac7d35fd37d26af865ed8d912e0dcf6); the suites server +4,440 ~4, salt_shared +317, app +767; nine gate mutants, one per ruled slot, each killed by a value (one — "Undo" drawn on a withdrawal's receipt — survived first and got its test); the S2 property (no stale label with a figure; every fresh label's figure is its stored energy) over all 1,342 labels after every apply and withdrawal measured. ONE VERIFIER ROUND (wf_5149072b-02f: code, text, and data on the library's copy; claude-opus-5-5; 766,526 tokens), briefed to REFUTE the gate's changes: NO CODE DEFECT — the code verifier found no move a library line takes that the follower definition does not read back (field == receipt on salt 55 / 55, brisket 3 / 3, corn 5 / 5, thigh 9 / 9, whole chicken 25 / 25), no writer that freshens an interrupted label without a compute, and killed six mutants of its own by a value — one re-proving "a person's row is never a follower", whose lane proof had mutated a function G1 removed; the data verifier re-measured on its own copies the fixpoint (nothing moves, 0 requests), the outage (1,103 done, 95 failed; 104 stale, none with a figure; a sweep equals the base), the boot reset, the five decisions (receipts and fields equal the lane's and the gate's; only the picked row differs), the 96 cases line for line and the two keys the probe had left out. 2 MED and 6 LOW, all in the texts, closed by hand, no second round: the probe covered 16 of the 18 keys with lines on more than one record (said so; the other two measured by the round); and the reader class the S2 gap line gave as "none measured" WAS measured by the round in two synthesized states — tamales keeps 722.33 kcal on its card beside a section a withdrawal under an outage left interrupted, restaurant-style-herb-sauce-for-pan-seared-steaks 107.46 beside a section the boot reset interrupted (the line now says so; the interrupted label itself shows none). DEVIATIONS FROM THE MOCKUPS (docs/KNOWN-GAPS.md section 4): U1's sketch drew a detail line under each Recipe review title ("5 lines, nothing counted"); the page draws no such line for any category — the words are in the API's `detail` — OPEN WITH THE OWNER; U30: "Undo" is the outline button the mockup draws, the caption under the question is not dimmed, the Guided tab draws no strip. LIMITS (docs/KNOWN-GAPS.md, 24 lines marked "v136"; the v135 line S2 closed is deleted): "Stop using it" is one long request with no progress; after a Confirm every engine line already on that food counts as following (553 butter lines); a withdrawal interrupted by a server stop leaves the lines not yet recomputed on the decided food. NEXT: U19 / U20; then the real-recipe lines of docs/KNOWN-GAPS.md (the v132 line — re-read a sub-recipe's readers — first among them). The kit: `.claude/diag/2026-12-04/build/` (briefs, patches, reports) and `.claude/diag/2026-12-04/lanes/owner/` (the gate).
- **2026-12-04 — Logs tab: day rows and "the newest 300" (Run 095 U41 option A + U42 option A; the mockup `docs/mockups/logs-date-and-limit.html`, approved by the owner on 2026-12-04; app only — logs_repository.dart, logs_tab.dart, new logs_tab_days_test.dart; no server, salt_shared or docs/API.md change; NOT deployed).** WHAT A PERSON SEES: the Logs tab printed a clock time only, so a page that crossed midnight read as one day; now a thin row heads every page and every change of the viewer's LOCAL day — `TODAY · 2026-12-04`, `YESTERDAY · 2026-12-03`, else the date alone — in the table and in the phone list. And the tab asked for 300 records and said "300 records" as if that were the whole log; it now asks for 301 (inside the route's documented maximum of 1,000), shows 300, and when the extra one comes back says so: the pager reads `Showing 1–50 of the newest 300` and the line under it `The newest 300 records from the persisted log — older ones are in the download. …`; with no older record both read exactly as before. BUILT by one agent in its own worktree with two verifiers (code, and the look against the mockup's frames); merged and gated by the orchestrator with step 3 (the same suites; one case added by the gate to the 'yesterday' test — an evening clock, where "yesterday" taken from UTC fields drops the word in a zone west of UTC). Six lane mutants killed by values. LIMITS (docs/KNOWN-GAPS.md, four lines): a tab left open across midnight with Live off keeps the old TODAY until it redraws; an unfiltered view reads the last 512 KiB of each log file, so with very long records it can hold fewer than 301 and not say older ones exist; a day row wraps to two lines at 284 px and text scale 2.2; three broken versions of the day arithmetic die only outside UTC (CI's zone not checked).
- **2026-12-04 — Matcher v135: the third fix batch of the review of everything since v111 (Run 095/096) — four built lanes: the card's kcal (U15, U17) and the count pin (U10); a cup or jar label (U3); a decision does not strand a weighed line (U24, rule N1); a sweep goes on from the caches after an outage (U47) — and U2 measured, NOT built (matcherVersion STAYS 115: no stored row and no label moves; engine.dart, bulk_job.dart, salt_database.dart, nutrition_handlers.dart, the five save paths, the serving-basis route and the app's nutrition_label.dart; no migration, no new string, no FDC request, no salt_shared lib file, no contract golden moves; NOT deployed).** THE RULINGS: the owner's answers of 2026-12-04 — "No figure" (U15 + U17), "Unit only" (U3), "Not pinned" (U10); the orchestrator's under the standing matcher authorization of 2026-10-07 — U24's rule N1, U47, and U2 "measure first, build only with no new string" (it needs one: a line of docs/KNOWN-GAPS.md). The full account is docs/API.md "Matcher v135". WHAT A PERSON SEES. (1) A recipe card shows no kcal while its label is partial, and loses it at once when the recipe is edited (the editor, a rescan of a hand-edited file, an import), until the next compute; a save that reverts the edit brings it back. On the deployed library's copy the listing's cards with a figure go 1,191 → 1,061 and `calories:<400` 478 → 415 hits. (2) Setting the serving count back to the recipe's own number unpins it: the count follows the recipe again. (3) A per-cup or per-jar label reads "1 cup" / "1 jar" with no grams (19 labels; the grams were the raw ingredient weights and read as a wrong density). (4) Picking a food that cannot weigh some lines of an ingredient (frozen corn by the cup, for "8 ears corn") no longer writes it onto those lines: the "apply to" offer and its receipt count only the lines it can weigh (12 / 12 → 5 / 5 on the corn example), the others keep their food and grams, and five recipes that went `complete` → `partial` stay complete; a later compute, an amount edit and an un-skip agree. (5) When USDA stops answering during "compute all", the job no longer ends at the first recipe: it finishes every recipe it can from what is already cached (1,103 of 1,198 on the measured outage), leaves the rest for the next sweep with nothing marked wrong on them, and ends `failed` with one log line saying where it stopped. HOW IT WAS BUILT: a Workflow of four builders, each apart in its own worktree on 0bb167f with its own verifier (U24 took a closer and a second verifier round); the orchestrator merged the four patches by hand and gated them. THE GATE'S OWN FINDINGS — three lib changes, all in U24, each from a check the lanes could not make: (a) U24 × U47: the lane wrote a waiting decision whenever the line's own match could not be read, an outage included, so under a stopped sweep such a line took the food with no grams and its recipe read fresh — a later sweep skipped it; now the decision is dropped and the line takes the engine's failure path (pinned for both failure scopes). (b) and (c) a coat's share: the lane left breading / frying-oil shares out of the rule, unjudged; measured on the library's copy, picking "Oranges, raw, navels" for orange zest and applying it wrote the almond-crusted chicken's zest (1.28 g of its crust) with no grams and turned a complete label partial, and an un-skip did the same, where the compute itself kept the row — both clauses deleted, pinned on that recipe. The second and third came out of a surviving mutant: three of the gate's twelve first survived; one had no pin (added), one WAS the defect, one was pinned by a test file the run had left out. PROOF: suites server +4,420 ~4, salt_shared +317, app +736; the replay on SNAPW2, both orders, equals the v134 reference set in every table, the line sums and the panel dump (md5 3ac7d35f…); thirteen owner mutants killed by values; ONE verifier round of three roles (wf_cbcd494f-d45: code, text, data on the library's copy; claude-opus-5-5; 782,835 tokens): no code defect — the refutation of the gate's three changes failed, the coat-share rule holds over 2,976 (ingredient, record) pairs (one row differs between the trees: the zest's), an outage sweep followed by a healthy one equals the healthy one alone; four MED and eight LOW, every one a figure or a sentence of the docs, corrected in place (the onion example re-measured on the gated tree: 252 / 260). NOT BUILT, STATED: U2 (ragu-alla-bolognese's per-cup label counts its pound of pasta; every fix needs a new sentence — the owner's, mockup first); a card keeps its kcal when a COMPUTE rather than a save leaves the label stale (the next lane, S2); the app does not say how many lines an apply kept on their own food (a new string). docs/KNOWN-GAPS.md: +15 lines for the batch, +4 for the Logs tab. The approved mockup docs/mockups/per-loaf-label.html is the record of 2026-11-21 and still draws "1 cup (283g)". NEXT: the three approved builds — U1 (a label that counted nothing), U30 (stop using a decided food; Undo on the apply receipt) and S2 — then U19 / U20.
- **2026-12-04 — DEPLOYED: Matcher v134 and the first fix batch of the Run 095/096 review (the live build 23f03dd → 487d706, three commits: 4e17cff docs only, 2aa180c and 487d706; matcherVersion 114 → 115; no migration, `user_version` 24 stays; no code changes in this entry).** THE OWNER's go of 2026-12-04 ("Deploy now"), for this deploy only, after CI was green on 487d706: rehearse on a copy, back up the live database, one restart, one re-compute of every label. THE REHEARSAL (`rehearse134.sh`), on a `.backup` copy of the live database with its key row and its session deleted first (key rows 1 → 0, sessions 1 → 0, API tokens 0): the copy's foods dump and search dump equal SNAPW2's (md5 93e1034f651704c66a1623780ad4c794 and debd9f258d13f8ce2b43c92bb9f8d9dd); a replay of the tip on it — rows, recs, sections, calls and notes each equal to the v134 set and equal in both orders, calls 0, the buckets equal, the line sums of both orders equal to `v134_sums.tsv` (1,342 ids), the panel dump 38,611 lines, md5 3ac7d35fd37d26af865ed8d912e0dcf6, the digest 768357.78 | 1881992.0 | 1342, the gate's own. THE DEPLOY (the v133 kit `deploy133/`; the server stopped 07:54:28 and started 07:56:07 CST): (1) the backup `apps/server/.data/backups/salt-pre-v134-20261204T075434.db` (63,582,208 B; integrity ok; no `recipe_nutrition` and no `ingredient_matches` row differing from the live file's); (2) the web build staged by the kit's `build_and_stage.sh` (its marker: head 487d706, built 13:55:50Z) and the server then built by `dart_frog build`; (3) the stale sweep, job 82: 1,198 recipes and 144 sections stale before it (the version stales every row), 1,198 done, 0 failed, 13:56:19Z to 13:56:37Z; stale 0 and missing 0 after it, recipes and sections; (4) compared with the reference (`compare_live.py --ref v134`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the live digest 768357.78 | 1881992.0 | 1342, the rehearsal's; the line sums equal to `v134_sums.tsv` on 1,342 ids; the panel dump 38,611 lines, md5 3ac7d35fd37d26af865ed8d912e0dcf6, `v134_panel.tsv`'s; the buckets equal to `v134_bucket.out`; `user_version` 24, the stored matcher version 115, integrity ok; the cache as before (foods 1,150, searches 1,919, the foods dump md5 unchanged — no FDC request); decisions 0; match rows auto 13,674, confirmed 869, overridden 5, unmatched 19; (5) `bundle_check.sh` ALL OK (32 checks), before the look and after it; `search_probe.sh` OK (four queries, each 200); no error line in the server log. THE LOOK in the live app through a throwaway admin session (its row and its cookie script removed after; sessions 1 as before): hearty-tuscan-bean-stew 472 kcal a serving, 16/16 matched, "Trans Fat not known"; 30-minute-tarte-tatin Total Fat 34.7 g, 44 % (45 % before v134's U6); grilled-steak-tips draws "Trans Fat not known" and "Vitamin D not known" (U4; neither line was drawn before). STILL OPEN: `HEAD /` answers 405 (`GET /` 200). NOTHING is undeployed after it. The kit and its outputs: `.claude/diag/2026-12-04/deploy/` (plan.md, rehearse134.sh, rehearse.out, live_backup.out, stage.log, sweep.log, live_compare.out, bundle_check.out, search_probe.out).
- **2026-12-04 — Matcher v134: the second fix batch of the review of everything since v111 (Run 095/096) — fifteen measured rules and two statements in the docs only (U23, U9), in three groups: a person's act, weights and the matcher, the label (matcherVersion 114 → 115; engine.dart, grams.dart, matcher.dart, nutrition_handlers.dart and salt_database.dart; no migration, no new string, no FDC request, no app or salt_shared lib file; ten shared contract goldens move; NOT deployed).** THE SPEC: the review's union table `runlog_095.md` (U1–U56) and the three measure files of step 1 (`fix/measure_m1.md`, `measure_m2.md`, `measure_m3.md` — 23 candidate patches, each measured on a copy of the deployed library) under `.claude/diag/2026-12-03/review095/`. RULED BY THE ORCHESTRATOR under the owner's standing matcher authorization of 2026-10-07 (no owner ruling is reversed): sixteen of the 23 candidates (one of them, U23's, docs only) compose into one patch with the version bump; of the seven others two are the alternatives not chosen (U21's and U32's first forms), U9's is replaced by a sentence in the docs, and four are a line of docs/KNOWN-GAPS.md (U27) or a question put to the owner (U10, U15, U47). U6 was ruled from a model of its rounding over the stored totals, its sweep run by the batch afterwards. THE BATCH (wf_634fd3a3-f09 on claude-opus-5-5: 8 agents, 1,776,364 tokens — per group a fixer, a verifier, and a closer with a second verifier on a FAIL): group P FAILED its second round on one MED (a cap test of nutrition_v83_test.dart left red by U26) and two LOW; W and L PASSED (5 and 3 LOW). WHAT A PERSON SEES — P: (U21) a pick of another food on a "Salt and pepper" line no longer stores the step's teaspoon of salt as that food, and no longer spreads to the salt rows of other recipes (a black-pepper pick on italian-style-turkey-meatballs|6 stored 6.01 g of pepper and, applied to all, moved the salt rows of 55 other recipes: the measure step); (U22) a coating line a person skipped, picked or typed grams on still holds the mixture parts dredged with it (maple-glazed-pork-tenderloin|6); (U26) the apply offer no longer counts rows the apply would rewrite unchanged (whole chicken: 3 / 3 → 0 / 0 on the fixtures); (U28) grams typed on a skipped row count (classic-macaroni-and-cheese|2); (U23) a pick of a move's target record re-points its whole key — STATED, not changed. W: (U33) a bread slice on a record that lists its slices by size takes the regular one, or the thick one where the line says thick; (U34) a drained jar or can that prints its drained volume weighs that volume; (U35) a weight printed for the alternative after "or" is not the primary's; (U38) "(1½ cups/5 ounces)" reads 5 ounces; (U37) country-style bread ranks as crusty bread; (U31) a line wrapped on "⅜-inch dice" continues the line above; (U32) a basis names the step number the recipe prints. L: (U4) a label line with a base and no publishing record is drawn ("not known", or "0.0g" where nothing is unread: 17 and 2 of the library's 19 such entries) and not left out; (U5) a plant record that publishes no cholesterol counts as 0 mg; (U6) the % Daily Value is rounded once (30-minute-tarte-tatin's fat 44.46 % printed 45 %); (U7) a serving-basis change on a sub-recipe no longer turns its parents stale; (U9) docs only. THE OWNER GATE (`.claude/diag/2026-12-04/v134/owner/`). The three group patches merged on the one lib patch; the full suites then listed three stale pins the groups had not carried (the nachos of nutrition_v41_test.dart, U35; the pakoras' frying oil of nutrition_v66_test.dart, U38; the cap test of nutrition_v83_test.dart, U26) — each re-pinned BY HAND to its measured value; one test added by hand for a LOW of group P's second verifier (a Confirm of the coat, then typed grams — P's fourteenth) and two expects for one of group L's (the PUT back moves no `computed_at`). NO lib statement was changed by the gate. THE REPLAY, both orders identical, calls 0: the base 2aa180c equals the v131 reference set on every check; this tree differs from it on 17 of 14,567 rows (the clock column `child_stamp` and the version's hash inside `derived_seq` aside) — 11 stored rows (U33 1, U34 3, U35 2, U38 3, U37 1, U31 1) and U32's six basis texts — with no bucket, note, status or count moved; kcal a serving moves on 8 labels (roast-chicken-with-warm-bread-salad 981.42 → 968.38, hungarian-beef-stew 666.92 → 660.25, the campanelle 895.23 → 825.49, hearty-tuscan-bean-stew 421.10 → 471.83, the nachos 1,051.21 → 1,040.90 and their salsa 89.17 → 47.94, the enchiladas 877.16 → 872.23, the pakoras 225.00 → 211.39); `line_sums` moves on 76 labels (cholesterol alone on 68) and every stored % Daily Value is whole. NINETEEN MUTANTS of the gate's own (`mut_v134.py`: snapshot restore, a unique anchor, run only when applied), at least one per rule: 17 die by a value; 2 survive and went to the code verifier to refute — the reach guard with `!asPicked &&` added STANDS as equivalent on the library (`asPicked` is true only when the picked record is one the line's own moves move away from — `_carriedIdOf`: the lean-and-fat sibling, fresh over cured, the trim depth — and on the 349 stored rows of the two-food seasoning keys no pick of any cached record makes one: the verifier's 402,989 picks; the gate replaced it by a mutant that leaves the apply path unguarded, which dies), and `_leftOnItsRecord` without its "weighed by its printed weight" term is told apart by no stored row but IS one person's act away (a pick of shelled mussels on paella|14, an edit that lays the line again, then a Confirm of the in-shell record on cioppino: the tree offers and moves the line, 1 / 1; the mutant leaves it out) — the app is right there, a test-gap line of docs/KNOWN-GAPS.md. THE PERSON PROBE (the v133 gate's own probe on the shipped API alone, the base in a worktree against this tree, calls 0): the matches GET differs on the replay's 17 items and no other; of 4,319 pick sequences on the 857 stored rows whose line has no amount the picked item differs on 217 — the olive-oil pick on the 186 step-weighed salt rows, which stored the salt's print as oil and stores no grams now, and U32's step numbers on 31 sequences — and on no other; a pick of 746775 on each of the 1,485 salt rows with an amount moves no item. THE GATE'S ONE VERIFIER ROUND (wf_abc08ba3-dc2 on claude-opus-5-5: a code verifier in its own worktree and two text verifiers, 793,797 tokens; reports under the gate directory's `hv1/`): NO lib statement and no stored value is questioned. The code verifier re-ran each of the five hand edits and reverted its named rule (the old value came back as the test's Actual each time), showed the re-pinned cap test still kills a broken memo, tabled a value proof for each of the fifteen rules (six by mutants of its own, all dead), and found TWO LOW in test text (a stale comment in nutrition_v83_test.dart, stale figures in a test name of nutrition_v66_test.dart) and one throw where a value was meant (the gate's handler mutant died on a null check: the expect now reads `?.fdcId` and the mutant dies on 746775 against null). The two text verifiers re-derived the replay, the probe, the mutant and the batch figures from the raw files (all hold) and found FOUR MED and FOURTEEN LOW in the texts: the count of rules (seventeen items listed as sixteen), U6's measure (a model, not a candidate patch), which moves set `asPicked` (above), the herb-key line of docs/KNOWN-GAPS.md (thyme, basil and parsley are two keys on ONE record), and wording — whose fingerprint reads what (U7), what "no drained share" covers (U34), a decision by any verb (U26), two attributions, five lines of docs/KNOWN-GAPS.md short of an example or of a named effect. EACH CLOSED BY HAND in the tests, two lib comments and the texts — every corrected figure first re-read by the gate in the code or the replayed library; no second round (the owner's ruling of 2026-12-03). RULED IN THE GATE: on a "Salt and pepper" line a pick of the pepper, then a skip and an un-skip, returns the line to the automatic salt match (the order stays; stated in docs/API.md, pinned in nutrition_v131_test.dart's model, a line of docs/KNOWN-GAPS.md). TOLD TO THE OWNER with this batch: (1) the deploy is one bulk sweep of all 1,342 stored ids (the version stales every row; no FDC request) and waits for the owner's go; (2) API clients lose the tenth of `dv_percent`; (3) a non-salt pick on a one-food salt line ("Kosher salt" picked to olive oil) now stores no grams — the print was never that food's; (4) NOT BUILT, each a question for the owner: U1 (a `complete` label with nothing counted), U2, U3, U10, U15 and U17 (a partial recipe's kcal on tiles and in `calories:`), U24, U30 (withdraw a decision), U41 and U42, U47; U19 and U20 (a line-scoped live search) are a later batch. docs/KNOWN-GAPS.md gains 18 lines (12 real-recipe, 2 wording, 4 test-gap). Suites at the gated tree: server +4,392 ~4 (the base's +4,348 ~4 plus the 44 tests of the three new files), salt_shared +317, app +726 — run whole after the last change to a lib or test file; analyzers clean (server, salt_shared); `dart format` changes none of the 55 changed or new Dart files; the 50 changed or new server test files load without the corpus (+200 ~1,082). Docs: docs/API.md "Matcher v134" and the dated notes at the rules it changes (the nutrition GET, the match PUT, the serving-basis PUT, the v131, v132 and v133 blocks); docs/KNOWN-GAPS.md.

- **2026-12-04 — The review of everything since v111 (Run 095/096) and its first fix batch: fourteen server and app fixes (no matcher rule, no stored nutrition value, no new string, no colour; no migration; one API contract value moves — the matches GET's `others`; NOT deployed).** THE REVIEW (the owner's go of 2026-12-03: one evidence-gated review of `5beedc4..4e17cff`, 31 commits, aimed at real use): ten lenses, each one real-use surface with a ground file written and driven beforehand, run twice on identical inputs (Sonnet 5.5, then Opus 5.5); 72 surviving findings (41 and 31), re-run by the orchestrator (69 commands and probes of its own; none false; S31, S32 and S41, whose commands were prose, were not re-run) and merged into 56 mechanisms U1–U56 — the table, with the real recipe and the measured figures of each, is `runlog_095.md` under `.claude/diag/2026-12-03/review095/`. THE FIX PROGRAM, STEP 1 (wf_17ad0a8f-f88 on claude-opus-5-5, 2,122,942 tokens: two fixers, each with a verifier, a closer and a second verifier; three measure agents for the matcher and label items). BUILT, SERVER AND SHARED — each with a test that fails on 4e17cff and a broken copy of the rule that its test catches by a value: (U51) the match PUT refuses an `fdc_id` that is not a whole number in 1…2147483647 (`1e400` was a 500, `170931.9` was stored as 170931); (U53) it refuses a `confirmed` or `skipped` that is not a JSON boolean (`"true"` answered 200 with nothing done); (U11) the serving-basis PUT refuses a fraction (`1.9` was stored as 1, a per-batch label); (U55) a rescan that cannot rewrite a hand-edited file in canonical form counts it in `export_failed`, logs one WARNING and goes on (it threw out of the scan and the report was never stored); (U54) a title whose letters are all of a script the slug does not fold ("Борщ", "麻婆豆腐") is created under the slug `recipe` (it was a 422 "Title must contain at least one letter or digit."); (U16) every `calories:` operator compares the whole number a tile prints (`calories:=14` missed a recipe stored at 14.01; on the deployed library the stored figure of no recipe lies where `<400` or `>=300` would now answer differently — the verifier's counts, 478 and 907 on both trees); (U25) the apply offer counts RECIPES as the receipt does ("in 52 recipes", then "Applied to 50": a section's lines now count under its recipe); (U48) the recover command no longer migrates a database older than its own build — it prints one line and exits 1 (run from a newer checkout it moved the file to a schema the running build refuses at its next start); (U13) a colon after Serves or Makes reads as the space does ("Serves: 4" read no count; the fixer's dump of what the 1,198 corpus recipes parse to is byte-identical before and after). BUILT, APP: (U8) the label's % Daily Value cell grows with the text scale, so a figure stays on one line (in the fixed 44 px cell, on the 20 real label bodies of the tests, every three-digit figure broke from text scale 1.5 and every two-digit one at 2 — the verifier's count; at text scale 1 and under its frames are unchanged); in the Logs tab (U44) an older answer that lands after a newer one is dropped, (U46) a Live poll waits for the load in flight and a search of only spaces is no search, (U45) no pager or record count is drawn under the error box, (U43) Refresh, turning Live on and Download search the text the box shows, as Enter does. NOT BUILT: (U52) a `Host` or `X-Forwarded-Host` of `a:b` or `[::1` is still a bare 500 — shelf_io builds the request before any handler of ours runs, and owning the listen loop was ruled left on 2026-11-16; the two shapes are added to that documented row of docs/API.md. THE OWNER GATE (`.claude/diag/2026-12-03/review095/fix/gate/`): every lib hunk read; BY HAND, tests and texts only — a test row for each side of a rule the second verifier found unpinned (a fraction under one half on both PUTs, a non-whole bound on each `calories:` operator, a colon with no space, a digit of another script), one doc sentence in logs_tab.dart, and in docs/API.md the U52 shapes and the meaning of `others`; 13 broken copies of the changed rules run by the gate (`mut.py`, restored by snapshot), each caught by a value. Suites at the gated tree, each run whole with the corpus after the last change to a file a test reads: server +4,348 ~4 (the base's +4,342 ~4 plus the 6 new tests), salt_shared +317 (+316 plus 1), app +726 (+720 plus 6). Analyzers clean on the three packages; `dart format` changes none of the batch's 18 Dart files; every new or changed test file loads without the corpus. `docs/KNOWN-GAPS.md` gains 10 lines (two real-recipe, three wordings, three test gaps, two app layout). NEXT: Matcher v134 — the sixteen measured candidates the measure agents returned for the matcher and label items, ruled by the orchestrator under the standing matcher authorization; then the questions that are the owner's (U1, U2, U3, U10, U15 with U17, U24, U30, U41 with U42, U47).
- **2026-12-03 — DEPLOYED: the one deploy of Matcher v112 … v133 and the app-only commits since v111 (the live build 0830783 → 23f03dd, 29 commits; matcherVersion 97 → 114; migrations 023 and 024; no code changes in this entry).** THE OWNER's go of 2026-12-03 ("Go, after the Logs commit"): one deploy with everything — back up, rehearse on a copy and compare with the expected results, continue to the live database if the rehearsal matches, and report. THE REHEARSAL (`rehearse.sh`), on a `.backup` copy of the live database with its key row and its API token deleted first: the seed, the merge and a replay of the tip — rows, recs, sections, calls and notes each equal to the v131 set and equal in both orders, calls 0, the buckets equal, the line sums of both orders equal to `v132_sums.tsv` (1,342 ids), the panel dump 38,611 lines, md5 07697b91fee29d3574c9eb6a2503f6a3; the live file's md5 the same before and after. THE DEPLOY (`deploy_live.sh` and the v111 kit, copied to `deploy133/`; 15:43 to 15:47 CST, the server stopped until its start): (1) the backup `apps/server/.data/backups/salt-pre-v133-20261203T154321.db` (59,711,488 B; integrity ok; eleven tables' dumps equal to the live file's — read through `?immutable=1`, because the script's own `?mode=ro` check cannot open a WAL-mode backup that has no `-shm` beside it); (2) seed L55 from snapshot 33 (`INSERT OR IGNORE`): foods 1,142 → 1,150, searches 1,915 → 1,919, index rows 34,242 → 34,316, the three cache dumps equal to snapshot 33's; (3) the merge `--numbers 269.3,606,605` — the dry run, the merge and the merge again, each report equal to the rehearsal's; the foods dump md5 93e1034f651704c66a1623780ad4c794, SNAPW2's; (4) the web build staged by the kit's `build_and_stage.sh` (its marker: head 23f03dd, staged 21:46:16Z) and the server then built by `dart_frog build`; (5) the boot: `user_version` 22 → 24; the library scan read 1,198 files and changed none; the item-key backfill keyed 172 match rows; the server's own scheduled backup written; (6) the stale sweep, job 81: 1,198 done, 0 failed; stale 0 and missing 0 after it, recipes and sections; (7) compared with the reference (`compare_live.py --ref v131`): 1,198 recipes, 144 sections and 14,567 ingredient rows, 0 differing; the live buckets equal to `v131_bucket.out` and to the rehearsal replay's; the digest 768466.58 | 1882693.4 | 1342 on the live database and on that replay; the line sums equal to `v132_sums.tsv` on 1,342 ids, NULL on none; the panel dump 38,611 lines, md5 07697b91fee29d3574c9eb6a2503f6a3, v131's; status, serving basis, basis set, stamp and total grams differing from that replay on 0 ids; (8) the bundle check ALL OK (34 checks, among them the strings 'All levels' and 'too many ingredients list no amount of this nutrient' in the served bundle) and the search probe OK; CI 47209264510 on 23f03dd green (Analyze & test, Docker build). The cache's three counts are the same before and after the sweep (no fetch was cached), and from the boot to the end of the look the server's log holds no record above INFO but the audit line of the gate's own read of the log. LOOKED AT in a browser on the live server, through a throwaway admin session that was deleted afterwards: best-beef-stew's label equals the approved page's (`docs/mockups/label-line-marks.html`) figure for figure, with the sentence under it; our-favorite-chili reads Trans Fat "≥0.9g" and Sodium "928mg" "40%" with the "≥" footnote; pan-seared-brined-salmon reads Trans Fat "not known" with its footnote; in an 820 px window the Logs tab draws the list. A MISSTEP, corrected before the server started: the gate's first build step copied the web build with a plain `cp -r` and left the v111 marker file in place; the build was staged again with the kit's script, and the bundle check ran on that. OPEN, as before the deploy: `HEAD /` answers 405. NOT RUN: the dual-fleet review of v111's fixes to the tip — held for the owner's all clear. Records: `.claude/diag/2026-12-03/deploy/` (the plan, the scripts and each step's output; the replay database of the rehearsal kept as `rg/rp_main.db`).
- **2026-12-03 — Logs tab: a narrow layout (app only — no server, matcher, stored value or colour changes; no migration; NOT deployed).** Closes 3e18d04's "NOT BUILT: a narrow layout for the Logs tab". THE OWNER approved the page `docs/mockups/logs-narrow.html` on 2026-11-30 with "A on all four": (1A) in the list the request id sits under the message; (2A) where the level switch does not fit, a level dropdown ("All levels", Debug, Info, Warn, Error) takes its place; (3A) the records are a LIST above text scale 1.3 and in a tab narrower than 560 px × the text scale, and today's table otherwise; (4A) the wide table's REQUEST cell stays as it is. A SEPARATE SESSION built it in `apps/app/lib/features/settings/logs_tab.dart`: `_tableFits` (the 3A rule, one `LayoutBuilder` on the tab's own width), `_record` (a list row: clock, level pill and logger on one line, the message, then `REQUEST` and the id when there is one), the toolbar in two groups under the one-row width (level and logger, then search, Live and refresh), `_levelSelect` beside the switch (both write the level through `_setLevel`), the controls as tall as the Forui field at the text scale (`_controlHeight`), and the pager as a `Wrap`. At text scale 1 in a tab of 720 px or more nothing moves. TESTS: `apps/app/test/logs_tab_narrow_test.dart` (new, 6 tests) and `apps/app/test/logs_tab_text_scale_test.dart` re-pinned for 3A (which frame draws the table is written out; "no error from the table" is now "no error anywhere in the tab"). THE GATE, LIGHT by the owner's choice of 2026-12-03 ("Light check, then commit"; results under `.claude/diag/2026-12-03/logs-narrow-gate/`): the whole lib diff read; the app suite on 799c69e with the change, +720 (the base's +714 plus the 6); analyzer clean; `dart format` changes none of the three Dart files; ONE check round (wf_42a2b56f-232: a hunter and a reader on claude-opus-5-5; 399,103 tokens) — the reader PASSED with nothing at LOW or above; the hunter's real-font frames (144 fresh mounts over 24 tab widths and 6 text scales, and its filter, search, Live, pager, resize and error walks) raised no error and drew nothing outside the tab, and it reported ONE LOW: on a phone the search box's placeholder is cut shorter than before ("Search message or re…" in a 314 px tab). MEASURED by the gate against the approved page in a browser: the page cuts it the same way — its first phone frame gives the text 159 of the 198 px it needs, where the hunter's probe read 160.6 of 197.8 px on the build — so this is the approved design, not changed. THE BUILT APP was then compared with the page in a browser over an empty scratch data dir, at a 390 px and a 1,100 px window and text scales 1 and 1.5: each frame as the page draws it, and the level dropdown picked Warn and showed the one WARN record. NO SECOND ROUND, by the owner's rulings of 2026-12-03: what the round noted about the tests, and a limit seen on the way that is the base's (the window crossing 720 px starts a settings tab again), are one line each in `docs/KNOWN-GAPS.md`, new with this commit.
- **2026-11-30 — Matcher v133 (batch PG1 — a person's pick on a line with no amount keeps the weight the recipe prints for it, and a kosher-salt volume weighs by its own density before a record's portion; NO matcherVersion bump, 114 stays; no stored row, rec, section, note, call, bucket, panel value or line sum moves on the replay snapshot — person paths only; engine.dart and grams.dart; no migration, no handler, no app or salt_shared file, no new string, no FDC request; NOT deployed: one deploy at the very end).** FOUND while gating v131 and v132: on a line with no amount whose steps print one, a person's PICK of a food stored no grams and left the recipe `partial`, while a Confirm, an un-skip and an apply-to-all stored the printed weight — italian-style-turkey-meatballs|6 "Salt and pepper", whose step 2 prints 1 teaspoon of salt: a pick of its own record 173468 now stores 6.0133 g `density` (sodium a serving 825.26 → 1,407.92 mg, the label before any decision); and a pick of 746775 "Salt, table, iodized" weighed a kosher-salt volume by that record's 6.1 g teaspoon — roasted-bone-in-chicken-breasts|1 "1½ teaspoons kosher salt" 9.15 g, now 4.49998 g `density`. RULED BY THE ORCHESTRATOR under the owner's standing matcher authorization of 2026-10-07 (.claude/diag/2026-11-29/pg1/orchestrator_rulings.md, R1–R7 and RB1–RB9; no owner ruling is reversed and no string is new): R1 a pick on a line with no amount keeps the weight the engine itself measures for the line on the picked record — a step's printed amount, the host bird's giblets (R2) — when it is above 0 g and the line is not the 0 g seasoning rule row's; R3 the seasoning rule rows and R4 the amount-less 0 g `unmeasured` rows stay no grams on a pick; R6 a kosher, flake or coarse sea salt volume weighs by its salt density before a record's unit portion, nothing wider; R7 a weight nobody prints stays no grams; R5 no version bump, because the batch ships before the single deploy. THE RULE: engine.dart `_byHoldKind`'s null arm asks the new `_recipeWeighs` (`(outcome.grams ?? 0) > 0` and `!isSeasoningToTaste(item) || measuredStepSalt(recipe, eaten, item)`); grams.dart `_resolveGrams` step 2's record-portion gate gains `&& !kosher && entry?.$1 != 'kosher salt'`. THE WAY HERE: the prep (.claude/diag/2026-11-29/pg1/: a census of what each verb of a person stores, three designs, their measurement, a proposal and a critic who built and measured the merged patch whole — 2 MED and 4 LOW, each repaired) and THE BATCH (wf_32798461-3e8: a fixer, two verifier rounds and one closer on claude-opus-5-5; 1,074,186 tokens): the fixer applied the measured patch as written, re-pinned the 42 tests it moves (40 of nutrition_v131_test.dart, one each of v121's and v132's), wrote nutrition_v133_test.dart and killed eleven mutants by a value, two more shown equivalent each by its own run; verifier round 1 FAIL on one LOW (a comment's step amounts), closed; round 2 PASS with zero defects. The census, the class table, the person sweeps and the deploy note's measurements are in docs/API.md "Matcher v133". THE OWNER GATE (.claude/diag/2026-11-29/pg1/owner/). Re-based on 3e18d04, an app-only commit (its server tree is a63439c's): the returned tree's diff cmp-identical to verifier round 2's saved patch, the lib diff to the measured patch. HAND EDITS, tests and docs only — no lib statement: pin 7 reads the apply's reach exactly (one recipe, one line, none failed); pin 5 gains two rule rows, and pins 1c and 3b are new (below); three comments (nutrition_v131_test.dart's `_decided`, pin 2's, the test header's); in the docs the figures and sentences the gate and its verifiers corrected, three shapes STATED, and this account. The two replays re-run on the gate's own databases and a worktree of the base: each both orders identical, calls 0, equal to the v131 set in rows, recs, sections, calls, notes and buckets, its panel dump 38,611 lines, md5 07697b91fee29d3574c9eb6a2503f6a3, its line sums of both orders equal to v132_sums.tsv. A PROBE OF THE GATE'S OWN on the shipped API alone (owner_pg1.dart; each tree on a copy of its own replayed database, calls 0): the whole-library matches GET, 14,567 items, byte-equal base against tip; the whole-library nutrition GET, 1,340 bodies, equal but for `computed_at`; and on each of the 857 stored rows whose line has no amount — 437 on a food, 420 on none — a pick of its own record, of 173468, of 746775 and of 748608, the own pick then a Confirm, a Confirm then the own pick, and the own pick then a match pass (on the 420: the three records): 4,319 sequences a tree, the same 31 refused on both (422); 1,158 cells differ, the 193 rows' six sequences that end in no Confirm, and none outside the 193. A MODEL OF THE GATE'S OWN written from the ruling's words and the stored rows (model_pg1.py): the rows the recipe weighs — on a food, no amount, an unheld stored weight above 0 g by `density`, `portion` or `weight` — are 193 (186, 6 and the giblets row) in 188 recipes; on each of them the tip's own-record pick stores the row's stored grams and source where the base stored none; the pick, the pick then a Confirm, a Confirm then the pick and the pick then a match pass agree in record, grams, source and basis (on the base: on none of the 193); the label after the pick is the label before any decision (170 ids `partial` after it on the base, `complete` on the tip); and the tip's pick of another record stores what the BASE's pick then Confirm stores — on 193 of 193 for 173468 and for 748608, on 170 of 193 for 746775, the 23 others each a kosher-salt line weighed by the kosher density where the base read the record's teaspoon (×2.033). The one amount-less plan row (spaghetti-and-meatballs|10, 10.02 g `discarded`) stores no grams on a pick on both trees (U1). A pick of 746775 on each of the 1,485 stored rows on a food whose line has an amount and whose text contains "salt" (904 hold the word; the others are "unsalted", "salted" and saltines): the picked row differs on 67, each naming a kosher, flake or coarse salt — 59 at ×2.033 and 4 at ×1.719 `portion` → `density`, 4 mixed lines `density` → `density` (×1.188, ×1.258) — and none of those lines reads the record's portion on the tip. NINE MUTANTS run by the gate, each diff read before its result — six of its own and three of its code verifier's. Four die by a value at once (`_recipeWeighs`' two operands joined by `&&`; only a `density` weight kept; the grams test at 0.4 g; the record's portion skipped for every salt key). FOUR SURVIVED the tests as they then stood, and real rows tell each apart: `measuredStepSalt` asked of 'salt' (under it a pick stores the pepper's print on two "Ground black pepper" rule rows, 6 cells of the probe — pin 5 gained stuffed-pork-chops|14 and farfalle-with-tomatoes-olives-and-feta|6); the grams test at 0.3 g and, the verifier's, at 0.034 g (no cell of the probe, whose picks weigh no kept line under 0.374998 g, but a pick of a lighter record — pin 1c, quick-cooked-tough-greens|4 on 168570 "Peppers, hot chile, sun-dried", 0.192708 g, and on 169373 "Peppers, sweet, red, freeze-dried", 0.033333 g); and, the verifier's, `derivedFor` passing the host's recipe (tortilla-soup|8 and tamales#Red Chile Chicken Filling|7 lose their weight under each of the six sequences, 12 cells of the probe — pin 3b). Each survivor was first reproduced by the gate; those eight now die by a value. The ninth, the verifier's grams test at 0.03 g, survives and is EQUIVALENT on every cached record: of the 229,516 weighings above 0 g that the 1,150 cached records give the 857 rows (the verifier's scan, re-run by the gate), the lightest is that 0.033333 g. THE GATE'S VERIFIERS (claude-opus-5-5; their reports under the gate directory's `hv1/` to `hv4/`): round 1 (wf_b206dcef-750: a code verifier, a hunter and a text verifier; 946,982 tokens) — the hunter found no throw, no new string and no deploy-window residue after a match pass (a decision the base stored equals the tip's once its recipe is re-matched), and TWO LOW, each a shape only a synthesized recipe reaches (STATED in docs/API.md with a third it noted); the code verifier found THREE MED (the gate's grams test at 0.3 g was not equivalent; its own mutant of `derivedFor`'s recipe survived; this account misdescribed one probe's rows); the text verifier ONE MED ("sodium a serving on 191 salt rows": 186 salt rows and five others) and SIX LOW, one of them in the gate's notes. Round 2 (wf_f582386d-d5f: a code and a text verifier on the delta; 445,330 tokens) — ONE MED (pin 1c left the grams test open under 0.192708 g) and FOUR LOW, wording. Round 3 (wf_b16ad828-9d8: a code and a text verifier on the delta and on this passage; 420,115 tokens) — TWO MED and ONE LOW, wording only: which portion weighs pin 1c's pick of 169373 (the median of its two; a comment and a docs sentence), and two clauses of this passage. EACH CLOSED BY HAND in the tests and the texts — no lib statement moved; each surviving mutant the gate ran was first reproduced by it (h3 and h4 in `mut/run1/`, v1 in `mut/run3_before/`, the verifier's T3 and T4 as v2 and v3 in `mut/run4_before/`), every corrected figure first re-measured by it (`figures_r2.out`, `figures_r3.out`, `hunt_rerun/`). Round 4 (wf_e5d5dff8-914: one text verifier on that delta; 146,929 tokens): PASS — nothing at LOW or above. TOLD TO THE OWNER with this batch: (1) NOT BUILT — a pick still reads no coat or frying-oil plan (U1) and an own-record pick still re-resolves a two-record rule to one record (U2): the order-dependences that remain; and three synthesized shapes no corpus row has are STATED in docs/API.md — a plan line, a line held `in_shell` and a non-seasoning rule row, each printing its amount in a step, now keep that print on a pick (on the plan line where a Confirm counts the plan's share); (2) a pick of a WRONG food on one of the 193 lines now counts that food at the line's printed amount, as the base's pick then Confirm did — 173468 on classic-gazpacho|10's olive oil stores 48 g of salt (sodium a serving 376.44 → 2,701.92 mg) where the base stored no grams; the card shows the record and the basis; (3) the deploy note — a decision stored before this change is re-derived at its recipe's next match pass, not by a recompute of the totals alone; the live build is v111, so the deploy's sweep re-matches every id. Suites at the gated tree (run whole after the last change to a lib or test file): server +4,342 ~4 (the base's +4,323 ~4 plus the 19 tests of nutrition_v133_test.dart), salt_shared +316, app +714; analyzers clean; `dart format` changes none of the six changed or new Dart files; the four changed or new server test files load without the corpus (+30 ~230). Reference: unchanged (.claude/diag/2026-10-09/v131_* and v132_sums.tsv). Docs: docs/API.md "Matcher v133", the match PUT's RULE A paragraph and two dated notes (v131's Q2, v132's P2); docs/IMPLEMENTATION.md.
- **2026-11-30 — The Logs tab's LEVEL column follows the text scale, so the level pill's word stays on one line (app only — no server, matcher, stored value, string or colour changes; no migration; NOT deployed).** FOUND while gating the narrow nutrition panel (a63439c, 2026-11-29): in its fixed 66 px cell the level pill of the Logs tab (Settings) breaks its word over two lines at a larger text scale ("ERRO" / "R"). A SEPARATE SESSION measured it with the app's real fonts and fixed it with one getter in `apps/app/lib/features/settings/logs_tab.dart`: `_levelColumnWidth`, 66 px times the ambient text scale and never under 66 px, read by the header's LEVEL cell and by every row's level cell. ITS DEVIATION FROM ITS BRIEF, kept: the brief asked that all four fixed columns (TIME 88, LEVEL 66, LOGGER 86 and REQUEST 84 px) follow the text scale; measured, that takes 324 px × (scale − 1) from the MESSAGE column — at text scale 2 a 773 px pane keeps 75 px for the message (333 px with the LEVEL column alone) and the row of a 573 px pane overflows by 125 px — so the LEVEL column alone grows; the three other cells hold plain text that wraps, as before. THE OWNER GATE (`.claude/diag/2026-11-30/logs-level/gate/`) measured the real tab with the real fonts over 510 frames of its own — ten pane widths from 284 to 773 px, text scales 0.50 to 3.00 in steps of 0.05, one record per level (DEBUG, INFO, WARN and ERROR, the four the server's log store writes). On the base, on that grid, the level words break from text scale 1.25 (DEBUG), 1.3 (ERROR), 1.35 (WARN) and 1.7 (INFO) at every pane width, and all four sit on one line on 150 of the 510 frames. On the candidate all four sit on one line on every frame, the LEVEL column is 66 × max(1, scale) px on every frame, each row's cells start under the header's, and at text scales up to 1 every measurement of every frame equals the base's (110 of 110). WHAT IT COSTS, STATED: the MESSAGE column gives up 66 px × (scale − 1), and a row with no room for that overflows. The row's fixed parts take 374 px at text scale 1. On the base the row overflows in every pane under 374 px and in no other (153 frames: the 284, 314 and 354 px panes, by 90, 60 and 20 px at every text scale; the MESSAGE column is 0 px wide there). On the candidate it overflows in every pane under 374 + 66 × (max(1, scale) − 1) px and in no other: on the 120 frames of those three panes above text scale 1 the overflow is larger (156, 126 and 86 px at text scale 2), and on 95 frames it is new — on that grid the 374 px pane from text scale 1.05, the 393 px pane from 1.3 (0.8 px there, 47 px at 2) and the 441 px pane from 2.05. In the real settings page — pumped by the gate's hunter at ten window widths and re-run by the gate: the Logs pane is the window less 76 px below a 720 px window, and the window (1,100 px at most) less 327 px from there — a pane under 374 px is a window under 450 px wide, and at text scale 2 the new overflows are windows of 450 to 515 px and of 720 to 766 px. NOT BUILT: a cap that stops the growth where the row has no room (the pill would break there as it does on the base), and a narrow layout for the Logs tab — its own task, mockup first. TESTS: `apps/app/test/logs_tab_text_scale_test.dart` (new, 2 tests — the real tab over a fake repository with the app's real fonts: panes of 773 and 573 px at text scales 0.5, 1, 1.15, 1.3, 1.5 and 2, each freshly mounted; and, in the 773 px pane, the text scale changed from 1 to 1.15, 2, 1.3 and 0.5 while the tab stays mounted, the same State. On each of those frames the table raises no error, each of the five header cells starts where the rule puts it — the gate's pin: the LEVEL column's width, and no other fixed column grown — each row's cells start under the header's, and each level word is one line tall). On the base both fail. 18 mutants run by the gate — the session's four, eleven of its own and three of its verifiers' — each killed by a value. THE GATE'S VERIFIERS (claude-opus-5-5; their reports under the gate directory's `hv1/` to `hv5/`): round 1 (wf_e4667c2b-f5b: a code verifier, a hunter and a text verifier; 579,194 tokens) — the hunter found no frame that the candidate draws worse than the base beyond what is stated here (its own real-font frames: finer and larger text scales, bold text, right to left, a live change of the text scale, the tab's empty, error and pager views), and one LOW (the grid's scales read as thresholds); the code verifier found ONE MED (the width computed once per State passed the test, which remounted the tab before every frame) and one LOW; the text verifier three LOW. Round 2 (wf_bb71fec0-16b: a code and a text verifier on the delta; 374,678 tokens) — the code verifier PASSED, nothing at LOW or above, and noted two more survivors of its own (the width cached per whole step, and per half step, of the text scale: a change from 1 to 1.15 tells them apart); the text verifier found ONE MED (the test's doc comment miscounted the frames read). Round 3 (wf_d9488342-fa2: one text verifier on the delta and on this passage; 158,505 tokens) — ONE MED, in this passage: its account of the hunter said more than the hunter found (under a non-linear text scaler a level word can still break — now STATED below, the verifier's probe re-run by the gate on both trees). Round 4 (wf_963dfc40-569: one text verifier on that delta; 145,180 tokens) — ONE LOW (that limit was worded as a rule), reworded. EACH CLOSED: by hand in the test and the text, and, where the finding was which file the logs had run on, by re-running the gate's mutants and suite on the final files — no lib statement moved; each of the three surviving mutants first reproduced by the gate (`mut/run2_before/`, `mut/run3_before/`), then killed by the second test. Round 5 (wf_f1fb0752-7a3: one text verifier on that rewording; 129,277 tokens): PASS — nothing at LOW or above. STATED: the tests read no pane too narrow for the row, and of a live change of the text scale only the five frames named above (a width cached on a finer step of the text scale than those take is not pinned); every frame above is under a linear text scaler, and the getter asks the scaler for the scale of a 1 px font — a scaler that scales the pill's 11.5 px font more than that can leave the column short: under two synthetic scalers of that kind, run by the gate on both trees, a level word still breaks — DEBUG alone where the base breaks three of the four, and three where the base breaks all four; errors raised outside the table (the toolbar above it) appear from text scale 1.1 on the gate's frames, the same count on the base and on the candidate on each of the 510, and are not this change's. App suite +714 (the base's +712 plus the 2); analyzer clean; `dart format` changes neither Dart file.
- **2026-11-29 — The nutrition panel on a narrow surface, and the phone match badge's label given all the room before the chevron, as the mockup draws it (app only — no server, matcher, stored value, string or colour changes; no migration; NOT deployed).** FOUND while gating v132 (2026-11-28): in the widget tests' font, rows of the nutrition label and the match badge overflowed on a surface 240 to 320 px wide. A SEPARATE SESSION reproduced it — four rows: the Serving size row, the Calories row, the fold bar and the badge — and fixed it with four edits: in `apps/app/lib/features/nutrition/nutrition_label.dart` the serving size wraps against the right edge, the word "Calories" gives way with an ellipsis while the figure stays whole, and the fold bar's words wrap; in the shared pill `apps/app/lib/core/widgets/salt_badge.dart` the label of every pill that is not a dismissible chip wraps where it is wider than the pill's bound. WITH THE APP'S REAL FONTS (that session's probe of the panel, re-run by the gate on the base with the same result on each of its 2,112 frames — 22 bodies, one of them synthesized for a long badge label, 8 widths from 240 to 1,200 px, both layouts, open and folded, text scales 1, 1.5 and 2): 394 frames raise an overflow on the base — at text scale 1 the rail's badge alone (14 frames, 240 to 360 px), at 1.5 and 2 also the Serving size and the Calories rows (at 240 px, and at 240 to 320 px); the fold bar never. No frame of the candidate raises one. THE OWNER GATE (`.claude/diag/2026-11-29/label-narrow/gate/`) measured the shared pill ALONE with the real fonts: over 3,939 labels (every short string literal of apps/app/lib, and 590 strings in the match badge's three forms), four variants and five text scales, given loose and unbounded width — 157,560 pills, the outputs before and after byte-identical and every label on one line; bounded at 80, 140, 220 and 328 px (1,426 of the labels), the base's 1,440 pumps report 68,962 errors (959 of them at least one) and the candidate's none. **FOUND BY THE GATE and fixed in the same commit — the build did not match the approved mockup (since 64e18ff, 2026-07-18):** the STRETCHED pill (`expand`: the match badge of the phone layout, its one caller) laid its label out beside a `Spacer`, two flex children sharing the free room in halves, so the label wrapped at HALF the room the pill had for it and the chevron sat short of the far edge wherever the label was narrower than that half; `docs/mockups/p6-nutrition.html` draws the badge on one line with the chevron at the far edge. The label is now `Expanded`, with a fixed 6 px gap before the chevron. In a 328 px pill with its icon at text scale 1, of the labels the badge can draw among those strings, each of the 31 "N/N ingredients matched" labels and of the 87 "M/N ingredients matched — review" labels takes one line where it took two, and each of the 93 "N/N ingredients matched — L low-confidence — review" labels two where it took three. THIS IS VISIBLE: every phone-layout frame of the panel's probe changes (1,056 of 1,056); every rail frame equals the fix session's (1,056 of 1,056), and no rail frame differs from the base's where the base raised no overflow. TESTS: `apps/app/test/nutrition_label_narrow_test.dart` (new, 3 tests over 20 real bodies — the v132 fixture's 15 and five contract goldens — in the rail and the phone layout, open and folded: on an 800 px surface nothing gives way; at 320 px the serving size and the badge's label do; at 240 px those, the word "Calories" and the fold bar's words; each is read for HOW it gives way; the word "Calories" and the badge's label for where their lines start; the size, the fold bar's words and the badge's label for being drawn whole, no line cut off) and two new tests in `apps/app/test/salt_badge_test.dart`, each reading the pill as drawn — the label's box, the gap, the chevron and the label's lines (the stretched pill's label has all the room before the chevron; a label wider than its pill wraps, whole, from the left edge of its box, over two lines in a 300 px pill and four in a 200 px one, the stretched pill and the intrinsic one alike). On the base five of those tests fail. 32 mutants of the gate's own, each killed by a value. THE GATE'S VERIFIERS (claude-opus-5-5; their reports under the gate directory's `hv1/` to `hv3/`): round 1 (wf_66250050-e82: a code verifier, a hunter and a text verifier; 763,953 tokens) — the hunter PASSED, nothing at LOW or above; the code verifier found ONE MED (the badge label's lines centred in their box passed the tests) and one LOW; the text verifier ONE MED (a figure in the gate's notes) and five LOW. Round 2 (wf_1d8ef4ae-995: a code and a text verifier on the delta; 432,114 tokens) — TWO MED (a wrapped badge label cut at two lines passed the tests; so did the cut word "Calories" right-aligned) and two LOW. EACH CLOSED BY HAND in the tests and the text, each surviving mutant first reproduced by the gate (`mut/run2_before/`, `mut/run3_before/`); after round 1 no lib statement moved (one comment line did). Round 3 (wf_1ccb18af-27d: a code and a text verifier on the delta; 391,936 tokens) — PASS on both, nothing at LOW or above. Round 4 (wf_fd6c24bc-17c: one text verifier; 184,014 tokens), this passage's text: PASS — nothing at LOW or above, three NOTES (its wording "no vertical position" taken). STATED: the tests read horizontal extents (and, of the three texts that wrap, that no line is cut off) in the test font at text scale 1 — no vertical position, no glyph order — and their longest wrap is four lines, so a badge label cut at five or more lines is not pinned (the labels the badge can draw take at most three lines in a 328 px pill at text scale 2, and up to six in a 220 px one: `max_lines_drawable.out`). TOLD TO THE OWNER with this batch, from the gate's own real-font probe (`cut_probe_analysis.out`; the panel's 2,112 frames and the logs tab's level pill): the word "Calories" is cut on 220 frames, each one a frame where the base overflowed — never at text scale 1, at 1.5 only at 240 px, and at text scale 2 at 240 to 320 px: at 293 and 320 px, in both layouts, only beside a four-digit figure (at 320 px the word lacks 6 px), and not at 360 px; and in its 66 px cell the logs tab's level pill breaks DEBUG and ERROR over two lines from text scale 1.3, WARN from 1.5 and INFO at 2, where the base overflowed. App suite +712 (the base's +707 plus the 5); analyzer clean; `dart format` changes none of the four Dart files.
- **2026-11-29 — Matcher v132 — Label line marks (batch PB3 — a label line that ingredients with no figure leave too low says so, and a label that borrows a similar food's figure says so once; matcherVersion 113 → 114; migration 024; two additive keys on each nutrition-GET `per_serving` entry; the app's label; NO stored amount moves, so the reference set stays v131's; NOT deployed — the one deploy at the very end).** WHY: the label adds what the counted ingredients' records publish, and a record that publishes no figure for a line adds nothing to it — v125's panel fill borrowed a same-food figure for 184 records, and 112 records (and every FNDDS record's trans fat) still publish none, so the line read too low and said nothing. The owner asked for a mark, mockup first, and answered the mockup (docs/mockups/label-line-marks.html, the approved page byte for byte) on 2026-11-23, word for word: "go with your recommendations" — 1A, 2A, 3A, 4A, 5A. BUILT (docs/API.md "Matcher v132"): the compute keeps six batch sums per label line in its one pass over the rows (`recipe_nutrition.line_sums`, migration 024; `labelLineKeys`, `lineBaseKeys`, `_cantMatter`; a routed row adds its child's sums × its share, and a counted child with none makes the parent's NULL — fail closed); the nutrition GET derives two shares from them on each of the 13 label lines (`withLineShares`: `unread_share`, `filled_share`, 4 places, present only above 0); the app (`labelMarkStrings`, `labelLines`, `labelMarkCutoff` 0.25) marks a line whose unread share is a quarter or more — "≥" before its amount, or "not known" with no % where the amount prints as zero — adds one footnote line per kind of mark, speaks "{name}, at least {amount} {unit word}" on a "≥" line, and writes "Computed from USDA FoodData Central. Some amounts use a similar food’s figures." under the label where a drawn line borrows; the folded label is unchanged. The version bumps with no total moving because a row stored before migration 024 holds no sums: the stamp is what makes every id stale for the deploy's bulk recompute. RULED BY THE ORCHESTRATOR under the owner's standing matcher authorization of 2026-10-07 (.claude/diag/2026-11-23/pb3_brief/orchestrator_rulings.md Q1–Q7; .claude/diag/2026-11-28/pb3_rebase/orchestrator_rulings_rebase.md RB1–RB5): the spoken unit words "milligrams" and "micrograms" (Q1: no printed string); the sums live in a column; the base is the counted fat or carbohydrate before the braise deduction; fail closed; the three things that moved on the approved page since it was measured are DATA, not wording (RB1: pan-seared-brined-salmon gains a "not known" Trans Fat line, so 634 recipes are marked where the page says 633; the class beside the owner's 3A answer is 16 / 12 where the page says 17 / 13; our-favorite-chili's Sodium reads "928mg" "40%" where the page prints "346mg" "15%" — each v130's or v131's salt rows). THE GATE on SNAPW2 against the v131 set: the base and the tip each replay both orders byte-identical to it, calls 0, the panel dump the v131 panel (38,611 lines, md5 07697b91fee29d3574c9eb6a2503f6a3); the kit's model reads the stored sums of all 1,342 ids with 0 differing; 1,873 `unread_share` and 6,851 `filled_share` keys on 1,313 ids and no body differing beyond them; the app's real strings equal the approved page's eight labels but the one moved cell; GATE-P (sw5–sw14 with sw8r) identical base against tip. THE BATCH (wf_64a332b2-9a7: a fixer and one verifier round on claude-opus-5-5; 864,983 tokens): the fixer built the re-based brief with 53 server and 31 app mutants, each killed by a value, and three stated equivalents each shown by its own whole replay; verifier round 1 PASS with zero defects — its own replays, a model of its own over every stored id (0 differing), seven sweeps re-run, twelve mutants of its own each killed by a value. STATED: P2's µg pin and P4's FNDDS pin sit on substitute real recipes (maryland-crab-cakes, classic-chicken-noodle-soup), the brief's two asking searches the fixtures do not record. THE OWNER GATE (docs/API.md, the block's last bullet): the two replays again; a probe of the gate's own (every stored id's GET, the serving-count paths of every recipe, 11,070 sequences of a person's decisions through the real PUT's function) and a model of its own from the rule's arithmetic — every stored sum, every share and every rewritten state equal, the sums and the totals moving together in all of them; the app's real function over 12,412 bodies against the gate's own reading of the page, and the page itself read as HTML; migration 024 previewed on a `.backup` copy of the stopped live database; 39 mutants of its own; of the first 38, against the returned tests, thirteen survived — nine of the label's line names (no app test read them as drawn), the sentence asked of unmarked lines only (22 stored labels), the fail-closed flag reopened by a later child, the smallest unread share, and one equivalent — FOUR PINS BY HAND, test only, after which 38 of the 39 die by a value and the equivalent is stated. Hand-edit verifier round 1 (wf_e6c420f0-897: a code verifier, a hunter and a text verifier on claude-opus-5-5; 885,089 tokens): the code verifier re-ran the probe on both trees (cmp-equal), re-derived every figure the gate states by scripts and a model of its own, re-ran the 39 (the same result lines) and ran eleven neighbours of its own — six die by a value, three are notes, and TWO SURVIVED on real data, each a MED: the routed arm adding a child's sums only when the child is complete (a person's pick that stores no grams makes a routed section partial on two recipes), and the spoken label carrying the line's % cell (the % read twice); the hunter PASSED, nothing at LOW or above (2,397 seeded sequences of decisions, 150 apply-to-all PUTs, re-matches in both orders, 630 recipe edits, the deploy window and 220,000 label bodies: 0 throws, 0 model mismatches); the text verifier found ONE LOW (a shortened slug in the block). EACH CLOSED BY HAND, test and text only — TWO MORE PINS: a pick of 173468 through the real PUT on thai-green-curry-with-chicken-broccoli-and-mushrooms#Green Curry Paste (the section partial, the host's stored sums the model's, its unread shares trans 0.9299, fiber 0.2480 and sugars 0.2759); each of the nine "≥" lines of the 15 bodies as drawn speaking exactly its sentence — and the slug. The round re-run whole with the verifier's two and three more of the gate's own: 43 of the 44 die by a value and the equivalent is stated. Round 2 (wf_75aba5b9-ef1: the same three roles; 758,574 tokens), the delta: the code verifier derived the two new pins by hand, re-ran the 44 (the same result lines) and ran a census by statement of the batch's lib diff — 209 operands, 124 covered before, 111 mutants of its own: 101 die by a value, four are equivalent, four are notes and TWO SURVIVED on real data, each a MED: a record that lists no fat or no carbohydrate adding 1 for 0 to that base (a person's pick of 746775 "Salt, table, iodized" reaches it), and a label line the body does not hold ending the label (318 of the 12,412 bodies lack Trans Fat or Saturated Fat before lines they hold); the hunter PASSED, nothing at LOW or above (the routed arm under every child state it could make, 8,928 sequences and 60,900 states: 0 mismatches, 0 throws; the label's whole semantics tree on all 1,342 stored bodies against the base's: no difference outside the source line, the marked lines and the footnotes); the text verifier found ONE LOW (a comment's count in a test file). EACH CLOSED BY HAND, test and text only — TWO MORE PINS: that pick through the real PUT on roasted-bone-in-chicken-breasts (Dietary Fiber and Total Sugars keep a base of 0 and no share); pan-seared-salmon-steaks' stored body, which holds no Trans Fat (its twelve other lines drawn; one real body in a fixture file of its own) — and the comment. The round re-run whole with the verifier's two: 45 of the 46 die by a value and the equivalent is stated. Round 3 (wf_008a4834-fee: the same three roles; 668,286 tokens), the delta: the code verifier derived the two new pins by hand, rebuilt the fixture's body through the real GET, found the 9.15 g of P2's pick the base's too, re-ran the 46 (the same result lines) and ran eleven neighbours — seven die by a value, two are equivalent, one is a note and ONE SURVIVED on real data, a MED: a second absent line in a row ending the label (cold-brew-coffee-concentrate after a person's Confirm holds six of the 13 lines); the hunter attacked the two classes round 2 opened — 41 records with no base figure picked through the real function on 140 rows, 2,299 sequences and 10,704 states on each tree (the gate's model equal on 10,320 of them, the other 384 states of the 14 recipes that a decision on their sub-recipe leaves as stored; 0 throws, base and tip equal), and every one of the 360 bodies that lack a label line, with 140 synthesized ones, through the real panel on both trees (no difference outside the approved marks) — and found ONE MED in the gate's own text, a figure copied from round 2's report (of the cached records 35 list no carbohydrate number and 21 of those no fat number either; the text had said 35 list neither); the text verifier found the same and ONE LOW. EACH CLOSED BY HAND, test and text only: the gate's fixture now holds one real body for each of the five sets of label lines a body of the 12,412 lacks, and A10 reads on each the held lines in the label's order, each drawn once, and no absent line. The round re-run whole with the verifier's one and two more of the gate's own: 48 of the 49 die by a value and the equivalent is stated. Round 4 (wf_5fc7b0e5-94e: a code verifier and a text verifier; 409,235 tokens), the delta: the code verifier counted the five absent-line sets and cut the five bodies with code of its own, rebuilt the two decision bodies through the real functions, re-ran the 49 (the same result lines) and attacked the loop with 22 mutants of its own — 13 die by a value, four are told apart by no body of the 12,412 and FIVE SURVIVED with real reach, one MED: of a body that lacks a line the test read the lines and neither the footnote lines nor the line under the label; the text verifier found ONE MED in the gate's own text, the hunter's wording copied (the 384 states it called unchanged after a refused request are states of 14 recipes that route to a picked recipe, which a decision on that recipe leaves as stored). EACH CLOSED BY HAND, test and text only: the fixture gains a sixth body, which lacks a line beside a marked one, and A10 now reads on each body all that `labelMarkStrings` gives and the same as drawn, against a table written from the page's rule. The round re-run whole with the verifier's five: 53 of the 54 die by a value and the equivalent is stated. Round 5 (wf_2c28f95e-c44: a code verifier and a text verifier; 433,532 tokens), the delta: the code verifier derived A10's table with a script of its own from the page's rule (equal on every entry), re-ran the 54 (the same result lines), re-measured the gate's two measurements and attacked the class with 26 new mutants — 13 die by a value, five are told apart by no body of the 12,412, four change a row's style alone, two drop one of the label's two fixed lines, and TWO are one MED: the % cell as drawn on a body that lacks a line; the text verifier found ONE LOW (wording). EACH CLOSED BY HAND, test and text only: A10 now reads each row as drawn — its two texts, its indent, and the bold and italic it is given — and the label's block of texts whole and in order, and A9 the same row facts on best-beef-stew's 13 lines. The round re-run whole with the verifier's eight and round 2's three style notes: 64 of the 65 die by a value and the equivalent is stated. Round 6 (wf_7fc7584a-9cd: a code verifier and a text verifier; 440,440 tokens), the delta: the code verifier derived the row styles and the two fixed lines by hand, dumped what the real panel draws for the six bodies (nothing in the block but the expected list), re-ran the 65 (the same result lines) and ran 21 new mutants — 12 die by a value, one is told apart by no body, three it classed constant paint and FIVE are two MED: the row reader read bold and italic where the argument is written, not as drawn; and the gate's own ruling claimed every drawn text read, where A10 reads the label's block and the line under it (the header, the calories, the partial lines and the fold's toggle, which this batch's diff does not touch, are not read); the text verifier found the same two and ONE LOW. EACH CLOSED BY HAND, test and text only: the reader now merges each span's style over its parents' (the part of a row's line drawn bold, the part drawn italic), and the ruling says what is read. The round re-run whole with the verifier's three: 67 of the 68 die by a value and the equivalent is stated. Round 7 (wf_abc49334-f12: a code verifier and a text verifier; 424,861 tokens), the delta: the code verifier PASSED, nothing at LOW or above — the rewritten reader read against the widget and against 65 rows derived by hand, the 68 re-run (the same result lines), every clause of the ruling true against the test's code, and 22 new mutants of the label and of the shares' parsing: 17 die by a value, three are equivalent and two change a % cell's paint; the text verifier found ONE LOW (the ruling's "the parts of it drawn bold", where the reader reads the row's line), corrected. Round 8 (wf_fbd0eced-99a: one text verifier; 149,879 tokens), that delta's text: ONE LOW, wording, corrected. Round 9 (wf_fb49c365-6c9: one text verifier; 136,314 tokens), that delta's text: PASS — nothing at LOW or above, three NOTES. TOLD TO THE OWNER with this batch: RB1's three data moves; Q1; the two substitute pins; on eight recipes the sentence shows where the one borrowed figure sits on a line that reads "not known"; a folded label still shows the sentence under it. Suites at the gated tree: server +4,323 ~4, salt_shared +316, app +707; analyzers clean. Docs: docs/API.md "Matcher v132" and the GET's `per_serving` paragraph; docs/mockups/label-line-marks.html.
- **2026-11-28 — Matcher v131 (batch P9b — an amount-less salt line counts the amounts the steps put in the food; matcherVersion 112 → 113; 36 rows in 36 recipes move, sodium and four minerals only — no energy figure moves; the reference set is now v131's; no migration, no app code; NOT deployed — the one deploy at the very end).** WHY: 36 recipes list their salt with no amount ("Salt and pepper", "Table salt") while the steps print how much goes where — Best Roast Chicken with Root Vegetables dissolves ½ cup in the brine and sprinkles 1 teaspoon on the vegetables. Since v121 such a line counts the amounts the steps print, but ONE amount that a brine or the pasta pot takes made the whole line count nothing. Now the line counts the amounts the steps put in the food and names the others: "from step 7: 1 teaspoon (no amount on the line) · not counted: ½ cup the steps leave out of the food". THE OWNER ANSWERED the wording page on 2026-11-23: "go with your recommendations" — option A, the ending "the steps leave out of the food" on the eight brine rows (docs/mockups/v130-divided-salt-copy.html draws them); the 28 others end with v121's shipped "the steps drain off or discard". BUILT (docs/API.md "Matcher v131"): engine.dart — `_droppedSaltPrint` (a counted print a medium takes, asked per print and memoised per position and amount, `_printedSaltMedium`; else a print the steps lose, to drained cooking water; the medium wins), `stepAmountGrams` (drops those prints for the engine's row and for a person's decision alike, and names each under its medium's ending), `measuredStepSalt` (the line counts when a counted print is kept), `_tailOf` (the ending by medium: a salt bed, an ice bath or a brine is left out; any other is drained) and one clause per ENDING. On the replay snapshot: 36 rows from the 0 g seasoning rule row to table salt (173468) by density, 125.90 g of salt in all; library sodium 4,315,010.81 → 4,363,806.08 mg (+48,795.27); each recipe complete before and after; no calorie figure, section, note, call or bucket moves. STATED, each told to the owner: barbecued-baby-back-ribs|0 counts its rub's ¾ teaspoon whole though the rub is partly used; pasta-alla-norcina|0 and shepherds-pie|2 name an eaten amount as not counted (both on the approved page); the 12 eaten amounts the steps "lose" stay uncounted (not built); on 15 of the 17 lines whose every amount is dropped, a person's pick then Confirm now counts 0 g where it weighed the dropped amount (3 of them an eaten amount). FOUND ON THE WAY, not built: a person's PICK on an amount-less step-measured line stores no grams until a Confirm (149 lines before this batch, 185 after) — its own batch, before the deploy. THE OWNER GATE FOUND TWO DEFECTS in the returned build, both on shapes no cookbook prints, and fixed them by hand: (H1) a step that repeats "adding <amount> salt for each …" with an amount a medium takes, and no other counted amount kept, made the whole recipe's compute THROW (two guards; such a line stays the seasoning row); (H2) a line losing amounts to a brine AND a salt bed printed the same ending twice (now one clause per ending — "one ending per reason", as drawn for the owner on 2026-11-24). Both were found by a seeded fuzz of 300,000 hand-typed recipes (one amount-less salt line each) run on the base (0 throws), the returned tree (2,559) and the gated tree (0, every invariant holding); the replay and the gate's probe of the shipped API (665 salt rows × 16 decision sequences) read the same before and after the hand edits. A THIRD HAND EDIT (H3) came from the agents that verified the first two: a "Salt and pepper" line whose PEPPER the brine takes was newly measured and then zeroed by the compute ("discarded in cooking — counted as 0 g" while ½ teaspoon goes on the food); such a line now stays the seasoning row — as before this batch where the brine prints its salt's amount, and in place of the 0 g row the base itself stored where it does not, where the pepper goes into drained water, a salt bath or cheese milk, or where the line itself says "for soaking" (in each of those, typed grams are now refused until a food is picked) — counting that ½ teaspoon is the backlog's. Eleven pins in all — two from the second verifier round — the line's own "for brining" (the salt's own check stays) and each medium that takes the pepper — with one shape more from the third round, the line's own "for soaking", eleven from the fourth — the "for brining" line under a title that poaches (its salt then reads drained cooking water) and ten cases in which both checks answer a medium at once — two from the fifth, beside a rinsed pepper cure, and after the sixth a last pin, written from a census of every answer the two checks can give beside a kept amount (twenty-one pairs with a medium; four had no case): a salt line with one ingredient, a line with a purpose ("Table salt for the chicken") beside a brine, and a cooking liquid the recipe keeps a part of. RULED BY THE ORCHESTRATOR under the standing matcher authorization (.claude/diag/2026-11-23/p9b/orchestrator_rulings.md R1–R9; brief/orchestrator_rulings_brief.md Q1–Q4; at the gate: one clause per ending; the cap test's exact `lineMentions` pin stands; a dropped amount is named without a repeat's count — backlog; H3 fails closed). VERIFIED: the prep (wf_9c581435-eb6: nine agents; 2,234,685 tokens), the brief (wf_90f005a4-208: an author and a critic; 959,283 tokens — 3 MED and 5 LOW, each repaired) and the build (wf_ac6db2e1-7cc: a fixer, four verifier rounds and three closers on claude-opus-5-5; 1,732,546 tokens — round 1 FAIL on two LOW, round 2 FAIL on one MED, pinned as (g4), round 3 FAIL on one LOW, round 4 PASS with zero defects). At the owner gate: the two replays, a model, a probe and a fuzz of the gate's own, and sixty-one mutants — fifty-seven die by a value, a revert and a weakening of the crash fix die by the crash alone, two survive, stated with their reach measured. The hand edits were then verified by agents: round 1 (wf_8d9a6940-4ff: a code verifier, a hunter and a text verifier; 993,533 tokens) found two MED — an unpinned clause shape (pinned) and H3's shape (closed by H3; four of its 48 sequences, a coat-plan hold, stand stated) — and four LOW in the text, each corrected. Round 2 (wf_e0462aaa-efc; 1,037,023 tokens) found two MED, both pins that were missing — the salt's own check beside H3, and H3 on a medium other than a brine — each pinned, and three LOW in the text, each corrected. Round 3 (wf_a04d89e5-ca5; 960,764 tokens) found one MED, a pin that was missing — H3 on a line whose own words say "for soaking" — pinned, and three LOW in the text, each corrected. Round 4 (wf_ebde14f5-503; 957,068 tokens): the code verifier passed; the hunter found one MED, a pin that was missing — the same "for brining" line under a title that poaches, where its salt reads drained cooking water — pinned, and the text verifier four LOW, each corrected. Round 5 (wf_8142fe7f-c6e; 915,473 tokens): all three found one MED, a pin that was missing — a pair of answers the fourth round's cases left out, the salt's drained cooking water beside a brine the whole line reads from a rinsed pepper cure — pinned, and three LOW, each corrected. Round 6 (wf_aeaff4f1-dd8; 906,901 tokens): the hunter passed; the code and the text verifier found one MED, a pair of answers still without a case (a cooking liquid the recipe keeps a part of, which both checks read), and one LOW. Closed after a census of the reader (wf_4df8ba03-b10: seven agents; 1,722,615 tokens — twenty-one pairs, four without a case) and an attack on the census (wf_c1326f01-a00: five agents; 1,295,310 tokens — no pair outside it): one new test, a fourth kind of walk, no lib edit. Round 7 (wf_65f7a946-948; 1,089,113 tokens): the code verifier and the hunter passed with nothing at LOW or above — no further pair in 33,924 and 29,700 cells of their own; one neighbouring mutant survives on a second route to a pair already pinned, stated — and the text verifier found three LOW, wording alone, each corrected. Round 8 (wf_0996cb0e-f82: one agent; 237,755 tokens), that text alone: two LOW, wording, each corrected. Round 9 (wf_28f00ec2-82e: one agent; 180,855 tokens), that text alone: PASS. NEXT: PB3 (the label marks; brief in .claude/diag/2026-11-23/pb3_brief/), then the pick-leaves-no-grams batch, then the one deploy. Suites at the gated tree: server +4,303 ~4, salt_shared +316, app +694. Reference: .claude/diag/2026-10-09/v131_*.
- **2026-11-24 — Matcher v130 (batch M112 — a salt line the steps divide between something nobody eats and the dish counts the dish's written share; matcherVersion 111 → 112; six rows in six recipes move, sodium and four minerals only — no energy figure moves; the reference set is now v130's; no migration, no app code; NOT deployed — the one deploy at the very end).** WHY: in six recipes the steps split one salt line between drained cooking water, a bed of salt or an ice bath and the dish itself (Classic Macaroni and Cheese: 1 tablespoon in the pasta water, 1 teaspoon in the sauce). Each row was held for review and none of its salt reached the label. THE OWNER RULED on 2026-11-21: "Count the dish's share (Recommended)" — the row counts the amount the steps put in the food, the rest counts 0, and the row says how much was left out. The approved ending "the steps drain off or discard" is true on the four drained-water rows and untrue on the two salt-bath rows (no step drains off or discards a salt bed or an ice bath), so a wording page asked for a new ending; THE OWNER ANSWERED on 2026-11-23: "go with your recommendations" — option A, "· not counted: {amounts} the steps leave out of the food". The page is docs/mockups/v130-divided-salt-copy.html. BUILT (docs/API.md "Matcher v130"): engine.dart — `_dividedSaltPrint` (a salt line held as cooking water or a salt bath whose dish's share the engine already reads as written: an eaten plus part, or for cooking water a written pot share), ONE condition joined to `engineOutcome`'s existing policy branch (the row counts the kept grams it already stored, unheld; the whole line is never counted), and ONE clause function, `_notCounted(amounts, medium)`, with two tails chosen by the medium — v121's clause moved onto it byte for byte — so the next salt batch passes a brine and gets the same new ending. The six: classic-macaroni-and-cheese|2, stovetop-macaroni-and-cheese|5, cincinnati-chili|0, broccoli-salad-with-creamy-avocado-dressing|1 (drained water), salt-baked-potatoes-with-roasted-garlic-and-rosemary-butter|0, pistachio-gelato|5 (salt bath). Their labels' sodium a serving: 806 → 1194, 850 → 1142, 997 → 1385, 64 → 501, 10 → 83 and 475 → 1058 mg; each recipe reads complete. One new contract golden (a held liquid with an eaten part: Shrimp Salad's lemon juice), four goldens move. TOLD TO THE OWNER on the wording page, each a consequence: a "use this food everywhere" on 'table salt' now reaches five of these rows and one on 'salt' the sixth (the potatoes'); after a Confirm or a pick on one, the note "eaten part counted after your confirm / pick" no longer shows. THE GATE: the base replays SNAPW2 byte-identical to the v128 set; the tip differs on exactly the six rows, six recs, five bucket lines and 30 panel lines. THE OWNER GATE: its own replays (the same), a model written from the ruling and the approved page (the six strings 6 of 6; over the stored totals of all 1,342 ids exactly 30 values move, each the row's grams × table salt's published number), and a probe on the shipped API — the whole-library matches GET (14,567 items: the six differ), the nutrition GET (1,340 bodies: the six differ, their sodium the approved page's) and five person actions through the real PUT on every held or discarded row (3,265 a tree: 24 lines differ, all on the six). Five mutants of its own: two killed by a value, three survived six of the batch's test files — the whole-library replay and the whole probe under each equal the tip's. HAND-EDIT VERIFIER ROUND 1 (wf_59ae4b24-7cd: two agents on claude-opus-5-5, 639,895 tokens) re-measured the gate (the same figures) and found two MED and one LOW: one of the three survivors IS told apart on real data — a person's pick of an olive-oil record whose nutrients are a sibling's, on any of the six rows (the clause sits before the "nutrients of" note) — a neighbour of its own, no clause on a skipped row, moved six probe lines and survived, and a new doc comment was untrue for three of the six rows. Each closed by hand: two pins on real data in nutrition_v130_test.dart (test (g) extended, a new test (h)) and the comment — no lib statement edited; the replay re-run on the edited tree equals the v130 set, and the mutant round re-run whole: four die by a value, two survive, stated (no data on disk and no match decision tells them apart). The text verifier's eight LOW, each corrected. ROUND 2 (wf_b52acc55-96f: two agents, 428,597 tokens): the text verifier passed; the code verifier re-measured the delta, walked nine more sequences of decisions on each of the six rows (nothing wrong or new in what a person sees) and found two more unpinned behaviours, each a MED: a mutant that names the WHOLE line as left out after a pick on a row whose pot share is written survived the whole server suite, and the clause's place before the "nutrients of" note was pinned on cooking water only. The class closed by path, by hand — nine tests: on each of the six rows twelve sequences of decisions through the real PUT, the stored row, its basis and its portions read after every step and after a recompute (186 of those cells are the verifier's own walk's, equal); a Confirm, a pick and a skip on two rows the rule refuses; and a pick applied to all from another recipe landing on each of the six, on two records. The mutant round re-run whole, twenty-one mutants: nineteen die by a value, the same two survive, stated. Round 3 (wf_0581ccc7-274: two agents; 472,235 tokens), the delta: both verifiers found one LOW, the same — the test file's header listed the records its inputs use and left out 167747, which test (j) sends — corrected by hand, one comment line; the code verifier re-ran the twenty-one mutants (its run equal to the gate's), ran eleven neighbours of its own (five die by a value, six move no line of its oracle) and walked the readers and writers of the six rows that no test reads (an apply-to-all from each of the six, both review queues): no new string, no hold note — walked, not pinned. After the correction the file alone, the twenty-one mutants (the same nineteen and two) and the suites were run again. Round 4 (wf_d299c89c-bfe: one agent; 173,465 tokens), that delta's text: PASS — nothing at LOW or above, one NOTE. THE WAY HERE: the brief (track E of wf_5cdca448-bd8: six agents on three tracks, 2,196,603 tokens — its critic found that the approved clause was untrue on the salt-bath rows, which became the owner's question); the wording page (wf_bc789d7d-fae: two agents, 434,453 tokens) and its version 2 with the next batch's brine rows (wf_2f223f62-2d3: two agents, 603,242 tokens); the re-base on v129 with the answer applied (track M of wf_e43d8e3a-5e9: four agents on two tracks, 1,404,380 tokens — its critic built the rule in a scratch worktree as a measurement and found 3 MED and 2 LOW, each closed); the build (wf_41a0f62d-11d: a fixer and one verifier round on claude-opus-5-5; 779,209 tokens): round 1 PASS with zero defects. Suites at the gated tree: server +4,116 ~4, salt_shared +316, app +694. NEXT: P9b (uncounted step salt on amount-less salt lines; prepared in .claude/diag/2026-11-23/p9b/, to be re-based on v130 — its eight brine rows take the same new ending), then PB3 (the label marks; brief in .claude/diag/2026-11-23/pb3_brief/), then the one deploy.
- **2026-11-23 — Matcher v129 (batch M113 — two robustness rules for hand-typed recipes: a typed fraction, range or decimal after a yield's count is no whole count, and a step that spells an ingredient with its accent names it; matcherVersion stays 111 and no row, rec, section, note, bucket or panel value moves — NO reference set, no migration, no API key, no app code; NOT deployed — the one deploy at the very end).** WHY: v128's owner gate found that a yield typed on a keyboard — "MAKES 3 1/2 CUPS", "MAKES 2-3 CUPS", "MAKES 1.5 CUPS" — read as the whole number before it, so its label would say "Per cup · makes 3 1/2 cups" over a third of the batch; and v126's gate found that a step writing "jalapeños" never named the line whose head is `jalapeno` (heads are accent-folded, step text was not), so every step reader missed that line. No cookbook servings text has RULE A's shape, and on the cookbook as written RULE B moves 14 step namings and no stored value — both matter once recipes are typed in by hand. Ruled by the orchestrator under the standing matcher authorization; nothing here needed the owner. BUILT (docs/API.md "Matcher v129"): RULE A — salt_shared's `wholeYieldCount` refuses a digit count continued by a dash (hyphen, en or em dash, spaced or not) and a digit or a vulgar fraction, a decimal point, a slash, a mixed number or a space and a vulgar fraction ("3 ½", what autocorrect makes of "3 1/2"); G5 then reads the yield as the whole batch and rule U as `batch` — the owner's approved rule for "1½ cups". A fraction that follows a space and is followed directly by a hyphen is a SIZE and keeps the count: "MAKES 4 1/2-CUP JARS" is four jars. RULE B — the step index's text is accent-folded as `normalizeItem` folds an item (`_StepIndex.lower`, four test mirrors), and the one note that quotes a step's words keeps the cookbook's spelling ("2 tablespoons crème fraîche is used outside the dredge, eaten"). THE GATE: the base and the tip each replay SNAPW2 byte-identical to the v128 set and panel. THE OWNER GATE added two probes of its own: a servings probe — none of the 260 distinct servings texts of the cookbook changes, and on 73 hand-typed texts written from the rulings the built rule gives the wanted count on every one (41 move from a count to none; 28 keep their count); and a TWIN LIBRARY — the replay snapshot with every ingredient word of three or more letters spelled with an accent wherever a step writes it (38,129 words in 1,176 recipes): the base tree moves 1,102 rows in 484 recipes, the built tree 4 rows in 2, and those four are the two readers of fixed English words the batch leaves ("pancetta", "discard the remaining starter" — spellings nobody accents; with those two scratch-folded the twin replays exactly). TWO hand edits of lib: a stale doc comment on the folded field, and Q6 — ONE CHARACTER CLASS, ruled at the gate after hand-edit verifier round 1 named the form: a dash before a VULGAR fraction ("MAKES 2-½ CUPS", what autocorrect makes of "2-1/2") read a whole 2 where the rulings had the dash and the vulgar fraction each in; the dash alternative now reads it, with one test. 27 mutants, each killed by a value: four of the gate's own, the batch's M37 run again and 22 on Q6 (one per character of its class among them). GATE-P's tip side, run again after Q6: every line set equal to the batch's. STATED LIMITS: the comma decimal ("1,5"), a count WORD with a fraction, the fraction slash U+2044 and the non-breaking hyphen keep today's reading; piece and DOZEN yields keep `parseYieldCount`; fixed-word readers are not folded. THE WAY HERE: the brief (wf_f9f12f57-c31: a writer, a critic and a repairer, 833,823 tokens — 1 HIGH, 2 MED, 1 LOW, each closed), the orchestrator's rulings Q1–Q5 applied and attacked again (wf_3278b04d-76e: two agents, 551,903 tokens — 3 LOW, each closed); the build (wf_bbb6f875-3f2: a fixer, two verifier rounds and one closer on claude-opus-5-5; 924,439 tokens): verifier round 1 FAIL on one MED (the note's per-step split memo had no value pin) and one LOW, the closer pinned it, round 2 PASS with zero defects; hand-edit verifier round 1 (wf_5ab1469c-5d1: two agents; 452,231 tokens): one MED and two LOW in the gate's text (one LOW found by both verifiers), each corrected, and the form Q6 closes; round 2 (wf_668145cb-22e: two agents; 444,852 tokens), on the tree with Q6: the code verifier PASS — the batch's 56 RULE A mutants regenerated on the Q6 tree, 52 still killed by a value and the four stated equivalents still equivalent — and one LOW in the text, corrected. Suites at the gated tree: server +4,068 ~4, salt_shared +316, app +694. NEXT: M112 (divided salt) and PB3 (the label marks), each waiting on the owner's answer, then the one deploy.
- **2026-11-22 — Matcher v128 — Yield label (batch YL1 — the nutrition label of a recipe that makes a loaf, several loaves or pizzas, a batch, or cups, jars or pounds says so instead of "per serving", and the nine recipes with a fractional yield read per batch; matcherVersion stays 111: no row, section, note, call, bucket or total moves — the serving basis of nine recipes does; migration 023; two additive keys on the nutrition GET; NOT deployed — the one deploy at the very end).** WHY: 70 recipes print neither a serves count nor countable pieces, only a whole item or a volume ("MAKES ONE 9-INCH LOAF", "MAKES TWO 9-INCH PIZZAS", "MAKES ABOUT 2 CUPS"), and their label called the result a "serving" ("Per serving · serves 1" beside a "per batch" tag on a 1,206 g loaf). The owner approved the relabel on 2026-11-21 from the mockup docs/mockups/per-loaf-label.html: groups 1–4 "Approve as shown (Recommended)", and for the nine fractional yields "A · Per batch (Recommended)". BUILT (docs/API.md "Matcher v128"): salt_shared's yield helpers (`yieldUnitWords` — loaf, pizza, baguette, cup, jar, pound — `yieldClauseOf`, `yieldWordsOf`, `yieldUnitOf`, `wholeYieldCount`); the server's default rule G5 (`defaultServingBasisOf`: the serves minimum, else 1 for a unit yield whose count is not one whole number, else the yield count, else 1), the person flag (`recipe_nutrition.basis_set`, migration 023: the stored basis is read only when a person set it) and rule U (`basisUnitOf`); the nutrition GET's `basis_unit` and `yield_words`; the app's one pure function `yieldLabelStrings` ("Per loaf", "Per loaf · makes 2 loaves", "Per batch" with the grey line "The recipe makes about 1½ cups.", "1 loaf (1206g)", "Amount per loaf") — the "per batch" tag, `perBatchYieldLine` and the label's `yieldText` plumbing are deleted. NINE recipes' basis becomes 1 and their per-serving figures the batch total (chunky-guacamole 318.24 → 954.71 kcal); the other 1,189 recipes keep their basis and every total is unmoved. TWO DEPARTURES FROM THE PAGE, each ruled by the orchestrator and told to the owner: the server sends two keys where the page said "one new field" (so the unit and the words come from one request), and the page's "one-time reset of nine stored counts" is built as its own "stored flag" option — a count no person set now follows the cookbook's default on EVERY compute (an edited servings text re-derives it; nutrition_v85_test.dart's gazpacho, edited from SERVES 8 TO 10 to SERVES 4, now divides by 4), and a count a person set survives. ALSO RULED (Q1): a recipe that counts 0 g keeps its serving-size row in the new format ("1 batch (0g)" on latin-flan, cold-brew-coffee-concentrate; "1 pound (0g)" on homemade-ricotta-cheese; "1 cup (0g)" on sourdough-starter) — why those count nothing is the backlog's. THE GATE: the base replays SNAPW2 byte-identical to the v125 set; the tip equals it in rows, sections, calls, notes, buckets and the panel, and its recs differ on exactly the nine lines — so a new reference set v128 is written. THE OWNER GATE added a probe and a model of its own: of the 1,342 stored ids' GET bodies exactly the nine differ beyond the two new keys; rule G5, rule U and the words agree with the model on every id and on 8,386 person-path steps (a PUT at 7 and at 1 and a request basis of 3 on each of the 1,198 recipes: every set count is kept, on both trees); the app's real function over the built bodies reproduces the approved page's 70 headers and 8 example labels. 9 mutants of its own — six killed by a value, three survived — then fifteen more of its own (nine around the person flag, four on rule U's unit words, two on a stale body), and thirteen survivors of the six hand-edit verifier rounds' own neighbours that the gate pinned; every pin BY HAND, no lib edit, after which all thirty-seven (the gate's twenty-four and the verifiers' thirteen) die by a value: a yield in parentheses after a serves count ("SERVES 8 (MAKES 2 LOAVES)", fougasse; 21 such texts) is no yield clause — unpinned, a mutant put such text ("8 (makes 2 loaves)") into `yield_words` on 15 stored ids; a person's 3 on "MAKES 2½ TO 3 CUPS" is a serving, never a cup (rule U asks the WHOLE count); the serves count is asked before G5's unit rule (a stated synthesized servings edit); lemon-pound-cake ("MAKES ONE 8-INCH LOAF, SERVING 8") at a person's 1 is the one loaf, `loaf`; a PUT of the count already stored still marks it a person's, and the mark is pinned through a plain recompute, a re-match (with every food cached, and during a USDA detail outage), a match decision and the parents' recompute — apply-to-all, which makes the parents' call, carries no pin of its own; a person's 1 on a serves recipe is kept (it does not go back to the cookbook's count); a section never reads its host's count; a yield of exactly one pizza, baguette or jar is a batch ("Per loaf" is for one loaf alone); and the GET sends both keys on every computed body — a unit only where rule U reads the WHOLE servings text ("MAKES FOUR 9-INCH PIZZAS, SERVING 4 TO 6" is 4 servings, not 4 pizzas), the words beside a serving too, both on a stale body. The deploy note's check, previewed on a copy of the stopped live database: migration 023 changes no column of any of the 1,342 rows, no stored count differs from the old default (no person-set count would be lost) and exactly the nine will move. THE WAY HERE: the mockup (2026-11-20) and the owner's two answers (2026-11-21); the brief (track D of wf_5cdca448-bd8: six agents on three tracks, 2,196,603 tokens — its critic found 2 HIGH, 7 MED and 17 LOW, each closed before the build), re-based on v127 (wf_96996e8b-d4f: two agents, 678,768 tokens — 3 MED and 7 LOW, each closed); the build (wf_e1bf33d5-e5e: a fixer, two verifier rounds and one closer on claude-opus-5-5; 998,894 tokens): verifier round 1 FAIL on one MED (rule U's loaf arm read a missing whole count as 1 under an unpinned mutant) and two LOW, the closer pinned it, round 2 PASS with zero defects. Suites at the gated tree: server +4,023 ~4, salt_shared +300, app +694. STILL "per serving" beside a loaf or batch label (the backlog; none on the approved page): the recipe tile's screen-reader label, the review sheet's "+N kcal per serving", the search hint and a settings text. NEXT: M112 (divided salt) and PB3 (the label marks), each waiting on the owner's answer, then the one deploy.
- **2026-11-22 — Matcher v127 (batch M110 — the review card of a meat the recipe cooks and then discards reads its own words; WORDING ONLY: matcherVersion stays 111 and no row, rec, section, note, bucket or panel value moves; one optional key on the matches GET, two server strings derived per GET, the app's card strings; no migration, no FDC request; NOT deployed — the one deploy at the very end).** WHY: seven rows are held because the engine reads their line as a meat a step cooks in the pot and then discards while the pot's fat stays (`DiscardedMedium.fatKept`: Best Chicken Stew's wings, two bacon lines, two salt-pork lines, Italian Wedding Soup's ground pork and ground beef). Their review card read the copy written for poured-away LIQUIDS ("Looks like a cooking medium the recipe discards …", "Skip, poured away") and, after a decision, "poured away — counted as 0 g". The owner approved the reason on 2026-11-19 and the corrected card — four more strings — on 2026-11-21 (the v3 mockup: the first version showed a Confirm button this card does not have, so "Confirm (discarded)" was withdrawn). BUILT (docs/API.md "Matcher v127"): `fatKeptLine` (engine.dart — the medium call `heldMediumLine` reads) and its three readers: the matches GET's optional `fat_kept: true` on a row held `discarded_medium` whose line reads fatKept (absent otherwise, never `false`), `_gramBasis`'s person 0 g basis "discarded — counted as 0 g" and `derivedFor`'s note "discarded after your confirm" / "… pick"; in the app `IngredientMatch.fatKept`, the reason "Cooked in the pot, then discarded — the fat and juices it leaves behind are eaten, and how much is not written", its what-to-do line and the "Skip, discarded" button, on the review sheet, the guided flow and the queue pane. An older app ignores the key and an older server sends none: either alone reads the liquid copy. THE GATE: the base and the tip each replay SNAPW2 byte-identical to the v125 set and panel, so no reference set is written. THE OWNER GATE added a probe of its own on the replayed library: of the 14,567 items of every stored id's GET exactly the seven rows gain the key, and of 1,306 decisions (a Confirm and a pick of the own record on each of the 653 held or discarded rows) exactly the seven rows' fourteen change wording; 12 mutants of its own — nine killed by a value, three survived; TWO pinned by hand — the key needs the `discarded_medium` hold itself (a row of such a line stored under another hold carries none), and `fatKeptLine` reads the item normalized (a gap the hand-edit verifier found: a line in the cookbook's own print form, "bacon (about 3 slices)", tells the un-normalized read) — after which eleven die by a value and one stays, told apart by no data on disk. NOT CHANGED, reported to the owner with this batch: the admin queue's list row still says "Skip if it is poured away" on the seven rows (a new wording there is a mockup first), and an eighth line of the kind (the bacon of Huevos Rancheros' Refried Beans section) holds no row today. THE WAY HERE: the brief written on 2026-11-19 (one of the two briefs of wf_d798d2e7-e6f: three agents, 878,611 tokens), re-based on v125 and on the owner's approval (track C of wf_5cdca448-bd8: six agents on three tracks, 2,196,603 tokens — its critic found 8 MED and 6 LOW, each closed before the build); the build (wf_542ff8e7-719: a fixer and one verifier round on claude-opus-5-5; 679,818 tokens): PASS with zero defects. Suites at the gated tree: server +4,008 ~4, salt_shared +265, app +685. NEXT: YL1 (the yield label), M112 (divided salt), PB3 (the label marks), then the one deploy.
- **2026-11-21 — Matcher v126 (batch M111, the engine tightening the v122 owner gate scheduled — the rinsed-cure application must name the food, and the scrape note's vessel test is one word-bound list; NO matcherVersion bump (111 stays): no row, rec, section, note, bucket or panel value moves; engine.dart alone; no migration, no app code, no FDC request; NOT deployed — the one deploy at the very end).** WHY: v122's owner gate left two stated limits of its step readers. The reader that ZEROES a rinsed cure took any rub word, or any spread … over / on, in a step that had named the food as an application of the cure — so a spread of something else could zero a line (no corpus row; one corpus sentence has the shape, crisp-skin-high-roast-butterflied-turkey-with-sausage-dressing's "Spread the bread in an even layer on two rimmed baking sheets …") — and the scrape note's vessel words were two lists read by prefix (a food beginning with "pot" or "pan" read as a vessel). BUILT (docs/API.md "Matcher v126"): R1 — `_appliesCure` admits a sentence only when one of its rub or spread words has an OBJECT naming the rinsed food (`_namesCureFood`: the food as the first or second word behind at most one determiner, or a part side / sides — with "of", the food after it; bare, by its ANTECEDENT: every food-or-line head before it in its sentence, else in the sentence directly before, is a food head), each word read only to its clause end; R2 — `_vesselNouns`, one word-bound list of 19 nouns for the object and the tail, the tail reaching at most two words, a part followed by "of" a vessel unless what follows is a line of the recipe. R1 ONLY NARROWS (the orchestrator's gate): on six kinds of evidence — 15,163 corpus rinse contexts among them, 333 differing — the tip never zeroes a line the shipped reader does not; the two true cures (the confit, the corned beef) keep their zeroed lines. THE GATE: the base and the tip each replay SNAPW2 byte-identical to the v125 set and panel, so no reference set is written. THE OWNER GATE added a differential test of its own (292,000 randomized recipes: the build equals the brief's ruled model on every one, no engine throws, the tip never widens the base); 22 mutants of its own, 18 of which survived the batch's tests though no stored row tells any; ONE lib correction by hand — a word naming the food AND a line ("the thigh-onion stack") was read as the food, so the zeroing reader failed open where its rule refuses; it now fails closed (813 of the 292,000 cases narrow; no corpus rinse context and no stored row moves; ruled by the orchestrator under the standing matcher authorization) — and 18 cases pinned by hand (the eighteenth a gap of the batch's pins that the hand-edit verifier found), after which 20 mutants die by a value and three stay, told apart by no data on disk. THE WAY HERE: the brief took three passes before the build — the design (wf_14edfe72-481: five agents, 1,290,147 tokens), the antecedent pass (wf_043e06f9-58e: three agents, 800,765 tokens — its critic broke the orchestrator's LAST-head rule, replaced by ALL) and the re-base on v125 (three of the five agents of wf_126136e1-d18); the build (wf_06c540d2-77c: a fixer, two verifier rounds and one closer on claude-opus-5-5; 859,507 tokens): round 1 FAIL on two LOW in the test file's comments, round 2 PASS with zero defects. Suites at the gated tree: server +3,995 ~4, salt_shared +265, app +674. NEXT: M110 (the discarded meat's fat), YL1 (the yield label), M112 (divided salt), PB3 (the label marks), then the one deploy.
- **2026-11-21 — Matcher v125 (batch PB2b, the third label batch of prep53 — the panel fill: where a record the totals read publishes none of a label line's numbers, the line reads a same-food record's number; matcherVersion 110 → 111; ten totals keys move — saturated, trans, cholesterol, sodium, fiber, sugars, vitamin D, calcium, iron, potassium — on 1,182 of the 1,342 recipe and section ids; no energy figure, row, status, note or bucket moves; no migration, no app code, no FDC request, no cache write; NOT deployed — the one deploy at the very end).** WHY: the label's non-energy lines undercounted (the M101 gate's panel scan, 2026-11-17: 204 of the 666 records in use lacked at least one of eight panel numbers) — the Foundation egg yolk gave the label no cholesterol, the Foundation flours no fiber, butter no trans fat. BUILT (docs/API.md "Matcher v125"): a table of 184 lines (`apps/server/tool/panel_fills.tsv`: own record → a same-food record, graded exact 78 / parent 48 / variant 58; the 112 records ruled NONE keep their partial lines), GENERATED into `lib/src/nutrition/panel_fills.g.dart` by `tool/gen_panel_fills.dart` from the archived raw details alone (22 refusals; the regenerate command is CLAUDE.md's one new Commands line); `withPanelFill` (engine.dart) wraps the record at the two sites of `recomputeTotals` that feed the totals, after `nutrientSiblings` — OWN-FIRST PER DEF (a record's own number always wins), saturated and trans scaled by own fat ÷ the fill's fat; the raw-dir loop of the v123 merge tool moved into lib (`readRawDetails`, fdc_provider.dart), shared by both tools, refusing where it used to die uncaught. THE GATE — the base (G0) and the tip (G1) replayed on SNAPW2, each byte-identical to the v124 set in rows, recs, sections, calls, notes and buckets, calls 0; the panel digest G0 → G1: 6,191 totals and 5,977 per-serving values move, every one in the ten keys, 0 ids differ in another key or column; an arithmetic check independent of the engine models every id (13,420 pairs, 0 differing). THE LABEL, library sums: saturated +2,633.46 g, trans +2,598.06 g, cholesterol +52,744.18 mg, sodium +11,296.30 mg, fiber +4,900.89 g, sugars +4,532.01 g, vitamin D +1,197.75 µg, calcium +16,106.61 mg, iron +233.60 mg, potassium +36,933.26 mg; 74 keys first appear (trans 47 — classic-prime-rib 48.13 g a batch); coverage of the counted grams: saturated 90.80 → 99.84 %, trans 63.47 → 78.64 %, cholesterol 72.14 → 99.40 %, fiber 83.35 → 99.46 %, sugars 85.89 → 98.73 %, vitamin D 56.57 → 96.96 %, sodium and the three minerals 99.06 → 100 %. TOLD TO THE OWNER (the orchestrator's rulings, under the standing matcher authorization): three bean records read a canned with-liquid record's fiber; the generic table wines' sodium and minerals are FDC's Merlot and Chardonnay samples; potatoes without skin read a flesh-and-skin record's fiber; honey ham reads a generic ham. Also told, a consequence and no ruling: a butter-heavy recipe now shows trans fat (unsalted butter 173430, filled from salted butter 173410). THE WAY HERE: the table built (wf_0e9ae627-658: 9 agents on claude-opus-5-5; 2,817,058 tokens), finalized (wf_3bc6421e-442: 3 agents; 758,756 tokens) and ruled; the brief drafted (wf_06bc3363-c8b: 3 agents; 1,003,922 tokens), then re-based on v124, critiqued and repaired (wf_b60d7848-250: 3 agents; 947,077 tokens — 0 HIGH, 2 MED, 10 LOW, all closed); THE BATCH (wf_7bfc2a1b-6c0: a fixer, two verifier rounds and one closer on claude-opus-5-5; 1,100,531 tokens): verifier round 1 FAIL on three LOW — the shared loop's path-order sort read by no pin, three "killed" mutants that were compile errors, one needlessly widened bound; the closer pinned the read order and re-spelled the three, each then killed by a value; round 2 PASS with zero defects. THE OWNER GATE: no lib or tool file edited by hand; the two replays, the digest, the kit's checks, the regeneration and the merge tool's widening re-run; a whole-panel model of the gate's own, written before the build returned, agrees with the stored totals on every id (1,326 exactly, the 16 braise / dry-heat ids by their deltas); eleven mutants, five killed by a value and SIX SURVIVED — each one's reach measured by a whole-library replay or a regeneration under it (none moves a value on disk); one, a generator check with no pin (two raws of a fill where the second publishes a number the first lacks), PINNED BY HAND and then killed by a value; the others stated. THE FILL'S MEASURED ERROR, where the truth is on disk (a key both the own and its fill publish): unbiased in the median on nine of the ten keys, within ±25 % on 88 % of the saturated pairs and 90 % of the cholesterol pairs but on 44 % of the sodium, 50 % of the iron, 56 % of the sugars and 35 % of the trans pairs — a filled figure is an estimate, and PB3's mockup offers a mark for a filled line as well as for a partial one. Hand-edit verifier round 1 (wf_aeae0bf8-e97: two agents on claude-opus-5-5; 453,020 tokens): the code verifier PASS with zero findings (the replays, the regenerations and the gate's model repeated; twelve mutants of its own, six killed by a value and six that differ on no data on disk); the text verifier four LOW in this bullet and the commit message, each corrected. Round 2 (wf_8c66de1b-01f: one agent; 138,915 tokens), the text delta alone: one LOW in the gate bullet's round-1 passage, corrected. Suites at the gated tree: server +3,847 ~4, salt_shared +265, app +674; analyzers clean. Reference set: .claude/diag/2026-10-09/v125_* (the TSVs byte-identical to v124's; v125_panel.tsv 38,610 lines, md5 34be628a110e3b7f339db783dc485608). The hand edits were verified by agents before the commit. NEXT: PB3's mockup (the mark on a partial or filled label line), the M111 engine batch, M110, the per-loaf label, then the one deploy.
- **2026-11-21 — Matcher v124 (batch PB2a, the second label batch of prep53 — a negative published amount reads as 0, and the cached details carry their own saturated and trans fat; matcherVersion 109 → 110; by code the `carbs` totals key ALONE moves, on 31 recipes, +90.39 g library-wide; the replay base moves to a snapshot widened once more, on which `saturated` moves on 17 ids and `trans` on 14; no energy figure, row, status, note or bucket moves; no migration, no tool change, no app code, no FDC request; NOT deployed — the one deploy at the very end).** WHY: the v123 gate measured six recipes storing a NEGATIVE total carbohydrate (roasted-bone-in-chicken-breasts −0.99 g a serving) — seven Foundation meat records publish carbohydrate by difference (205) below zero, on 31 counted rows in 31 recipes; told to the owner on 2026-11-20 with the recommendation built here (a negative published amount reads as 0), under the standing matcher authorization. And PB1's tool had REPORTED, as revisions it never applies, that the avocado's raw detail publishes saturated 4.15 and trans 0.01 where its cached row held neither. BUILT (docs/API.md "Matcher v124"): PART N — one statement of `recomputeTotals`'s closure `add`, `max(per100, 0)`, for every def; the key is still created (0.0 where nothing else adds), so the label prints "0 g", never "—"; not in a record wrapper (the Atwater fallback, ethanol and the braise read the record raw). PART M — data only: PB1's committed tool with `--numbers 606,605` merges into four cached details the saturated and trans fat their OWN raw details publish (avocado 2710824, sea scallops 2747667, and two spaghetti records no total reads) → SNAPW2 = .claude/diag/2026-11-20/pb2a/snap33w2.db (file md5 49dfe763d284f31d964383b3b063bde8), FROM HERE ON THE REPLAY BASE of every batch; SNAPW stays untouched. THE GATE — four replays, each byte-identical to the v123 set in rows, recs, sections, calls, notes and buckets, calls 0: the base on SNAPW (G0); the base on SNAPW2 (G1: 31 totals move, 17 `saturated` +128.57 g and 14 `trans` +0.30 g, the stamp the same); the tip on SNAPW2 (G2: 31 totals and 31 per-serving values move, every one `carbs`; 0 ids differ in another key or column); the tip on SNAPW (G3: the same 31 lines). Two arithmetic checks independent of the engine model every id from its stored rows. THE LABEL: the six negative totals read 0.0 or above (roasted-and-glazed-chicken-wings −0.67 → 0.37 g a serving: its pepper carries the total); grilled-glazed-bone-in-chicken-breasts and grilled-spice-rubbed-chicken-drumsticks, whose only carbs come from the negative record, keep the line at 0 g; the largest move is crispy-slow-roasted-pork-belly 9.27 → 10.47 g a serving; `trans` first appears, at 0, on pan-seared-scallops and grilled-sea-scallops. THE WAY HERE: the brief built, critiqued and repaired before the build (wf_a2c5738d-893: three agents on claude-opus-5-5; 805,518 tokens); THE BATCH (wf_fd27ae9f-5e1: a fixer and one verifier round on claude-opus-5-5; 569,173 tokens): verifier round 1 PASS with zero defects. THE OWNER GATE: one lib edit by hand before it ran (`max(per100, 0)` for the batch's `max(per100, 0.0)` under a lint ignore — the file's own idiom; the G2 panel dump md5-identical to the fixer's); the four replays, the four digests, both kit checks and the widening re-run; every moved id read against its lines by a script of the gate's own (31 + 17 ids, 0 mismatches); nine mutants, eight killed by a value and ONE SURVIVED the batch's file — a negative amount ending the whole record's add, so the meat's protein, calcium, iron, potassium, magnesium and phosphorus were never added — PINNED BY HAND on protein (a thirteenth test) and then killed by a value; hand-edit verifier round 1 (wf_6eede9c4-844: two agents on claude-opus-5-5; 359,894 tokens) found that pin too narrow — a mutant keeping protein and dropping the five minerals passed it — so the pin now models EVERY totals key but energy on the five recipes, and each of the ten mutants dies by a value; round 2 (wf_ea1cb19f-377: two agents; 274,480 tokens) PASS with zero findings, three neighbours of its own killed by a value. FOUND ON THE WAY, not this batch's: braised-chicken-with-mustard-and-herbs|1 prints "1½–2 ounds bone-in split chicken breasts" — a corpus typo, so its chicken has no grams (the backlog). Suites at the gated tree: server +3,809 ~4, salt_shared +265, app +674; analyzers clean. Reference set: .claude/diag/2026-10-09/v124_* (the TSVs byte-identical to v123's; v124_panel.tsv 38,536 lines, md5 c7e8fc0c086cc231846aa575958e59cc). The hand edits were verified by agents before the commit. NEXT: PB2b ("v125", the panel fill, on SNAPW2).
- **2026-11-20 — Matcher v123 (batch PB1, the first label batch of prep53 — Total Sugars from Foundation records; matcherVersion 108 → 109; the `sugars` totals key ALONE moves — on 948 of the 1,342 recipe and section ids, +53,506.65 g library-wide; no energy figure, row, status, note or bucket moves; no migration, no engine logic, no app code, no FDC request; NOT deployed — the one deploy at the very end).** WHY: FDC's Foundation records publish Total Sugars as nutrient number 269.3; the map read 269 alone and the caches keep only the numbers the map reads, so a record holding 269.3 and no 269 gave the label no sugars — Foundation 746784 "Sugars, granulated" (99.8 g / 100 g, 495 rows) read 0 g (L56 / L57, 2026-11-17: 269.3 on 75 of 209 Foundation raw details and 0 of 88 SR Legacy). BUILT (docs/API.md "Matcher v123"): `sugars` reads `['269', '269.3']`, the first present (the two apples that hold both still read 269); fiber stays 291 alone and there is no Added Sugars line (the owner's prep53 answers of 2026-11-17); the provider's detail parse is one public function, `fdcDetailNutrients` (the loop moved verbatim), so an offline tool reads a raw detail the way the provider does; `mergeNumbers` (pure, provider.dart) and `tool/fdc_merge_numbers.dart` widen the CACHED details with the numbers their archived raw details publish — one transaction of UPDATEs, `fetched_at` kept, never an INSERT, idempotent, a `--dry-run`; it refuses a number the map does not read, an unreadable raw and raws that disagree on a merged number, and it reports, never applies, FDC's revisions and the rule rows with no raw; `record_fdc_fixtures.dart --replace`; `tool/replay/panel_digest.sh` — the label's whole panel on two replayed databases, since the replay TSVs carry energy only. THE WIDENED SNAPSHOT: .claude/diag/2026-11-20/pb1/snap33w.db = snapshot 33 plus the 269.3 of 75 Foundation rows, made once by the tool (file md5 617a90959e1ac695e8b8455a0a26fe14); FROM HERE ON IT IS THE REPLAY BASE of every batch, and snapshot 33 stays untouched. THE GATE — four replays, each byte-identical to the v122 set in rows, recs, sections, calls, notes and buckets, calls 0: the base on snapshot 33 (G0); the base on the widened snapshot (G1: the widened cache alone moves no panel value); the tip on the widened snapshot (G2: 948 totals and 945 per-serving values differ, every one `sugars`; 0 ids differ in any other key or column); the tip on snapshot 33 (G3: the map alone moves nothing). An arithmetic check independent of the engine models every id's sugars delta from its stored rows (1,342 of 1,342 with the routed restatements chained). THE REACH: 1,667 rows and parts in 873 recipes and 64 sections on 43 records, +52,780.81 g on their own rows — granulated sugar 495 rows +43,246.78 g, yellow onions 258 rows +2,497.03 g, three canned-tomato records 93 rows +1,730.53 g. THE LABEL: over the 884 moving recipes the median gain is 2.89 g of sugars a serving, 317 gain more than 5 g and 117 more than 20 g; classic-banana-bread 0.58 → 207.75 g (its serving basis is 1); four ids gain a sugars line they did not have (grilled-lamb-kebabs, sous-vide-soft-poached-eggs, soft-cooked-eggs, rose-sangria's "Simple Syrup"). Sugars exceed carbs on 11 ids (6 before): four of the five new ones hold granulated sugar, which FDC publishes at sugars 99.8 beside carbohydrate 99.6 per 100 g. Fixtures: 43 of the 568 foods.json entries each gain exactly their 269.3; five raw details copied verbatim into test/fixtures/fdc_raw; 8 of the 9 contract goldens that carry sugars move, in `per_serving/sugars/amount` alone; 30 re-pins in 29 test files (26 `matcherVersion` 109, four stamp literals); the sweep-audit's hit-vs-detail census compares over the hit's numbers. THE BATCH: the brief revised, critiqued and repaired before the build (wf_279d3924-33f: three agents on claude-opus-5-5, 683,135 tokens — the critic found the brief's sugars check comparing 2-dp grams at 1e-6, which would have stopped a correct build; it reads the two replay databases instead); the build (wf_62f3a018-f6a: a fixer, two verifier rounds and one closer on claude-opus-5-5; 943,688 tokens): verifier round 1 FAIL on one MED — the tool's `--dry-run` opened the database read-only, which fails `SQLITE_CANTOPEN` on a WAL database with no `-shm` beside it (the live one after a clean stop: the deploy's first tool step) — and one LOW (112 leftover `-wal` / `-shm` files of deleted replay copies in the scratch dir); the closer opens read-write under `--dry-run` (no write statement runs), pinned on a WAL file; round 2 PASS with zero defects; GATE-P (sw5–sw13) run by the fixer and by verifier round 1 — every line set identical base vs tip: no person path moves. THE OWNER GATE: the four replays, the three digests and the deploy's composition (G0 against G2), the arithmetic check and the panel dump (38,534 lines, md5 7a67b32f27e3a7c59f08185393bf3050 — the fixer's) re-run on the gate's own databases; the widening repeated by the final tree's tool on a fresh snapshot-33 copy — the same file md5; the reach counted again by a script of the gate's own (1,675 rows on 45 records, 8 of them on the two records whose totals read a nutrient sibling — napa cabbage and watermelon — leaving the 1,667 on 43); eight ids read against their ingredient lines; six own mutants, each diff read before its result — four killed by a value and TWO SURVIVED (the merge appending in the reverse of the numbers' order; the disagreeing-raws refusal comparing every number, not the merged ones alone), neither moving the widened snapshot: PINNED BY HAND inside two existing tests, both then killed by a value. Hand-edit verifier round 1 (wf_8fe27b10-1bf) reproduced the gate and, with neighbours of its own, found two more unpinned gates of the tool — an unknown argument answered with exit 0 (a mistyped `--dryrun` would have exited 0 having done nothing) and the `.json` filter — PINNED BY HAND too; three more survivors are stated (docs/API.md). No lib and no tool file edited by hand. MEASURED ON THE WAY, not this batch's: six recipes carry a NEGATIVE total carbohydrate (roasted-bone-in-chicken-breasts −0.99 g a serving, …) because seven Foundation meat records publish a negative carbohydrate by difference — owed to PB2 with a ruling, told to the owner. STATED: the records read from a search hit keep their trimmed hits (41 records on 181 unheld rows have no cached detail); no Added Sugars line; fiber reads 291 alone; the label's other missing lines are PB2's. DEPLOY (written, not run): stop the server → `.backup` → the chain's L55 seeds → the merge's dry run on the live database → the orchestrator fetches a raw detail for each rule row with none → the merge, then once more (it must merge 0) → `dart_frog build` → start → the sweep (a merge AFTER the sweep would leave sugars unread until the next bump). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,796 ~4 (the base's +3,776 ~4 plus the 20 tests of nutrition_v123_test.dart), salt_shared +265, app +674; analyzers clean; the 31 changed or new server test files load without the corpus. Docs: docs/API.md "Matcher v123" and its dated note on the v114 STATED paragraph; apps/server/tool/replay/README.md; docs/IMPLEMENTATION.md.
- **2026-11-20 — Matcher v122 (batch M109, the tenth of the prep52 chain — the spelling / record keys and the rinsed cure, both owed before the chain's single deploy; matcherVersion 107 → 108; 23 rows in 8 recipes move, −431.43 kcal: three change record, ten go to 0 g, nine gain a note, one its stored confidence; no status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** Two parts earlier gates left stated (docs/API.md "Matcher v122"). PART S, the keys: v116's gate found three item keys whose two spellings sat on two records, so a Confirm with apply-to-all on one row re-pointed the other (turnip, portobello mushroom cap, bone-in turkey thigh), and v119's found quick-cooked-tough-greens|1 on the asparagus record. Now `_rankAs['turnip']` reads the weighed lines' answer (Foundation 2747674; one piece-table row, 120 g, FNDDS 2709809's own "1 whole"), `_rankAs['portobello mushroom caps']` the counted caps' (SR 169255), the bone-in turkey thigh is a skin MOVE key as the chicken thighs are (both spellings rank the skin-on SR 171533; `_skinlessRecords` gains 171533 → 174518, so a skinned line moves to the meat-only record and a decision on it decides 171533), and 'assertive greens' reads the cached 'kale' answer as a flagged stand-in (Foundation 323505, v119's stemmed share 0.64). PART C, the rinsed cure — the class the v120 gate found and the 2026-11-19 design pass measured: every line of a cure a step rubs or spreads on the food and a LATER sentence rinses off is 0 g "discarded in cooking" (`_rinsedCureLines`, asked by one wrapper over the shipped `discardedMediumOf` body only where that body gives no medium), an extension of the owner's 2026-10-01 rinsed-cure ruling under the standing matcher authorization; and C11, the owner's ruling of 2026-11-19: a paste scraped off the food STAYS COUNTED and says "approximate (scraped off the food — how much clings is not written)" (`_scrapedOffLines`, the approved wording). No table kind, no hold reason, no app code, no FDC request, no raw-line grammar. THE ROWS (the replay on snapshot 33 against the v121 set, both orders byte-identical, calls 0): farmhouse-vegetable-and-barley-soup|16 2709809 → 2747674 (33.60 → 40.78 kcal), spaghetti-with-quick-mushroom-ragu|3 2003598 → 169255 (59.02 → 49.90), quick-cooked-tough-greens|1 "Asparagus, green, raw" → "Kale, raw" (907.18 g, 213.45 kcal → 580.60 g, 203.21), turkey-thigh-confit-with-citrus-mustard-sauce|5 its confidence alone (0.545714 → 0.962857); ten rows to 0 g — the confit's onions, thyme, curing salt, sugar and pepper (|0–|4) and new-englandstyle-home-corned-beef-and-cabbage's rubbed spices (|1–|5), −419.25 kcal; nine rows gain the note — miso-marinated-salmon|0–|3, steak-tacos|0 |3 |4 |5, gravlax|4. THE LABEL: the confit 500.72 → 439.59 kcal a serving and 3,269.76 → 355.06 mg sodium (its 45.10 g of curing salt is rinsed off); the corned beef 584.11 → 577.55 kcal; the other three recipes by less than 2 % in kcal (the greens' sodium 13.21 → 84.56 mg a serving: kale for asparagus). THE PERSON PATH: on the base a Confirm with apply-to-all on either spelling re-pointed the key's other row (up to −774.74 kcal on the turkey pair); on the tip none does. THE BATCH (wf_6e8e1bcf-45d: a fixer, two verifier rounds and one closer on claude-opus-5-5; 1,323,285 tokens): the fixer built both parts and its return was cut short while its person sweeps ran; verifier round 1 FAIL on two HIGH — the docs block not inserted, and one stale census pin (the three fixture details the batch adds) that left the server suite red — and three LOW (an unpinned set-aside arm, two unpinned turkey crossings, two sentences still stating the old rules); the closer fixed the five, added four person-path pins and ran GATE-P (sw5–sw13: every base-to-tip difference a moved row or R3's person path); round 2 PASS with zero defects. TWO RULINGS at the gate: the confit's thyme sprigs (0 g on both sides, "not measured" → "discarded") are ACCEPTED — they are part of the rinsed cure; the note lands on NINE rows, not the eleven told to the owner on 2026-11-19 — steak-tacos|1 "scallions" and steak-tacos|2 "jalapeño" are not the names the matcher gives those lines, so the step does not name them — ACCEPTED and stated: naming a line by its own item words belongs to the adjustment round the YAML ingredient fields bring; the mockup's reach note is corrected. STATED, not built: cures patted dry and never rinsed (gravlax's sugar, salt and brandy 348.39 kcal; smoked-pork-loin-with-dried-fruit-chutney|0 377.05) stay counted; pepper-crusted-beef-tenderloin-roast|3's strained oil and jerk-chicken|18–|20's smoke-packet herbs are the backlog after the deploy; three limits of the note's vessel words measured at the gate (a food beginning with "pot" or "pan" reads as a vessel; "off the grill" and "off the small bowl" do not), no corpus row, note only; one limit of the zeroing reader measured at the gate — a spread … over / on that is no cure ("Spread pecans on rimmed baking sheet …"), in a step that has named the food and before the rinse, zeroes the lines it names — no corpus line is zeroed by one, but one corpus sentence has the shape and names no line (crisp-skin-high-roast-butterflied-turkey-with-sausage-dressing's "Spread the bread in an even layer on two rimmed baking sheets …", in the step that begins "While the turkey brines,"): a later engine batch, due before any change to how a step names a line. THE OWNER GATE: the replay re-run, byte-identical to verifier round 2's, and a worktree of the base replays the v121 set; every moved row listed by a script of the gate's own against the design's adjudication (each zeroed row RINSED, each noted row SCRAPED or the tacos' set-aside paste) and read against its recipe's steps; the energy and the sodium measured again on the gate's own two replayed databases (5 of 1,342 scopes differ); 112 own single-site mutants of engine.dart, each diff read before its result — against the batch's test file 30 killed and 82 SURVIVED, none deciding a corpus row (the batch pinned each word list by one word): PINNED BY HAND in five tests of 76 synthesized cases; ONE LIB CORRECTION by hand, from a survivor — the batch stopped the spread's read for over / on at the sentence's next period, which a period inside a sentence also is (hand-edit verifier round 1 measured the cookbook's own "1 (14.5-ounce) can" print losing the application): `_appliesCure` now reads to the end of its sentence, pinned, and the replay on the corrected tree is byte-identical; after both, 104 of the 112 die by a value, each newly killed one by a case of its own gate, and eight survive, stated and not pinned (two replayed alone and the six vessel words both lists hold replayed together, each byte-identical to the tip's). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,776 ~4 (the base's +3,706 ~4 plus the 70 tests of nutrition_v122_test.dart), salt_shared +265, app +674; analyzers clean; the 39 changed or new server test files load without the corpus. Docs: docs/API.md "Matcher v122" and its dated notes (v21's rank-as list, v35's portobello sentence, v38's turnip sentence, v116's THREE SPELLING KEYS, v119's STATED sentence, the Q2 (c) home-corned passage, the v120 gate bullet's cure sentences); docs/mockups/v121-removed-copy.html (string 1 built; the reach note; string 3's button withdrawn — that card has no Confirm button, a corrected card awaits the owner); docs/IMPLEMENTATION.md.
- **2026-11-19 — The removed-cure design pass, the orchestrator's ruling on it, and the owner's two answers of the day (no code; matcherVersion and every stored row unchanged).** Matcher v120's owner gate had found lines the label counts although the steps take them off the food. THE DESIGN PASS (wf_b8a9ce94-e35: 18 agents on claude-opus-5-5, 2,988,327 tokens; reading and python only — three scanners with different nets over all 1,198 recipes and their sections, a merge, two independent lenses per chunk, an adjudicator-designer, a critic with seven nets of its own; archive `.claude/diag/2026-11-19/cure/`): 305 candidate lines in 100 recipes or sections, every one read against its steps; the critic found no counted member the list lacks, and every figure reproduced. THE CLASS on the v120 rows: RINSED and still counted — 9 rows in 2 recipes, 419.25 kcal (turkey-thigh-confit-with-citrus-mustard-sauce |0 |2 |3 |4, new-englandstyle-home-corned-beef-and-cabbage |1–|5); SCRAPED off dry and counted — miso-marinated-salmon |0–|3 583.69 kcal (28.12 % of its figure a serving), steak-tacos |0–|5 540.46 (19.75 %; two tablespoons of the paste are set aside and eaten), gravlax |4 3.83; a cure patted dry and never rinsed — gravlax |0 |1 |3 348.39 kcal, smoked-pork-loin-with-dried-fruit-chutney |0 377.05; a whisked brine the chicken is lifted from wet — grilled-boneless-skinless-chicken-breasts |2–|5 145.18. RULED BY THE ORCHESTRATOR under the standing matcher authorization and reported to the owner as an EXTENSION of their 2026-10-01 rinsed-cure ruling (the largest row is a vegetable, not a co-solute): every line of a cure a step rubs or spreads on the food and a later sentence rinses off counts 0 g discarded, as the cure's salt already does — to be built in the next batch (the turkey confit 500.72 → 439.59 kcal a serving, the corned beef 584.11 → 577.55, by the design's python port: the batch's replay is the proof); the patted-dry cures stay counted by that ruling's own negative. THE OWNER'S ANSWERS (2026-11-19, in chat): (1) a paste or marinade SCRAPED off the food — asked with the two recipes' figures and three options — "go with your recommendation": it STAYS COUNTED and gains an "approximate" note (the owner's 2026-09-28 marinade ruling extended to a scrape); (2) the wording mockup `docs/mockups/v121-removed-copy.html` (three strings on real rows) — "approved": the row note "approximate (scraped off the food — how much clings is not written)" (11 rows in 3 recipes; not built yet), Matcher v121's salt clause "· not counted: {amounts} the steps drain off or discard" as built, and a review reason of its own for a meat the recipe simmers and then discards — "Cooked in the pot, then discarded — the fat and juices it leaves behind are eaten, and how much is not written", button "Confirm (discarded)" (seven held rows; an app change, not built yet). FOUND OUT OF CLASS, backlog after the deploy: pepper-crusted-beef-tenderloin-roast|3 counts the 6 tablespoons of oil its steps strain off and discard (756.00 of 1,134.00 kcal; 14.00 % a serving); jerk-chicken |18–|20, smoke-packet herbs counted (71.37 kcal). Still owed as mockups: "per loaf / per batch" on the label, the "≥" mark for a partial label line.
- **2026-11-19 — Matcher v121 (batch M108, prep52 chain P9 E1 — measured step salt behind the seasoning zero rule; matcherVersion 106 → 107; 150 salt rows — 149 in 148 recipes and one in a section — become food rows on SR 173468, 799.00 g; SODIUM only: no energy moves, no recipe status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** What audit 7 found: the label undercounts sodium — an ingredient line with no amount ("Table salt", "Salt and pepper") was zeroed as "Seasoning to taste" even where a step prints a measured amount ("Stir in 1 teaspoon salt"). What the batch builds (docs/API.md "Matcher v121"), engine.dart and matcher.dart: such a line whose steps print amounts is a food row on "Salt, table" at those amounts (`measuredStepSalt`; the shipped step-print reader R-H1 run with the form `salt`, guard (i) by naming); a print the steps lose is dropped and named in the basis (`_lostSaltPrint`, per print: pasta or blanching water that is drained, a soak, a squeeze, a dredge station with its crumbs, a skin that is discarded, a liquid remainder kept for another use or discarded); a line every print of which is lost, a coat station's dip and a line or print a shipped medium rule owns stay the 0 g rule row. No table, no new hold reason, no app code; one new basis clause. HOW IT GOT HERE: run 1 (wf_f2303f22-65e, 1,130,307 tokens) STOPPED — the design's premise that the shipped medium reader keeps pot and brine salt out was false (it caught 2 of 254 read rows) and a dip-station salt moved energy; a RULING PASS (wf_ba3880c0-c1b: 11 agents, 1,765,276 tokens) read every one of the 167 candidate rows against its steps by two independent lenses, adjudicated them (EATEN 133 rows 746.06 g, PARTLY 21, NOT EATEN 13) and measured three variants by replay; the orchestrator RULED the per-print variant with two narrowings — (c') a coat word alone is no dredge station, (e') a discarded remainder must name a liquid — and SEVEN partly-eaten rows counted whole and stated (54.43 g, about 51 g of it not eaten: no source gives the share and no narrow test reaches them); run 2 (wf_52a8e048-590: fixer and three verifier rounds with two closers; 941,827 + 506,043 tokens as the two launches reported them) built it — round 1 FAIL on three LOW (one unpinned gate, pinned on a synthesized line; the sodium by reading kind missing from the docs; a shortened slug and a load count), round 2 FAIL on one LOW in the text, round 3 PASS with zero defects. THE ROWS (the replay on snapshot 33 against the v120 set, both orders byte-identical, calls 0): 149 rule rows `confirmed` → `auto` on 173468 and brazilian-shrimp-and-fish-stew-moqueca|8 0.00 → 9.02 g; tamales|10, the routed row, restates its section's 3.00 g; the kcal column moves on no row. Against the adjudication: 128 rows at their whole eaten reading, 12 at exactly their eaten prints, the seven ruled rows, three eaten rows at fewer prints; 0 counted prints the adjudication calls lost. THE LABEL: sodium a serving rises on 149 recipes by a median 327.02 mg (largest roasted-cornish-game-hens 294.44 → 2,038.55 mg); 67 recipes more than double. STATED, not built: 36.80 g of eaten salt the test refuses (vietnamese-beef-pho|9, mushroom-bisque|3 and four more); the whole-line medium refusal's 85 rows, 43 of which hold eaten prints (a per-print rescue is a later batch); a "salt and pepper" line counts its salt only; E2 — the six divided pot or bath salt rows stay held (the owner's OQ5, asked 2026-11-18, unanswered). THE BASIS CLAUSE "· not counted: {amounts} the steps drain off or discard" (15 rows) was APPROVED by the owner on 2026-11-19 by mockup (`docs/mockups/v121-removed-copy.html`, added with this commit). THE OWNER GATE: the replay re-run, byte-identical to the fixer's final and verifier round 3's; the adjudication and the sodium each measured again by scripts of the gate's own (the sodium on its own base and tip replays); eight own single-site mutants, each diff read before its result — seven killed by a value, one SURVIVED the v121 file and the whole-library replay (byte-identical): (e')'s liquid words narrowed to `sauce` and `liquid`, the two on which a corpus sentence decides a seasoning-salt print (the corpus names `broth` and `water` in one such sentence each — braised-turkey, foolproof-spaghetti-carbonara — and neither follows a seasoning-salt print), so `broth`, `marinade`, `brine` and `water` were unpinned — pinned by hand on a synthesized step per word, the mutant re-run and killed by a value, and four more mutants each dropping one word die each at its own word. A chain script bug found on the way: its stop check matched the word STOPPED anywhere in an agent's first 300 characters and the fixer's return began "BUILT (not STOPPED)", so the chain ended after one verifier round — fixed (the first word only) and the same run resumed from its cached stages. Suites at the gated tree (run whole after the last change to a lib or test file): server +3,702 ~4 (the base's +3,667 ~4 plus the 35 tests of nutrition_v121_test.dart), salt_shared +265, app +674; analyzers clean; the 36 changed or new server test files load without the corpus. Docs: docs/API.md "Matcher v121", the dated notes on the "Seasoning to taste" paragraph and R-H1's "out of reach by construction" sentence; docs/mockups/v121-removed-copy.html; docs/IMPLEMENTATION.md.
- **2026-11-19 — Matcher v120 (batch M107, prep52 chain P8 — a counted piece beside a printed volume; matcherVersion 105 → 106; 33 rows in 28 recipes and 2 sections move, +889.66 kcal, and three dependent rows with them, +992.89 in all; no status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** What audit 7 found: three onion lines that print a count AND a volume ("6 medium onions, sliced thin (about 7 cups)"), each more than 15 % low — the count weighed at the piece table's size while the line's own volume, on the SR sibling's cup, says more. What the batch builds (docs/API.md "Matcher v120"), engine.dart only: the shipped clove reader of v84 (C3a) generalised and renamed — `_pieceVolumeOnSibling(line, own)` lets a `volumeSiblings` record's PIECE reading give way to the sibling's cup for any counted piece whose count carries no unit, with C3a's second-count guard `_countBeforeParen` kept as shipped; its two readers are `lineGrams` and `gramsFor`'s sibling fetch. No new reader, no table, no raw-line grammar, no piece-table change (the owner's Q9 (a) onion sizes stay for a line that prints no volume), no hold reason, no app copy. RULED BY THE ORCHESTRATOR under the standing matcher authorization and reported to the owner: the design's OQ2 = (b), which re-opens prep51's C3b (onions and every other sibling had kept their count). THE ROWS (the replay on snapshot 33 against the v119 set, both orders byte-identical, calls 0; grams, gram source `piece` → `portion`, basis and kcal alone move): yellow onion 790646 on SR 170000's cup, 19 rows, +748.60 kcal (hungarian-beef-stew|7 "6 medium onions, minced (about 6 cups)" 660.00 → 960.00 g); red onion 790577, 4 rows, +45.65; carrot 2258586 on SR 170393, 4 rows, +86.82; celery 2346405 on SR 169988, 4 rows, +6.86 (two fall: classic-tuna-salad|1 40.00 → 25.25 g, shrimp-salad|8 40.00 → 33.67 g); jalapeño 2747661 on FNDDS 2710096, 2 rows, +1.73. Three dependents through documented mechanisms: two routed rows restating their sections' moves (classic-roast-stuffed-turkey|7, cheesy-nachos-with-guacamole-and-salsa|5) and falafel|11's frying oil (21.64 % of a raw mix 25.00 g heavier: 86.69 → 92.10 g). Per serving 28 recipes move, none by more than 5 %: turkey-thigh-confit-with-citrus-mustard-sauce 481.09 → 500.72 (+4.08 %), smothered-pork-chops 446.66 → 464.00 (+3.88 %), summer-vegetable-gratin 245.02 → 252.94 (+3.23 %), hungarian-beef-stew 647.92 → 666.92 (+2.93 %). Notes, calls and the buckets are unchanged. STAYS, each pinned: the guard's 14 rows (a second count before the paren — potatoes-lyonnaise|1 keeps 150.00 g where its line prints about 3 cups; a "½-inch" cut reads as a second count too) until the YAML rework's fields replace the raw-line regex; a count carrying a unit (the clove, the head); a printed weight; the 21 rows on a record with no sibling. THE BATCH (wf_c218adbc-dc8: a fixer, three verifier rounds and two closers on claude-opus-5-5; 1,220,524 tokens): round 1 FAIL on two LOW (a v84 cost sentence left without a dated note; the property did not loop the off-sibling rows); round 2 FAIL on one MED — the new off-sibling pin compared against a cache of five sibling details, so a mutant giving the cucumber record the cabbage's sibling passed the whole server suite while moving grilled-chicken-souvlaki|3 150.00 → 44.50 g in the replay: the branch now caches every sibling detail (24 distinct), and that mutant and three more die by a value; round 3 PASS with zero defects. Shipped tests re-pinned: 51 comments in 36 server files; no contract golden and no fixture moves. THE OWNER GATE: the replay re-run, byte-identical to the fixer's final and verifier round 3's; all 36 rows read against their lines and, for the 28 recipes, against every step sentence that strains, discards, rinses, drains or removes. ONE moved row is counted where its steps take it out of the dish — turkey-thigh-confit-with-citrus-mustard-sauce|0 "3 large onions, chopped coarse (4¾ cups)" is the CURE: step 1 processes it with the thyme, the curing salt, the sugar and the pepper and spreads the mixture over the thighs, step 2 reads "Remove thighs from onion mixture and rinse well". It was counted at v119 (450.00 g, 171.00 kcal) and is at v120 (760.00 g, 288.80), beside the curing salt (45.10 g), the sugar (18.00 g, 69.30 kcal) and the pepper (3.45 g, 8.66 kcal): `_rinsedCure` is read for a salt or sugar head alone (one a step rubs on, with a later sentence that begins with the rinse), so the onion and the pepper are outside it, and this cure's salt and sugar are spread as a processed mixture and rinsed in the middle of a sentence. Not this batch's and not fixed in it; the batch's largest per-serving move is this row's. The class is wider than this recipe — the gate first wrote that a scan found no second recipe, and hand-edit verifier round 1 refuted it; each row measured on both sets, none moved by this batch: new-englandstyle-home-corned-beef-and-cabbage's rubbed spices |1–|5 are counted (19.88 g, 52.49 kcal) though step 3 reads "Rinse brisket and pat it dry"; miso-marinated-salmon's marinade |0–|3 counts 583.69 kcal though step 2 reads "scrape miso mixture from fillets (do not rinse)"; steak-tacos's herb paste |0–|5 counts 540.46 kcal though step 3 reads "Scrape the herb paste off the steak" (step 1 sets 2 tablespoons of it aside for the sliced steak). A cure, rub or paste the steps rinse or scrape off is OWED as a batch of its own before the deploy, after a design pass that measures the class. pasta-with-streamlined-bolognese-sauce|2 "½ small carrot … (about ½ cup)" is the book's own print (read in the EPUB): the volume is read, as ruled. Every class row derived again by a script that parses no amount (33 rows, 0 mismatches). Five own mutants, each diff read before its result: three killed by a value; two survived both test files — a count the record's own per-item portion sizes giving way to the sibling's cup too, and the unit gate narrowed to the clove and head units — and each differs on no corpus line (the whole-library replay under each byte-identical to the tip's; a probe of every corpus line holding a count and a volume, 418 lines, on each of the 25 sibling-keyed records reads the same 10,450 results): stated, not pinned — no ruling says what such a line weighs. Hand edits: three wordings ("an unsized onion" in matcher.dart's version note, a test comment and the v120 block's PINS clause — a sized count moves too), no lib code; in the v120 block the Per-serving clause on the confit, "both sides together" twice under GATE-P, the gate bullet and the last two sentences of STATED; a dated note on the Q2 (c) passage (the home-corned brisket); this entry and the commit message — verified by agents before the commit (the rounds, their findings and token counts: .claude/diag/2026-11-16/prep52/m107/owner/, closes_r*.md and hv_usage.txt). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,667 ~4 (the base's +3,645 ~4 plus the 22 tests of nutrition_v120_test.dart), salt_shared +265, app +674; analyzers clean; the 37 changed or new server test files load without the corpus; after the last docs edit the docs-reading files and nutrition_v120_test.dart re-run: server +812 ~1, salt_shared +8, app +74. Docs: docs/API.md "Matcher v120", the dated notes on v84's C3a passages and on the Q2 (c) passage; this entry. NEXT: P9 (measured step salt; batch M108), then the spelling / record batch (turnip, portobello cap, turkey thigh, 'assertive green' onto kale), a batch for the cures, rubs and pastes the steps rinse or scrape off (a design pass first), the label batches PB1 / PB2, ONE deploy — which must first seed the live database with live step L55's eight details and four searches.
- **2026-11-19 — Matcher v119 (batch M106, prep52 chain P7 — shell and produce refuse; matcherVersion 104 → 105; 98 rows in 89 recipes and 3 sections move, −2,579.89 kcal; no status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** What audit 7 found: weights counted gross where the line itself says the cook removes a part. What the batch builds (docs/API.md "Matcher v119"), grams.dart's yield tables and their readers only — no new reader, no table kind, no raw-line grammar, no hold reason, no app copy: S5 — "…, shells (removed and) reserved" is bought in the shell (`boughtInShell` gains one alternation and `buysRefuse` reads it), so seven shrimp lines count the shipped AH-102 item 2333 share, 0.81; S6 — eleven `produceYields` figure rows over fifteen records, each a prep word in the line's tail after a weight in its head and a share from the re-obtained USDA AH-102: kale 'stemmed' 0.64, edible-podded peas 'trimmed|strings removed|snapped' 0.94, iceberg 'cored' 0.93, green peas 'shelled' 0.38 (the design's four), asparagus 'trimmed' 0.53, snap beans 'trimmed' 0.88, tomatoes 'cored' 0.88 (three records), mushrooms 'trimmed' 0.97 (three records), radish 'trimmed' 0.92, napa cabbage 'cored' 0.93, mustard greens 'stemmed|trimmed' 0.93 (the brief's seven). RULED TO STAY GROSS by the brief, each pinned as a negative: shiitake, Swiss chard and spinach (no AH-102 row is their stems), the fava beans on an in-pod record (a record question). THE ROWS (the replay on snapshot 33 against the v118 set, both orders byte-identical, calls 0; grams, basis and kcal alone move): shrimp 7 rows, −659.27 kcal; kale 6, −317.93; edible-podded peas 4, −16.42; iceberg 1, −1.29; green peas 1, −227.79; asparagus 12, −617.59; snap beans 13, −271.76; tomatoes 22, −357.47; mushrooms 24, −59.26; radish 2, −14.52; napa 4, −21.59; mustard greens 2, −15.00. Per serving, 12 recipes move by more than 5 %: broiled-asparagus 56.58 → 39.86 (−29.55 %), pan-roasted-asparagus 149.85 → 116.40 (−22.32 %), fava-beans-with-artichokes-asparagus-and-peas 211.98 → 165.65 (−21.86 %), stir-fried-asparagus-with-shiitake-mushrooms −13.10 %, blanched-green-beans −12.00 %, braised-greens-with-bacon-and-onion −11.26 %, shrimp-cocktail −8.18 %, ultimate-shrimp-scampi −7.59 %, shrimp-fra-diavolo −7.40 %, grilled-tomatoes −6.92 %, roasted-green-beans −6.57 %, buttery-spring-vegetables −5.68 %. Notes, calls and the buckets are unchanged. THE BATCH (wf_016a1ed7-65d: a fixer, three verifier rounds and two closers on claude-opus-5-5; 1,272,344 tokens): round 1 FAIL on one LOW — the placement of `buysRefuse`'s new shell arm after its exclusions was a gate no pin read (pinned on a synthesized line); round 2 FAIL on one LOW in the text; round 3 PASS with zero defects. Shipped tests re-pinned: 70 comments in 42 server files; two contract goldens regenerated; two FDC details (2710823, 2346400) added to the fixtures. THE OWNER GATE: the batch's replay re-run, byte-identical (99 rows then), and all 99 rows read against their recipes. Three rulings: (RO1) MY BRIEF ruled the asparagus words 'trimmed', 'tough ends …' and 'stemmed' without reading the rows they reach — 'stemmed' reached one row only, quick-cooked-tough-greens|1, a line of kale, collards or mustard greens the matcher lands on the asparagus record (907.18 → 480.81 g, 213.45 → 113.13 kcal): asparagus reads 'trimmed' alone, the row stays at its v118 value and is a negative pin; its record is the defect and joins the spelling / record batch owed before the deploy; (RO2) roasted-radishes-with-yogurt-tahini-sauce|12 is weighed with greens the recipe eats, so the 8 % trim also comes off the greens: kept, stated; (RO3) spring-vegetable-pasta|1's reserved ends are simmered in the broth and strained out: deducted, stated. Five own single-site mutants of the batch's tree — each of the four engine readers of the widened `boughtInShell` reading v118's test, and the clause read only on a line naming shrimp — survived its 25 tests with the whole-library replay byte-identical under each: all 8 corpus rows carrying the clause sit on 175179, so only a person's verb reaches those sites. A closer and two delta verifier rounds (wf_aff10343-6e9: four agents on claude-opus-5-5; 759,278 tokens) applied the rulings and pinned the sites on a pick with apply_to_all on the 'jumbo shrimp' key and on a synthesized line; round 1 FAIL on one MED and two LOW, round 2 FAIL on one LOW in the text. They reported two things the gate had expected otherwise: a person's OWN pick on a reserved-shell line is stored with no hold (the gate expected `in_shell`) — RULED KEPT under the standing authorization: it is what every shipped in-shell line's pick does (a person's decision clears the hold; a record with no shell row counts at its gross weight, flagged approximate), pinned by hand on shrimp-cocktail|0 and the shipped shell-on line; and, not this batch's (the same at 4c32d05), a Confirm with apply_to_all leaves a same-key row already on the confirmed record at its stored confidence (0.953333) until its next compute writes 1.000000 — no grams, record, hold or energy differ: backlog. The final tree: the replay byte-identical to both delta verifiers'; every moved row checked by an independent script that parses no line (v118 grams and kcal × the record's ruled share, 0 mismatches of 98); nine own mutants, each diff read before its result, each killed by a value. Hand edits after the delta verifiers: one lib COMMENT rescoped (`boughtInShell`'s doc: "a person's own pick of such a record"), no lib code; two tests (the own-pick pins); the v119 block's PINS, MUTANTS and STATED sentences and its gate bullet; this entry and the commit message — verified by agents before the commit (the rounds, their findings and token counts: .claude/diag/2026-11-16/prep52/m106/owner/, closes_r*.md and hv_usage.txt). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,645 ~4 (the base's +3,615 ~4 plus the 30 tests of nutrition_v119_test.dart), salt_shared +265, app +674; analyzers clean; the 43 changed or new server test files load without the corpus; after the last docs edit the docs-reading files and nutrition_v119_test.dart re-run: server +820 ~1, salt_shared +8, app +74. Docs: docs/API.md "Matcher v119", its produce table and the dated note on the shell rule; this entry. NEXT: P8 (a counted piece beside a printed volume; batch M107), then P9, the spelling / record batch (turnip, portobello cap, turkey thigh, and 'assertive green' onto kale), the label batches PB1 / PB2, ONE deploy — which must first seed the live database with live step L55's eight details and four searches.
- **2026-11-18 — Matcher v118 (batch M105, prep52 chain P6 — portion and density figures; matcherVersion 103 → 104; 157 rows in 139 recipes move, −1,051.20 kcal; no status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** What audit 7 found: figures no source gives sizing lines. What the batch builds (docs/API.md "Matcher v118"), five table changes in grams.dart and one sibling read, no new reader and no raw-line grammar: W4 — a slice of supermarket French or Italian bread on its record's own slice (SR 174913, 29 g) before the 50 g fallback, and the remaining 454 g loaf flagged approximate; S8a — fresh ginger on its record's spoon (SR 169231, 2.0 g a teaspoon) in place of an unsourced 0.54 g/mL, and 6 g an inch for 8; S8c — gelatin by the spoon at the corpus's own print (¼ ounce to 2 teaspoons, 0.7190 g/mL) in place of USDA's "envelope (1 tbsp)"; S8b — instant espresso and coffee powder at 2.0 g a teaspoon in place of an unsourced 0.43 g/mL; S7a — whole, torn or loose mint leaves by the volume on SR 173474 "Peppermint, fresh" ('2 tbsp' 3.2 g, 25.6 g a cup), the chopped lines staying on spearmint's own spoon (91.2 g a cup). RULED BY THE ORCHESTRATOR under the standing matcher authorization and reported to the owner in chat (2026-11-18), the design's two open figures settled by live step L55's answers: the espresso at the two labels' teaspoon (FDC Branded 2059824 DeLallo and 2503093 Ferrara each print 1 tsp = 2.0 g), not the regular instant coffee record's 1.0 g; the mint on the peppermint record's own portion, so no cross-food stand-in was needed; and the loaf's flag (the design's OQ11). THE ROWS (the replay on snapshot 33 against the v117 set, both orders byte-identical, calls 0): W4 3 rows, −1,033.41 kcal (breakfast-strata-with-spinach-and-gruyere|0 450.00 → 261.00 g; acquacotta-tuscan-white-bean-and-escarole-soup|16 500.00 → 290.00 g; the bruschetta loaf's basis alone); S8a 81 density rows, −140.24, and 11 per-inch rows, −30.40; S8c 32 rows, +318.32 (buttermilk-vanilla-panna-cotta-with-berries-and-honey|1 4.67 → 7.09 g); S8b 17 rows, −13.27 (tiramisu|2 9.54 → 9.00 g); S7a 8 rows, −158.74 (thai-grilled-beef-salad|11 136.80 → 38.40 g); and five dependents, +6.54 together, each through a documented mechanism — four routed rows restating a child's move and the lumpia's frying oil. Per serving, two recipes move by more than 5 %: the breakfast strata 592.02 → 510.44 (−13.78 %) and the acquacotta 530.84 → 462.85 (−12.81 %). Notes and the buckets are unchanged; 125 recipes' figures and 22 sections' move. THE BATCH (wf_d77dcd28-3c2: a fixer, three verifier rounds and two closers on claude-opus-5-5; 1,365,038 tokens): round 1 FAIL on two unpinned gates of the new mint arm, each a surviving mutant that changes behaviour (two cut words no pin read; the sibling's fetch asked for a sprig line — a corpus line, berry-fool|8), and one LOW; both pinned, five mutants killed by a value; round 2 FAIL on two LOW in the text; round 3 PASS with zero defects. Shipped tests re-pinned: 157 comments in 60 server files; six contract goldens regenerated; one FDC detail (173474) and one search added to the fixtures. THE OWNER GATE: the replay re-run — byte-identical to the fixer's final and verifier round 3's; every moved row checked by an independent script that parses no line (151 rows each at their v117 grams × their class's ratio and their record's energy, 0 mismatches; the six others the four routed rows, the frying oil and the loaf's basis); eight own mutants, each diff read before its result: five killed by a value of the batch's pins; two survived and differ on no corpus row (the whole-library replay byte-identical under each) — pinned by hand, re-run and killed by a value; the eighth equivalent by construction. No lib file was hand-edited. The hand edits — two expectations added to one test, the gate's bullet in docs/API.md, this entry and the commit message — were verified by agents before the commit (the rounds, their findings and their token counts are in the archive: .claude/diag/2026-11-16/prep52/m105/owner/, closes_r*.md and hv_usage.txt). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,615 ~4 (the base's +3,590 ~4 plus the 25 tests of nutrition_v118_test.dart), salt_shared +265, app +674; analyzers clean; the 61 changed or new server test files load without the corpus; after the last docs edit the docs-reading files, nutrition_v118_test.dart among them, re-run: server +774 ~1, salt_shared +8, app +74. Docs: docs/API.md "Matcher v118" and its dated notes on the per-inch, crystallized-ginger and instant-espresso passages; this entry. NEXT: P7 (shells and produce refuse; batch M106), then P8, P9, the spelling batch, the label batches PB1 / PB2, ONE deploy — which must first seed the live database with live step L55's eight details and four searches.
- **2026-11-18 — Matcher v117 (batch M104, prep52 chain P5 — the strain and discard step readers; matcherVersion 102 → 103; six rows in four recipes move, −1,258.09 kcal; one recipe `complete` → `partial`; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** What audit 7 found: lines the steps strain out or discard still counted. What the batch builds (docs/API.md "Matcher v117"), four changes to the shipped step readers, no new reader and no raw-line grammar: S1a — a chile line's strain head (`_strainHeadOf`: `headNounOf` maps 'chile' to 'pepper', so the strained-solids class never saw a chile); S1b — "transfer the … mixture to" a pot carries a processor's lines as "add the … mixture" does (`_addsMixture`, a hyphenated mixture word too); W1-D — a bone-in wing a step discards by name reads as cured pork does (`_discardedPartHeads`: 0 g from a skimmed pot, else HELD — its rendered fat stays in the dish in a share no source gives); W1-E — ground stock meat is "named again" after its strain only by a sentence that names no bone-in part (`_boneInWord`). THE ROWS (the replay on snapshot 33 against the v116 set, both orders byte-identical, calls 0; each derived by hand and read against the recipe's own steps): caldo-de-siete-mares|0 "3 dried ancho chiles" 51.00 g, 143.31 kcal → 0 (pulsed coarse with the aromatics into the mixture the broth strains); chinese-style-barbecued-spareribs|0 ginger 48.00 g, 38.40 kcal and |1 garlic 24.00 g, 34.32 kcal → 0 (processed, transferred to the pot, the braising liquid strained); best-chicken-stew|3 "1 pound chicken wings" 226.80 g, 391.89 kcal → HELD `discarded_medium`, no grams ("Discard wings"; nothing skims the pot): the recipe goes `partial`; hearty-chicken-noodle-soup|1 "1 pound ground chicken" 453.59 g, 648.64 kcal → 0 (strained with the stock), and its DEPENDENT |0, the tablespoon of oil under the ruled browning-fat plan, 6.89 → 6.72 g (62.01 → 60.48 kcal: the plan sizes it from the heaviest counted meat row, now the breasts). Per serving: caldo 423.54 → 399.66, the spareribs 832.71 → 820.59, the stew 538.53 → 473.22, the soup 501.29 → 338.75. Nothing else moves: every other row, sections and notes byte-identical, 0 person rows; the buckets move by the held wing alone. THE BATCH (wf_8972b031-144: a fixer, three verifier rounds and two closers on claude-opus-5-5; 1,302,332 tokens): round 1 FAIL on one MED and two LOW — the MED: the chile helper's third site (`_keptSolidsOf`) half-built — its class test read the strain head and its mentions the plain 'pepper', so a chile line could share a kept part through black pepper's mention; the fixer's stated survivor there was not equivalent (the verifier's input: garlic 6.54 g and the chile 1.69 g, against 8.19 g and 7.00 g) — fixed in the lib and pinned by a property over every corpus recipe; the LOW: one measured guard misnamed and the guard of each unmoved look-alike row not stated (measured row by row and written); round 2: every close holds, GATE-P not re-run after that hunk — closer 2 ran it, line for line the round-1 tip's; round 3 PASS with zero defects. FOR THE OWNER, not built (a wording needs a mockup first): the held wing reads the shipped `discarded_medium` copy, "Looks like a cooking medium the recipe discards (frying oil, a brine, a soak, cheese-making milk, drained cooking water)", as the held cured pork and stock meat already do — owed with the other label mockups. THE OWNER GATE: the replay re-run — byte-identical to the fixer's, closer 2's and verifier round 3's; the six rows derived again; twelve own mutants, each diff read before its result: nine killed by a value of the batch's pins, three survived — the chile word read off the raw line, the bone-in word read in the mention's whole step, the discarded part read off the raw text — each differing on no corpus line (the counts: docs/API.md) and each pinned by hand on a synthesized line, re-run and killed by a value; the hand-edit verifier's two further neighbours likewise. One line of a lib comment was corrected by hand (the anchos are pulsed coarse, not into a paste); no lib code was hand-edited. The hand edits — the three pins, that comment line, the gate's sentences in docs/API.md, this entry and the commit message — were verified by agents before the commit (the rounds, their findings and their token counts are in the archive: .claude/diag/2026-11-16/prep52/m104/owner/, closes_r*.md and hv_usage.txt). Suites at the gated tree (run whole after the last change to a lib or test file): server +3,590 ~4 (the base's +3,512 ~4 plus the 78 tests of nutrition_v117_test.dart), salt_shared +265, app +674; analyzers clean; the 25 changed or new server test files load without the corpus; after the last docs edit the docs-reading files, nutrition_v117_test.dart among them, re-run: server +708 ~1, salt_shared +8, app +74. Docs: docs/API.md "Matcher v117" and its dated notes on the strained-solids, Q17, v85 and v96 passages; this entry. NEXT: P6 (portions and density; batch M105), then P7–P9, the spelling batch, the label batches PB1 / PB2, ONE deploy.
- **2026-11-18 — The key-split design pass, the orchestrator's two rulings on it, and Matcher v116 (the design pass and the batch ran 2026-11-17, the owner gate closed 2026-11-18; batch M103, prep52 — the owner's "same kind only": the decision key of a line naming `unbleached` carries the word; matcherVersion 101 → 102; ONE stored column moves — `ingredient_matches.item_key` on the 172 rows naming the word, in 161 recipes; no energy, grams, record or status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end).** THE RULING IT BUILDS (the v115 entry below): asked with v115's measured figures — one Confirm on either flour kind re-pointed the other — the owner chose **"Same kind only"**. THE DESIGN PASS (wf_7db1af2f-7a3: eight agents on claude-opus-5-5 — a code map of every site where the decision key is made, stored, read, compared or shown; a census of the kinds; a measurement on the v115 replayed database; two designs; a synthesis; a critic; the final — 1,804,807 tokens; archive .claude/diag/2026-11-17/keysplit/, the spec final/design_v2.md): of the 16 ingredient keys whose rows land two records, flour is the only one a ranking flag splits. Twelve are MOVE keys (skin, shell, can liquid, trim — whole chicken, both bone-in chicken thigh keys, boneless strip steak, chickpea, bone-in split chicken breast, mussel, both bone-in chicken piece keys, beef brisket, pinto bean, chicken leg quarter): the carry re-applies the move, so a Confirm, and a pick of either record the matcher uses, re-point nothing on any of them; a pick of a THIRD record is carried with the line's move dropped (measured on 7 of the 12; on the other 5 the chosen record needed an FDC request and was not measured). Three are SPELLING keys (turnip, portobello mushroom cap, bone-in turkey thigh; 8 rows — 4, 2 and 2): the rank-as entries differ by spelling (turnip and bone-in turkey thigh hold one for the singular alone, portobello mushroom cap one for each spelling), the two spellings land two records, and a Confirm on one re-points the other (turnip −61.05 / −33.60 kcal, portobello mushroom cap −9.12 / +3.38, bone-in turkey thigh −774.74 / +387.36). The critic refuted the census's claim that the rows TSV drops 21 rows (it holds all 14,567; a duplicate title is a `-2` slug). THE ORCHESTRATOR'S RULINGS on the design's two "owner questions" — made under the standing matcher authorization and REPORTED to the owner in chat on 2026-11-17, not asked (.claude/diag/2026-11-16/prep52/chain/m103_orchestrator_rulings.md): (1) NO spelling split — "turnip" and "turnips" stay one ingredient; the remedy is a MATCHER batch that lands both spellings on one food, so that nothing is left to re-point: OWED BEFORE THE SINGLE DEPLOY; (2) a pick of a third record on a move key keeps its shipped reach — the owner's egg-pair answer of 2026-11-17 ("Keep it as shipped": a pick is how a person undoes a rule) is the precedent; stated in docs/API.md, a carried pick keeping its line's move is backlog. THE CHANGE (docs/API.md "Matcher v116"): ONE function — `decisionKeyFor` is its v115 body, renamed `_decisionKeyOf`, plus a wrapper that puts `unbleached ` in front of a non-empty key when the item names the whole word (`namesUnbleached`, v115's flag); `lineKeyOf` and the boot re-key both read it. `itemKeyFor` — the query, the cache and the density key — `normalizeItem`, the stop words, `lineSearchFor`, `rankCandidates`, every SQL text and the app's code are unchanged (three app doc comments). THE ROWS (the replay on snapshot 33 against the v115 set, both orders byte-identical, calls 0): column 10, the item key, on exactly the 172 rows whose raw line names the word, `all-purpose flour` → `unbleached all-purpose flour` (5 of them section rows); every other column and every other row (14,395), recs, sections, notes and the buckets byte-identical. THE PERSON PATHS, measured on the built tree's own replayed database under a provider that refuses every call (calls 0): the matches GET of quick-cheese-bread|1 counted 135 other recipes / 148 lines at v115 and counts 0 / 0; chicken-and-sausage-gumbo|0 162 / 171 → 0 / 0; a Confirm + apply_to_all on the unbleached row re-pointed 148 plain rows (−1,843.81 kcal) and re-points none; on the plain row 171 unbleached rows (+2,003.51) and none; without apply_to_all, a Confirm followed by a compute of every other recipe of the key moved 149 / 172 rows at v115 and moves none; a pick of the other record reaches its own kind as before (170 lines in 159 recipes; 147 in 133). Both kinds decided are two decisions; an un-skip derives from its own kind; a decided line retyped to the other kind is no longer followed as the same ingredient (a one-way door on a person decision; no users). THE BOOT RE-KEY, measured at library scale on the v115 replayed database (the fixer, the batch's verifier and the hand-edit verifier; the owner on a copy of the v116 one with the item key and the two version markers put back — the same figures): a decision stored under `all-purpose flour` with the item "unbleached all-purpose flour" ends under the kind key, one with the plain item stays, the rows end 149 / 172. The review queue: one group re-keyed (the held `coating` row skillet-chicken-and-rice-with-peas-and-scallions|2), nothing else. GATE-P sw5–sw13 on each tree's own replayed database: identical base to tip but sw12, 133 combos both, divergent 56 → 54 — the two line-held flour rows each reached across kinds at v115. THE BATCH (wf_3dc70e41-14e: a fixer, a verifier, a closer and a delta verifier on claude-opus-5-5; 923,627 tokens): round 1 FAIL on three LOW — two lib comments still naming `itemKeyFor` as the decision key; the pin P7 deciding both kinds on the SAME record, so the verifier's mutant (the compute's carry reading the other kind's decision) passed the whole new file — re-built with each kind decided on the other kind's record and a second recompute, two mutants killed by a value; and a false grep-count sentence in the fixer's report; round 2 PASS with zero defects. STATED LIMITS (docs/API.md, each measured): the 12 move keys and the three spelling keys above; "…, preferably unbleached" ranks with the word and keys plain (0 corpus lines; pinned as today's value — the alarm for the YAML rework); the kind is not scoped to flour (pinned on three synthesized keys); a line of the unbleached kind has no search sibling, as a two-part key has none (measured on a synthesized plural line: it asks FDC for its own words). THE OWNER GATE: the replay re-run — byte-identical to the fixer's, the closer's and verifier round 2's; every row derived again by an independent script (the expected v116 line built from the v115 line and the rule, compared byte for byte: 172 rows name the word, 172 move, 0 unexplained); the reach probe, the boot re-key and the review queue re-run — the same figures. 28 own mutants, each one site moved to its nearest neighbour, run against five test files (nutrition_v116, v115, v23_writepath, review_groups, reuse): 13 killed by a value of the batch's pins, 15 survived. Two the owner pinned by hand, each re-run and killed by a value — the kind read off a two-part item's FIRST food alone (the synthesized "1 cup cornstarch plus 2 tablespoons unbleached all-purpose flour": the rule is "the item names the word", anywhere, so the key carries the kind) and the matches GET counting its reach under the key WITHOUT the kind (the reach had been pinned through `decisionReach` alone; the new pin P6b reads the GET: 0 / 0 expected, 1 / 1 read). The other thirteen — `lineKeyOf` swapped for the key without the kind at one call site each — the owner first stated as one class "no pin reaches". HAND-EDIT VERIFIER ROUND 1 (wf_330fb3f1-290: a code verifier and a text verifier on claude-opus-5-5; 555,894 tokens) measured every site on the real code, the base against v116 on thirty scenarios: NO wrong row and NO decision of one kind reaching the other — and FAIL on six MED and five LOW: the class was wrong as stated. Four of the thirteen sites are reached with a line naming the word and their mutants move state — the row a compute writes when FDC cannot be asked (under the mutant a plain pick + apply_to_all is written onto the unbleached line), the coat plan's same-ingredient test between an edit and the next compute, the key a layout stamps on a decided row it moves, and a "gone" count of an apply; two more are reached by shipped pins, and a third by two of the verifier's own scenarios (`_computePass`'s re-laid decided row), with a mutant that changes nothing there; and one reader matches the key's TEXT — `secondFoodRuleOf`'s citrus pair pattern — so a citrus zest-plus-juice line naming the word would miss its rule and be held (no corpus line; stated, and pinned as today's value, an alarm). The LOW: the retype sentence silent on the window before the next compute (a coat line retyped across kinds leaves its coat without a budget until then: chicken-fried-steaks 2,644.36 kcal in the window where v115 kept 2,881.59; the next compute 2,869.92 — stated and pinned); "5 rows" for the spelling keys' eight (and one rank-as entry for portobello's two); the five test files described as the only ones holding such a line (62 files under apps/server/test name the word); the search-sibling claim resting on the answer read, not on the request (measured since by a compute under a provider that records every call: it asks for "all-purpose flours"); and "put back to the v115 state" for a copy with the key and two markers put back. THE CLOSER (wf_c8546685-0a3, one agent, 199,092 tokens; the test file alone): five pins G1–G5 from the verifier's scenarios, every value measured first by a printing probe — and the second "gone" count, which the verifier had not reached, reached and pinned too; each of the five site mutants and the citrus pattern's neighbour re-run and killed by a value. The EIGHT sites left unpinned (three reached where the mutant changes nothing on any measured input, four no corpus line naming the word reaches, and the matches GET's search sibling), swapped TOGETHER in one mutant, passed the WHOLE server suite as it then stood (+3,509 ~4) — stated in docs/API.md site by site. ROUND 2 (wf_0bfef979-30e: a code verifier and a text verifier; 413,956 tokens), the delta: every close holds, each of the closer's six mutants dies on its own pin, and FAIL on one MED and four distinct LOW — the MED: of the code verifier's six narrowed neighbours of the new pins five die and one SURVIVED, `layoutMatchRows`' moved row KEEPING its stored key (in G3 the stored key is already the line's), not equivalent on a stale v115 key (a decided row edited and not computed since, moved by the layout): pinned by hand (G3b, a synthesized state), the neighbour re-run and killed by a value; the LOW: a test comment saying the recipe holds no table salt line (it holds no "1 teaspoon table salt" line), "each at a site that round reached" for five pins, one of whose sites (G4's second "gone" count) the closer reached, the round-1 tally one reached site short, and the suites sentence silent on the docs-reading re-run — each corrected. ROUND 3 (wf_17e73c35-b50: a code verifier and a text verifier; 292,813 tokens), the delta of those closes: FAIL on one MED and four LOW — the MED: a neighbour of G3b, the moved row taking the key of its OWN stored text in place of its line's, passes all 19 tests; the orchestrator ruled it stated, not pinned, on two grounds — it differs only on a row left off its line's text before the upgrade, which the library does not hold (0 of the 14,567 stored rows, no decision stored — snapshot 33 and the v116 replayed database), and a pin of the input that showed it would assert a behaviour as intended; the LOW, each corrected: a count of pins, two phrases of the commit message, and the combined mutant's "pass the whole suite" in the present tense for a run made before G3b (re-run on the test file as it then stood: 19 tests pass under it). ROUND 4 (wf_5dd96843-34d: a text verifier alone; 163,983 tokens) REFUTED THE RULING'S FIRST GROUND — one MED and one LOW: the two keys differ wherever a line's authored item keys apart from the parse of its raw text, 51 of the 13,615 lines of the corpus's recipes outside their titled sections (59 of 16,510 with them) and none of them across kinds, so the neighbour moves the key of a row ON its line's text at an ordinary move — and it passed the whole server suite. PINNED on a corpus line (G3c: hearty-beef-and-vegetable-stew|6 keys 'thyme', its text alone 'thyme or dried'), the neighbour re-run and killed by a value, and the owner's own neighbour — the key of the line at the row's OLD position — dying on G3, G3b and G3c; what stays stated and not pinned is round 3's synthesized input alone (a decided row whose stored text is of the other kind from its line, laid out as one ingredient before v116, then moved: the decision stays with its line across kinds, which v116 does not do for an edit made under it — no stored row sits off its line's text, and a pin would assert that behaviour as intended); the LOW: this entry's closer passage still said "pass" — corrected. ROUND 5 (wf_f91e46ae-912: a code verifier and a text verifier; 301,397 tokens), the delta of those closes: FAIL on one MED and four distinct LOW — the MED: a FIFTH neighbour of the same stamp, the key without its second food ('egg' for 'egg plus yolk'), passed the whole server suite; it differs on 24 of those 13,615 lines (30 of the 16,510), every one a two-part line. A pin per neighbour does not end the neighbours of "the line's key": the stamp is pinned as a PROPERTY (G3p — every corpus recipe's own lines, one seeded row per line under a key no line has, a line put first: each of the 13,615 moved rows holds `lineKeyOf` of the line it now sits on; the titled sections' 2,895 lines not looped), and all five neighbours die on it, the fifth on it alone; the LOW, each corrected: "19 tests" for the file under the combined mutant (re-run at the gate's end: 21 tests pass under it), the round-3 ruling told with one of its two grounds, an attribution in a test comment, and 13,615 named "the corpus's recipe lines". ROUND 6 (wf_9eb2c42d-aa2: a code verifier and a text verifier; 306,559 tokens), the delta of those closes: the code verifier reported NO finding — the property fails under a layout that does nothing, that drops the rows or that moves them without re-keying; a stamp that keeps the stored key for a row moved UP, or for a titled section's rows, differs on no ordinary edit of a corpus recipe (it needs a stale key), and `layoutMatchRows` has no section branch, so the 2,895 lines are a limit of the loop, not of the code; the text verifier one LOW — "a fifth neighbour" where this entry named four — corrected (the owner's own, above). ROUND 7 (wf_384c514f-0ec: a text verifier alone; 134,876 tokens), the delta of that close: nothing wrong in the docs; one LOW in the commit message alone (the titled sections' 2,895 lines named before the message had introduced them), corrected, and that correction checked by an eighth, text-only round (the hand-edit rounds' token counts: the archive's owner/hv_usage.txt). SECOND LESSON (saved): a ruling's ground is a measurement of THE NEIGHBOUR — where the two expressions differ over the whole corpus — never of the one input that happened to refute it. THIRD (the M102 lesson again): three rounds each pinned one neighbour of one stamp and the next round found another — "X is the line's key" is a rule with no finite set of spot pins; pin it as a property over the corpus at the first neighbour. No lib file was hand-edited. LESSON (saved): the owner's first build of one mutant wrote a regex into Dart as a non-raw string and so ran the ORIGINAL code three times — read every mutant's diff before its result; and "every site calls the one function" is a claim about the code, not about the pins — a class of survivors is stated site by site, each measured. Suites at the gated tree (run whole after round 5's close, the last change to a test file): server +3,512 ~4 (the base's +3,490 ~4 plus the 21 tests of nutrition_v116_test.dart and v115's one new same-kind test), salt_shared +265, app +674; analyzers clean; the 27 changed or new server test files load without the corpus; after the last docs edit — this sentence — the docs-reading files, nutrition_v116_test.dart among them, re-run: server +630 ~1, salt_shared +8, app +74. Docs: docs/API.md "Matcher v116" and the dated notes on the v115 passages and the key sentences; apps/server/tool/replay/person_sweeps/README.md; this entry. NEXT: P5 (strain and discard step readers; batch M104), then P6–P9, the spelling batch, the label batches PB1 / PB2, ONE deploy.
- **2026-11-17 — Matcher v115 (batch M102, prep52 chain P4 — "unbleached all-purpose flour" on the unbleached record; matcherVersion 100 → 101; 203 rows differ — the 172 lines naming the word, 15 coat co-parts, 16 routed rows; −2,003.50 kcal on the named rows; 166 recipes' per-serving figures move, none by more than 2.13 %; no status moves; no migration; NOT deployed — the chain ships with ONE deploy at its very end, after the label batches too).** What audit 7 found: 172 lines name "unbleached all-purpose flour", `unbleached` is a stop word, so their ranking words carried no variety and FDC's order landed Foundation 789890 "Flour, wheat, all-purpose, enriched, bleached" (366 kcal per 100 g) over 789951 "…, enriched, unbleached" (358; its detail cached since live step L55). What the batch builds (docs/API.md "Matcher v115"): a raw-word flag `namesUnbleached(raw)` — the whole word, any case — passed to `rankCandidates` as one more ranking token at the three call sites that pass the canned-legume flag (the compute, `_rankedCached`, `candidatesForLine`); the word stays a stop word, so key, query, cache and density are untouched; no new reader, no table, no key change. THE ROWS (the replay on snapshot 33 against the v114 set, both orders byte-identical, calls 0): all 172 lines land 789951 at confidence 0.983333 (was 789890 at 0.950000); 166 carry grams — 95 weight rows −1,939.63 and 50 density rows −132.27 with grams unchanged (each × 358 / 366: quick-cheese-bread|1 425.24 g, 1,556.39 → 1,522.37), 21 coat rows +68.40 (the M52 coat plan's carbohydrate budget on 73.2 % for 77.3 %: chicken-fried-steaks|0 96.71 → 102.13 g, 353.96 → 365.63); the dependents, each through a documented mechanism: 15 co-parts of the same coats +38.77, and 16 routed rows that restate their seven children's moves — two recipes, five sections (−239.06). Per serving 148 recipes fall and 18 rise: ciabatta 800.00 → 782.99 (−2.13 %) the largest fall, shrimp-tempura 281.09 → 283.84 (+0.98 %) the largest rise. Byte-identical: the 149 other rows of the key (148 unnamed, one "preferably bleached"), the 99 rows of every other key naming flour (King Arthur's 4, bread, cake, whole-wheat …) and, among those, every row left on 789890 (154). THE FINDING THE BRIEF ASKED FOR (R6) AND THE OWNER'S RULING: an unbleached and an unnamed line keep ONE decision key, `all-purpose flour`, and now land two records, so on this tree one Confirm on either kind re-points the other — with apply_to_all at once (148 unnamed rows to 789951, −1,843.81 kcal; or the 171 unbleached rows with a record back to 789890, +2,003.51, the batch undone for them), without it at each recipe's next compute; on the base the same Confirm moved nothing. Asked of the owner as one question with those figures: **"Same kind only"** — a decision on an unbleached line is to reach unbleached lines, on a plain line plain lines (not taken: one shared decision; dropping the split). The batch that separates the key by kind follows BEFORE the single deploy, with a measurement of the 15 other keys whose rows land more than one record on the v114 rows (99 rows); until then the tree does what is measured above, pinned. STATED in the owner gate (docs/API.md): the label's other lines move with the record (per 100 g protein 10.9 → 13.1, carbohydrate 77.3 → 73.2; the same 14 mapped numbers on both records, neither with fiber, sugars, saturated fat or cholesterol); the coat budget is grams of carbohydrate, so the lower-carbohydrate record counts 5.6 % more flour on a coat — RULED accepted as the M52 plan's ruled form, a mass-true plan backlog; a second reader of a row's record carbohydrate (the fried cauliflower's batter scale) reaches no corpus row naming the word, its synthesized test re-pinned; the token is the query's whatever the food — no corpus ingredient line names the word beside another food (180 lines, all all-purpose flour), and on the recorded answers bread flour would move to its unbleached record 790146, while an answer holding no such record is docked (cake flour 0.850000 → 0.533333, granulated sugar 1.000000 → 0.733333; panko bread crumbs fall under the 0.5 gate, 0.563333 → 0.455000) and can change its top record (23 of the 1,092 recorded answers that hold none and rank a record do) — the flag ranks every recorded answer but one as the query naming the word would, pinned. The batch (wf_b3f90d2a-9f6: a fixer, a verifier, a closer and a delta verifier on claude-opus-5-5; 1,145,621 tokens): round 1 FAIL on one HIGH, one MED and three LOW — the app suite red (four app pins not moved after the ten contract goldens holding a flour row were regenerated: fixed, re-derived by hand), the fixer's report incomplete (its person sweeps had been killed; the verifier's own GATE-P stands: sw5–sw11 and sw13 equal base to tip but for the moved rows, sw12 131 / 54 → 133 / 56, the split key's second representative), the reader's input (the raw line, not the item) held by the grep pin alone at two sites (pinned on a synthesized "…, preferably unbleached" line; three mutants killed), four RE-PIN comments naming the wrong row, one self-comparing expectation; round 2 PASS with zero defects. THE OWNER GATE: the replay re-run — byte-identical to verifier round 2's; all 203 rows classified and derived again by an independent script, none unexplained (each coat's carbohydrate before and after equal to 0.006 g but for the two coats that keep a share of the flour line and the crab cakes' unbound budget; each routed row equal to its child's flour rows); the 700 numeric literals the re-pinned tests changed checked against the replay's own changes (209 record / confidence / version swaps, 424 equal to a replay change, 16 whole-number displays, 51 read one by one); six own mutants, each one site moved to its nearest neighbour: four killed by a value, one by an error (the word taken out of the stop words — a different design), one SURVIVED (the token only on a query naming all-purpose flour) — pinned on the bread and cake flour answers, re-run and killed. No lib file was hand-edited. The hand edits verified by agents: round 1 (wf_d4efafa2-042: a code verifier and a text verifier on claude-opus-5-5; 446,719 tokens) FAIL on one MED and eight LOW — the MED: the verifier's own neighbour of the new pin, the token only on a query naming FLOUR, passed every test and is not equivalent (an answer off the flours is docked too): pinned on the granulated sugar answer (746784 0.733333 expected, 1.000000 read), with the whole-wheat flour and panko figures, the mutant re-run and killed; the LOW: the routed rows' children counted five for seven, the carbohydrate readers' census (its scope, and a read not named), which coats read a flour input (5 of the 21), a kept share's grams, two sentences of the label entry, and the class list's double count with a fill's wording — each corrected. Round 2 (wf_9fe8b51c-58e, the delta; 387,119 tokens): every close holds; FAIL on one MED and seven LOW, five of them distinct — the MED: another neighbour of the pin, the token only on an answer whose top stands at or above the 0.5 gate, passed: pinned on the frozen phyllo answer (172791 0.366667 expected, 0.475000 read) and, for every conditional token that changes a recorded answer's ranking, by a property over every recorded answer (the flag ranks it as the query naming the word would; one answer apart, pinned as it is), four rule mutants re-run and each killed by a value in both tests; the LOW: the budget-subtraction read measured on a coat of another shape (the two battered coats named now), the two recipe children misnamed, "keeps its record" too wide, an evidence file's label, and the suites sentence (the full runs predated the round-1 closes: all re-run whole after round 2's). Round 3 (wf_5c708faa-fc5, the delta; 369,417 tokens): every close holds, no finding in the code, the pins or the rows; five LOW, three of them distinct, in the text — "the whole class of conditional tokens" too wide (two of the verifiers' own conditional tokens pass the property, each equivalent on the recorded answers: stated), "would rank lower" true of 1,070 of the 1,092 answers, and a probe's archived output — each corrected, the corrections checked by a fourth, text-only round. Suites at the gated tree (run whole after round 2's closes; after round 3's, which change a comment alone in the code, the docs-reading files and nutrition_v115_test.dart re-run: server +608 ~1, salt_shared +8, app +74): server +3,490 ~4 (the base's +3,476 ~4 plus the 14 tests of nutrition_v115_test.dart), salt_shared +265, app +674; analyzers clean; `dart format` changes none of the 65 changed or new Dart files; the 59 changed or new server test files and the 3 app ones load without the corpus. Docs: docs/API.md "Matcher v115"; this entry and the next.
- **2026-11-17 — The label's missing lines: the gap measured, live steps L56 and L57, the prep53 design pass, the USDA AH-102 scan re-obtained, and the owner's nine answers of the day (no code; matcherVersion and every stored row unchanged by this entry).** THE GAP (found in the M101 owner gate, `.claude/diag/2026-11-16/prep52/m101/owner/panel_scan.py` / `.out`, on the v114 replay rows and snapshot 33's cache): of the 666 records the unheld rows and parts with grams sit on, 204 hold a cached detail lacking at least one of eight panel numbers (606 saturated fat, 601 cholesterol, 307 sodium, 291 fiber, 269 sugars, 301 calcium, 303 iron, 306 potassium) — 141 Foundation records under 3,774 rows and parts, 63 SR Legacy under 788; sugars missing on 188 records; 42 more have no cached detail. Energy is not affected. `fdc_provider.dart` keeps only the nutrient numbers `nutrients.dart` maps, so the cache could not say whether FDC publishes the rest. LIVE STEP L56 (`.claude/diag/2026-11-17/live56/README.txt`; ten raw details saved whole to `live56_raw/`, nothing cached, the key never printed, the live server stopped) found TWO causes: numbers FDC publishes that the map does not read — Foundation "Sugars, Total" is number 269.3 (granulated sugar 99.8 g per 100 g; the map reads 269 only, so Total Sugars reads 0 from a Foundation record unless it also publishes 269 — of the 209 Foundation raws read, two apples do) and "Total dietary fiber (AOAC 2011.25)" is 293 — and records sparse at FDC itself (the yolk 748236 and white 747997: no fatty-acid totals, cholesterol, sodium, calcium, iron or potassium; bleached flour 789890: no fiber, sugars or fatty-acid totals; garlic 1104647: 15 numbers). LIVE STEP L57 (`live57/README.txt`, `l57_checks.py` / `.out`; 287 raw details — every cached Foundation detail plus every SR Legacy detail lacking 269 or 291, minus the raws on disk — one request each, paced one every 4 s, 287 saved, 0 failed, nothing cached; snapshot 33's md5 unchanged): 269.3 on 75 of the 209 Foundation raws and on no SR raw; two apples publish both 269 and 269.3; 45 records in use would newly read sugars, +52,896.93 g over the library on the v114 rows (granulated sugar 43,264.70); 293 on 20 Foundation records, ELEVEN of them with no 291 (the three raw potatoes without skin 13.79–14.93 g per 100 g — 84–87 % of their carbohydrate —, steel-cut and rolled oats, six canned beans drained and rinsed); of 4,976 mapped (record, number) pairs compared with the cache 12 differ, all on pine nuts 2346392 (FDC now publishes unrounded values); still lacking once 269.3 is read: saturated fat on 111 records in use, cholesterol 112, fiber 77, sugars 144. THE DESIGN PASS (prep53, wf_0dbfbdca-77f: nine agents on claude-opus-5-5 — three census readers, three designers, a synthesizer, a critic, a finalizer; 2,245,691 tokens; `.claude/diag/2026-11-17/prep53/final/design_v2.md`): energy byte-identical by construction; two batches AFTER the prep52 chain's P9 — PB1: `sugars` reads ['269', '269.3'], the cache gains 269.3 merged offline from the raw details (a widened snapshot; no request at replay), a panel digest beside the energy digest; PB2: a per-nutrient FILL from a generated numbers table hand-ruled record by record (own value wins; never energy, fat, carbohydrate or protein; saturated and trans fat scaled by the own record's fat over the fill's) — then a blind audit 8 of the panel. THE OWNER'S ANSWERS (asked one by one in chat, each the recommended option; `.claude/diag/2026-11-17/prep53/owner_rulings.md`): (1) fiber — CLASSIC ONLY (291; 293 is not mapped), re-asked after L57 found eleven records with the newer figure alone, not one: "stick with the classic option for now but make a note that we might want to migrate to the newer figure eventually" — the eleven take 291 from a same-food record in PB2's fill; (2) a partial label line — MARK IT ("≥" and a footnote), a mockup first, after PB2 (PB3); (3) Added Sugars — NOT NOW; (4) "Trans Fat 0 g" where only a filled record says 0 — SHOW THE LINE; (5) a person's pick on an egg pair (v114) — KEEP AS SHIPPED (Change undoes the split and counts the first part alone; the orchestrator's gate ruling, now the owner's); (6) re-obtaining USDA AH-102 (prep52 OQ7) — YES: `ah102.pdf` downloaded from the USDA Agricultural Research Service (4,014,476 bytes, md5 9e742fa7995e7ec920d2dc688893d333; `.claude/diag/2026-11-17/ah102/`, gitignored), the produce rows P7 needs transcribed beside it (`ah102_produce_p7.md`: asparagus 53 %, snap beans 88, tomatoes cored 88, mushrooms trimmed 97, radishes without tops 92, Chinese cabbage 93, broadbeans shelled 34; no printed figure for a fresh shiitake's stem or for chard with its stalks removed; spinach 72 in bulk, 100 in a retail pack — P7's design rules those) and one correction of the 2026-10-06 transcription (items 445–446 are Chinese cabbage, not savoy; no code read them); (7) the deploy — ONCE, AT THE VERY END, after P4–P9 and the label batches; (8) and (9): the fiber follow-up above and the flour decision key (the v115 entry). BACKLOG NOTE (the owner's): a later migration of the fiber line to the newer method (293) is possible; it must settle the raw potatoes (their 293 figures come to 9,451.7 g of fiber over the library on the v114 rows against about 1,134 g at a borrowed 1.7 g per 100 g), the records that publish both figures and differ (yellow onions 2.71 against 1.9) and the method's partial coverage (20 of 209 Foundation raws), which would put two methods on one label line. Owed to the owner: the "per loaf / per batch" label mockup (after the chain) and the partial-line mockup (after PB2).
- **2026-11-17 — Matcher v114 (batch M101, prep52 chain P3 — egg parts, each on its own record; matcherVersion 99 → 100; 46 rows in 46 recipes move, +2,863.80 kcal; three recipes `partial` → `complete`; no migration; NOT deployed — the chain P1–P9 ships with ONE deploy at its end).** What audit 7 found: an egg line naming two parts ("2 large eggs plus 6 large yolks") counted the parts' summed piece weights on the WHOLE-egg record 748967 (148 kcal per 100 g), though a yolk is 334 on its own Foundation record 748236 and a white 55 on 747997 — yolk-heavy lines up to 39 % under, white-heavy ones over — and a line LED by a part ("5 large egg whites plus 2 large egg yolks") was held, uncounted. The owner's answer of 2026-11-16 ("Split, with new label") reverses checkpoint 5's "egg sum". What the batch builds (docs/API.md "Matcher v114"): the rule — every pair of two DIFFERENT parts, either order, each part on its own record at the piece table's 50 / 17 / 33 g (`secondFoodRuleOf`'s egg arm, `_eggRecords`) — on the shipped v49 two-part path widened for the class (a rule carries its two role names and its basis join; no egg-only branch): the five pair-row sites (`_pairOf`'s gate behind a native find of "plus"; `withParts`' roles; `_heldOnOf`, unchanged code; the handlers' `_heldOnOther`; `_gramBasis`' join) and the app's three `_twoPartCopy` entries, OQ14's copy word for word ("matched to two records, the whole eggs and the yolks:", "… the whole eggs and the whites:", "… the yolks and the whites:"), the three rows added to the approved mockup docs/mockups/v49-two-part-rows-copy.html §3. `eggPartsMassSumOn` is kept (its false arm still holds them all), its text corrected in place with the dated note. THE 46 ROWS (the replay on SNAPSHOT 33 against the v113 set, both orders byte-identical, calls 0; each also derived by hand, count × the piece weight × the part record's kcal per 100 g): 34 egg·yolk, 7 egg·white, 2 yolk·white, 1 each white·yolk, yolk·egg, white·egg. Grams are unchanged on the 43 rows counted before — the same mass, each part now under its own record: lemon-layer-cake-with-fluffy-white-icing|4 446.96 → 636.68 kcal the largest, fresh-pasta-without-a-machine|1 and hand-rolled-meat-ravioli|1 298.96 → 488.68; the white-heavy rows fall (raspberry-charlotte|17 220.52 → 128.45). The three part-led rows held `second_food` before now count — lemon-tart|2 545.46, chilled-lemon-souffle|4 204.31, coconut-layer-cake|2 164.75 — and each was its recipe's only held row: lemon-tart `partial` 403.24 → `complete` 471.42 a serving, chilled-lemon-souffle 344.28 → 395.35, coconut-layer-cake 780.22 → 796.69. Per serving over 5 %: lemon-tart +16.9 %, chilled-lemon-souffle +14.8 %, fresh-pasta-without-a-machine 397.14 → 444.57 (+11.9 %), hand-rolled-meat-ravioli 769.34 → 816.77 (+6.2 %); the largest fall lemon-ricotta-pancakes 487.77 → 467.31 (−4.2 %). The stored confidence moves on the four rows whose first part is a yolk or a white on a record the row did not sit on before (0.92 / 0.653333 / 0.633333 → 0.95). Nothing else moves: sections, notes and calls byte-identical to v113, 0 person rows, no dependent row; the look-alike classes on the replay (plain "N large eggs", "separated" with no plus, yolk-only, white-only, every other row on the three egg records, the five citrus pairs, the 16 bacon / can rows) byte-identical; the buckets move only as the rows explain (counted +3, `second_food` −3, `check` −3, complete +3 / partial −3, two-part piece rows 6 → 52). MEASURED CORRECTIONS: the orchestrator's own expectation in the batch prompt — that the rule alone moves nothing while `_pairOf`'s gate is citrus-only — was false: without the sites the 46 rows store their FIRST part's grams only (−1,902.44 kcal of partial counts), so the rule and the sites ship together; the design's "a three-part line … returns null as today" was false at base and tip (it reads two parts and drops the third; no corpus line; pinned as a stated limit); and the design's pin "the second part's DETAIL absent → held `food_gone`, no grams" — the held row keeps the first part's grams stored, never counted (the shipped citrus shape, pinned as it is). **STATED (told to the owner): (1) THE PICK, ruled kept in the owner gate.** A person's pick of an egg pair's own record (and its apply_to_all across the key) stored the WHOLE sum on 748967 at base and stores the first part's grams alone at v114, the second part dropped (fresh-pasta|1 202.00 g, 298.96 kcal → 100.00 g, 148.00; measured on a base worktree with the same PUT). docs/API.md's own sentence on a re-pick of the rule's record ("keeps the rule's grams — … the parts' summed weights") described the one-record egg rule, and no ruling covered the two-part one; the verifier raised it (D1) and both agents left it an owner question. Ruled by the orchestrator under the standing authorization of 2026-10-07: KEPT — a pick on a two-part row is how a person UNDOES the rule (v108 V3; the app's "Change" on a two-part row), and a pick on a "plus" line counts the line's first count alone on the picked record, the part after "plus" dropped, at base too (the part-led rows it held: lemon-tart|2, the seven yolks' 119.00 g on the picked whole egg, its two eggs dropped); a person keeps the pair by Confirm and counts one total on one record by typing the grams; the re-pick sentence is corrected in place with a dated note (found by the owner's own grep after hand-edit round 1 — the batch's three in-place corrections had missed it). **(2) THE PARTS' PANEL (found by the fixer; measured by the owner on snapshot 33's cache).** Foundation 748236 (yolk) publishes six nutrients (energy, protein, fat, carbohydrate, riboflavin, vitamin E) and 747997 (white) five — no saturated fat, cholesterol, sodium or minerals — where the whole egg 748967 publishes 23. The 2,137.00 g the 43 counted rows moved off the whole egg carried 68.38 g saturated fat, 8,783.07 mg cholesterol and 2,756.73 mg sodium that now count 0; the 52 yolk-only and 38 white-only rows have read those two records so since before v114. SR 172184 "Egg, yolk, raw, fresh" (322 kcal; 9.551 g saturated, 1,085 mg cholesterol, 48 mg sodium) and 172183 "Egg, white, raw, fresh" (52 kcal; 166 mg sodium) are cached with the whole panel, each in the cached "egg yolk" / "egg white" answers. Not this batch — and not an egg matter alone: the owner's scan of the cache (`owner/panel_scan.out`) found the gap a CLASS. Of the 666 records the replay's unheld rows and parts with grams sit on (0 g among them), 204 hold a cached detail lacking at least one of eight panel numbers (saturated fat, cholesterol, sodium, fiber, sugars, calcium, iron, potassium) — 141 Foundation records under 3,774 rows and parts, 63 SR Legacy under 788 — the sugars number on 188 of them (Foundation 746784 "Sugars, granulated", 525 rows, holds none), and 42 more have no cached detail. The provider keeps only the numbers nutrients.dart maps, so whether FDC publishes the rest under other numbers is NOT yet measured: a live look-up of the raw details comes first, then a design pass on the label's panel (the yolk and the white in it, not a batch of their own). **(3) sw9's settle** read its keys once from the snapshot's stored rows (v111's: no egg row with parts), so on the tip 35 never-settled egg recipes read stale before any PUT — 45 false divergences; the fixer's fixpoint settle is committed with this batch (the owner's run: tip 176 combos, base 130, 0 divergent both, the base's 130 lines all in the tip's set). The same limit kept sw13's decided multi-part hold to 5 of the 46 egg rows; run once more on each tree's OWN replayed database (every stored row that tree's own — the form the sweeps' README now names for later batches), sw13 reads tip 294 combos, 134 of them the hold arm (the 67 two-part rows × 2 parts, all 46 egg rows), base 202, 0 divergent 0 refused 0 errors both. **THE BATCH** (wf_909374af-ba3: 4 agents on claude-opus-5-5 — a fixer, a verifier, a closer, a delta verifier; 1,024,539 tokens, 433 tool uses): round 1 FAIL on one MED and two LOW — D1 the pick's change from base unstated (the closer measured the base figures and stated it, the ruling left to the owner: above), D2 "five rows" of moved confidence for four, D3 a test title that said "no grams" over a pin of the first part's grams; round 2 (the delta) PASS, zero defects. The fixer's 48 mutants, the verifier's 11, the closer's one and the delta verifier's one each killed by a value (one of the fixer's first SURVIVED — a same-part pair admitted, its input never reaching the gate — and was pinned on reachable lines). **THE OWNER GATE:** the replay re-run by the owner — both orders byte-identical, every TSV and the buckets cmp-identical to verifier round 2's, exactly the 46 rows and the three statuses, each row derived again from its raw line by the owner's own script (46 of 46); a scan of the replay for egg-part lines the rule does not reach (joined by "and" or a comma, or left held `second_food`): none; no FDC fixture changed. 21 own mutants, each ONE site moved to its NEAREST NEIGHBOUR rather than dropped: 16 killed by a value in the batch's own two test files (the gate without the white, and without the yolk, as a first record; the same-part refusal narrowed to the whole egg; a white at the yolk's 17 g; the part basis's `×` written `x`; a white second part on the yolk's record; the rank query, two ways; the join's order and `_gramBasis`' arguments; the gram source; the default roles and the default join; three app strings and keys); one (`_heldOnOther` passing every role but the bacon's) passes the v114 file and dies on v111's Y2 pin; the pre-check narrowed to the space-bounded word (`' plus '`) SURVIVED the whole file with the replay byte-identical — pinned on two synthesized lines (",plus" and a no-break space after the word), the mutant and its two one-sided neighbours re-run and killed (202.0 g expected, 100.0 read); the last (`_heldOnOther`'s set widened by `undrained`) SURVIVED seven files, and the owner first read it as a state that does not occur (1075|1 confirmed, its twin alone dropped from the caches under a food outage: the row re-derives un-split, no hold) — REFUTED by the hand-edit verifier: with the row's own record dropped too it is held `food_unavailable` ON the twin, its parts kept; pinned at that state (no `held_on` key, the plain "this food" refusal), the mutant re-run and killed. Hand edits: in the v114 test file four new tests, the pre-check test's two synthesized lines, the basis pins (`_personBasis`, `_firstBasis`) and the `_personStates` comment; sw9.dart's fixpoint settle and its README paragraph; the docs — and ONE to lib code, found by the second hand-edit round (below). The hand edits were then verified by agents (wf_6b7d94b1-8f8: a code verifier, then a text verifier, on claude-opus-5-5; 467,334 tokens): round 1 FAIL on one MED and seven LOW — the "does not occur" reading refuted (above); a corpus sentence on "plus" too wide (two rows end in the word); the pick sentence said the first "amount" for the first count; the part basis's decimal branch had no pin (the verifier's always-integer mutant survived the v114 and v8 files — pinned on the synthesized "½ large egg plus 1 large yolk", with the verifier's digit-before-"plus" narrowing of the pre-check: "0.5 × 50 g egg" expected, "0 × 50 g egg" read; 42.0 g expected, 25.0 read); −1,902.40 written for −1,902.44; a sentence quoted as the design's that was the orchestrator's own; "only" over a list of six nutrient numbers; a list of 15 mutants for 16 — each closed. Round 2 (wf_c6e05e05-57b, the delta; 242,387 tokens): every close holds, and FAIL on one MED and three LOW — on a pick of its own record a yolks-then-whites row (0885|9) served the basis "6 × 33 g each" beside its stored 102 g: `_gramBasis` missed the pair's joined sum and fell through to the generic weigh, and no pin read the basis. Fixed, the one lib hand edit: a row storing the rule's first part alone (a pick of the rule's first record, or the pair held on its gone second part) reads that part's own basis ("6 × 17 g yolk"); pinned on the GET's basis after every verb on all six orders (36 values) and on the three held rows of the gone-second-part test; three mutants of the new arm each killed by a value; the citrus picks' bases (five rows) and the replay of the final tree byte-identical before and after. The three LOW — a phrase quoted as v108 V3's that was this batch's own wording, the Pins list one test short, a commit-message clause that read backwards — each closed. Round 3 (wf_441e2746-332, the delta; 216,705 tokens): on the corpus rows the lib arm changes the twelve egg states alone (the six orders' pick of the own record, and the pair held on its gone second part) and the replay is byte-identical; FAIL on one MED and four LOW — the CITRUS pair's basis in the same two states is now served by the arm and no shipped test read it (the verifier's mutant wording the citrus arm alone passed the whole suite): pinned on 0536|3, 0989|1 and 0142|8, a pick of the peel and the pair held on its gone juice, the mutant re-run and killed; the arm's tolerance unpinned (widened to 60 g it passed every test): pinned on a synthesized row 0.04 g and 0.06 g off the first part's grams, the widened and a narrowed mutant killed; a phrase in quotation marks as v108 V3's that is the PUT section's paraphrase; the scan's "count on" over records reached only by rows at 0 g; and the sentence above that said a third round had verified the closes. Each closed. Round 4 (wf_2a3ce529-8bc, the delta; 195,580 tokens): every close holds; FAIL on one MED and three LOW — the owner had STATED that the arm restricted to egg pairs survives because the citrus pairs' generic weigh reads the same text: true of the five corpus pairs, REFUTED on a juice-first pair (a zest over a tablespoon printed after the juice; no corpus line), where without the arm the generic weigh read the juice's volume beside the peel's grams ("1/4 cup ≈ 59 mL" at 8.0 g) and the arm reads "4 teaspoon · USDA portion" — so the arm corrects that shape too; pinned on 0142's line 8 swapped for the synthesized "¼ cup lemon juice plus 4 teaspoons grated lemon zest", the egg-only mutant re-run and killed. The three LOW: the scan's wording (it counts rows with grams), the hand-edit list incomplete, and the sentence that said this round had verified the closes. Each closed. Round 5 (wf_eff08f27-8b9, the delta; 194,884 tokens): every close holds and it has no finding in the code or the pins; one LOW — the docs and a test comment counted "five" juice-first zest lines where seven print the juice before the zest (five joined by "plus", two by "and" or a comma, outside the rule) — corrected, and the correction checked by a sixth, text-only round. **CALIBRATION, the audit's own recipes** (two of the 46 are in the sample; against the blind calibrators, as returned): chilled-lemon-souffle −13.4 % → −0.6 % (the calibrator's whites and yolks on the SR records, 195.3 kcal; v114's 204.31); classic-chewy-oatmeal-cookies +6.2 % → +7.0 % — its egg line itself reads TOWARD the calibrator (99.16 → 130.78 against the calibrator's 128.3: the whole egg on SR 171287, the yolk on 748236), the recipe a little away because its other lines already sat above. **Suites at the gated tree:** server +3,476 ~4 (the base's +3,456 ~4 plus the 20 tests of nutrition_v114_test.dart — the batch's 16 and the owner gate's four), salt_shared +265, app +674 (the base's +673 plus the egg-pair copy test); the analyzers clean, `dart format` 0 changed; the 32 new or changed test files load without the corpus (server 27: +105 ~414; app 5: +89). Found in passing (backlog, not built): a half-drained can row whose liquid twin no cache holds counts the whole line on the bought record with no hold and no fetch (measured on 1075|1: 665.50 g on 2644288; in the library every twin is another row's food); the three-part egg line. **Archive:** `.claude/diag/2026-11-16/prep52/m101/` (the batch's whole scratch directory, the journal, `owner/`); the new reference `.claude/diag/2026-10-09/v114_*` (the owner's replay of the final tree on snapshot 33, which stays the replay base). NEXT: the live look-up of the raw FDC details and the panel design pass (a track of its own); P4 (the unbleached flour flag) continues the energy chain.
- **2026-11-17 — Matcher v113 (batch M100, prep52 chain P2 — record choice; matcherVersion 98 → 99; 21 rows in 21 recipes move, +1,885.83 kcal; two recipes `partial` → `complete`; no migration; NOT deployed — the chain P1–P9 ships with ONE deploy at its end).** What audit 7 found: "sweet Italian sausage" on a lean links record (the sample's second-largest error, −39.3 % a serving), raw cube steaks on a COOKED FNDDS record, yogurt cheese on cream cheese, plain tortilla chips on the flavored record, freekeh not counted at all (−36.0 %). What the batch builds (docs/API.md "Matcher v113") is table rows only — rank-as entries (a CACHED answer ranked under the right record's own words), flagged stand-ins, one dock token, one zero flavouring and one yield-table key; no new reader, no raw-line grammar: W6 — the turkey leg quarters and the "drumsticks and thighs" on FDC's leg record 171493 (144 kcal) in place of the thigh record 171533 (161), the grams AH-102's as before; the quarters stay flagged, the drumsticks and thighs lose the flag (they ARE the leg) — the v30 ruling changed, corrected in place with dated notes; W2a — the sweet, mixed and link spellings of Italian sausage on the raw mild pork record 171631 (290) in place of 172952 "…, sweet, links" (149); W2b — bulk pork sausage on the raw 172934 (288) in place of a cooked turkey-and-pork blend; W9a — raw cube steaks on raw top round 2646173 (146.437), flagged, in place of the cooked FNDDS 2705826 (187); W9b — the one bare "ground beef" line on the raw 80 % lean record 2514744 its siblings read; W7a — low-fat yogurt cheese on low-fat Greek yogurt 170903 (73), flagged, in place of low-fat cream cheese (208); W7b — a strained whole-milk yogurt on whole-milk Greek yogurt 2259794; S14′ — `flavored` an unasked modified form (the −0.06 dock): plain tortilla chips on 2708202; L368 — curry leaves a zero flavouring (the makrut precedent; FDC holds no curry leaf, the row showed "Beef curry" below the gate); W3 (the orchestrator's OQ1) — cracked freekeh on dry bulgur 170688 at the record's own cup, 210.00 g, flagged twice (the record and the grams). THE 21 ROWS (the replay on SNAPSHOT 33 against the v112 set, both orders byte-identical, calls 0; each also derived by hand, grams × the record's kcal per 100 g): W6 three (turkey-and-gravy-for-a-crowd|12 3,629.51 → 3,246.27 kcal; slow-roasted-turkey-with-gravy|7 and braised-turkey|3 2,190.85 → 1,959.52), W2a six (×1.95: italian-sausage-with-grapes-and-balsamic-vinegar|1 1,013.78 → 1,973.13 the largest), W2b three (the cooked blend's 307 → 288), W9a chicken-fried-steaks|7 1,590.41 → 1,245.42, W9b classic-stuffed-bell-peppers|5 887.91 → 843.04, W7a light-new-york-cheesecake|5 471.74 → 165.56, W7b the Turkish eggs' yogurt 188.41 → 230.30, S14′ three (the nachos' 8 ounces 1,177.07 → 1,070.48), L368 palak-dal|9 (no grams → the zero row), W3 chicken-and-spiced-freekeh|10 (no grams → 718.20). Grams unchanged on every row but the freekeh's (and the curry leaves' zero row: no grams → 0.00 g). Per serving, the largest: sausage-with-grapes 397.79 → 637.63, the freekeh recipe 295.47 → 475.02, sausage-meatballs 618.19 → 738.11, sunday-gravy 890.52 → 970.47, chicken-fried-steaks 536.79 → 479.29. Nothing else moves: sections, notes and calls byte-identical to v112, no person decision touched, the buckets moving only as the two rows that left below-gate explain; the look-alike classes measured on the replay (the other sausages, turkey parts, yogurts, bulgur, farro, gelatin, oyster-flavored sauce, every line naming `flavored`) move 0. MEASURED CORRECTIONS OF THE DESIGN: W9b's entry as designed read the chuck key's own answer and landed a bison record with no detail (0 kcal, the recipe partial) — built on the answer its siblings read; S14′ moves one head noun (`oyster-flavored sauce`, `flavored` → `oyster`; its 7 rows stay) and one ALTERNATIVE's confidence in the shared contract golden (regenerated; the app suite joined the gate); and W6's recipe-level dependent, which the design expected to stay. **THE W6 DEPENDENT (stated; told to the owner):** the v94 braised-pair deduction (`braisedKept`, the fat a fat separator takes off a braised leg) is keyed on the RECORD, and 171493 is no key: braised-turkey|3 and the crowd's |12 no longer take v94's −163.40 / −270.69. No key was added, on a measurement: the leg record's own roasted pair 171494 is cached, and v94's protein tracer on it keeps 1.011629 of the energy and 1.023440 of the fat — the doctrine deducts NOTHING from the leg record (a key would ADD 1.16 %; the thigh record's −7.5 % came from its fattier raw composition, and the leg rows' energy is already below v112's deducted thigh energy). The rows fall −231.33 / −383.24, the recipes −67.94 / −112.55 a batch (529.28 / 546.98 a serving); v94's reach paragraph is corrected in place with a dated note. **THE BATCH** (wf_17b4fcd9-ead: 6 agents on claude-opus-5-5 — a fixer, a verifier, a closer, a delta verifier, a closer, a delta verifier; 1,375,186 tokens, 492 tool uses): round 1 FAIL on three MED — D1 the freekeh row's grams were not flagged approximate ("USDA portion" asserted bulgur's cup for freekeh; fixed, a `trimStandInFlagOf` arm on the 167781 precedent); D2 the lost deduction above was unannotated and the verifier proposed a `braisedKept` key (the closer measured the pair: REFUTED by its own figures, closed as stated); D3 the moved rows' pins did not pin the stored CONFIDENCE — 24 of the fixer's 28 "expected-equivalent" surviving mutants kept the record and moved a ruled row's confidence on the replay, and one of the verifier's own (the `ground beef` words narrowed to the chuck's) took it to 0.3825, below the gate, the stuffed peppers partial, with the whole file passing (fixed: the confidence on all 21 rows, the recipe's status, the (answer, words) of the three entries whose landing AND confidence were unchanged); round 2 FAIL on two LOW (the freekeh flag's case-fold with no pin; a grep count's breakdown); round 3 PASS, zero defects. **THE OWNER GATE:** the replay re-run by the owner — both orders byte-identical, every TSV and the buckets cmp-identical to verifier round 3's, exactly the 21 rows and the two statuses; the five new fixture details and three searches each equal to snapshot 33's cache row, no shipped fixture entry changed; 33 own mutants, each one site moved to its NEAREST NEIGHBOUR rather than dropped — 33 killed by a value, two of them a rank word added or dropped with the landing unchanged — killed by the stored-confidence pins of D3 (the dropped word by those pins alone, the added one also by a sibling-equality pin); one more SURVIVED the whole file and left the replay byte-identical: the dock applied to `flavored` whatever the query asks — the block's "a query naming `flavored` is exempt" had no pin; pinned on the recorded tortilla-chips answer (synthesized queries, stated), the mutant re-run and killed (0.990000 expected, 0.930000 read); one hand edit to lib code, a COMMENT that named two corpus lines as exempt queries (neither reaches the ranker holding the token). The hand edits verified by agents (wf_8982863c-175: two verifiers on claude-opus-5-5, 365,554 tokens): round 1 found the owner's new pin too weak — a narrower mutant of its own (the gate skipped for a hyphenated `-flavored` query alone) passed it, because the pin read only that query's first record and the docked flavored record still ranks first; each query's confidence is pinned now, the mutant re-run and killed (0.727500 expected, 0.667500 read) — and seven text items, each corrected; round 2 (wf_2ba483f2-27e, the delta; 129,241 tokens): every close holds, one more text item — which of the two confidence mutants dies by the confidence pins ALONE — corrected in the three places that said it. **CALIBRATION, the audit's own recipes** (seven of the 21 are in the sample; against the blind calibrators, as returned — at the engine's energy order, audit 7's correction, sausage-with-grapes reads −38.3 % → −1.1 % and the chili +0.5 % → +0.1 %, the other five the same): the freekeh recipe −36.0 % → +2.9 %, sausage-with-grapes −39.3 % → −2.6 %, the cheesecake +6.7 % → −0.8 %, the beef chili +0.1 % → −0.4 %, palak-dal unchanged at +0.1 %; two read AWAY — chicken-fried-steaks −5.6 % → −15.7 %, where the calibrator priced the printed raw weight on a cooked FNDDS record (2705831, protein 29.72 g per 100 g) and the audit's own adjudication of the line names 2646173, the record v113 lands, as the better one; and turkey-and-gravy-for-a-crowd −6.7 % → −7.8 %, where the calibrator's leg line is on 171493 too and differs by an unsourced bone share (2,540.1 g against AH-102's 2,254.35). **Suites at the gated tree:** server +3,456 ~4 (the base's +3,404 ~4 plus the 52 tests of nutrition_v113_test.dart), salt_shared +265, app +673 (the contract golden moved); analyzers clean; the 40 new or changed test files load without the corpus (+161 ~615, no load failure). Found in passing (backlog, not built): none new. **Archive:** `.claude/diag/2026-11-16/prep52/m100/` (the batch's whole scratch directory, the journal, `owner/`); the new reference `.claude/diag/2026-10-09/v113_*` (the owner's replay of the final tree on snapshot 33, which stays the replay base). NEXT: P3 (egg parts each on its own record; the app's three two-part labels — the app suite joins the gate).
- **2026-11-16 — The prep52 design pass, the owner's three design answers, and Matcher v112 (batch M99, prep52 chain P1 — poultry edible share; matcherVersion 97 → 98; five rows in four recipes move, −4,545.93 kcal; no migration; NOT deployed — the chain P1–P9 ships with ONE deploy at its end).** THE DESIGN PASS (wf_7807ae11-e1e: 8 agents on claude-opus-5-5 — five planners, a synthesizer, a critic, a reviser; 2,388,560 tokens, 709 tool uses; read-only, 0 FDC requests; the critic's 6 MUST-FIX and 9 NOTE items all applied): every NEW pattern of audit 7 measured over the whole library, not the sample, and cut into NINE batches, each one fixer and one gate, each bumping matcherVersion — P1 poultry edible share (5 rows, −4,545.93 kcal), P2 record choice (sausage, cube steak, ground beef, yogurt cheese, strained yogurt, tortilla chips, turkey leg quarters, curry leaves: 20 rows, +1,163.86; with the freekeh stand-in 21 rows, +1,882.06), P3 egg parts each on its own record (46 rows, +2,863.80), P4 unbleached flour on the unbleached record (166 rows, −1,944.56), P5 strained and discarded solids the step readers miss (6 rows, −1,258.09), P6 the bread slice, ginger and gelatin figures (126 rows, −885.68; with the espresso and mint figures up to 151 rows, −1,172.76), P7 shrimp shells and produce trim (17 rows, −1,217.72), P8 a counted piece beside a printed volume (outside the core, built on the decision below: 33 rows, +906.70), P9 measured step salt behind the seasoning zero rule (147 rows, 153 with a divided salt's eaten share; sodium only); each figure the design's model for its core (what is built with no owner answer), the conditional items named beside it; each batch's replay decides. The core: 533 row moves in 331 recipes, 27 recipes moving more than 5 % a serving. The spec: `.claude/diag/2026-11-16/prep52/design_v2.md` (with the planners' kits and the critique beside it). THE OWNER'S THREE ANSWERS (asked one by one in chat, each the recommended option): (1) an egg line naming parts ("2 large eggs plus 2 large yolks") is SPLIT, each part on its own USDA record (748967 whole, 748236 yolk, 747997 white) — reversing the checkpoint-5 "egg sum" — and the app gains three two-part labels on the approved v49 pattern (P3); (2) a serving RANGE ("Serves 4 to 6", 522 of the 1,198 recipes) keeps dividing by the low end — no change; (3) a whole-item yield ("Makes one loaf", about 70 recipes) is RELABELLED "per loaf" / "per batch", a mockup first, after the matcher chain. DECIDED BY THE ORCHESTRATOR under the standing authorization (told to the owner; any is reversible): freekeh counted as a flagged stand-in on dry bulgur 170688 at its 140 g cup (P2); the counted-piece-beside-a-printed-volume ruling of prep51 re-opened (P8); instant espresso on a sourced teaspoon (P6); the eaten share of a divided salt counted (P9); the three remaining changed rulings built as designed (turkey leg quarters on the now-cached leg record 171493, the classic chicken soup's whole bird, the measured step salt — the fourth, the egg sum, is the owner's answer (1)) and curry leaves as a zero flavouring. Owed to the owner: the whole-loaf label mockup; an ask to download USDA's AH-102 for the produce-trim rows it would source. **M99 → v112** (wf_6b8e0c85-68d: 4 agents on claude-opus-5-5 — a fixer, a verifier, a closer, a delta verifier; 867,554 tokens, 353 tool uses; verify round 1 FAIL on three LOW pin gaps and no code or row defect, round 2 PASS with zero defects). What it builds (docs/API.md "Matcher v112"): W1-A — a whole bird whose PREP reads "cut into N pieces (…)" naming breast pieces, thighs and drumsticks and nothing else counts those parts' share of the carcass, USDA AH-102 583 × 584–586: meat and skin 0.4399, meat 0.3811 (`wholeBirdKept`, `'chicken whole pieces'`), in place of the whole bird's ready-to-cook 0.608; W1-B — a skin set aside, then RENDERED and strained out no longer vetoes the skin-off move (`_skinVetoed`, `_skinRendered`, `_strainedAfter`), and a part-scoped skin sentence trips a whole bird whose kept parts name the part; W1-C — a whole bird whose breast alone is kept, "remaining chicken" to a strained stock, counts the breast (0.1998 / 0.1755, `'chicken whole breast'`), changing the STATED "stays on 171447 at 1,104 g" (corrected in place with a dated note). The readers read the line's `prep` field, never the raw line. THE FIVE ROWS (the replay on snapshot 32 against the v111 set; each also derived by hand — the printed weight × the share, × the record's kcal per 100 g): coq-au-riesling|0 171447 1,242.00 g → 171052 777.89 g (2,670.30 → 925.69 kcal); moroccan-chicken-with-olives-and-lemon|8 738.75 → 648.24 g (879.11 → 771.41); chicken-with-40-cloves-of-garlic|1 1,035.00 → 748.26 g on 171447 (2,225.25 → 1,608.75); classic-chicken-noodle-soup|1 171447 1,104.00 g → 171052 318.42 g (2,373.60 → 378.92); and the DEPENDENT classic-chicken-noodle-soup|0, the tablespoon of browning oil, 14.00 g → 4.84 g (126.00 → 43.56) — the ruled browning-fat plan sizes it from the recipe's heaviest counted meat row, now the kept breast. Per serving: coq 827.13 → 390.98, moroccan 373.24 → 346.31, 40-cloves 769.10 → 614.97, classic 523.91 → 177.72. Nothing else moves: sections, notes and calls byte-identical to v111 (calls 0), 0 person rows, the buckets equal; the class measured on the replay — the 23 other ready-to-cook whole birds, the 82 AH-102 part rows, the 3 Cornish rows, the 73 other poultry rows and every row of the five other vetoed skin-off recipes differ 0. GATE-P sw5–sw13 base vs tip: every tip-only combo is on classic-chicken-noodle-soup|0 (a new plan row: +44 / +44 / +3 / +75 / +56), sw10's one divergence is moroccan|8 against the snapshot's stored v111 row, sw11's 200 calls-only lines and sw12's 52 identical, sw13 0. THE OWNER GATE: the replay re-run by the owner — byte-identical to the fixer's and both verifiers' sets, exactly the five rows; 16 own mutants, each one site narrowed: 6 killed by a value, 10 SURVIVED the batch's pins (none a row defect) — seven now pinned by new synthesized negative paths (a pieces list that does not open the prep, a list of two kinds, a piece with trailing words, the breast "reserved" with no "remaining chicken" clause, a skin rendered again after the strain, a render that sets the skin aside in its own sentence, a render in the strain's own sentence; each mutant re-run and killed by its own value), two were arms of the render pattern that no sentence of the 1,198 recipes reaches — REMOVED, the one hand edit to lib code (`_skinRendered` is now `skin is rendered`, coq's own phrase; the replay byte-identical before and after; three mutants on the shipped pattern killed by a value), one (the kept list read as the breast alone) the owner first STATED as reaching only a stated limit — REFUTED by the verifier of the hand edits and now pinned (below), and the batch's one stated-equivalent mutant re-measured (7 cached records publish a ready-to-cook portion; the two whole-bird records are the two chicken records; the replay under it byte-identical). CALIBRATION, the audit's own recipe: against audit 7's blind calibrator (R56: 2,020.9 kcal a batch, 505.2 a serving) coq au Riesling read +63.7 % at v111 and reads −22.6 % at v112; of the 456.98 kcal now between them 249.18 is the engine's ruled alcohol retention on the wine (the calibrator counted it whole), 231.40 the 2 tablespoons of rendered fat the steps reserve and return (no ingredient line carries it — STATED, the class goes to the backlog), and the chicken line itself stands +6.7 % above the calibrator's 729.2 g on the same record; against the calibrator less that retention (1,771.72 kcal a batch) the recipe reads −11.7 %. The other three recipes are outside the audit's sample. THE HAND EDITS VERIFIED (wf_8fbd5094-aa6: two agents on claude-opus-5-5, one after the other; 345,273 tokens, 108 tool uses). A read-only recount of about 140 figures and claims of the hand-written text from the gate's files: 133 right as written, 7 findings (1 MED, 6 LOW). A mutating verifier: its own replay byte-identical to the new reference; 8 mutants re-spelled, each killed by the pin written for it and by no other; 8 of its own, 5 killed by a value and 3 SURVIVED; the whole server suite under each of the two mutants the owner had stated passed unchanged (+3,404 ~4). What they changed: the stated mutant was no equivalent — under it coq's skin sentence with its three kinds named thighs-first and its skin discarded does not trip, where v112 is exact — so that sentence is pinned and kills it; the render pattern's leading word boundary ("pigskin is rendered") and `_skinVetoed`'s early return (with no vetoing sentence the strain is never read) are pinned; the pattern's trailing boundary is STATED (no English word continues "rendered"); six text corrections (a grep count of 1 that reads 2, the basis of the −11.7 %, the reach of the stated-equivalent mutant, "three preps" for four lines of two shapes, this entry's batch figures on mixed bases, and "the four changed rulings" that listed curry leaves). ROUND 2, the delta (wf_22aee3cc-4b9: one agent, 199,755 tokens, 69 tool uses): the ten findings closed; the three new pins each kill their re-spelled mutant by a value and by no earlier expect, and two more of the verifier's own are killed; the trailing-boundary statement not refuted (no English word and no corpus text continues "rendered"); 94 figures of the changed text recounted, 89 right — five more LOW text corrections, applied (the count of text corrections above; the thighs-first pin also discards the skin; what `_skinPart` reads; the live step's request list; ground beef in P2's list). ROUND 3, read-only, on the text written after round 2 (wf_86922283-0f3: one agent, 125,695 tokens, 19 tool uses): the round-2 sentence right on 12 of 12 claims, every grep count of the API.md block re-run and equal, the tallies consistent; three LOW text items — strained yogurt missing from P2's list here, and two stale phrases in the commit message — corrected. SUITES at the gated tree, the owner's runs: server +3,404 ~4 on the live corpus (the base's +3,383 ~4 plus the 21 tests of nutrition_v112_test.dart; 0 load failures), salt_shared +265, app +673; the three analyzers clean, `dart format` 0 of 28 files changed; the 25 new or changed test files load without the corpus (+45 ~338, 0 load failures). FOUND IN PASSING (backlog, not built): a fat the steps measure and return with no ingredient line (coq's 2 tablespoons); a skin sentence naming one of several kept kinds. Archive: `.claude/diag/2026-11-16/prep52/` — `design_v2.md` and the design kits, `chain/` (the batch script and the brief), `m99/` (the batch's whole working directory, the journal, usage; `m99/owner/` the gate: the replays, the mutant kit and its logs, the suite logs). The new reference set is `.claude/diag/2026-10-09/v112_*` (the owner's replay of the final tree); the replay base for THIS batch was snapshot 32. THE LIVE STEP L55 (the same day, the owner's key copied into a scratch copy of snapshot 32 and removed after; 15 requests: the design's list less its two freekeh searches, whose answers were already cached): 8 record details cached — 172934 pork sausage, 2646173 beef top round, 170903 low-fat Greek yogurt and 2708202 plain tortilla chips (P2), 789951 unbleached all-purpose flour (P4), 173474 fresh peppermint (P6), 172183 and 172184 egg white and yolk (P3's piece weights) — 1 raw-only detail (2709797 green peas, NOT cached: one row lands it today as a search hit, so P7 decides), 4 searches (`cubed steak` and `beef cubed steak raw`: no raw cube-steak record, so the flagged top-round stand-in stands; `wheat durum`; `mint raw`: no mint-leaf record) and 2 Branded label searches read by hand (instant espresso powder: two labels print 1 tsp = 2.0 g; unflavored gelatin: two labels print 1 packet = 7.0 g). The keyless copy is SNAPSHOT 33 (`.claude/diag/2026-11-16/snap33.db`, md5 c9700138e5be0f6935e33310759560b3; foods 1,142 → 1,150, searches 1,915 → 1,919; the record of the step in `.claude/diag/2026-11-16/live55/README.txt`); STEP ZERO: the v112 tree on snapshot 33 reproduces the v112 reference byte for byte, calls 0 — none of the 8 details is landed by a row today. NEXT: P2 (record choice) on snapshot 33.
- **2026-11-16 — Owner rulings on the four items open after v111, and blind accuracy AUDIT 7 (no code; matcherVersion 97 and every stored row unchanged).** RULINGS (asked one by one in chat; each answered with the recommended option): (1) the GONE state on a rule line — KEEP v111's hold (`food_gone`, no grams, one ask); the stand-in marker stays backlog. (2) Y5 and Y6 (outside the matcher) — KEEP both; a defect a review measures outside the matcher keeps being fixed in the same batch and reported after. (3) The listen loop — LEFT as documented, no code; a checklist item for the first real deployment (the proxy must send `Host`, an origin-form target, never a one-line comma list of `X-Forwarded-Proto`). (4) The next item — the random-sample accuracy audit FIRST; Run 093/094 is not run now: v111 (the span from 5beedc4) gets its dual-fleet review TOGETHER with the batch the audit leads to (the owner was told that v105–v111 moved no library total: digest 763,726.73 since v104). **AUDIT 7** (wf_b7da65f5-999: 37 agents on claude-opus-5-5 — 20 auditors, 10 adjudicators, 5 calibrators, a synthesizer, a checker; 4.77 M tokens, 571 tool uses; read-only, 0 FDC requests): the FIRST uniform sample — 60 recipes drawn at random (seed 7) from the 1,198 of the v111 reference (`v111_{rows,recs}.tsv`), EVERY row of each: 681 lines, 643 counted, 54 complete / 6 partial recipes (library 1,055 / 143); audits 1–6 were stratified. Method = audits 5/6 (two blind auditors + one adjudicator per chunk; 10 chunks of 6 whole recipes), changed twice: the calibrators are BLIND to the engine (all 60 recipes by hand, batch kcal only — the synthesizer applies the engine's serving basis) and a checker recounts the headline. HEADLINE (library estimates, Wilson 95 %; among the 643 counted lines): food WRONG 5 = 0.8 % [0.3–1.8]; DOUBTFUL 35 = 5.4 % [3.9–7.5]; state WRONG 6 = 0.9 % [0.4–2.0]; mass beyond 15 %: LOW 10 = 1.6 % [0.8–2.8], HIGH 22 = 3.4 % [2.3–5.1]; CANNOT 3; counted but not eaten 51 = 7.9 %, of which 44 are 0 g bookkeeping rows and 7 carry grams (1.1 % [0.5–2.2], 482 kcal); uncounted lines that should count 8 of 38 (2 carry energy: freekeh 718 kcal and a whites-plus-yolks line, about 223 by the report's estimate). PER SERVING, err = (engine − hand) / hand, seeded bootstrap over the 60 recipes: against the blind calibrators (A) median |err| 5.0 % [3.5–7.1], mean 7.9 %, signed −0.4 % [−3.5 to +3.1], beyond 15 % 5 of 60, beyond 30 % 3 of 60; against the adjudicated line grams (B) median 0.5 %, mean 5.2 %, signed +0.8 %, beyond 15 % 4, beyond 30 % 3. The three beyond 30 % are one line each: coq au Riesling +63.7 % on A (a whole chicken counted with the reserved wings and back and the rendered skin), Italian sausage with grapes −39.3 % ("sweet Italian sausage" on the lean-links record 172952 with 171631 cached), chicken and freekeh −36.0 % (freekeh uncounted; STATED). A and B stand more than 15 % apart on the doughnuts, the barbecued chicken and the coq au Riesling: the truth is uncertain there. NEW PATTERNS by kcal at stake on the sample (5,154 in all — the next batch's input): W1 a whole bird with parts reserved / skin rendered off 1,804; W2 the sausage record 959; S1 strained, pressed or skimmed solids still counted 603 (9 lines, 5 recipes); W4 a 50 g bread-slice fallback where the record prints a 29 g slice 490; W9 raw cube steak on a cooked FNDDS record 391; W7 yogurt cheese on cream cheese 306; S3 separated eggs 207; S4 a count noun at its piece figure beside a printed volume 153 (3 recipes); S5 "shells reserved" shrimp 74; S6 weighed-then-trimmed refuse 66; S7 leaf herbs by the cup 52; S8 small-volume figures 36; S14′ flavored for plain tortilla chips 13; S13 salt the steps measure behind a zero rule (about 37 g of salt, sodium only). RULED or STATED patterns the auditors contest (1,930): freekeh 718; turkey leg quarters read as thighs 384; the 45.36 g sandwich-bread slice 261; cooked poultry 6 oz a cup 233; cooking oil poured off or wiped 176; thick-cut bacon 86; class stand-ins 56; fresh herbs on dried records 13; dropped zest 3. REFUTED auditor patterns (0 kcal): "extra-virgin olive oil 748608 and watermelon 2747675 count 0 kcal" — the engine reads the documented siblings (884 and 30 kcal per 100 g on the sample's 9 + 1 lines, the owner's recount); the auditors could not see the engine's kcal. SERVINGS: no calibrator's reading differs from the engine's basis; 28 of the 60 recipes print a range and the engine divides by the low end; a basis of 1 or 2 makes "per serving" a whole loaf (quick cheese bread 3,260.62; ciabatta 800.00). Against audit 1's counted strata (stratified, snapshot 16; like for like by gram source only): mass HIGH 16 % → 3.8 %, food WRONG 0.5 % → 0.9 % (intervals overlap). CHECKED: the checker's verdict was FAIL on three TEXT figures only (603 → 482 kcal on the seven lines; R37's B* −0.5 → −3.2 kcal per serving; R17 "13 %" → 15.0 %), corrected in place in the archived report (the returned file kept beside it); every section-0 figure is reproduced by the checker and by the owner's own recount (`owner/recount.py`, written without reading either's scripts). Archive: `.claude/diag/2026-11-16/audit7/` (kit/ with the sampler and the rebuild commands, run/, cal/, owner/, the journal, usage). NEXT: the design pass for the batch these patterns lead to, then the dual-fleet review over v111 and that batch together. (Corrected 2026-11-16, the prep52 critic's finding, measured by the owner: the audit kit's lookup helper read a record's energy as nutrient 208, else 957, else 958, while the engine reads 208, 958, 957 (`fdcNumbers` in nutrients.dart). 55 calibrator lines in 34 recipes sit on a Foundation record with no 208 whose 957 and 958 differ, and were priced at 957; re-priced at 958 (`owner/reprice958.py`), hand A reads median |err| 4.2 % [3.2–6.9], mean 7.6 %, signed +0.1 % [−3.0 to +3.6], beyond 15 % 5 of 60, beyond 30 % 3 of 60 — the A figures above (5.0 %, 7.9 %, −0.4 %) are the calibrators' as returned. Every line verdict and hand B are unchanged (`owner/recount958.out` is identical to `owner/recount.out`: no line priced on a better record sits on such a record). One calibrator line (the cannellini beans of R15, priced 75.4) used neither figure and is left as returned.)
- **2026-11-15 — Matcher v111 (batch fix111; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 091/092 over v110 (3dc4506..5beedc4) at the tip 5beedc4, union Y1–Y9; NO corpus row moves — the replay on snapshot 32 byte-identical to the v110 set; no migration; zero requests; ONE new error code, 400 `bad_request`; ONE optional scan-report field, `export_failed`).** THE REVIEW (2026-11-15, .claude/diag/2026-11-15/review091/; the forty-fourth dual-fleet run, the thirty-first on Sonnet 5.5): the launcher authored by an 8-agent workflow (wf_98242d13-aec; 2.22 M tokens, 586 tool uses); Run 091 = the Sonnet 5.5 fleet (wf_2a387a32-3bb; 36 agents; 4.23 M tokens, 797 tool uses; 13 raw = 13 claimed → 13 survived, 0 killed; 4 empty lenses) and Run 092 = the Opus 5.5 fleet (wf_06f27e66-de9; 32 agents; 3.89 M tokens, 632 tool uses; 13 raw = 13 claimed → 13 survived, 0 killed; 2 empty lenses; O/S 0.92× by tokens), identical args, sequential; the union's own measurements (wf_b61668d8-3bb: 3 agents, 0.83 M tokens, 307 tool uses) → union_Y.md: TWO MED (Y1, found by both fleets; Y5, which Sonnet alone reported, as a LOW docs premise, and the union measured through the real create endpoint), the rest LOW, no HIGH; Y6 claimed by NEITHER fleet (the launcher's own gap 4, measured by the union). THE RULINGS (the orchestrator's, under the standing authorization of 2026-10-07; fix111_brief.md; Y5 and Y6 lie OUTSIDE the matcher and are flagged to the owner): Y1 the rule row's target is its DETAIL, a GONE record holds the row `food_gone` on its own record, `_heldOnOf`'s own-record test reads the detail, a re-hold writes `held_on` as computed; Y2 "second food" only for a pair's second record; Y3 / Y4 pins for the fleets' surviving mutants; Y5 the minted slug cut, a failed export rolls the write back, the scan goes on past one row; Y6 a NARROW 400 for a Host or forwarded header that can move the routed path; Y7 the docs; Y8 my kits (outside the batch); Y9 one corpusless bridge pin. THE BATCH (wf_6f0f92db-203: fixer, verifier, closer, verifier — 4 agents, 1.06 M tokens, 402 tool uses; archive review091/fix111/): verify 1 FAIL on two LOW, no code defect (D1 a pin gap — the mutant removing the slug cut's trailing-dash trim survived, the `½` title's check vacuous; D2 an unstated moved shape — a row STORED before v111 under a 219–246-character id) → closer 1 (one test pin, docs) → verify 2, the DELTA: PASS, 0 defects. SHIPPED: **Y1** (MED, both fleets; base == tip, not a regression): `_ruleRowFor`'s target read `knownFood` first — a cached SEARCH hit, no portions — so with the peel's detail uncached and a search answer listing it a zest-plus-juice line was stored `auto`, UNHELD, grams NULL, FRESH, with no request and never re-opened (0536 line 3: 591.13 kcal per serving for 603.92). Now the target is the record's DETAIL (`_cachedFood`): one ask, the pair derived (86.0 g, two parts); FDC answering "no such food" holds the row `food_gone` on its own record (one ask, then none; the record's arrival re-opens it). (b) `_heldOnOf`'s own-record test reads `_foodFromCache` — with both details uncached a failure on the PEEL was pinned on the juice (a v110 regression; back to v109's output). (c) `IngredientMatchRow.copyWith` gains `clearHeldOn`, and `countFoodFailure` writes `held_on` as computed — a row held ON the juice whose juice arrived and whose peel then failed kept the stale `held_on`. MEASURED, NOT BUILT: a confirm with `apply_to_all` under the juice outage stores the plain confirm's row; the half rule's twin (1075 line 1) is stored with both parts in id order and in the bulk job's order. STATED: `withParts`' zest read and `_heldOnOf`'s parts loop stay on `knownFood` (moving the loop BREAKS — pinned); `gramsFor`'s 404 arm caches a search hit AS the food, so a cached "detail" can be a stand-in — BACKLOG, it needs a marker (a migration). **Y2** (LOW, a v110 regression): `_heldOnOther` fired on a ONE-food parts row — 0040 line 5's bacon row held on its own part 168322 was served `held_on` and worded "this line's second food"; now only when `held_on` is no stored part, or the part stored under it has role `juice` (the bacon row: no key, "this food", as v109). **Y5** (MED; PRE-EXISTING): the editor minted `manual-<yyyymmdd>-<slugify(title)>` from a title of up to 250 characters (266 characters; 766 with `½`) and the id is a FILE name — the create answered 500, the row STAYED with no export, and every later reconciliation scan threw at it. Now (1) the minted slug is cut at `maxMintedSlugLength` 190 (an id of at most 209, every derived file name at most 246 bytes); (2) `SaltDatabase.transaction` — the upsert and the export in one transaction, the create's source row with them (`_inTransaction` joins an open transaction); (3) the scan's self-heal catches a failed export per row, counts it in `export_failed`, logs ONE SEVERE and goes on; (4) MEASURED: an imported `id:` of 247 or more characters stored a row and broke the scan — `isSafeRecipeId` gains `maxRecipeIdLength` 218. STATED (D2): a row stored before v111 under a 219–246-character id is re-exported on every scan and a hand edit of its file is never reconciled (reach 0: the longest stored id is 97; no person uses the app). **Y6** (LOW at the app; PRE-EXISTING; neither fleet): dart:io builds the requested URI from `X-Forwarded-Proto` + `X-Forwarded-Host` (else `Host`) + the request line with no trust check, and shelf routes on it — `GET /` + `Host: h/main.dart.js?` was served the file. Now a `host` / `x-forwarded-host` value holding `/`, `?`, `#` or `\`, or an `x-forwarded-proto` value with a piece that is no scheme token, is a 400 `bad_request` (`ApiErrorCodes.badRequest`) right after the 414 check, in the uniform envelope, not logged; pinned on the production bind (anyIPv6) and on loopback IPv4. NOT changed, the owner's backlog decision: an ABSENT `Host` on the production bind is a bare pre-pipeline 500 (owning the listen loop in `run()`). **Y3 / Y4 / Y9**: pins — the 414 for a body-carrying POST, OPTIONS, an unknown method and a routes-arm path; the app's wording on an AUTO row held on its juice; the `apply_to_all` refusal under the outage; `_heldOnOf`'s pair arm on the two density juices and its parts loop; ONE bridge test that runs without the corpus (CI ran none of v110's). **Y7**: dated notes in docs/API.md. THE OWNER GATE (2026-11-15; archive review091/fix111/owner_gate/): the mutant runner's self-test on a scratch worktree at 5beedc4 (MUTS SELFTEST: ALL OK) and the gate kit's (GATE SELFTEST: ALL OK) — the outputs on file are the 17:07 CST runs, before the final mutant run and the final gate run. ONE HAND CODE EDIT: the batch's Y6 rule read the JOINED `x-forwarded-proto` value, so two header lines each a scheme (`https` then `http`, a proxy chain that adds its own line — answered at v110, where dart:io routes on the first line) were refused though no path moved; a refusal with no measured harm behind it, so narrowed to every comma PIECE a scheme token (`proto.split(',').every(_schemeToken.hasMatch)`) with a pass row and two refuse rows. OWN MUTANTS, one per ruled slot and NARROWED (per rule record, per arm, per reader, per piece), 20: against the batch's pins and my three new header rows 14 killed by a value, 6 SURVIVED after the batch's two verifier rounds — none a code defect: Y1 (b) the own-record test narrowed to the ORANGE peel (the pin held the orange row alone); Y5 `availableSlug` reading the UNCUT slug; `createRecipe` without its outer transaction (the `my-recipes` source row stayed after a failed first create); the scan's SEVERE removed; and two I believed equivalent — the target spelled `knownFood(…) ?? detail` with the detail still awaited first, and the gone row keeping `outcome.grams`. The first four closed by hand with a pin each (the O8 pin on the density pair 0142 line 8; the served slug; a NEW test — a FIRST create on a fresh database with a read-only library directory; the SEVERE record read in the scan test), each then killed by a value. HAND-EDIT VERIFY, round 1 (wf_195c6421-702: two verifiers, 0.38 M tokens, 114 tool uses): A re-attacked the code edit and the pins (seven mutants of its own spelling, each killed by a value; no `x-forwarded-proto` value passing the per-piece rule moved a path on either bind; the base's answers measured in a scratch worktree) and took the two equivalences — the `knownFood(…) ?? detail` spelling NOT REFUTED (STATED equivalent); the gone row keeping `outcome.grams` REFUTED: a portion-less stand-in resolves grams on 105 of the 115 corpus rule lines (the lemon and lime juices by density, the whole egg by piece, the whole lemon's two lines), both gone pins sat among the 10 where it gives none, and under the mutant a `food_gone` row stored and served 15.230404 g (0859 line 15) and 84.0 g (0866 line 7) — closed by a NEW pin on those two lines, where the mutant now dies by that value. A also found the header test's pass rows blind to a moved path ((404, entered once) for any path — the routed path is now asserted) and a PRE-EXISTING shape the header check cannot see, base == tip: a request target that is not origin-form (`GET @x/main.dart.js`) routes `/main.dart.js` with every header passing — STATED in docs/API.md, Conventions, with the deployment fact. B checked every hand sentence against the logs: six text defects (two adjacent "final tree" paragraphs with different counts; a gate cited as the final tree's though the docs moved after it; the self-tests' file times; an unmeasured "at every version"; a doc comment contradicting the new rule; "verified" written before the verify) — all applied. STATED with the new pin, MEASURED on both trees (the pin's state: the record's detail uncached, a search answer listing it, FDC answering "no such food"; owner_gate/zz_gone_probe_test.dart): v110 stored 0859 line 15 as (auto, 167747, no hold, 15.230404 g `density`) with no request, 511.45 kcal per serving unchanged — counted on the search hit — and v111 asks once and holds it `food_gone`, 510.34; 0866 line 7, v110 84.0 g `piece` at 498.97, v111 `food_gone` at 483.43. So in the GONE state v111 holds EVERY rule row, also the 105 lines v110 counted on the hit — a behaviour change of this batch with reach 0 on the corpus and the live library (it needs FDC to stop serving one of the seven rule records AND that record's detail uncached; no code evicts the food cache). Kept as built — a held row shows in the review queue and asks once; counting on the hit would ask FDC at every compute or cache the hit AS the food: the stand-in marker question (BACKLOG; flagged to the owner). Round 2 (the DELTA; wf_b29d3a9c-dd3: two verifiers, 0.31 M tokens, 67 tool uses): A PASS, 0 defects (three mutants of its own on the new pin, each killed by a value; the measurement above re-measured with its own probe, every value confirmed; the routed-path assertion shown non-vacuous); B four LOW text defects (the docs-reading log named no file; the probe's source was not on file; record 2709168 is the whole lemon, not a juice; a round-2 result written ahead of its verdict) — applied. All 20 mutants re-run on the final code and tests: 19 killed by a value, 1 the stated equivalent. The gate on that tree (run_gate.sh, its exit status the judge's — check_gate.py): GATE: PASS (27 steps) — analyze ×3, format, the replay cmp-identical to the v110 set AND to the verifier's final set, main == rev, calls 0, the buckets identical; suites server +3,383 ~4 (the batch's +3,381 and the two new tests), salt_shared +265, app +673; the five changed test files loaded without the corpus, 0 "Failed to load". The docs moved after that run (the measured GONE statement, round 2's corrections): the ten docs-reading test files re-run on the final docs, all passed — server +211 ~1, app +11, salt_shared +1 (owner_gate/docs_tests.log, which names the files and the docs' md5). DEPLOYED 2026-11-15 18:52 EST (0830783; CI 43776963000: green on the first run — Analyze & test ✓ 6m42s, Docker build ✓ 3m13s; .claude/diag/2026-11-15/review091/fix111/deploy111/): the new header check had been run against the live v110 build FIRST and FAILED there, as it must (`bundle_check.sh` exit 1: "(9) FAIL: GET / + X-Forwarded-Host: localhost/main.dart.js? → 200"; with it (1) and (8), the commit having moved HEAD and the tree past that build — 3 FAIL lines, 29 of 32 OK lines); `rows_md5.sh` BEFORE 987b04e4… (the kit's `<NULL>` form; the digest 763,726.73, 1,342 rows; caches 1,142 / 1,915 / 34,242; user_version 22); the v110 server stopped; `build_and_stage.sh` (main.dart.js 5,659,421 B, its md5 and ETag "dcea6003b3a11aad2301c40ea0af0c4e" — byte-identical to v110's bundle, public_hash c8e706c7… unchanged: no app source moved; the inputs hash moved to 7ecbd0ce…, salt_shared/lib being a bundle input) and `bundle_selftest.sh` ALL OK BEFORE `dart_frog build` (build/ == the tree by content — the kit's new check — and build/public == public) and the start (serverId 7069ff6f-ef94-42f9-8f72-eeb04ae42d35; no migration, user_version 22; matcherVersion 97 unchanged, so NO stamp moved; the boot scan 1,198 files, 0 skipped, 0 re-exported); bulk counts missing 0 / stale 0 before and after, the stale job 80 total 0 (no sweep, 0 requests: the caches unchanged); the reference v111_* = the owner gate's replay set, each file cmp-identical to v110_*; `compare_selftest.sh v111` ALL OK (16 mutations) then `compare_live.py --ref v111`: 1,198 recipes / 144 sections and 14,567 ingredient rows, both directions, 0 differing, the digest 763,726.73 unchanged, COMPARE: OK; `compare_db_selftest.sh` ALL OK (34 mutations; it now SAYS that the generated `host_id` is a function of the join key — compared tautologically, so no mutation behind it can exist: union_Y Y8's last kit item, stated, not pinned) then `compare_db.py` — the live database against the gate's REPLAYED one, recipe_nutrition on 12 columns and ingredient_matches on 17, both directions, three named clocks excluded — COMPARE-DB: OK; `rows_md5.sh` AFTER == BEFORE; live buckets == the reference on a `.backup` snapshot; held_on rows 0; `bundle_check.sh` exit 0, 32 checks ALL OK — its new checks live: (8) build/ == the tree and the listener started after the build, (9) `GET /` + `X-Forwarded-Host: localhost/main.dart.js?` → 400 `bad_request` and a comma-separated `X-Forwarded-Host` → 200, the shell; two raw requests more: two `X-Forwarded-Proto` lines (`https`, then `http`) → 200 (the owner gate's narrowing), `X-Forwarded-Proto: http://localhost/main.dart.js?` → 400; four live searches through the worker → 200 (292 / 214 / 42 / 319 results); the long-path probe: the 400 KB GET → 414 in 41 ms, the `/healthz` sent 5 ms after it answered in 33 ms and the one sent 50 ms after it in 2 ms (25,000 / 100,000 segments: 414 in 11 / 31 ms, the +5 ms `/healthz` in 6 / 26 ms) — the wait the Y7 correction describes, seen live; 21 log records since boot, all INFO (neither the 414s nor the 400s are logged). The sweep and the search probe each INSERT one session row for user 1 into the live salt.db and delete it on exit (sessions 0 before, 0 after). HAND-EDIT VERIFY round 3 (wf_3865d9cb-e9a: one read-only verifier, 0.11 M tokens, 13 tool uses), on the text written after round 2: PASS, 0 findings — run before the commit, recorded here. Cleaned up: the gate's replay database deleted, no scratch worktree, no copy of the live database left.
- **2026-11-14 — Matcher v110 (batch fix110; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 089/090 over v109 (b3d19f0..3dc4506) at the tip 3dc4506, union X1–X8; NO corpus row moves — the replay on snapshot 32 byte-identical to the v109 set; no migration; zero requests).** THE REVIEW (2026-11-14, .claude/diag/2026-11-14/review089/; the forty-third dual-fleet run, the thirtieth on Sonnet 5.5): Run 089 = the Sonnet 5.5 fleet (wf_6514e64e-fd7; 43 agents; 4.95 M tokens, 797 tool uses; 15 raw = 15 claimed → 14 survived, 1 killed; 4 empty lenses) and Run 090 = the Opus 5.5 fleet (wf_636a1c14-83c; 29 agents; 3.53 M tokens, 600 tool uses; 13 raw = 13 claimed → 13 survived, 0 killed; 3 empty lenses; O/S 0.71× by tokens), identical args, sequential; the union's own measurements (wf_53088ee1-e40: 3 agents, 0.53 M tokens) → union_X.md: ONE MED found by BOTH fleets (seven findings from five lenses — the new batch-regressions lens among them, on its first run), the rest LOW, no HIGH. THE RULINGS (the orchestrator's, under the standing authorization of 2026-10-07; fix110_brief.md): X1 a path over the bound is REFUSED, not passed through — 414 `uri_too_long` at the very top of the outermost, one bound in one place; X2 the pair's second record is its DETAIL (one definition, both readers); X3 `held_on` served and the texts name the line's second food; X4 a bridge word must hold a word character (ONE token of `_negatedAct`; its limits stay STATED, not tuned); X5 pins for the fleets' surviving mutants; X6 DECLINED (the lock group's bound would fail the real code under a stall); X7 the docs; X8 my kits and the review bundle (outside the batch). THE BATCH (wf_9b091ee7-d89: fixer, verifier, closer, verifier — 4 agents, 0.96 M tokens, 407 tool uses; archive review089/fix110/): verify 1 FAIL on four LOW, no code defect (D1 a pin gap — its mutant, the gone arm gated on the search stand-in, survived every pin; D2 a docs figure, 70 for 72; D3 an unstated equivalent; D4 a test comment's figure) → closer 1 (test + docs only) → verify 2, the DELTA: PASS, 0 defects. SHIPPED: **X1** (MED, a regression of v109's own W1 fix against v107 AND v108, anonymous): v109's `fileOf` answered null over 4,096 characters and the request passed UNTOUCHED to bare shelf_static — but a path padded with empty segments (`/` × 4,085 + `main.dart.js`) still names the file there, so every validator was skipped (`If-Modified-Since: garbage` or a 20-digit Range → 500 + a SEVERE record; v107 and v108: 200 + ETag). Now `maxRequestPathLength` (4,096) read by the FIRST statement of `buildOutermostMiddleware`'s handler — before the request id's `provide`, the method read, the validators and every route — answering 414 `uri_too_long` in the uniform envelope with a fresh id, `no-cache` and the security headers; `fileOf`'s guard and `_maxPathLength` deleted; `ApiErrorCodes.uriTooLong`. The bound is safe: the longest path a validated parameter makes is 558 (a 60-character tag, percent-encoded); STATED: a recipe SLUG has no validator (corpus max 82; reachable by id). Cost, in-process first byte: a 400 KB path 75.7 / 65.0 ms at the base → 56.6 / 37.7 ms (the residual is dart:io's own parse of the request line). **X4** (LOW; the ONE claim Sonnet's panel killed, revived by the union's three-version table): v109's bridge word `[\w'’-]+` admitted a punctuation-only token, so "Do not skim the foam - just fat." read a NEGATED skim at v109 and a real skim at v107 and v108; now `(?=[\w'’-]*\w)[\w'’-]+` — 11 of 216 table sentences move, each back to its v107 = v108 reading; the corpus scan 24,173 sentences, 0 differing. **X2** (LOW; base = tip, not a regression): `withParts` fetched a pair's juice only when `knownFood` answered null, and `knownFood` also answers a cached SEARCH hit (no portions) — 0536 line 3 stored the partial `second_food` (24 g of 86 g) with no request; now the gate and `_heldOnOf`'s arm read the DETAIL (`_foodFromCache`, through `_cachedFood`). **X3** (LOW): the matches body serves `held_on` when a hold waits on another record than the row's food; both 422s and the app's label and explanation line say "this line's second food" (text + one optional model field: no new screen). **X5**: pins (`windowOpen`'s forward arm and a small backwards step on all three readers; the throttle key's fallback line and the VM's real depth padding; two share-token row pairs). THE OWNER GATE (2026-11-14; .claude/diag/2026-11-14/review089/fix110/owner_gate/): the mutant runner's self-test FIRST, on a scratch checkout (ALL OK, its two new negatives — no recorded clean tree, a stale mutant with no marker — refused for the first time); analyze ×3, format; the replay cmp-identical to the v109 set AND to the verifier's final set, calls 0; suites server +3,362 ~4 (base +3,350 ~4), salt_shared +265, app +671, each as predicted; every changed test file loaded without the corpus. OWN MUTANTS on every ruled code item (X1–X5), narrowed by act, hold, rule, reader or request shape where the slot has one (the X1 bound also widened, by the query): against the batch's pins 7 of 14 killed, 7 SURVIVED after two verifier rounds — none a code defect: X1 one long segment (404 for 414); X4 a bridge word with a LEADING apostrophe, and the lookahead dropped for the DISCARD act alone and for the WIPE act alone; X2 the gone arm on a DENSITY juice; X3 the OUTAGE hold's body key and its refusal. Five closed by hand at once; the two acts I first STATED equivalent, by a construction argument and a seeded differential (4,000 generated sentences through three public reads: discard 0 differing, wipe 0; reuse 66, skim 8; pour-off 0 too, though live). A fifteenth mutant (the bound read from the path plus the query) was written with its pin. HAND-EDIT VERIFY (wf_faf8a45b-deb: two verifiers, 0.47 M tokens, 112 tool uses): A re-attacked the five pins with six mutants of its own spelling (each killed by a value) and REFUTED the equivalence — 14 of 35 hand-built discard sentences and 14 of 35 wipe sentences differ under the per-act mutants, every one a class my generator never built: the exclusion reads a bridge word's START, so an act verb after an in-word hyphen or quote ("re-discard", "pan-wipe") sits inside a bridge word and a span can reach it; B checked every docs sentence against the logs: nine LOW text defects (a miscounted lens figure, an overclaimed "each also narrowed", the fifteenth mutant never introduced, an unarchived gate), all applied; a DELTA round (wf_4a0f65d2-a69: one verifier, 0.22 M tokens, 50 tool uses) killed the new test's two acts with two mutants of its own spelling, by a value, and found three LOW text defects — round 1's own report had miscounted its rows (15 and 16 for 14 and 14) — applied. So the two acts are PINNED, in one new test ("Do not discard - re-discard oil." a real discard; "Do not wipe - re-wipe skillet." a real wipe), and the in-word-verb class is a STATED limit of the bridge (reach 0; not tuned). Three more own mutants on X5's window rule (its backwards arm dropped at ONE reader) are killed by the shipped pins. 18 of 18 killed by a value; server +3,363 ~4 with the new test. THE KITS (X8, mine): the mutant runner really refuses a tree that is not the recorded clean one; the deploy's database comparison reads generated columns too and refuses a missing replay; `bundle_check.sh` requires an exact count of OK lines and gains the 414 check (FAILED on the live v109 build, as it must); the long-path probe sends a second `/healthz` at +50 ms; the review workflow keeps a failed adjudication's reason. FOUND at this gate: my gate's ruled-rows step had been CRASHING SILENTLY since its input file was left a bare `[]` (the v109 gate too) — its stderr was not teed and nothing required its PASS line; the identity case was still covered by the replay's own cmp, so no result was wrong; fixed, with its negative. LESSONS: (1) a bound that passes an over-bound request THROUGH hands it to whatever lies below without the layer's guards — refuse at the top; and a stated limit's PREMISE ("a longer path names no file") must be measured, not argued; (2) the lens written for the last three batches' failure (a fix batch's own regressions) found the fourth's MED on its first run, in both fleets — it stays; (3) a panel's kill is re-read against the older versions: the killed claim was a regression against both; (4) per-HOLD and per-RULE narrowing belongs in the owner's mutant plan beside per-act — a pin on `food_gone` says nothing of `food_unavailable`, a pin on the orange juice nothing of a density juice; (5) a check that cannot fail is no check — a gate step's stderr is teed and its PASS line required; (6) an "equivalent" survivor is a claim to REFUTE, not to prove: my construction argument and my 4,000-sentence differential agreed and were both wrong — the generator shared my blind spot, and its positive control had already read 0 for a live mutant; a second reader built the counterexample in one round (the second time, after v109's). DEPLOYED 2026-11-14 16:11 EST (a5fd072; CI 43640758571: green on the first run — Analyze & test ✓ 6m11s, Docker build ✓ 3m28s; .claude/diag/2026-11-14/review089/fix110/deploy110/): the new 414 check had been run against the live v109 build FIRST and FAILED there, as it must (`bundle_check.sh` exit 1: "(7) FAIL: url.path 4,097 → 200", 27 of 28 OK lines), with the long-path probe's second `/healthz` at +50 ms (the 400 KB GET 375 ms, that `/healthz` waited 326 ms); `rows_md5.sh` BEFORE b8973941… (the digest 763,726.73, 1,342 rows; caches 1,142 / 1,915 / 34,242; user_version 22); the v109 server stopped; `build_and_stage.sh` (main.dart.js 5,659,421 B — v109's was 5,659,207: the app's hold texts and its new optional `held_on` model field moved — its ETag "dcea6003b3a11aad2301c40ea0af0c4e"; inputs hash 3266613c…, public_hash c8e706c7…) and `bundle_selftest.sh` ALL OK BEFORE `dart_frog build` (build/public == public) and the start (serverId aec71bbc-11c9-4fab-a2f7-a22508b9a2c1; no migration, user_version 22; matcherVersion 97 unchanged, so NO stamp moved); bulk counts missing 0 / stale 0 before and after, the stale job 79 total 0 (no sweep, 0 requests: the caches unchanged); the reference v110_* = the owner gate's replay set, each file cmp-identical to v109_*; `compare_selftest.sh v110` ALL OK (16 mutations) then `compare_live.py --ref v110`: 1,198 recipes / 144 sections and 14,567 ingredient rows, both directions, 0 differing, COMPARE: OK; `compare_db_selftest.sh` ALL OK (34 mutations) then `compare_db.py` — the live database against the gate's REPLAYED one: recipe_nutrition 1,342 rows on 12 columns (`computed_at` excluded), ingredient_matches 14,567 rows on 17 columns (`updated_at` and `child_stamp` excluded) — one column more on each table than v109's run, the generated `host_id` the kit now reads — COMPARE-DB: OK; `rows_md5.sh` AFTER == BEFORE; live buckets == the reference on a `.backup` snapshot; held_on rows 0; `bundle_check.sh` exit 0, 29 checks ALL OK (the 28 fixed and the app string "second food, which" in the served bundle), its new check (7) live: the slash-padded `url.path` of 4,096 → 200 with the ETag, of 4,097 → 414 `uri_too_long`; four live searches through the worker → 200 (292 / 214 / 42 / 319 results); X1 live, the same probe: the 400 KB GET → 414 in 46 ms and the `/healthz` sent 50 ms after it answered in 1 ms (25,000 / 100,000 segments: 414 in 8 / 23 ms); 20 log records since boot, all INFO (the 414s are not logged). Cleaned up: the gate's replay database and the scratch checkout deleted, no copy of the live database left. (Corrected 2026-11-15, Run 091/092 union Y7: "the `/healthz` sent 50 ms after it answered in 1 ms" does not show that a small request never waits behind an over-bound one — the 414 had answered at 46 ms, BEFORE that `/healthz` was sent. Measured in-process in batch fix111 (one run each, .claude/diag/2026-11-15/review091/fix111/out/o11/run.out): a small request sent on another connection 7.4 ms after a 400,001-byte path waited 69.1 ms (the 414 itself 74.6 ms), and one sent 5.9 ms after a 1,000,001-byte path 51.4 ms (the 414 56.7 ms) — about the 414's own time: dart:io's parse of the request line blocks the isolate, and dart:io bounds it at 1 MiB. The v109-build figure above stands — that `/healthz` waited 326 ms behind the 375 ms GET: it was sent while the GET was still being answered.)
- **2026-11-13 — Matcher v109 (batch fix109; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 087/088 over v108 and the search worker lifecycle (b885baf..b3d19f0) at the tip b3d19f0, union W1–W19; NO corpus row moves — the replay on snapshot 32 byte-identical to the v108 set AND the salt_shared corpus golden byte-identical; no migration; zero requests).** THE REVIEW (2026-11-11/13, .claude/diag/2026-11-11/review087/; the forty-second dual-fleet run, the twenty-ninth on Sonnet 5.5): Run 087 = the Sonnet 5.5 fleet (wf_bef5cf96-cb6; 52 agents, 1 failed; 5.77 M tokens, 976 tool uses; 19 raw → 18 claimed → 15 survived, 3 killed; 2 MED; 2 empty lenses) and Run 088 = the Opus 5.5 fleet (wf_2ba64ebe-50b; 33 agents, 4.02 M tokens, 743 tool uses; 11 claimed → 10 survived, 1 killed; 2 MED; 3 empty lenses; O/S 0.70× by tokens); the union W1–W19 (union_W.md): both MED found by both fleets, no MED missed outright — but ONE reproduced Sonnet MED was DROPPED by the review workflow itself (its adjudicator's worktree was misprovisioned and the failed adjudication discarded the finding: recovered from the journal, confirmed by the owner's own run; the bundle patched so a failed adjudication KEEPS its finding as `unadjudicated` — W19), and one claim Opus's own panel had KILLED was REVIVED by the union's re-read (W13: the votes conceded the mechanism). THE FIXES (docs/API.md "Matcher v109" — symbols, grep commands and hit counts, never a line number): W1 MED a v108 REGRESSION — `fileOf`'s per-segment join was QUADRATIC, synchronous, on every request the outermost sees: one anonymous 400 KB path of 200,000 segments stalled the server 8,973 ms (v107: 70 ms) — now an O(1) length bound (4,096 characters: longer names no file, the request passes untouched) before any work and ONE linear pass (`staticJoin`), 59 ms; W2 MED the owner's deploy kit, a second time — `compare_live.py` compared two RECIPE fields (kcal, status), so a database with every recipe's grams doubled passed `COMPARE: OK` (fixed by the owner: `compare_db.py`, the live database against a fresh REPLAY on every column of both tables but three clock fields, both directions, its own 34-mutation self-test); W13 the two card-hydration lookups (`_tagsFor`, `_favoriteIdsAmong`) through the prepared cache with ONE fixed text each (`IN (SELECT value FROM json_each(?))`) — a transient statement kept a READ TRANSACTION open in a killed search worker's connection and every later checkpoint stopped there (the WAL 12 → 37 MB, measured; now busy 0 and an empty WAL in 3 of 3 kill probes); W9–W12 the search worker — the channel read ONCE after the spawn (an eviction in between was a bare `_TypeError` and a leaked port: now the lifecycle's StateError), a test seam for a worker that dies on its own (the exit handler's crash arm had no pin), pins for the `_disposed` guard and for the exit wait's bound (it holds the wait under 2.5 s, not the figure 1 s — G7), u1 "equivalent by measurement"; W4 the SEVERE throttle keyed on the error type + the first frame in the server's OWN code with its depth stripped (the top frame merged every SqliteException and every `.first` into one site for 60 s); W5 ONE window rule `windowOpen` (never seen / passed / the clock went backwards) for the throttle, the untrusted-proxy warning and the admin log-read audit; W8 the pair row's second record fetched in ONE place, `withParts`, for every caller — a confirm while FDC answers "no such food" for the juice (a request per PUT and per compute, never re-opened) and an un-skip with the juice uncached (no fetch at all; its arrival re-opened nothing) stored a fresh partial with `held_on` null: now held `food_gone` / `food_unavailable` ON that record, re-read cache-only (`_rereadsHold`, one rule for the decided arm, the engine arm and `settleKeyInRecipe`) and re-opened by its arrival (`underivedSql` reads both no-record holds); sw13 gains the un-skip and the gone-confirm shapes with controls; W6 the negated-act bridge — a comma before a contrast word ends it ("do not skim the broth, only the fat." a skim again: v108's regression vs v107), a bridge word may hold an apostrophe or a hyphen, and the exclusion reads the act's own inflected verb; W16 the span memo keyed on the SENTENCE (its length counted once: five negated acts per sentence filled the 2 MiB bound inside one section — 5,600 scans for 3,200); W7 the share token admits a spaced mixed number and a range ("(1 ½-2 recipes)"; salt_shared); W3 + W14 two static-arm pins (a spelling that still differs after the join; ONE fixed file name in the served directory, cleaned at start); W15 run.sh refuses a broken sweep (the settle's status, every shard's status, exactly N SUMMARY lines); W17 the docs corrected in place with dated notes. THE BATCH (wf_13077639-91d; 4 agents, 1.17 M tokens, 541 tool uses; PASS in 2 rounds, the second a DELTA round): verify 1 FAILED on D1 MED — W7's new share token was itself QUADRATIC per `(` run (one `matchAndCompute` over 400 cap-length reference lines 16,162 ms for 490 ms; the hyphen sat in both the token class and the range separator: the range's first number now reads without it — 400 such lines through `parseShare` 5,605 → 59 ms — and a COST pin holds it) — and four LOW pin gaps (a two-digit frame depth, "rather" / "but", the en dash, the lookups' first id); all closed, 0 new. THE OWNER GATE (2026-11-13; .claude/diag/2026-11-11/review087/fix109/owner_gate/): on the batch's PASS tree the replay was byte-identical to v108_* and cmp-identical to the verifier's set (0 calls), analyze clean ×3, format 0 changed, suites +3,349 ~4 / +261 / +669 — then SIXTEEN own mutants, one per ruled slot: 6 killed (5 by a value; `_ruleRowFor` read cache-only by 15 uncaught errors and no compared value — said) and TEN SURVIVED. Four of the ten were the W6 exclusion's stems (drain, discard, reserv, wip: no pin read any act's exclusion but skim's — the "skimmed" row), and reading why found a REGRESSION OF THIS BATCH that both verifier rounds had passed (G1): the fixer's stem + `\w*` exclusion ended the bridge on an adjective or noun on a two-word act's stem — "Do not pour off the drained fat." read a REAL pour-off (v107 and v108: forbidden; reach 0 — the corpus holds one negated act). RULED: the exclusion reads the act's inflected verb WITH its particle (`(?:pour|spoon|drain)\w* off`, reuse's `scrap\w* up`), one parameter; the four sentences and one row per act pinned. The other six: "then" of the contrast list (G2, pinned), the throttle key's fallback for a trace with no frame of the server's own (G3, pinned), the un-skip's new catch rethrowing a GLOBAL failure (G4, pinned — both catches by a value), the carried row's cache-only fetch (G5: its pair branch UNREACHED on every measured input — the reading names only two shapes that would reach it (a weighed line other than the line, carrying a pair the line lacks; a provider changing its answer for the peel within one derivation), a corpus count (16,510 lines, 5 pairs, all on the line itself) and a reach probe (23,848 visits, 0 hits); stated), the channel read "before the port exists" (G6, stated unpinned) and the 1 s exit-wait bound, whose pin holds "under 2.5 s" (G7, stated). THE GATE CLOSE (wf_47cffd69-546; 4 agents, 0.81 M tokens, 285 tool uses; closer 2 → verify 3 → closer 3 → verify 4): every code, pin, mutant, replay and suite item PASSED in verify 3 and again in verify 4; both FAILED on TEXT alone, reach 0 — verify 3: a two-word act's participle WITH its particle before the object ("Do not pour off the poured off fat." reads a real pour-off where v107 and v108 read none) unstated, a false "(= v107)", two W8 sentences against their logs; verify 4: the exclusion's `\w*` reads ANY word on the stem ("the skimpy fat"), stated by the owner (API.md W6 and the engine's doc comment). RULED not narrowed: a regex cannot tell a participle from a second act, the hyphenated spelling ("the poured-off fat") reads forbidden, the corpus scan differs on 0 of 24,173 sentences, and each narrowing or widening of this bridge has cost a regression (v108's against v107, the fixer's W6 against both). THE OWNER'S DELTA GATE (the final tree): TEN own mutants — six on G1, each an act's pattern NARROWED instead of removed (closer 2 and the verifiers had removed them), "then" misspelled, the G3 fallback on another frame, and G4's two catches each swallowing a global failure — 6 killed by a value, 4 SURVIVED: the throttle fallback on the BOTTOM frame (`frames.last`: G3's pin held one-frame traces — now two new top frames over one shared bottom frame: the mutant 6 records for 7); reuse without its PARTICLE (`scrap\w*` for `scrap\w* up`, the reuse analog of G1, unpinned — now "Do not deglaze the scraped skillet. Pour off the fat." {20}, the mutant {}); discard and wipe BARE — equivalent on every realistic shape (`_Fat.discards` and `_pansWiped` read only the bare verb contiguous with its object, so no inflection is ever a real act: 17 probe sentences read alike; stated, no pin — and "Do not discard the discardable fat." loses a span, never a verdict). Then the replay byte-identical to v108_* and cmp-identical to verify 4's set (0 calls, 0 person rows); suites server +3,350 ~4 (base +3,329 ~4), salt_shared +261 (+7), app +669; analyze clean ×3, format 0 changed, the six changed test files load without the corpus (0 "Failed to load"). THE HAND-EDIT VERIFY (wf_49307017-e3d; 2 agents, 0.54 M tokens, 179 tool uses — the owner's hand edits since verify 4, five files): verify 5a (the code, the two pins and the API.md block, by measurement) — no code, pin, count or grep finding, the two new pins killed again by its own spellings (the second-frame fallback too; two G3 spellings W4 does not claim survive — the fallback keeping its `#N`, equivalent: a top frame is `#0`; the top frame's file without line:col), and TWO text defects: the discard / wipe equivalence REFUTED as written (ten sentences, none a recipe's — a bridge word holding the bare verb after a hyphen or a quote, "Do not wipe the wiped re-wipe skillet." — move a verdict; 64 others and the owner's 17 read alike: restated "on every realistic shape") and the under-load passage (23 s, not 20; the first search had been sent); verify 5b (this entry against the archive, read-only) — 13 text defects, each applied (a pin's figure, two figures' provenance, six overclaims — "and pour's", "UNREACHABLE", "each … NARROWED", a causal "because", "four more survivors", "every column" — two inverted "X for Y", a misquoted brief, a report called a question, a time range). Verify 6 (wf_36076fb6-610; 1 agent, 0.20 M tokens, 54 tool uses; read-only, on that last docs delta and on the commit message): the fifteen applied, and SEVEN more text defects — every one in a sentence the owner had just added (a "fell … to 159 %" read off ONE sample: the burners' CPU shows no drop beside a foreground run; a time off by ~4 min; "64 more" for 60; the commit message's "no endpoint or response change" — a confirm on a pair row held `food_gone` answers 422) — applied as written. THE BURNER INCIDENT (2026-11-13 ~11:12–12:11 CST): the brief asked the fixer for the wiring file "100 of 100 under CPU load (as close1 did: ~45 busy processes)", as the lifecycle's closer 1 had run it; its loop ran 45 NORMAL-priority busy loops for ~59 minutes (load average 168 on 15 cpus) and the owner's machine became unusable — stopped by pid on the owner's report, an addendum withdrew every load loop from the agents (the fixer re-started its loop once, ~12:12 by the files' clocks (its note says 12:16), before it had read the addendum, and stopped it itself within ~1 min), and that loop has NO result (it kept no iteration count). The under-load run is now the orchestrator's alone: the burners AND the test under `taskpolicy -b` (background QoS: they contend with each other in a band of ≈3 cores here; the iterations that began beside a foreground test run's start took 150–169 s, though the burners' one CPU sample per iteration shows no drop (a mean 319 % in the 35 taken during a foreground run, 298 % outside; run 83's 159 % is one sample); the file alone in the band 15 s, with 30 burners 28 s, with 45 a median 39 s), a per-iteration log, and a SEPARATE checkout (the fixer's first idle loop lost 30 runs to its own engine.dart edits: the wiring test compiles engine.dart). RESULT: 99 of 100, on a checkout whose search_service.dart, wiring test and salt_database.dart are md5-identical to this commit's. The one failure (iteration 83) is the test's 30 s default timeout in "a stale request's timeout never kills the replacement", before its scenario's second request: the first search was sent ≥ 29.7 s in and the second only after the tearDown's dispose, so setUp + the spawn took ≥ 29.7 s (a spawn hung until the tearDown cannot give this log: `svc.dispose` is registered only after the spawn returns) — in an iteration of 150 s that began 23 s before verify 3's full server suite started in the foreground. The six iterations over 120 s are the cold first one (130 s) and the five that began beside the start of a foreground 6–7-minute test run (150–169 s): of those five, four passed and this one timed out; the 94 iterations under 51 s all passed. Not an assertion and no value the lifecycle code produced; NOT re-run for a clean 100. Not established: whether the stretch was the CPU share or macOS's background I/O throttling. LESSONS: (1) a load loop is the ORCHESTRATOR's, at background QoS, with a per-iteration count — never a brief's "under N busy processes" (a memory note; the owner reported the machine slowing down); (2) a background loop's load includes every foreground job — run it ALONE, or stamp its iterations against the foreground jobs as here; (3) the owner's mutants found what two verifier rounds passed — a stem pinned for one act is not the class: one mutant per ACT, and a pattern NARROWED finds what a pattern REMOVED does not (the delta gate: reuse without its particle survived where its removal had been killed — a pin added; discard and wipe bare survived as equivalents on every realistic shape); (4) a mutant that survives may be EQUIVALENT — read the positive reader before writing a pin (discard, wipe) — and an equivalence is a claim to have attacked: verify 5a found the ten sentences, none a recipe's, where it fails; (5) a reviewer's failed adjudication must KEEP its finding (W19: the bundle patched); (6) the deploy kit compares against a REPLAY, column by column (W2) — a reference of chosen fields passes whatever it did not choose. DEPLOYED 2026-11-13 19:31 EST (b4f0872; CI 43534480279: green on the first run — Analyze & test ✓ 5m38s, Docker build ✓ 3m37s; .claude/diag/2026-11-11/review087/fix109/deploy109/): the OLD build (b2e9da7) started FIRST, for W1's live negative — ONE anonymous GET of 200,000 `a/` segments (400 KB) answered in 9,539 ms and a `/healthz` sent 300 ms after it waited 9,230 ms (25,000 / 100,000 segments: 101 / 757 ms); `rows_md5.sh` BEFORE b8973941… (every column of ingredient_matches + recipe_nutrition; the digest 763,726.73, 1,342 rows); the old server stopped; `build_and_stage.sh` (main.dart.js 5,659,207 B, BYTE-IDENTICAL to v108's — the ETag "ac4d57d33f1b78ae9226eecb888210f6" and public_hash d7b9ed64… unchanged: the share-grammar change is not reachable from the app — while the inputs hash moved 09dd4b96… → 03905c06… because packages/salt_shared/lib is an input) and `bundle_selftest.sh` ALL OK BEFORE `dart_frog build` (build/public == public, 55 files) and the start (serverId 06f537f8-80d9-4bb8-bb2c-77342ea4c5ea; no migration, user_version 22; matcherVersion 97 unchanged, so NO stamp moved); W1 AFTER, the same probe: 296 ms and `/healthz` 1 ms (25,000 / 100,000: 47 / 152 ms) (corrected 2026-11-14, Run 089/090 S10 / O10: this probe sent its `/healthz` 300 ms after the GET started — AFTER a 296 ms request had answered — so it could not show a stall shorter than 300 ms; re-probed on the live v109 build with a second `/healthz` at +50 ms: the 400 KB GET 375 ms and that `/healthz` waited 326 ms — the residual was a stall of about a third of a second per such request, not 1 ms; v110 X1 refuses the path at the top); bulk counts missing 0 / stale 0 before and after, the stale job 78 total 0 (no sweep, 0 requests; caches 1,142 / 1,915 / 34,242 unchanged); the reference v109_* = the delta gate's replay set, each file cmp-identical to v108_*; `compare_selftest.sh v109` ALL OK (16 mutations) then `compare_live.py --ref v109`: 1,198 recipes / 144 sections (kcal per serving + status) and 14,567 ingredient rows (twelve fields), both directions, 0 differing, COMPARE: OK; NEW (W2) `compare_db_selftest.sh` ALL OK (34 mutations, each with its required exit) then `compare_db.py` — the live database against the gate's REPLAYED one: recipe_nutrition 1,342 rows on 11 columns (`computed_at` excluded), ingredient_matches 14,567 rows on 16 columns (`updated_at` and `child_stamp` excluded), both directions, COMPARE-DB: OK; `rows_md5.sh` AFTER == BEFORE; live buckets == the reference on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; `bundle_check.sh` exit 0, 25 checks ALL OK; four live searches through the worker → 200 (292 / 214 / 42 / 319 results); no SEVERE record since boot. NOTED at the cleanup: two copies of the LIVE database from the kit's authoring (2026-11-11) had stayed in the scratchpad for two days — deleted with 282 other scratch database files; a kit's self-test deletes its own copies.
- **2026-11-09 — the search worker's lifecycle (the search_isolate_wiring_test flake v108 named as a follow-up; no matcher change, no migration, no API change).** One test, two symptoms, both reproduced before the fix: (1) the tearDown's `deleteSync` "Directory not empty" — an evicted worker is only asked to die and `dispose()` returned at once, so the search it was evicted under re-created `salt.db-shm` under the recursive delete (16 and 25 of 300 idle, 91 of 600 under load; 0 of 600 when the evicted worker is idle); now every kill goes through `evict()`, which keeps the isolate's exit signal, and `dispose()` waits for all of them, bounded at 1 s. (2) CI's `emitted (items: [], total: 0)` — a zero timeout raced a zero timer against the reply; a non-positive timeout is now expired before the reply is awaited (production passes the 10 s default only). Each fix has a pin killed by a value; the two are separate (the second alone still failed 7 of 600 under load). (3) A killed worker's SQLite connection was never closed (sqlite3 2.9.4 closes from a Dart `Finalizer`, which does not run for a dead isolate; `lsof`-measured): the worker now opens with `closeAtIsolateExit`, native finalizers that close the connection and its cached statements when the isolate is gone, before its exit signal; pinned through SQLite (`PRAGMA journal_mode = DELETE` on a fresh connection). STATED limit: a kill landing while a statement is first being prepared, in the two uncached hydration lookups, or between `sqlite3.open` and the connection's attach still leaves the connection open (a cold worker's first few hundred microseconds; production evicts after 10 s, and since (4) only a request's OWN timeout evicts). The finalizers running at ONE isolate's exit is measured VM behaviour held by the pin, not an SDK guarantee (`NativeFinalizer`: "at the latest, when an isolate group shuts down"). Closing the handle from the serving isolate was tried and REJECTED — it double-finalizes FTS5's internal statements (segfault, reproduced). (4) The closer, 2026-11-11 (verify round 1 FAIL: A 3, B 8 defects; three pre-existing siblings fixed): a timed-out request evicts only the isolate it was sent to (`identical(_isolate, target)`; a stale timeout killed the replacement — serving, or spawning so that every later search hung: 9 of 31 hung in verifier A's sweep — corrected 2026-11-13, v109 W17: 9 of 31 is the figure of the tree PATCHED so far, before this rule; the BASE tree hung 7 of 31 (verify_A.md) — pre-existing, not a regression of the patch); `_spawn` races `ready` against the exit signal, so a worker that dies before it is ready fails the spawn (StateError) instead of hanging it forever; `dispose()` awaits a respawn in flight (2 s) and then evicts whatever the slot holds — shutdown's worst case ≈10.1 s from the signal when a respawn is in flight, else ≈8.1 s. New pins: a rollback-journal `BEGIN EXCLUSIVE` group holds a worker inside SQLite — the stale-timeout pin, the late-exit pin (3 spawns for 2) and the dispose kill-and-wait pin (`released` false for true under the kill dropped, the wait cleared, the wait skipped), each asserting nothing a starved worker falsifies on the real code (one stated assumption: the dispose pin needs the worker to start the search within the 2 s reply bound); the two dies-before-ready pins (the base HANGS); the dispose-during-respawn pin (`refused: database is locked`). UNPINNED, stated: the timeout raised AFTER the send (a negative wait) and the connection's `detach` (undefined behaviour, no observable value). The wiring file 100 of 100 idle and 100 of 100 under 45 busy processes; full suite +3,329 ~4. Detail and measurements: docs/API.md, "Search worker lifecycle"; evidence: .claude/diag/2026-11-09/wiring-flake/ (its README names what each log holds). OWNER GATE 2026-11-11 (the patch came from a side session; gated here): the replay byte-identical to v108_* (salt_database.dart is on its path), suites +3,329 ~4 / +254 / +669, the wiring file 40 of 40, nine own mutants — eight by a value, the race dropped by the test's 30 s timeout (RULED accepted: the hang is the defect); RULED the ≈10.1 s shutdown worst case stays as stated. Verified by two verifiers on the author's patch (11 findings) and three closer / delta-verifier rounds (no executable line changed since the first — round 2 reworded two comments; round 2's closer left a live mutant in the tree — restored by the verifier, the runner now restores from a signal trap). DEPLOYED 2026-11-11 14:08 EST (b2e9da7; CI 43084198699 green on the first run — Analyze & test ✓ 6m25s, Docker build ✓ 2m14s; .claude/diag/2026-11-09/wiring-flake/owner-gate/deploy/): no bundle rebuild — the six bundle inputs are unchanged since 7c7f2d7 (bundle_check (1) the recorded input hash == HEAD's, (1d) public/ holds what was staged); `dart_frog build` and the start (the app had stopped the v108 server; no migration, user_version 22; matcherVersion 97); the stale job 77 total 0, 0 requests (caches 1,142 / 1,915 / 34,242 unchanged); `compare_selftest.sh v108` ALL OK then `compare_live.py --ref v108`: 1,198 recipes / 144 sections / 14,567 ingredient rows, 0 differing, the digest 763,726.73 unchanged; `rows_md5.sh` AFTER == BEFORE; live buckets == v108_bucket.out; bundle_check (1)–(6e) 0 FAIL; live through the search worker: four searches (a word, tag:, title:, ingredient:) → 200 with 292 / 214 / 42 / 319 results; a live SIGTERM (the app's stop): 'Shutdown complete' 10 ms after 'SIGTERM received' on stdout, the WAL file at 0 bytes after — then started again (serverId bcaaf94d-08cc-4155-b6eb-385323a11380), the same searches and COMPARE: OK. NOTED, pre-existing: the admin log store never holds the 'Shutdown complete' record (its subscription is cancelled in `disposeServer()` before that line is logged) — 32 'SIGTERM received' records and 0 'Shutdown complete' in the two log generations; read the stopped process's stdout for it.
- **2026-11-09 — Matcher v108 (batch fix108; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 085/086 over v107 (069fe70..b885baf) at the tip b885baf, union V1–V13; NO corpus row moves — the replay on snapshot 32 byte-identical to the v107 set AND the salt_shared corpus golden byte-identical; no migration; zero requests).** THE REVIEW (2026-11-09, .claude/diag/2026-11-09/review085/; the forty-first dual-fleet run, the twenty-eighth on Sonnet 5.5, the FIFTH fleet pass over the fleet's own fixes): Run 085 = the Sonnet 5.5 fleet (wf_3dfcc758-c13; 32 agents, 3.78 M tokens, 697 tool uses; claimed 18 → 18 survived, 0 killed; 5 MED + 13 LOW; 1 EMPTY lens — performance-rule-c) and Run 086 = the Opus 5.5 fleet (wf_f9356c50-b02; 30 agents, 3.58 M tokens, 608 tool uses; claimed 16 → 16 survived, 0 killed; 2 MED + 14 LOW; no empty lens; O/S 0.95× by tokens); the union V1–V13 (union_V.md; no MED mechanism missed outright by either fleet). THE FIXES (docs/API.md "Matcher v108" — symbols, grep commands and hit counts, never a line number): V2 MED one method gate — dart_frog 1.2.6's `Request.method` throws for a token outside its enum and the outermost catch read it again in its own log text (a bare shelf_io 500 once per window, no record ever written): ONE read at the outermost entry inside the security-headers path → the 405 `method_not_allowed` envelope with `Allow`, the request id and no-cache, nothing logged, no second guard; V1 MED one throttle — v107 throttled only the outer catch-all, so a truncated JSON body on the anonymous login wrote a full stack per request one layer down (~2,500–3,000 requests evicted both log generations): `SevereThrottle` (one definition, an injectable clock, ONE instance both catch-alls read), a record when the site is new, its 60 s window passed or the clock went BACKWARDS, EVERY written record with its stack (v107's "stack only on the first" REVERSED, ruled), the bookkeeping after the write; V5 + V4 + V8 the static arm answers exactly what shelf_static answers — v107's separator refusal (the owner's ruling) was wider than the harm: it 404ed `PUT /api/v1/tags/%2Fquick/style` and the SPA deep link `/r/a%2Fb`; the refusal and the `api` special case are DELETED and `fileOf` resolves as shelf_static 1.1.3 does (the POSIX join of `request.url.pathSegments`, a file, its real path inside the root — no new dependency), the invariant pinned row by row against BARE `createStaticFileHandler` (the pipeline differs only by the validators' headers; an ETag exactly on a file), `GET /` → 200 pinned through the outermost seam (V4 MED: no pin held the front door), and the owner's WRONG v107 rationale for deleting the dot-segment clauses corrected (it is shelf's `Request` constructor, not `Uri`, that keeps a dot segment out — the deletion stayed equivalent); V3 MED the pair fetch reads its consumer's predicate — v107 U4's juice fetch ran for a PICK (a row `withParts` never splits), so a person's pick of a citrus peel during a juice outage was stored underived and held out of the totals: `_splits` + `_pairOf` are ONE definition read by `withParts`, the fetch and `_heldOnOf`, which now names the rule's second record on a row storing no parts; sw13 gains the pick-on-a-pair shape with a measured control; V6 the negation verdict by MATCH SPAN (v107's per-clause verdict regressed "Skim the foam from the broth; do not skim the fat.", split a coordinated object and let the bridge swallow a second verb): `_negatedSpans` found ONCE per (sentence, act) across every reader, a verb forbidden iff inside a span, an object counted only outside every span; `_forbids` / `_forbiddenAt` / `_clauseCut` DELETED; NO verdict pin of v101–v107 flipped (four COST pins re-pinned as equalities); V7 the share token, its gate and its reader agree ("(1 ½ recipes", any case; salt_shared); V11 no test moves the process cwd; V12 run.sh fails loudly with no shard output; V9 STATED — the framework's pre-pipeline bare 400 / 500 has no in-app seam (README: cap the container log); V10 the v107 section's one dated correction note; V13 (the deploy kit: compare_live compared 4 of the 12 row fields, one direction, and always exited 0; bundle_check never hashed what public/ holds) fixed by the owner the same day, each kit with its own negative self-test. THE BATCH (wf_6ac61dcb-bcf; 4 agents, 1.12 M tokens, 405 tool uses; PASS in 2 rounds, the second a DELTA round): verify 1 FAILED on 5 defects — the full suite RED (the process-wide throttle default made two log_store tests share a window: a fresh throttle per test in that harness, the production default untouched), sw13's new class counting the recipe's OTHER rows' asks (a control added), three unfilled placeholders in the docs, a grep printed across line breaks, a dangling symbol reference — all closed, 0 new. THE OWNER GATE (2026-11-09): gate.sh byte-identical to v107_* and cmp-identical to the verifier's final set; seven own mutants, one per ruled slot (six on neither list, the window boundary the fixer's again), all killed by a value — one SURVIVED the batch's pins first (`_heldOnOf`'s own-record test) and got its pin (V3 (e)), and the span memo's only bound (the clear past 2 MiB, and its count restart — the half the pin's own verifier found unpinned) got its own corpus-free pin; ONE ruling — no refusal for shelf_static's NUL-truncated spelling (`/main.dart.js%00.html`: `public/` holds only the build's files, containment is on the resolved path, the CSP runs no inline script; a refusal would be v107's again); suites server +3,320 ~4 (base +3,304 ~4), salt_shared +254 (+4), app +669; one environmental failure named (search_isolate_wiring_test's "a timed-out search evicts the worker", its tearDown `deleteSync` "Directory not empty" — the first TWO full runs on the final tree −1 on it, the file alone and the third full run green; a teardown race four earlier gates also hold — an evicted worker isolate's exit is awaited by nobody — NOT fixed here, a follow-up (fixed 2026-11-09/11 after v108 — 'Search worker lifecycle')); analyze clean ×3; every changed test file loads without the corpus. LESSONS: a refusal is ruled only against a MEASURED harm — the v107 separator refusal cost two regressions and its replacement is an equality with the library underneath; a process-wide default needs its test harness checked (the fixer never ran the tip suite — the verifier's own full run is what caught it); a sweep's new class needs a control before its negative means anything. BACKLOG noted: `HEAD /` answers 405 (the root route is GET-only — an uptime probe's HEAD), pre-existing and outside the span. DEPLOYED 2026-11-09 23:46 EST (7c7f2d7; CI 42757751291: green on the first run — Analyze & test ✓ 6m05s, Docker build ✓ 3m02s; .claude/diag/2026-11-09/review085/fix108/deploy108/): `rows_md5.sh` BEFORE (every column of ingredient_matches + recipe_nutrition, read-only: b8973941…); `build_and_stage.sh` (main.dart.js 5,659,207 B, BYTE-IDENTICAL to v107's — the ETag "ac4d57d33f1b78ae9226eecb888210f6" unchanged, the share-grammar change is not reachable from the app — while the inputs hash moved 54bf1557… → 09dd4b96… because packages/salt_shared/lib is an input; the marker now records public_hash d7b9ed64…, V13) and `bundle_selftest.sh` ALL OK BEFORE `dart_frog build` (build/public == public, 55 files) and the restart (the v107 server c866caf4… stopped; v108 serverId 27117ac8-667f-4656-9c39-f8965606c77a; no migration, user_version 22); matcherVersion 97 unchanged, so NO stamp moved: bulk counts missing 0 / stale 0 before and after, the stale job 76 total 0 (no sweep, 0 requests; caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,726.73 (1,342 rows) UNCHANGED; `compare_selftest.sh v108` ALL OK (the base passes, 16 single mutations each caught) and then `compare_live.py --ref v108`: 1,198 recipes / 144 sections / 14,567 ingredient rows on TWELVE fields in both directions against v108_* (cmp-identical to v107_*), 0 differing, COMPARE: OK (corrected 2026-11-13, v109 W2 / W17: the twelve fields are the INGREDIENT ROWS'; recipes and sections were compared on kcal per serving + status only — replaced at v109 by compare_db.py, every column but three clocks against a replay); `rows_md5.sh` AFTER == BEFORE; live buckets == v108_bucket.out on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; bundle_check.sh (1)–(6e) ALL OK — the NEW (1d) public/ holds exactly what was staged, the re-ruled (6d) `/%2F<abs-root>%2Fmain.dart.js` → 200 WITH the ETag (v107: the refusal's 404) and `/%2Fmain.dart.js` → 404, and the NEW (6e) live: TRACE / PROPFIND / FOO `/main.dart.js` → 405 `method_not_allowed` with `Allow` and an x-request-id, FOO `/api/v1/auth/me` → 405, PUT `/api/v1/tags/%2Fquick/style` with no session → the ROUTE's 401 (v107: the static arm's 404), GET `/r/a%2Fb` → 200 the shell byte for byte (v107: the JSON 404); the same script run against the live v107 server before the restart FAILED every new check (its negative, kept: bundle_check_v107_negative.out); one live V1 probe: 30 truncated login bodies over raw sockets → ONE SEVERE record with its stack in the server log (v107: one per request), the only error since boot.
- **2026-11-08 — Matcher v107 (batch fix107; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 083/084 over v106 (eb9614c..069fe70) at the tip 069fe70, union U1–U11; NO corpus row moves — the replay on snapshot 32 byte-identical to the v106 set AND the salt_shared corpus golden byte-identical; no migration; zero requests).** THE REVIEW (2026-11-07, .claude/diag/2026-11-07/review083/; the fortieth dual-fleet run, the twenty-seventh on Sonnet 5.5, the FOURTH fleet pass over the fleet's own fixes — v106's NEW static-file arm under two new HTTP lenses): Run 083 = the Sonnet 5.5 fleet (wf_93671f7d-c01; 47 agents, 4.88 M tokens, 762 tool uses, 24.9 min; claimed 18 → 18 survived (13 verified, 5 escalated), 0 killed; 2 MED + 16 LOW; ALL ten lenses produced) and Run 084 = the Opus 5.5 fleet (wf_c5553e2c-6a4; 45 agents, 4.61 M tokens, 726 tool uses, 24.7 min; claimed 22 → 21 survived (19 verified, 3 escalated), 1 killed — sw13 (b)'s two no-hold combos, refuted: no path evicts the cache; 3 MED + 18 LOW; 1 EMPTY lens — person-paths-decisions; O/S 0.95× by tokens); the union U1–U11 (union_U.md; 39 survivors → 11 mechanisms; 7 shared; BOTH MEDs found at MED by BOTH fleets) — U1 MED the static arm's RESOLVER MISMATCH: `fileOf` joined `[root, ...uri.pathSegments]` with the OS separator while shelf_static resolves with `p.joinAll` + `p.isWithin`, so a TRAILING SLASH (`/main.dart.js/`, typeSync ENOTDIR) or a percent-encoded ABSOLUTE segment (`/%2F<abs-root>%2Fmain.dart.js`; Docker's /app/public public) made fileOf null while shelf_static SERVED the file with EVERY validator skipped — the date-only 304 (U4's rollback class) and the 500 envelope on a garbage If-Modified-Since / an overflowing Range (U3's class) reachable again by an ANONYMOUS GET, no ETag; the REVERSE case (`/%2Fmain.dart.js`) stamped the router's 404 envelope with main.dart.js's ETag and 304'd on it; and BOTH fleets' critics followed the 500 into the bounded admin LogStore (4 MiB + one backup) it now floods BELOW the request rate limiter (~5.3 KB SEVERE record per request; ~1,560 requests evict all retained history — v106's catch created the persisted record), the attacker's header value appended UNCAPPED to the record and displacing its stack (the store's own S15 inversion via the error string); U10 MED the ORCHESTRATOR's deploy kit: its input hash named apps/app/pubspec.lock, which does not exist (`resolution: workspace`), so THREE trees were hashed, apps/app/assets / apps/app/pubspec.yaml / the ROOT pubspec.lock uncovered (a logo edit or a forui upgrade deployed without a rebuild passed every check), the marker `public/.build_inputs` SERVED anonymously, and compare_live.py compared kcal/serving + status only while the v106 deploy note claimed "0 rows differing from v106_*"; plus U2 the share grammar (a spaced ASCII fraction / an upper-case E routed the whole batch; `_shareToken` OVER-MATCHED non-share parentheticals — '(2-recipe batch' killed a real amount share, a v106 regression; the token's class characters unpinned), U3 the negation grammar NARROWER than the v105 substrings it replaced (qualified / object-less / "careful not to" / `cannot` / double-space negations read as the act — a regression), the whole-sentence guard erasing a real act on a same-verb negation of another object, and the REGEXES' other readers unguarded (four `_Fat.discards` readers, the `reused` arm — the limits lesson's third turn: the predicate's callers were guarded, the regexes' readers were not), U4 the decided arm's partial `second_food` write on a missing part of a Rule-B1 pair row (0536|3) stamped fresh at the under-count (the FIFTH held_on arm; operator-level reach), U5 If-Range read by neither shelf_static nor the validators (a stale If-Range + Range → 206 of the NEW bytes), U6 `_forbids` once per `_pansWiped` MATCH over the whole sentence (3.1 s / 3.8 s / 3.7 s at the caps vs 0.23 / 0.57 / 0.65), U7 the production default `publicDir` and three gates unpinned, U8 a closed Range past EOF → a bare 416, U9 no x-request-id on static responses + the devCors spread (U7's third arm), U11 docs. THE FIX BATCH (wf_4999539b-dca: a fixer on the main checkout, a verifier in a worktree at the base with its own replay, GATE-P sw5–sw13 REQUIRED, suites and mutants, closers until PASS — DELTA verifier rounds ≥ 2, the fix106 starvation lesson): 4 agents, 1.08 M tokens, 446 tool uses, 5.6 h — the fixer (U1 → U9 in the brief's order, 48 mutants on snapshot copies, the replay after U2 / U3 / U6 and on the final tree, GATE-P 12 shards base vs tip, the three suites) → verify1 FAIL on SIX LOW (D1 the refusal ran on EVERY request the outermost sees — an /api segment decoding to a separator (a free-text tag name, `/api/v1/tags/a%2Fb/style`) was the validators' 404 before routing: corpus reach 0 (0 of 214 tags), an unstated endpoint change; D2 U9's stamp-when-absent gate unpinned — a mutant overwriting a route's own id survived; D3 the throttle's 60-s re-record arm wholly unpinned — the suppressed count, the window and the stack-once each survived; D4 the per-request canonicalisation cost unstated; D5 `_clauseCut`'s ' and ' / ' but ' / ',' each unkilled by every pin file v100–v107; D6 the many-clause count pin 43 = clauses + 3, above the ruled + 2) → closer 1 (D1 the refusal SCOPED under /api/ to a segment STARTING with a separator or `..` — an inner one joins identically in both resolvers, a tag name reaches the routes as at v106; D3 an injectable `now` clock on `buildOutermostMiddleware`; D6 `_forbiddenAt.at` reads the whole verdict only for a one-clause sentence and a verdict already read false answers every clause free — 42 = clauses + 2, the cut cap shape 4 → 2 per sentence; pins for D1 / D2 / D3 / D5 / D6 (+3 tests); the docs) → verify2 PASS 0 defects — a DELTA round (the fix106 starvation lesson): v2/tip.patch against v1's hunk by hunk, every differing hunk inside D1–D6 and no numeric bound widened; its own re-spelled mutants for D1–D6 all killed by value; the replay once both orders byte-identical to v106_*; the full server suite once (+3,304 ~4 = round 1's +3,301 + 3); GATE-P tip only (engine.dart moved for D6), byte-identical to round 1's tip; corpusless loads. THE RULES: U1 the CANONICALISATION RULE in `staticFileValidators` (web_app.dart) — the decoded segments read once; a segment that holds `/` or `\` is REFUSED with the 404 envelope through the header path (`errorResponse`, the request id; shelf_static never reached; nothing logged) — under `/api/` only a segment STARTING with a separator (p.joinAll's absolute reset); the empty segments DROPPED (a `.` or `..` segment never arrives — Dart's `Uri` removes dot segments, `%2E`-encoded too, before `pathSegments`: the fixer's two dead clauses deleted in the owner gate, below) (`/main.dart.js/`, `//main.dart.js`, `/main.dart.js/.` ARE `/main.dart.js` with its ETag); every segment left a plain name, so `fileOf` (now over the segments) and shelf_static join the same path; the outermost catch's SEVERE write throttled per throw site (the error's type + its stack's top frame — never the path or header text): the first with its stack, then at most one per 60 s naming the suppressed count (`_severeEvery`; the response the 500 envelope every time); `_withError` (log_store.dart) caps the error text at `maxLogTextChars` (redacted first) BEFORE the stack; U2 `_recipeShare`'s ASCII fraction `\d+\s*/\s*\d+` and `_shareToken` led by a digit / a vulgar fraction / `.\d`, `\s+` before 'recipe', any case (`_num` untouched); U3 `_negatedAct` — the negation words + `cannot`, an optional to / ever / bother / first, `\s+` throughout, the closed determiner run then up to three more words before the object, OR no object (the verb or 'verb it' ending its clause); `_forbidsReuse` (scrape up / deglaze / leave / reserve on bits / fond / fat / oil / drippings / grease / skillet / pan / pot); `_forbiddenAt(s, act)` → (any(), at(i)) — the whole-sentence verdict lazily ONCE per sentence and act, the CLAUSE of offset i (`_clauseCut` `;` `,` `(` `)` ' but ' ' and '; the cuts found once, a binary search per offset, one memo per clause; one clause → the sentence's verdict; a verdict read false answers every clause free) read by EVERY regex reader — `_Fat.discardsIn` (`_eatenAfterDiscard`, `_fries`, the oil-owner scan, `_m52Fries`, `_panFactsOf`), `_skimsFatIn` / `_skimsTheFat(s, forbidden)`, `defatsSentence`, `_panFactsOf`'s `reused` (`_panReused`) and `discarded`, `_wipesPan` (`_panFatLines` — was an unguarded `_pansWiped.hasMatch` — and `_panFactsOf`, its pour guard shared); U4 `derivedFor`'s decided arm fetches a peel row's rule-B1 second record (`_cachedFood`, as the engine arm `_ruleRowFor`) when no cache holds it, so a failure is this derivation's — held `food_unavailable` held_on the juice (`unavailableRow` / `_heldOnOf`), re-opened by `unholdOn` on its arrival — never `withParts`' partial `second_food` under a fresh stamp; sw13 (b′) the pair combos (an auto row whose parts carry role 'juice', the juice arriving through `cachedFood`; classes held-not-no-record / not-reopened); U5 / U8 the validators drop a Range under an If-Range that is not the strong ETag (weak / date / other) and one whose start ≥ the file's size (`_usableRange` captures the start): 200, the whole file, the ETag; U6 RULE C — `forbidsEvaluations` (@visibleForTesting) counts `_forbids`' regex evaluations: 2 per one-clause cap sentence, 42 for 39 forbidden clauses + 1 real; U7 the pins (the default publicDir under a temp Directory.current, the public2/ sibling symlink, the same-mtime different-size rewrite, the 206's / a POST's ETag); U9 the outermost mints the id ONCE (`newRequestId`), provides `RequestId(id)` below (the catch and the refusal read it) and stamps it on any response without one (a route's own id kept); devCors's `...response.headers` spread deleted (copyWith merges). DEVIATIONS (stated): U1 an empty / `.` segment is dropped ANYWHERE, not refused in a non-final position — the brief's own pin `//main.dart.js` → 200 + the ETag needs it; no request rewrite (shelf's `Request.change` cannot rewrite the URL — both resolvers join the same segments after the refusal); U2 the token's leading class admits `.\d` so v106's pinned '(.5 recipe' → written, null stays unchanged (the brief's bare digit-led class would have flipped it), and '1 cup Sauce Base (2-recipe batch)' reads the amount share 2.0, not the brief's ⅔ — the real child prints MAKES ½ CUP; U3 `_pourOffAllButFat` (its three readers: `_pourOffFatAt`, the browning-fat reader, `reused`) and `pourOffFatSentence` (`_dryHeatOf`'s roast test) left UNGUARDED, stated — 'pour off all but N' IS the kept-part reading and the corpus step scan finds no negated form (0); U4 the held state is FRESH with grams null (the derived hold, as the engine arm's and v105 U1's — the row out of the totals: 591.4 on snapshot 32, 591.13 on the fixtures), not 'not fresh' as the brief wrote — it is not-fresh after the arrival re-opens it; pinned on the recorded fixtures (86.0 g / 603.92) while the S6 repro on snapshot 32 (604.2 / 597.22 → 591.4) ran base vs tip as a probe; U6 done with U3 (the same code), before U4. REPORTED, NOT FIXED: sw13 (b′)'s four lemon / lime pair rows (0142|8, 0860|2, 0861|5, 0989|1) held food_unavailable on the juice at base already — their held pass asked it (calls 3 / 6); why their path fetched it and 0536|3's did not was not traced; the verifier's observations — Dart's `Uri` removes a `%2E%2E` dot segment before `pathSegments` (the `..` refusal's own test is EQUIVALENT: `/%2E%2E/etc/passwd` reaches the router as `[etc, passwd]`), `\` is no separator on POSIX (the leading-`\` test equivalent there, kept for a Windows host), `_recipeShare` is case-sensitive while `_shareToken` is not ('(½ Recipe; recipe follows)' now written-and-unreadable → no_share, ruling-conform, reach 0), the U7 default-publicDir pin sets the process-wide `Directory.current` inside a parallel suite (a relative-path flake window in other isolates; passed on every run); the throttle key is the throw SITE (type + top frame), so two sites of one type and frame share a window (the ruled 'per message' — stated, not pinned). THE OWNER GATE (gate107/): gate107/, run 1 GREEN on the FIRST run — analyze ×3 clean; format 10 files 0 changed; the replay on fresh snapshot-32 copies main == rev, rows / recs / sections / calls (0) / notes / buckets byte-identical to v106_* (= v105_* = v104_*) AND cmp-identical to the verifier's final-tree set, staleAfter 0, 0 person rows; server suite +3,304 ~4 (= base +3,267 + 37: nutrition_v107_test 20, static_asset_headers_test 17) 0 'Failed to load', salt_shared +250 (= +235 + 15; the corpus golden passing), app +669; 22 owner mutants of my own spelling (o_u1 ×6 — the `.` segment kept, the envelope's header id 'x', the status 400, the window 61 s, the suppressed count carried over, the cap ×8; o_u5 the If-Range comparison inverted; o_u8 a missing range start read as the size; o_u7 the containment `'$root'`; o_u9 ×2 — a constant id, the spread re-added; o_u2 ×2 — the fraction's left `\s*` dropped, `recipes?` → `recipe`; o_u3 ×6 — the `first` slot, `{0,3}` → `{0,2}`, the object-less `$`, the parens cut, the wipe arm read whole, the reuse act read as the wipe act; o_u4 the peel fetched for the juice; o_u6 ×2 — the one-clause verdict false, the memo dropped): 18 KILLED by value on the first run (the two 'compile-ish' counts were the word Error inside 'StateError' in the Actual text — length 2 expected, '(7 like it suppressed)' for '(2 …)'); FOUR SURVIVED — o_u1_dot EQUIVALENT (measured: Dart's `Uri` and dart:io's request parser remove dot segments, `%2E`-encoded too, before `pathSegments` — `/main.dart.js/.` → [main.dart.js, ''], `/./main.dart.js` → [main.dart.js], `/%2E%2E/x` → [x]; `typeSync('file/.')` notFound — so the fixer's `s == '..'` refusal and `s != '.'` drop were DEAD CODE: both DELETED, the doc comment and API.md's U1 bullet and deploy note corrected — the separator refusal is the whole rule), o_u8_suffix (no suffix-range pin: `bytes=-1` → 206 '}' added to the past-EOF test), o_u3_first and o_u3_qual2 (the `first` slot and the THIRD qualifier word unpinned by the fifteen sentences: '(do not first skim the fat)' and '(do not skim the thick yellow surface fat)' added to the braise list — 17) → the three RE-RUN against the new pins: KILLED by value; corpusless loads of every new / changed test file (the owner gate's corpusless.sh) 0 'Failed to load'; after the lib edit analyze clean, format 0, the two test files green alone, the FULL server suite re-run +3,304 ~4 (the three pins sit inside existing tests); salt_shared and app stand from run 1 (no file of theirs moved in the close-out). THE ORCHESTRATOR'S KIT (U10, done before the fleets returned from the authoring's own live measurement): deploy107/build_and_stage.sh hashes SIX tracked inputs (apps/app/assets, apps/app/lib, apps/app/pubspec.yaml, apps/app/web, packages/salt_shared/lib, the root pubspec.lock), refuses when `ls-tree` prints fewer lines or any is dirty, writes the marker to apps/server/.build_inputs (OUT of public/) and copies with `cp -Rp`; bundle_check.sh (1) the recorded hash == HEAD's, (1b) `/.build_inputs` → 404, (1c) no marker inside public/, (6d) the five path spellings live; compare_live.py compares the 14,567 INGREDIENT ROWS (fdc_id / grams 0.01 / status / hold, keyed host slug | section title | position) beside the 1,198 recipes and 144 sections — measured on the live v106 before this batch: 0 rows differing. DEPLOY NOTE: no migration; matcherVersion unchanged, so no stamp moves — no stale sweep, 0 requests, the digest unchanged at 763,726.73; the bundle rebuilt and staged by build_and_stage.sh BEFORE `dart_frog build` and the restart. DEPLOYED 2026-11-08 05:07 EST (fe92d3d; CI 42470011136: green on the first run — Analyze & test ✓ 6m15s, Docker build ✓ 3m34s; .claude/diag/2026-11-07/review083/fix107/deploy107/): the U12 order — `deploy107/build_and_stage.sh` refused nothing (the six bundle inputs committed), ran `flutter build web --release --no-web-resources-cdn` (main.dart.js 5,659,207 B, BYTE-IDENTICAL to v106's served bundle — the ETag "ac4d57d33f1b78ae9226eecb888210f6" unchanged: the salt_shared share-grammar change is not reachable from the app and dart2js emitted the same bytes, while the inputs hash moved 346db829… → 54bf1557… because packages/salt_shared/lib is an input), wrote `apps/server/.build_inputs` (inputs_hash 54bf1557482a6c5e…, head fe92d3d, built_at 2026-11-08T10:07:29Z) OUT of public/ and copied with `cp -Rp` BEFORE `dart_frog build` (build/public == public, 55 files) and the restart (the v106 server 9d75b012… stopped; v107 serverId 235e6df8-b290-4e7b-9ed4-0b94ecc688a6; boot: library scan 1,198 files 0 updated, search on 1 isolate, user_version 22 — no migration); matcherVersion 97 unchanged, so NO stamp moved: bulk counts missing 0 / stale 0 before and after, the stale job 75 total 0 (no sweep, 0 requests; caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,726.73 (1,342 rows) UNCHANGED; compare_live.py (the U10 rows comparison): 1,198 recipes / 144 sections / 14,567 INGREDIENT ROWS compared against v107_* (cmp-identical to v106_* = v105_* = v104_*), 0 differing (kcal 0.01 / status; fdc_id / grams 0.01 / status / hold); live buckets == v107_bucket.out on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; no server errors; bundle_check.sh (1)–(6d) ALL OK — (1) the recorded SIX-input hash == HEAD's, (1b) `/.build_inputs` → 404, (1c) no marker inside public/, (2) public == build/web == build/public (55 files), (3) all 55 served byte for byte, (4) the app-change string present, (5) user_version 22 == the tree's last migration, (6) every served file `Cache-Control: no-cache`, (6b) the ETag, If-None-Match → 304, the rollback shape → 200, (6c) If-Modified-Since alone → 200, (6d) the five spellings LIVE: `/main.dart.js/`, `//main.dart.js`, `/main.dart.js/.` → 200 WITH the ETag; `/%2F<abs-root>%2Fmain.dart.js` and `/%2Fmain.dart.js` → 404 with no ETag; `/main.dart.js/` + If-Modified-Since = Last-Modified → 200 (was the date-only 304) and + a garbage If-Modified-Since → 200 (was the 500); live probes (live_probes_headers.log): every static 200 / 206 / 304 carries an x-request-id (U9), If-Range = the ETag + bytes=0-3 → 206 and a stale If-Range → 200 whole (U5), a closed Range past EOF → 200 (U8; was a bare 416), `bytes=-1` → 206 of the last byte (the owner pin), `/main.dart.js/` + If-None-Match → 304 (the validators now apply on the slashed spelling), `/%2Fmain.dart.js` + If-None-Match → 404 with no ETag (was 304), `/api/v1/tags/a%2Fb/style` → the ROUTER's 405 envelope (closer 1 D1: route data, not the validators' not_found), `/api/%2Fmain.dart.js` → the validators' 404 envelope, a 200-request garbage-If-Modified-Since burst on `/main.dart.js/` → 0 ERROR records in the admin log store (its last ERROR record 04:07Z is my own pre-deploy bundle_check (6d) dry run against v106, where that class wrote one record per request). The reference set for the next batch = v107_* on snapshot 32 (byte-identical to v106_*, v105_* and v104_*).
- **2026-11-07 — Matcher v106 (batch fix106; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 081/082 over v105 (5e6b4d7..eb9614c) at the tip eb9614c, union U1–U13; NO corpus row moves — the replay on snapshot 32 byte-identical to the v105 set AND the salt_shared corpus golden byte-identical; no migration; zero requests).** THE REVIEW (2026-11-07, .claude/diag/2026-11-07/review081/; the thirty-ninth dual-fleet run, the twenty-sixth on Sonnet 5.5, the THIRD fleet pass over the fleet's own fixes): Run 081 = the Sonnet 5.5 fleet (wf_0ff8d79d-e36; 27 agents, 3.12 M tokens, 562 tool uses, 39.1 min; claimed 8 → 8 survived (6 verified, 2 escalated), 0 killed; ALL LOW; 3 EMPTY lenses — person-paths-decisions, staleness-write-path, performance-rule-c) and Run 082 = the Opus 5.5 fleet (wf_9db8634d-c7c; 21 agents, 2.64 M tokens, 548 tool uses, 24.1 min; claimed 8 → 8 verified, 0 killed; ALL LOW; the same 3 EMPTY lenses; O/S 0.85× by tokens); the union U1–U13 (union_T.md; 6 shared; NO MED ON EITHER SIDE — the first run of the series) — U1 `_negatesSkim` INCOMPLETE on its sibling phrases (never / no need to / avoid × pour / spoon / drain off) AND SENTENCE-LEVEL / OBJECT-BLIND (a negation of another object erased a real skim, pour-off or wipe — a v105 REGRESSION at corpus reach 0, found by both fleets) AND read by a THIRD reader outside v105's ruled grep (`defatsSentence` → `braisedKeptOf`'s defatted pair — found by BOTH fleets' critics) AND `_panFactsOf`'s discard-verb / wipe arms unguarded for their own negation (Opus critic); U2 `writesShare` / `parseShare` missed the ASCII fraction and the decimal ('(1/2 recipe)' — the corpus's own `item:` spelling — routed the whole batch); U3 a malformed If-Modified-Since or an out-of-int64 Range made shelf_static throw and shelf's bare 500 escaped the middleware without Cache-Control, CSP or a request id (pre-dates v105; measured live); U4 Last-Modified-only validation (no ETag): a client whose cached copy was NEWER than the served file (a rollback) got 304 and kept the wrong bundle (measured live: If-Modified-Since one day later → 304); U5 the real images route's `private, max-age=86400` pinned only against a stub, `/`'s own no-cache now redundant; U6 the U7 pin's `recipe` field unpinned both ways; U7 `{...response.headers}` collapsing multi-value headers (latent); U8 the IMPORTED class — `applyRecipeToOthers`' one memo across target writes vs the ResolverMemo docstring (reach 0 by three traces); U9 GATE-P never exercised v105's U1 or U3 arms (no sweep PUTs a `child`; 0 decided multi-part rows on snapshot 32); U10 "once" vs the (21, 8) pin; U11 grams.dart's unsourced "within 6 %" (+6.1 %); U12 bundle_check (1) read the COPY's mtime (a skipped `flutter build web` passed); U13 the 416 record row. THE FIX BATCH (wf_4fd4a205-2e5: a fixer on the main checkout, a verifier in a worktree at the base with its own replay, GATE-P sw5–sw13, suites and mutants, closers until PASS; 8 agents, 1.89 M tokens, 677 tool uses, 9.3 h — the ROUND CAP reached: verify1 FAIL 4, verify2 FAIL 5, verify3 FAIL 2 — closed by closers 1–3 (the ETag's resolved-path cache key, the weak-comparison strip, the HEAD + If-None-Match 304, the Range START-field bound, pins) — verify4 FAIL on FOUR LOW: three UNPINNED gates of the new static-file arm (the path-containment gate — a symlink out of the root would have leaked the file's md5 as an ETag under the mutant, the tip correct; the regular-file gate; the missing-root catch) and the API.md mutant list; verify4 was FORCED before its GATE-P and suites — GATE-P base == tip stands from verify1–3, the engine unchanged since) → THE CLOSE-OUT (wf_871f58fe-b51, fix106_close.js: a closer per ruling4.md — tests + docs only, the lib tree final — and a FOCUSED verifier: wf_871f58fe-b51 (2 agents, 237 K tokens, 47 tool uses, 15 min): closer 4 built D1–D3 as pins on the real cascade in static_asset_headers_test.dart (+3: the out-of-root symlink `public/leak.txt` → a 'TOP SECRET' file in the temp dir answers 404 with NO ETag and never a 304 even with If-None-Match of the file's md5, the in-root symlink `public/alias.txt` → `public/real.txt` shares /real.txt's ETag; a directory request (/assets, /assets/) answers the SPA shell 200 with no ETag — a STATED deviation from the ruling's "404": the real cascade serves the shell for an extension-less path, and the pin asserts the measured value, never a 500; a missing public root passes every request through, /api/v1/x → 200) and D4 (API.md's U4 bullet and Pins / Mutants paragraphs list closer 3's two and closer 4's three mutants with their killing values); verify5 PASS 0 defects — its OWN spellings of the three mutants each killed by a VALUE (null for the md5 ETag; (500, the envelope) for (200, the shell); (500, the envelope) for (200, 'api')), the lib hunks byte-identical to verify4's patch (only API.md and the SH test differ), the replay once byte-identical to v105_* both orders, analyze clean, format 0, the SH file loads corpusless (+18), the closer's full-suite log +3,267 ~4 = +3,264 + 3; three owner notes (the Gate paragraph's +3,264 / 10 → +3,267 / 13; three earlier mutants listed without killing values; 688 MB of verify4's orphaned sweep DBs) — each handled by the owner before the commit). THE RULES: U1 `_forbids(piece, act)` — ONE object-aware negation helper (negation not | n't | n’t | never | no need to | avoid | without | refrain from; the verb and its -ing form; determiners between; the act's OWN object) with four acts (`_forbidsSkim` skim → fat | grease | drippings; `_forbidsPourOff` pour / spoon / drain off → fat…; `_forbidsDiscard` discard → oil | shortening | lard | fat; `_forbidsWipe` wipe → skillet | pan | pot) read by EVERY reader — `_skimsFatIn` per arm (the skim arm `_skimsTheFat`, linear per piece, the separator arm, the pour arm), `defatsSentence` per period-free piece, `_panFactsOf`'s `discarded` per arm (the discard verbs, `_poursOffFat`, `_pansWiped` per match: its pour arm vs its wipe arm) — the 18 substrings deleted; U2 `_recipeShare` reads the vulgar fraction, an ASCII fraction (+ the mixed "1 1/2") and a decimal; `_shareToken` makes any numeric-looking "(… recipe" a WRITTEN share, and a written share `_recipeShare` cannot read is NO share (never the whole batch); `_num` (SERVES / MAKES) untouched; U3 `staticFileValidators` drops a Range not matching `^bytes=\d{0,15}-\d{0,15}$` and `buildOutermostMiddleware` catches every uncaught error into the uniform 500 envelope with a fresh request id THROUGH the header path (`newRequestId` exported from request_context.dart); U4 the same `staticFileValidators` (web_app.dart; applied inside `buildOutermostMiddleware(publicDir:)` around the cascade) resolves a request to a file exactly as shelf_static does (the root's real path + the URL's segments; a file; its real path INSIDE the root), hashes it ONCE per resolved path + mtime + size (md5), answers `If-None-Match` (GET / HEAD; `*`; the weak comparison) with 304 + ETag, STRIPS `If-Modified-Since` before shelf_static (no date-only 304 — the rollback now answers 200 with the new bytes), sets the ETag on every static 200; U5 the real images route pinned on 200 and 304 through images_from_url_http_test (admin auth, the real 0857 hero), routes/index.dart's and spaFallback's own `no-cache` DELETED (the outermost branch is the single source; middleware_test:313 re-pinned isNull — a chain-only harness); U6 the app pin's two missing shapes (a food pick: recipe false / child null; a routed Confirm: recipe true / child null); U7 the `...response.headers` spreads deleted at both sites (dart_frog's copyWith is shelf's change, which MERGES — two Set-Cookie values stay two); U8 ONE probe through the real PUT on snapshot 32's own shape (giblet pan gravy: 0158|10 → 0154#Giblet Pan Gravy, 0154|8 the host's row; pick and share variants): stored == recomputeTotals == a fresh compute == the GET on both targets — NOT reproduced, the ResolverMemo docstring corrected to state the apply's reach; U9 sw13.dart NEW (170 combos: 128 recipe-pick applies over 64 routed keys × pick / share + 42 decided multi-part holds — decide, drop one part + FOOD fault, held / served / again — classes recompute-ne-stored / compute-ne-stored / get-ne-stored / held-on-ne-part / not-healed / again-moved; 0 divergent at the tip, at eb9614c and at 5e6b4d7, sorted line sets md5-identical; its own negative 23 divergent; what it does NOT reach stated: v105 U1's two-part SEQUENTIAL re-stamp, pinned by nutrition_v105_test alone); U10 / U11 text. DEVIATIONS (stated): '(0.00001 recipe)' reads a share of 0.00001 (`validShare`'s (0, 100] is the one predicate; 1e-9 already pinned valid) — not "no share" as the brief listed; U3a's Range / IMS drop and U4's IMS strip are ONE removal; no "static wrapper" existed — `staticFileValidators` is new and `buildOutermostMiddleware` gained `publicDir`; the catch re-spelled at the outermost layer (closer 3: the first mutant survived because the stub threw inside the router's errorHandler). REPORTED, NOT FIXED: `_pansWiped` in `_panFatLines` and `pourOffFatSentence` read no negation (reach 0; v105's standing pair); grams.dart:350's same unsourced "125 g/cup" clause; the fleets' S6 / O6 full-app-suite spellings killed on the pin file only; the 47 line-held rows + 5 pie parents (the L1 carry) unchanged. THE OWNER GATE (gate106/): analyze ×3 clean; format 15 files 0 changed; the replay on fresh snapshot-32 copies main == rev, rows / recs / sections / calls (0) / notes / buckets byte-identical to v105_* (= v104_*) AND cmp-identical to the verifier's final-tree set, staleAfter 0, 0 person rows; server suite +3,267 ~4 on the FIRST run (= base +3,202 + the 65: nutrition_v106_test 51, static_asset_headers_test 13, images_from_url_http_test 1), salt_shared +235 (= +223 + 12; the recipe_yaml_corpus golden passing = byte-identical), app +669 (U6 extends a pin in place); 19 owner mutants of my own spelling (o1 ×5 — the skim act's `fat` object dropped, `never` dropped, `defatsSentence`'s guard removed, the discard arm's guard removed, the wipe arm read under the pour act; o2 ×3 — the decimal alternative dropped (the server and the shared pins), the unread-written-share fall-through; o3 ×2 — the Range drop removed, the catch narrowed; o4 ×3 — If-Modified-Since kept, the ETag cache keyed on path alone, the If-None-Match comparison inverted; o5 the images route's header dropped; o6 `recipe: offer.child != null`; o7 the header spread re-added; oD1–oD3 the three fileOf gates — containment dropped, the regular-file gate → notFound, the FileSystemException catch narrowed) ALL killed by value (0 compile kills — oD2 / oD3's 'compile-ish' counter matched the envelope text inside the failing test's Actual; each ran +15 −1), sources restored by snapshot copy + cmp + md5; every new or changed test file loads without the corpus (7 files, 0 'Failed to load'). DEPLOY NOTE: no migration; matcherVersion unchanged, so no stamp moves — no stale sweep, 0 requests, the digest unchanged at 763,726.73; the Flutter bundle rebuilt and staged by the NEW deploy106/build_and_stage.sh (U12: `public/.build_inputs` records the git tree hash of apps/app/lib + apps/app/web + apps/app/pubspec.lock + packages/salt_shared/lib at build time, HEAD and the build time; `cp -Rp` keeps the build mtimes) BEFORE `dart_frog build` and the restart; bundle_check.sh (1) compares the recorded input hash to HEAD's, (4) requires an app-change string when apps/app/lib moved since the recorded HEAD, (6b) an If-None-Match round trip → 304 and the ROLLBACK shape (a mismatching ETag + a later If-Modified-Since) → 200, (6c) If-Modified-Since alone → 200. DEPLOYED 2026-11-07 20:40 (8532c68; CI 42435121915: green on the first run — Docker build ✓ 2m53s, Analyze & test ✓ 4m15s; .claude/diag/2026-11-07/review081/fix106/deploy106/): U12's NEW order — `deploy106/build_and_stage.sh` refused nothing (the bundle inputs committed), ran `flutter build web --release --no-web-resources-cdn` (main.dart.js 5,659,207 B, rebuilt at 01:39:23Z — the salt_shared change is a bundle input), wrote `apps/server/public/.build_inputs` (inputs_hash 346db8291dbd…, head 8532c68, built_at 2026-11-08T01:39:34Z) and copied with `cp -Rp` (public keeps the build mtimes) BEFORE `dart_frog build` (build/public == public) and the restart (the v105 server ea206e06… stopped; v106 serverId 9d75b012-7de8-44fc-807e-771460d92a2e; boot: library scan 1,198 files 0 updated, the scheduled backup written, user_version 22 unchanged — no migration); matcherVersion 97 unchanged, so NO stamp moved: bulk counts missing 0 / stale 0 before and after, the stale job 74 total 0 (no sweep, 0 requests; caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,726.73 (1,342 rows) UNCHANGED; 0 rows differing from v106_recs / v106_sections (= v105_* = v104_*) by > 0.01 kcal or status; live buckets == v106_bucket.out on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; no server errors; bundle_check.sh (1)–(6c) ALL OK — (1) the staged bundle's recorded input hash == HEAD's bundle inputs (U12: a skipped build would show a stale hash), (2) public == build/web == build/public (56 files incl. the marker), (3) all 55 served byte for byte, (4) the v103 string present, (5) user_version 22 == the tree's last migration, (6) all 55 served files carry `Cache-Control: no-cache`, (6b) main.dart.js carries ETag "ac4d57d33f1b78ae9226eecb888210f6", If-None-Match → 304, and the ROLLBACK shape (a mismatching ETag with an If-Modified-Since one day later) → 200 — no date-only 304 is reachable any more, (6c) If-Modified-Since alone (a pre-ETag client) → 200; live probes: a weak W/ If-None-Match → 304, `If-Modified-Since: garbage` → 200 with no-cache and referrer-policy (U3 measured live — was the bare 500), an overflowing Range → 200 with the whole body, `bytes=0-99` → 206, HEAD carries the ETag, `/` carries the middleware's no-cache (its own line deleted, U5), /api/v1/auth/me → 401 with no-cache and an x-request-id, /nope.js → 404 with no-cache. The reference set for the next batch = v106_* on snapshot 32 (byte-identical to v105_* and v104_*).

- **2026-11-07 — Matcher v105 (batch fix105; matcherVersion 97 UNCHANGED — the fixes of dual-fleet review Run 079/080 over v104 (9836d4e..5e6b4d7) at the tip 5e6b4d7, union U1–U14; NO corpus row moves — the replay on snapshot 32 is byte-identical to the v104 set; no migration; zero requests).** THE REVIEW (2026-11-06, .claude/diag/2026-11-06/review079/; the thirty-eighth dual-fleet run, the twenty-fifth on Sonnet 5.5, the second fleet pass over the fleet's own fixes): Run 079 = the Sonnet 5.5 fleet (wf_ed8f2916-67a; 27 agents, 3.48 M tokens, 750 tool uses, 65.9 min; claimed 10 → 9 survived, 1 escalated-killed — the '<0.01' staged prefill, unreachable with real data; 3 MED + 6 LOW; 2 EMPTY lenses — records-figures-standins, app-half-contract) and Run 080 = the Opus 5.5 fleet (wf_ebbf0497-ccb; 23 agents, 3.02 M tokens, 714 tool uses, 39.5 min; claimed 9 → 9 survived; 5 MED + 4 LOW; 3 EMPTY lenses — step-reader-semantics, records-figures-standins, app-half-contract; O/S 0.87× by tokens); the union U1–U14 (union_S.md; 5 shared; 0 MED misses on either side — the first of the series) — MED: U1 the compute's DECIDED re-read arm re-stamps no `held_on` (Both; v104 U6's fourth arm — a confirmed two-part bacon row stayed held on the part already cached while the recipe read fresh), U3 a recipe pick applied to others decoded and rescanned the child once per reached row (Both; 14–16 s for three cap parents against the 10 s backstop — one missing `references: memo`), U4 the static bundle shipped with no Cache-Control (Opus reproduced a browser reusing a month-old main.dart.js after a redeploy; Sonnet argued it LOW); plus U2 routeShareOf's A9 bare-count arm reading a line that writes its own share, U5 a negated pour / spoon / drain-off still a skim and a discard, U6 `_cutForm` without chopped / chunks, U7 / U8 / U10 unpinned arms, U9 v104's host memo an EQUIVALENT MUTANT (the `_sectionHosts` Expando answers every path; the gate's o9 was "killed" only by the memo's own counter — a tautology), U11 / U12 docs, U13 the matches GET's section-candidate scan per (row, candidate) (160,000 reads at the caps), U14 the apply's one memo across target writes (argued; probed once, not reproduced). THE FIX BATCH (wf_f9fe47ea-0e8: a fixer on the main checkout, a verifier in a worktree at the base with its own replay, GATE-P sw5–sw12, suites and mutants, closers until PASS; 6 agents, 1.41 M tokens, 578 tool uses, 8.4 h): verify1 FAIL on three (D1 U1's `|| decided.heldOn != heldOn` disjunct unpinned — pinned on a STATED raw held_on-only UPDATE, as v104's sibling; D2 U8 unpinned — the fixer had shown no provider fault alone reaches the arm (the weigh asks every food it re-reads under onePass), closer 1 found the one reach, the KEY'S DECISION MOVING during the apply, and pinned it as a STATED synthesized racing PUT; D3 the limits' line numbers of no committed tree), verify2 FAIL on one LOW docs defect (the U5 grep list short one doc-comment hit, :4544), verify3 PASS 0 defects (30 verifier mutants of its own spelling + the fixer's 41 killed by value; the fleets' 16 reproduction commands re-run base then tip; GATE-P base == tip). THE RULES: U1 the decided re-read arm = the cacheOnly arm's form (`_heldOnOf` + `markDerivedIfUnchanged(heldOn:)`, fired on derived_seq OR held_on); U2 `!writesShare(line.raw)` in the A9 conjunction; U3 `references: memo` on the apply's per-target `derivedFor`; U13 `_sectionCandidateJson` reads `madeFromRecipe(section, memo)` (made public — the same predicate over the same lines, keyed by the section id) with `referenceReads` counting what the pin pins; U5 thirteen negation substrings in `_negatesSkim`, and `_panFactsOf`'s `discarded` reads both pour-off arms under `!_negatesSkim`; U6 `_cutForm` adds `chopped|chunks?` (sliced stays at the shredded print — FDC 171688's slices portion is on no record on disk); U9 case (a): the wrapper, the `memo:host` cost family and the tautological pin deleted (one section builder, `sectionRecipeOf`, sets the Expando); U4 `buildOutermostMiddleware` gives every response without its own Cache-Control `no-cache` (the images route and the shell keep theirs; If-Modified-Since still 304). THE STANDING RULE FROM THIS RUN: every fix's LIMIT is GREP OUTPUT (the command and its hit list, re-run by the verifier and diffed — the markDerivedIfUnchanged callers (5), the derivedFor call sites (8), the pour-off readers (13)); every gate mutant is killed by a VALUE the mutant does not itself write. DEVIATIONS (stated): U5's guard is `_skimsFatIn`'s negation half, not `_skimsFatIn` itself (its skim arm would read as a discard — a widening; and `_pansWiped`'s "pour off the fat" arm had to join the guard, measured); U13 adds a test counter rather than a memo bool; U8's pin is a racing PUT, not a provider fault. REPORTED, NOT FIXED: `settleKeyInRecipe` Arm 1 (the PUT's own-recipe settle writes derived_seq only — the record's standing line); `_pansWiped` in `_panFatLines` and `pourOffFatSentence` outside the ruled grep (a negated pour-off there ends the sauté window early; corpus reach 0 for both); sw12's 47 line-held rows + 5 pie parents (the deferred L1 carry), base == tip. THE OWNER GATE (gate105/): analyze ×3 clean; format 0 changed; the replay on fresh snapshot-32 copies main == rev, rows / recs / sections / calls (0) / notes / buckets byte-identical to v104_* AND cmp-identical to the verifier's final-tree set, staleAfter 0, 0 person rows; server suite run 1 +3,201 ~4 −1 — test/search_isolate_wiring_test.dart's tearDown "Directory not empty" under the parallel load (the standing environmental class, recorded at v97; the file untouched by the batch; alone +3), run 2 +3,202 ~4 All tests passed! (= base +3,171 + the 31); salt_shared +223; app +669 (U7 extends an app pin); 14 owner mutants of my own spelling (o1 ×2 the heldOn argument and the guard's `||`, o2 the A9 guard, o3 the memo argument, o13 a fresh memo per call, o5 ×2 the discard guard and 'without draining off', o6 chunks?, o9 the Expando read dropped — v104's o9 RE-SPELLED, killed by hostDecodes 404 for 4, o10, o8, o4 ×2 no-store and always-overwrite, o7 grams:null in the app) ALL killed by value (0 compile kills), sources restored by snapshot copy + cmp + md5, engine.dart's md5 unchanged after; every new or changed test file loads without the corpus (4 files, 0 "Failed to load"). DEPLOY NOTE: no migration; matcherVersion unchanged, so no stamp moves — no stale sweep, 0 requests, the digest unchanged at 763,726.73; the Flutter bundle rebuilt into apps/server/public BEFORE `dart_frog build` and the restart (U26's order), and deploy105/bundle_check.sh gains (6) every served file carries `Cache-Control: no-cache` and (6b) If-Modified-Since on main.dart.js → 304. DEPLOYED 2026-11-07 06:11 (1efde52; CI 42366994163: green on the first run — Analyze & test ✓ 5m12s, Docker build ✓ 4m02s; .claude/diag/2026-11-06/review079/fix105/deploy105/): U26's order — `flutter build web --release --no-web-resources-cdn` (main.dart.js 5,659,207 B, byte-identical to v104's served bundle: v105 changes no apps/app/lib file) copied into apps/server/public BEFORE `dart_frog build` (build/public == public) and the restart (the v104 server c25aa2d5… stopped; v105 serverId 46804f23-0d1d-4002-9100-e73dbafa6173; boot: library scan 1,198 files 0 updated, user_version 22 unchanged — no migration); matcherVersion 97 unchanged, so NO stamp moved: bulk counts missing 0 / stale 0 before and after, the stale job 73 total 0 (no sweep, 0 requests; caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,726.73 (1,342 rows) UNCHANGED; 0 rows differing from v105_recs / v105_sections (= v104_*) by > 0.01 kcal or status; live buckets == v105_bucket.out on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; no server errors; bundle_check.sh (1)–(6b) all OK — the served main.dart.js newer than the last apps/app/lib commit, public == build/web == build/public (55 files), all 55 served byte for byte, the v103 string present, user_version 22 == the tree's last migration, and U4 MEASURED LIVE: all 55 served files carry `Cache-Control: no-cache`, If-Modified-Since on main.dart.js → 304. The reference set for the next batch = v105_* on snapshot 32 (byte-identical to v104_*).

- **2026-11-06 — Matcher v104 (batch fix104; matcherVersion 96 → 97 — the fixes of dual-fleet review Run 077/078 over v98–v103 (84df1c4..9836d4e) at the tip 9836d4e, union U1–U26; ONE corpus movement — two cup densities at their edible / cut state: the strawberries cup (one row) and the cubed Granny Smith cup (the stuffed turkey's stuffing section row and, through the v41 route, its host's routed line); no migration; zero requests).** THE REVIEW (2026-11-06, .claude/diag/2026-11-06/review077/; the thirty-seventh dual-fleet run, the twenty-fourth on Sonnet 5.5, the first fleet pass over its own fixes): Run 077 = the Sonnet 5.5 fleet (wf_f34b97c7-4e0; 32 agents, 4.33 M tokens, 1,032 tool uses, 139.8 min at load ~8; claimed 16 → 15 survived, 1 panel-killed; 4 MED + 11 LOW; 2 EMPTY lenses — step-reader-semantics, person-paths-decisions) and Run 078 = the Opus 5.5 fleet (wf_48fd6114-4ca; 28 agents, 3.90 M tokens, 933 tool uses, 43.5 min at load ~3; claimed 12 → 12 survived, 1 panel-survived argued; 3 MED + 9 LOW; 2 EMPTY lenses — degenerate-numerics, staleness-write-path; O/S 0.90× by tokens); the union U1–U26 (union_R.md; 4 shared) — MED: U1 the strawberries cup = the print's purchase weight over the hulled volume (Sonnet; the v103 U3 class, the one sibling the v103 census missed), U6 a kept row held `food_unavailable` on a two-part record stays held on the CACHED part once the first lands (Opus critic 3; v103 U5's second half), U9 a section's "reserved <mixture>" note decoding its host per line (Opus O1: 403 decodes at the cap), U26 the served Flutter bundle = the 2026-10-08 build (Opus critic 1; d495ba7's app half never shipped — VERIFIED: the v103 label string absent from apps/server/public/main.dart.js); plus U2 the cubed Granny Smith cup (the stuffing line read the shredded bundt print), U3 a zero yield offered a cup unit (Infinity share), U4 an amount-less line writing "(0 recipe" routed the whole batch, U5 a negated skim read as a skim, U7 a decision's reach ≠ the compute's decided arm (shell-bought and M52 plan rows), U8 a reference line's resolved identity unhashed (a library addition moved the route under a fresh stamp), U10 the child decoded and rescanned per decided row (10.2 s GET at the caps), U11–U17 unpinned arms, U18–U20 the review UI (a search result's staged share, a section's routed line without Confirm/Skip, the '<0.01' floor), U21/U22 the proof kit's own negatives (gate.sh's cmp chain, sw11_classify's bucket), U23–U25 docs. THE FIX BATCH (wf_4860e1de-db4: a fixer on the main checkout, a verifier in a worktree at the base with its own replay, GATE-P, suites and mutants, closers until PASS; 4 agents, 1.30 M tokens, 702 tool uses, 7.4 h): verify1 FAIL on three LOW (D1 U4's GET reason `no_amount` vs the ruled `no_share` — closed by keeping `noShare` in `resolveReference` for a line that writes its own share; D2 U6's held_on-only disjunct unpinned — pinned on a STATED raw UPDATE; D3 the `recomputeParentsOf` memo uncounted — a (10, 4) count pin), verify2 PASS 0 defects (24 mutants + the fleets' 2 spellings killed by value; 2 stated equivalent survivors). THE RULES: U1 `_densities` 'strawberries' × 0.94 (AH-102 item 2473, good-quality flesh 94 %) = 133.24 g/cup; U2 `_cutForm` (the `_hardCheeseForm` shape: cube/cubes/cubed/dice/diced/pieces) selects the Skillet Apple Brown Betty cubed print 1½ lb × 0.78 / 4 cups = 132.68 g/cup, the shredded 176.9 g otherwise (16-row census: 2 density readers, 3 counted, 11 weighed); U3 `yieldMeasureOf` null unless finite > 0; U4 `writesShare` (parseShare's own `_recipeShare`, no second grammar) guards rule WB; U5 `_skimsFatIn` = `!_negatesSkim && _skimsFat` read by both `_fatSkimmed` and `_fatLinesOf`; U6 the cache-only arm re-stamps `held_on` through `markDerivedIfUnchanged(heldOn:)` in the same guarded UPDATE (+ unholdOn's EXPLAIN in its comment); U7 `decisionReach` = the rows the compute's decided arm moves, MEASURED FIRST by the new person sweep sw12 (base 14 divergent in the U7 classes → tip 0; the apply writes a line-held target through `decidedKeyRowFor`); U8 the `routes` term (each reference line's resolved identity, once per identity, formed in `_proseReadsOf`'s existing `_resolveInOrder` pass); U9 `index.memo(('host', …))`; U10 `ResolverMemo._madeFrom` + `madeFromScans`, `_childRowOf` and `recomputeParentsOf` on `childRecipeOf`, the matches GET's `derivedFor` on the request memo; U18 a staged candidate with no share_text → empty field, no figure, no share sent; U19 `barDecides = (!routed || section) && !_fixOpen`; U20 the numeric share at four places when share_text does not parse. DEVIATIONS (stated): U7's rule is narrower than "drop both exclusions" (a shell line is reached only when the decided record moves it; v10 B6 caught the wider first version); U10 also hands the GET's memo to `derivedFor` in nutrition_handlers.dart (else the decided GET still decoded 401 times). REPORTED, NOT FIXED: sw12's 47 line-held rows the reach query never selects and 5 pie parents (the deferred L1 cross-recipe carry), base == tip; `settleKeyInRecipe` Arm 1 writes derived_seq only (U6's class on the PUT's own-recipe settle). THE OWNER GATE (gate104/): analyze ×3 clean; format 0 changed; the replay on fresh snapshot-32 copies main == rev, rows differing from v103_rows.tsv on EXACTLY the three ruled lines (columns 7/12/17: strawberries-and-grapes|7 566.99 → 532.97 g; the stuffing section |3 353.80 → 265.35 g; the host's routed |7 2,988.70 → 2,900.30 g — the section's ten rows at 2 places sum to 2,900.28, stored at 0.1; the fleets' 2,900.25 was the unrounded difference), recs on the two recipes (1,251.73 → 1,247.04 and 125.27 → 123.41 kcal/serving), sections on the stuffing line; calls (0), notes and buckets byte-identical; cmp-identical to the verifier's final-tree set; server suite +3171 ~4, salt_shared +223, app +669 (the shared package and the composite golden moved, so the app suite joined the gate), each All tests passed! with a full log; 19 owner mutants of my own spelling (o1–o20 over grams, servings_parser, engine, the handler, the two app files) ALL killed by value, sources restored by snapshot copy + cmp + md5; every new or changed test file loads without the corpus (0 "Failed to load"). DEPLOY NOTE: no migration; the version bump and U8's `routes` term stale every stamp (one stale sweep, 0 requests expected); the digest moves by the two per-serving deltas AND the stuffing section's own batch row; U26: the Flutter bundle is rebuilt into apps/server/public BEFORE `dart_frog build` and the restart, proved by deploy104/bundle_check.sh (the served bytes == build/public, newer than the last apps/app/lib commit, carrying a v104-only string). DEPLOYED 2026-11-06 18:32 (8d4306a; CI 42312381145: Docker build ✓ 3m13s, Analyze & test ✓ 5m55s — green on the first run; .claude/diag/2026-11-06/review077/fix104/deploy104/): U26 FIRST — `flutter build web --release --no-web-resources-cdn` (main.dart.js 5,659,207 B, carrying the v103 'It names its own recipe' string and the v104 share-prefill regex, neither in the 2026-10-08 bundle the server had served since) copied into apps/server/public BEFORE `dart_frog build` (build/public == public) and the restart (the v103 server 45189c8f… stopped; v104 serverId c25aa2d5-29d8-4cd3-92bb-7ce0b631e10e; boot: library scan 1,198 files 0 updated, user_version 22 unchanged — no migration); bundle_check.sh: the served main.dart.js newer than the last apps/app/lib commit, == build/public, == the bytes :8080 serves (5,659,207 B), both strings present; the version bump and the `routes` term staled EVERY stamp — stale sweep job 72: 1,198 recipes + 144 sections → 0 in 18 s, 0 failed, 0 FDC requests by the server's own counter (search_strict / search_loose / food / food_404 / retry all 0; caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,780.12 → 763,726.73 (1,342 rows) = the two per-serving deltas (classic-roast-stuffed-turkey −4.69, strawberries-and-grapes −1.86) + the stuffing section's own batch row (−46.84) EXACTLY; 0 rows differing from v104_recs / v104_sections by > 0.01 kcal or status; live buckets == v104_bucket.out on a `.backup` snapshot; held_on rows 0, decisions 0, computing flags 0; no server errors. The reference set for the next batch = v104_* on snapshot 32.
- **2026-11-06 — Matcher v103 (batch fix103; matcherVersion 95 → 96 — the fixes of dual-fleet review Run 075/076 over v30–v43 (33dd159..0962242) at the tip 63e4315, union U1–U24; ONE corpus movement — the Granny Smith cup at the edible yield: two apple rows and, through the v41 route, the stuffed turkey's host line onto its stuffing section; migration 022 `ingredient_matches.held_on`; zero requests).** THE REVIEW (2026-11-05, .claude/diag/2026-11-05/review075/; the thirty-sixth dual-fleet run, the twenty-third on Sonnet 5.5): Run 075 = the Sonnet 5.5 fleet (wf_f39999a7-498; 29 agents, 4,197,083 tokens, 1,060 tool uses, 77.6 min; claimed 14 → 14 survived — 13 verified by reproduction, 1 panelled and 0/3 refuted; 0 killed; 1 EMPTY lens — records-maps-and-keys; 4 MED + 10 LOW; critics 1 and 3 the same MED no lens held — the share reader's unguarded arms — and 2 the `shareText` floor) and Run 076 = the Opus 5.5 fleet (wf_f293ab03-279; 27 agents, 3,894,619 tokens, 1,025 tool uses, 107.7 min; claimed 12 → 12 survived — 11 verified, 1 panelled 0/3; 0 killed; 2 EMPTY lenses — records-maps-and-keys, step-reader-semantics; 4 MED + 8 LOW; critics: the apply-to-all resend dropping the section, the share reader's arms again, nothing material); the union U1–U24 (union_P.md; MED U1 `shareReaderOf`'s written "(N recipe" and `recipe`-amount arms unguarded — "(0 recipe" → the child_share CHECK throws and the recipe never computes, "(500000 recipes" counted and fresh (three critics, no lens); U2 a MAIN library child's yield text hashed by neither the child nor its parent (both fleets); U3 the Granny Smith `_densities` key = the print's gross purchase weight over the peeled flesh's volume, 1/0.78 heavy on two rows (both); U4 the un-skip of a kept row whose food no cache holds stores an `auto` row with no grams, no hold, under a fresh stamp (Sonnet); U5 a kept row held `food_unavailable` on a failing PART record never re-opened by a cache gain (Opus); U6 `_baconN`'s unbounded digit run quadratic in `_baconExtra`, reached from every oil line (Sonnet); U7 `skinDiscarded` rescanning every skin sentence per distinct item (Sonnet); U8 the matches GET quadratic in routed reference lines through `recipeReach` (Opus); LOW–MED U9 the apply-to-all resend dropping the picked section (Opus's critic); LOW U10–U24 — the candidate decode per line, the fix panel's refused actions on a section line, the staged pick's old share, the `self` reason leak, a skin sentence about another food, seven AH-102 figures and the E4 parts-arm copy and eight arms unpinned, the `shareText` floor, six doc items); the RUNLOG entry Run 075/076 written the same session (the bundle repo, the owner commits; tally after it: MED misses Sonnet 41 / Opus 49, empty lenses 18 / 27, cost 0.93×, the union beat either fleet alone 34 of 36, critics out-found lenses 28 runs). THE RULINGS (fix103/brief.md R-U1 … R-U24, the orchestrator's under the standing authorization 2026-10-07): U1 ONE predicate `validShare` (finite, > 0, ≤ 100 — the PUT's own bound) in salt_shared, read by all three `shareReaderOf` arms and the PUT; U2 `servings` hashed for EVERY recipe (the hash has no resolved-children term; every stamp stale once — the version bump stales them anyway); U3 the cup re-derived at v43 Y8's edible yield, 1.5 × 453.592 × 0.78 / (3 × 236.588) = 0.7477 g/mL, 176.9 g/cup (was the gross 226.8; USDA's apple, raw, chopped 125), the two rows jam|2 283.49 → 221.13 g and the stuffing section|3 453.59 → 353.80 g, bundt|12 unchanged (the weight path), matcherVersion 96; U4 the un-skip's `onRow == null` food row → the compute's held shape (`food_unavailable`, no grams, food and retry kept) + v102 R2's `onUnavailable`; U5 migration 022 `held_on INTEGER` on ingredient_matches — the record a no-record hold waits on when it is not the row's own food — written at the compute's one held write, `unholdOn` matching `fdc_id IN ids OR held_on IN ids` (a column, not a re-open-all on every cache gain, which would thrash under an outage); U6 the run bounded `{1,12}` (as `_amountRun`); U7 the skin sentence facts (part, off, left-on) once per sentence in the `#skinSentences` memo, the recipe-wide veto once, count family `skinSentenceFacts`; U8 `recipeReach`'s walk memoised per (item key, child) in the request's `ResolverMemo` with the caller's exclusion as a filter (the handler's own-recipe semantics untouched — it keeps own-recipe rows at unpaired positions), `_resolveInOrder` through `childRecipeOf`, `hostDecodes` counting every decode; U9 `ApplyOffer.childSection`; U10 the library candidates through `childRecipeOf(db, library.id, memo)`; U11 `holdActionsOf(hold, routed:, section:)` — no `recipe` on a section's own line; U12 `_reset()` on every candidate change from the STAGED candidate's share (`share_text` on every candidate); U13 the `self` arms; U14 a bird-vocabulary veto on part-less skin-off sentences; U15/U16/U17 value pins; U18 `shareText` "<0.01" for 0 < share < 0.005; U19–U24 the docs. CODE (64 files + 4 new, +972 / −184 before the owner gate): salt_shared servings_parser.dart (`validShare` + the three arms), quantity.dart (the floor), hold_actions.dart (`_sectionRouted`, the `section` bit); apps/server nutrition_handlers.dart (the PUT's check through `validShare`; the gate passing `section:`), migrations.dart 022 (`held_on` + its partial index beside 017's), salt_database.dart (`IngredientMatchRow.heldOn`, both upserts 19 binds, the review SELECT, `unholdOn`'s OR, `copyWith` clearing it with the hold), grams.dart (the density + its label), matcher.dart (96 + the flavouring doc), nutrition_composite.dart (`childRecipeOf`; `share_text` on both candidate maps), engine.dart (`_skinFactsOf` / `_SkinFact` / `_skinOffFor` / `skinKeptPart` over the facts; `_skinFrom` + `_birdWords`; `ResolverMemo._reach` + the filtered `recipeReach`; `_resolveInOrder`'s `childRecipeOf`; `_baconN {1,12}`; the unconditional `servings` term; `_computePass`'s `heldOn: _heldOnOf(db, row)`; `unskippedRow`'s `unavailable()` arms; `_heldOnOf`; `_dredge`'s doc); apps/app nutrition_repository.dart (`RecipeCandidate.shareText`, the `self` doc), nutrition_cubit.dart (`childSection` through `_decide` / `offerOnReload` / `applyToAll`), match_fix_panel.dart (`offers` / `offeredOn` with `section`), recipe_fix_panel.dart (`_canRecipe`, the gated share field, unpickable search results, `_reset([staged])`), nutrition_label.dart + review_sheet.dart (the `self` arms; the sheet's Change gated); cost_bounds.dart (`skinSentenceFacts`); 5 contract goldens + `share_text`, the new golden nutrition_matches_staged_share (0598 + 0640, fixtures/contract-recipes/v103.json); docs/API.md the "Matcher v103 (batch fix103 …" section above v102's + the candidate field list + U19–U21 in place, MATCHER_HISTORY.md (U19, U22), person_sweeps/README.md the v103 GATE-P paragraph. REACH (the replay on fresh snapshot-32 copies against the v102 set, both orders byte-identical, 0 person rows, calls 0): rows.tsv differs on EXACTLY THREE lines, each in grams / kcal / basis (columns 7, 12, 17) only — classic-strawberry-jam|2 "1¼ cups peeled and shredded Granny Smith apple" 283.49 → 221.13 g (150.13 → 117.10 kcal), classic-roast-stuffed-turkey|3 (the stuffing section's "2 Granny Smith apples … (about 2 cups)") 453.59 → 353.80 g (240.21 → 187.37), and classic-roast-stuffed-turkey|7 "1 recipe Bread Stuffing with Bacon, Apples, Sage, and Caramelized Onions (recipe follows)" 3088.50 → 2988.70 g, 5438.23 → 5385.38 kcal — the host's routed line carries the stuffing section's batch total, so it loses exactly |3's 99.79 g; recs on the two recipes (turkey 8,925.00 → 8,825.20 batch, 1,257.01 → 1,251.73 /serving; jam 2,157.10 → 2,094.70, 686.14 → 677.88), sections on the stuffing section; notes, calls and the buckets == v102; user_version 22, 0 rows `held_on`. THE BRIEF'S GATE MISCOUNTED THAT ROUTE ("EXACTLY TWO lines"): the fixer reported the third line and went on; verify1–verify4 each carried it as the one defect D1 (benign, attributed, "needs a ruling"); RULED 2026-11-06 (fix103/ruling4.md, the orchestrator's): |7 ADMITTED as R-U3's own movement propagated — the ruled set {jam|2, turkey|3, turkey|7}. COST (base 63e4315 → v103 at the caps, RULE C): U6 the 120-step digit-run shape ~281 s (2.36 s per 10,000-character step) → 0.68 s, `memo:baconKept` 1; U7 400 lines × 1,200 skin sentences 170.7 s → compute 1.97 s / GET 1.82 s / recompute 0.48 s, `skinSentenceFacts` 1,200 and `skinScans` 400 exact; U8 the GET at 400 × 0977|0 19.7 s → 0.76 s (1 / 100 / 200 lines 56 / 1,501 / 5,212 → 55 / 259 / 429 ms), the same rows reached, `hostDecodes` 5 exact; U10 the 136-title note at 400 lines the fleet's 112 s → 0.93 s, `hostDecodes` 135 ≤ 137. GATE-P (12 shards, fresh snapshot-32 copies, base and tip): sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 bare + 156 typed — 0 divergent, 0 refused, calls 0 on both, settled 268, a second pass 0; sw11 39,760 combos, 14,070 refused, 200 divergent on both, all energy-only (inherit 0, other 0, err 0), the tip's tags byte-identical to the base's (tip ⊂ base). FIXER DEVIATIONS (fix.md; ruled ACCEPTED in ruling4.md): U4 a second arm beyond the brief's `onRow == null` — a food known only as a cached SEARCH HIT whose detail no cache holds (S3's own probe: 0857's butter survives in a cached answer) runs the compute's cache-only `gramsFor` and holds on its throw; U13 the unreachable `section` / `served_with` arms KEPT (their emitters still exist); U11 the bit passed only where the table's answer can differ (a held recipe hold on a section line keeps `recipe`); U14 the object up to three words, not the lazy first (0002 Hearty Chicken Noodle Soup takes it "from the reserved cooked chicken"; verify1's single-word mutant killed by nutrition_v43_poultry); U5 `_heldOnOf` names a failing part only (a candidate's failure carries no id — a ponytail comment); U6's `{1,11}` value-equivalent and `+` killed by the clock alone (stated); U12 a candidate with no `share_text` falls back to the line's share of the current child. PINS (every recipe a corpus file, synthesized inputs STATED): apps/server/test/nutrition_v103_test.dart 34 tests (U1 ×3 on 0184's "(0 recipe" / "(500000 recipes" / the real "(½ recipe"; U2 the fleets' 0471/0472 probe — the child restales, the parent recomputes at 1/6, 878.52; U3 ×3 incl. the fixtures' 1750342; U4 S3's probe + the `retryUnavailable` repair 13/13 464.1; U5 ×3 — O2's probe held_on 168322 → the gain re-opens → a cache-only compute 274.36 at 0 calls, the migration (user_version 22, 22 migrations, NULL everywhere), a skip clearing hold and held_on; U6 / U7 / U10 CAPS; U8 ×2 — the caps' `others` == a fresh-memo walk and the memo keyed per child (1006|0 on 0975 vs 0973); U14 ×2 (0148 + the peppers sentence trips nothing, + the chicken sentence trips; 0637 'wings' RE-PIN); U15 ×7 through the real PUT (0630 drumsticks 2646171 → 1,247.38; 0526 wings 421.84; 0154 the whole turkey 174518 → 3,408.98; turkey drumsticks STATED synth 1,251.91 / 1,179.34; 0162 the leg 1,288.20; 0163 leg quarters 2,032.09); U16 E4's parts arm; U17 ×8); salt_shared servings_parser_test (U1's arms incl. "5 cups" over MAKES 1 TEASPOON → null, the predicate incl. NaN / Infinity / 100.0001), quantity_test (U18), hold_actions_test (U11); apps/app/test/nutrition_v103_test.dart (U11 ×5 — the table, the fix panel on a section cubit over Pumpkin Pie's real routed dough line and on the host, the review sheet's Change on a section and on the host; U12 the staged ¾ on grill-roasted-beer-can-chicken|3, the PUT without a share; U13 v47's Boston Cream Doughnuts shape) + nutrition_cubit_apply_test (U9, OC1's shape); the contract golden nutrition_matches_staged_share. RE-PINS (equalities, RE-PIN comments; nothing deleted, no bound widened — every numeric bound in a changed pin diffed): 18 `matcherVersion` pins 95 → 96 + 15 test names; four hash literals measured on the base with the bump + U2's term (seasoning_ci a6d727a6 → b1ace3e0, v47_resolver 6eba444c → 369273da, v101 kibbeh b7d51339 → b6e8c416; v83 F5c ba41a980 → 1322ff0e = the bump alone); v44_sections' "a main recipe's hash does not carry its yield" → isNot (U2's stated consequence) + v85 B1a's serves gate re-pinned in isolation; U3's v37 jam row, v51 stuffing route and v69 stuffed-turkey per-serving figures; v7's older-build un-skip ('auto', 'food_unavailable', 747431, null); migration_upgrade capability 22, v101's migration count 22, v44_storage's snapshot-19 dump excluding held_on; U7's exact count maps (v85 +2, v98 +14,280, v83 F3 +16,560, v86 E2b + `memo:skinSentences` 1); v44_api's own-section candidate + 'share_text' '⅛'; v101 U4 SKIN-KEPT's shape sentence (0706's squash trips nothing now → 1098 Fried Yuca's real part-less sentence). THE FIX BATCH (2026-11-05 15:45 → 2026-11-06 00:00, wf_a8e84c48-2e8 = fix101_batch.js adapted; 8 agents — the fixer, four verifiers, three closers; 8.26 h, 1,820,816 tokens, 744 tool uses; a verifier worktree at the base for step zero each round, byte-identical to v102): verify1 FAIL — D1 (the route), D2 LOW the reach memo's childId key pinned by nothing (keyed on the item alone the whole suite passed), D3 LOW `copyWith`'s held_on clear pinned by nothing → closer1 the two pins (each mutant killed by value); verify2 FAIL — D1, D4 LOW the API.md pins bullet stale, D5 LOW the review sheet's Change on a section line pinned by nothing (dropping `section:` passed the whole app suite) → closer2 the doc + two widget pins (the mutant killed by value); verify3 FAIL — D1 alone; closer3 no change (a ruling, not code); verify4 FAIL — D1 alone, "no code fix short of reverting R-U3". The verifier's PASSED set each round from its own runs: step zero, the replay (the three lines), every fleet repro and critic probe base → tip (S2 the peppers sentence, S3 the un-skip, S4 / S5 / O3 the cap shapes, O2 the part hold, O7 the staged share, O8 the yield edit, the docs), GATE-P, 23 + own mutants killed by value, the suites (server +3150 ~4 — the base on the main checkout +3114 ~4 + 32 fixer + 2 closer1 pins + the new golden's comparison + migration 022's populated-upgrade case; salt_shared +222; app +663), analyzer, format, hygiene. verify2's two observations (no reproduction) carried to the backlog: a staged candidate with no `share_text` shows the current child's share; `copyWith` keeps a prior held_on when a re-hold through it computes none (a spurious re-open at worst). OWNER GATE (gate103/, archived under fix103/gate103/; run 2026-11-06 00:04–00:19 on mains power, one heavy run at a time: 31 mutants on snapshot copies of 13 files (the fixer's 28 anchors + the closers' D2 / D3 / D5, each count exactly 1, `mut && run`, restored by copy + cmp + md5; tree 68 entries before and after) — ALL 31 KILLED BY VALUE (0 compile kills, 0 survivors; U6's bound not run — `{1,11}` value-equivalent and `+` clock-only, stated): U1 the written arm and the PUT's check (v41_api every 422), U18 the floor, U2 the term, U3 the density and the version (seasoning_ci), U4 the cache-only arm and the onRow-null arm (v7 M2), U5 the OR arm (binds → −1), the writer and copyWith's clear, U7 the facts per item (the CAPS count), U8 the memo, the resolver's childRecipeOf, the exclusion filter and the per-child key (1006|0), U10 the memo, U14 the bird gate and 'chicken' dropped, U15 drumstick meat 0.55 → 0.54 (1,247.38 vs 1,224.70) and leg-quarter meat, U16 the parts arm, U17 the bowl / with-their-liquid / other-part arms, U9 the resend field, U11 the table bit (salt_shared), the search pickable and the sheet's Change, U12 the staged share, U13 the label; dart analyze apps/server (tool/replay included), packages/salt_shared and flutter analyze No issues found; dart format on the 58 changed Dart files 0 changed; gate.sh on fresh snapshot-32 copies (md5 ffd1cf26… unchanged) main == rev, rows differing EXACTLY the three ruled lines in columns 7 / 12 / 17 (the THREE-ROW CHECK PASS), recs 2 (columns 3, 10; 0 status changes), sections 1, calls 0, notes and buckets == v102, person rows 0, staleAfter 0, kcalCheck 209 — cmp-IDENTICAL to the verifier's round-4 final-tree set (fix103/v4/gate_tip) in all five TSVs and the buckets → the v103 reference .claude/diag/2026-10-09/v103_*; the full server suite +3150 ~4 All tests passed! on its FIRST run (7:06), salt_shared +222, the app suite +663 All tests passed! (its corpus-gated pins ran under SALT_CORPUS_DIR)). Deploy note: migration 022 at boot; matcherVersion 96 AND U2's hash term stale every stamp (1,198 + 144), one stale sweep, 0 requests expected; the digest moves by the two recipes' per-serving deltas AND the stuffing section's own row, which carries its batch kcal (763,846.51 → 763,780.12 = −5.28 − 8.26 − 52.85; the note as committed in d495ba7 predicted 763,832.97, omitting the section row). DEPLOYED 2026-11-06 00:21 (d495ba7; CI 42167915529: Docker build green, Analyze & test RED on the new test file's ONE declaration-scope corpus read — the bdd0c5e loader trap: the U17 `_baconVeto` group's `real` / `line` / `row` evaluated while the file loaded, `1,326 passed, 1 failed, 1,700 skipped` — made `late final` (test-only) in the docs commit: the file without the corpus `+0 ~34: All tests skipped.`, the full server suite without the corpus `+1327 ~1733: All tests passed!` with 0 'Failed to load' (CI's view), the file with the corpus `+34: All tests passed!`; dart_frog build; the v102 server 30e39e05… had been stopped by the app, preview_start salt-server serverId 45189c8f-ec1f-4db4-9fff-c3cdff35da41; deploy archived under fix103/deploy/): migration 022 applied at boot (user_version 22, `held_on` present, 0 rows); the version bump and the hash term staled EVERY stamp — stale sweep job 71: 1,198 recipes + 144 sections → 0 in 17 s, 0 failed, 0 requests by the server's own counter (caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,846.51 → 763,780.12 (1,342 rows) = the v103 set's sum exactly; 0 rows differing from v103_recs / v103_sections by > 0.01 kcal or status; live buckets == v103_bucket.out on a CONSISTENT `.backup` snapshot (LESSON: a plain cp of the WAL-mode salt.db without salt.db-wal is a TORN snapshot — it showed 11 child-stamp mismatches, 18 rows at the v101 timestamp and job 71 still running; the read-only URI connection and `.backup` read through the WAL: 0 mismatches, 1,342 rows at 05:22Z, job done); computing flags 0, decisions 0; library scan 1,198 files 0 updated; no server errors.
- **2026-11-05 — Matcher v102 (batch M98; matcherVersion 95 UNCHANGED — a food decision settles its own recipe: the pick's key is derived on the deciding recipe's other lines at decision time, so the stored rows equal the compute's (the sw11 `inherit` class 999 → 0 and the 6 shared-key `other` combos → 0 at the tip); the un-skip's FOOD failure marks the PUT's totals unavailable; ZERO corpus rows move, zero requests, no migration, no stale sweep at deploy).** THE SUBJECT (the v101 sw11 ruling: "tip ⊂ base + 0 of U1's class; the `inherit` class = the next person-path batch"): at v101 the pick-another sweep (sw11, 39,760 combos, 14,070 refused) diverged on 1,197 combos — 999 `inherit` (a decision's key on the deciding recipe's OTHER lines stays on the pre-decision row under a fresh stamp, so stored ≠ compute until an unrelated recompute) + 6 shared-key `other` (the same class through apply_to_all, which also never settles the own recipe) + 192 energy-only (the NoNet artefact: rows equal, calls > 0). THE DESIGN PASS (2026-11-04 14:22–15:31, wf_571d90d0-451, 7 agents, 1,570,260 tokens, 484 tool uses, 66 min; .claude/diag/2026-11-04/m98/{briefs,design}/: pA census → pB rule → pC pins/GATE-P/docs → critique → design.md → critique2 → design_v2.md): ONE batch, NO owner questions. R1 — NEW `decidedKeyRowFor(db, provider, recipe, position, line, {memo})` = `unskippedRow`'s decided-key arm MOVED (the reference gate, `_lineRuleRow`, `_ruleRowFor`, `_decidedLineRow`, the reference fallback after a null derivation; no catch) and NEW `settleKeyInRecipe(db, provider, recipe, {position, itemKey, seq, derivedSeq})` → `({Set<int> foods, bool unavailable})`: one pass over the siblings (≠ position, key == itemKey, row present, `!isDecidedRow`), the compute's `failed` shape and `lineProvider` rule (cacheOnly on a held `food_unavailable` row), the write `upsertIngredientMatchIfUndecided(next, layoutSeq: seq)` (refused + layout unmoved → go on; layout moved → stop), the compute's FIVE failure arms in the compute's catch ORDER (1 `identical(lp, cacheOnly)` → `markDerivedIfUnchanged(... keepRetryCount: true)` when stale, continue — FIRST because cacheOnly throws GLOBAL scope; 2 DetailsSuspended → left, unavailable; 3 _Escalated unreachable, folded into 4; 4 GLOBAL → stop, unavailable; 5 FOOD → the line left as engineUnavailable would, unavailable); the handler calls it between the touched row's write and the ONE `recomputeTotalsResolving`, gated `decidedFood && itemKey.isNotEmpty`, on the re-read `recipe`/`seq`, `derivedSeq = derivedKeyOf(seq, derivedOn)`, totals `only: {...foodsOf(stored.fdcId), ...settled.foods}`, `unavailable: settled.unavailable || unskipFailed`; `_computePass` UNTOUCHED (the equality rule R-2: settle == the compute's decided branch, ONE function for the derivation). R2 — `unskippedRow(..., {onUnavailable})`: a FOOD failure of the decided-key derivation at an un-skip (today silently the generic arm under a fresh stamp — half of the energy-only class was this real defect E2) now marks the PUT's totals unavailable (`unskipFailed = true`), so the next compute asks again. Receipts: an own-recipe-only key → `others` 0 / `others_lines` 0; `applied` counts OTHER recipes only. Limits stated with figures (API.md): L1 the CROSS-recipe carry (incl. 131 host↔section twin pairs / 55 hosts) DEFERRED — a follow-up batch; L2 apply_to_all leaves other recipes' line-held rows; L3 close; L4 the sweep oracle's blind spots; L5 arm 5's inequality (the line left, the totals unavailable). THE RULINGS (fix102/brief.md R-1 … R-8, the orchestrator's under the standing authorization 2026-10-07): SHIP as design_v2 §2 (R-1); the equality rule (R-2); GATE-P sw11 1,197 → 200 energy-only calls-only (= 192 + the 8 `0249-roast-fresh-ham|o2|0` tags that were `compute,calls` at base), inherit 0, other 0, tip ⊂ base, 14,070 refused both; sw5–sw10 0 both (R-3); the replay BYTE-IDENTICAL to v101_* (R-4); suites base +3085 / +216 / +655 plus exactly the new file (R-5); docs (R-6); the test file nutrition_v102_test.dart, RE-PINs marked "(M98 batch, v102)", reuse_test:435 exact (R-7); hygiene (R-8). THE FIX BATCH (2026-11-04 15:31 → 2026-11-05 07:42, wf_eed910bb-373 = fix101_batch.js adapted, 8 agents, 16.2 h: fixer → verify1 → closer1 → verify2 → closer2 → verify3 → closer3 → verify4; reports archived .claude/diag/2026-11-04/m98/fix102/reports/): verify1 D1 LOW (own mutant o9, the handler's `derivedSeq` argument, survives the PUT pins) → closer1 CLOSED BY STATEMENT (arm 1 through the PUT needs a held sibling's cacheOnly miss on a record the touched pick did not resolve; snapshot 32 holds 0 `food_unavailable` rows → a READ, pinned by the direct call P11a2); verify2 D1 LOW (own mutants o15 unskippedRow's FOOD-catch sub-recipe gate and o19 decidedKeyRowFor's trailing reference fallback survive all 20 un-skip test files — design_v2 §2.3's "guarded by v101's un-skip pins" FALSE as measured, unpinned since v101) → closer2 CLOSED BY STATEMENT with reach (0 decisions, 0 routed rows sharing a key in-recipe, 4 routed rows / 3 keys sharing one with an unrouted line elsewhere → READS); verify3 D1 + D2 LOW (own mutants o29 `if (next == null) continue;` → `break;` and o24 the `failed` shape's engineUnavailableNote-row disjunct survive) → closer3 CLOSED BY PIN, two STATED synthesized pins (P11d 0767 table salt |3 decided 746775 uncached, a provider answering null once → |11 left 173468, |15/|20 → 746775/1; P11a3 0002|2 the `unmatched` engineUnavailableNote row held food_unavailable with a stale derived_seq, 170000 uncached → no ask, marked derived), no lib code changed; verify4 NO DEFECT, verdict "NOT PASS — INCOMPLETE VERIFICATION" (the Mac on battery stopped its re-run of sw5/sw6/sw8/sw11c/sw8c; verify3 had run the FULL GATE-P base + tip = §2.10 exactly, and closer3 changed only tests + docs, so verify3's sweeps are the standing measurement of the committed code). FIXER DEVIATIONS (fix.md, each pinned as the tree behaves): the brief's `row.copyWith(itemKey: itemKey)` on the settle's write NOT written (every derived row already carries `itemKey = lineKeyOf(line)` == the filter's key — verified by grep over `referenceRowFor`, `_ruleRowFor`, `_lineRuleRow` ×3, `_decidedLineRow`; a no-op); m13's call-site half (`settled.unavailable` not passed to the totals) SURVIVES — no fixture PUT where a sibling FOOD-fails and the touched row does not (the same record) → a stated READ (design §4.4); m7 (the apply's per-target chain) not constructible as a one-site mutant — its halves m3 + m8 killed; the two v82 GATE-P mutants not re-run (their code unchanged); FOUR existing pins went red under R1 and were re-pinned EXACT as the intended consequence (stored == compute): writepath E3 (0405 olive oil: offer (1,1) → (0,0), applied (1,1,0) → (0,0,0) — the pick writes the edited line itself), pairing S19 ×2 (`othersOf` 0 after the pick, then the STATED synthesized write-back → 1), v26_rule_a I1 twins (0129 liquid smoke: the first Confirm settles the twin to the flavouring RULE row — measured on 78e9aad, the next compute writes the same row), reuse :435 ("… is settled by the pick itself": sibling alt/auto/1, othersOf 1, appliedIs 1/1/0/0, the bundt on alt); the end-to-end cost 'apply-to-all' step rebuilt (a `<id>-twin` of the cap recipe so the apply still reaches 400 lines; `indexes` bounds UNCHANGED; NEW exact pins: 'salt' / 'water' PUT pick and confirm settle 399 rows `auto` 173468 confidence 1 — base 0); P8b grep: no `greaterThan*` left on others / applied / lines. PINS (nutrition_v102_test.dart, 29 tests, every recipe a corpus file, synthesized inputs STATED with their source): P1 ×4 the sibling settled (0002|7 → |2, 0249|11 → |2, 0351|0 → |20 748608 11.19 g E 7272.38, 0402|15 → |0), P2 ×2 Confirm (0002|2 → |7 .9367 → 1 E 3143.46; hearty E 2005.15), P3 1105|10 → |5 5.97 g / |7 139.52 g E 5193.23, P4 ×3 LINE holds kept (0510|10, 0358|26 discarded_medium no grams; + apply 0/0), P5 the shared key, P6 ×4 left alone, P7 the 0072 rule row, P8 ×2 receipts (own-only 0/0; with hearty others 1/2, apply 2/1), P9 + P9b the cold un-skip stale (R2), P10 ONE request food:746775, P11a1/a2/a3 arm 1 (held |2 → cacheOnly, marked derived, no ask), P11b arm 5, P11c ×2 (FOOD goes on 3 asks / GLOBAL stops 1 ask), P11d the null derivation goes on, P12 the layout race (|11 skipped kept; one ask); `_settled` = rows + totals + fresh + the NoNet compute equal, calls 0. MUTANTS (the fixer's m1–m16 + the verifiers' o24/o29/n1, every anchor count exactly 1, snapshot-copied, cmp-restored; m16's first spelling a compile error, re-spelled `&& 1 > 2`): m1 the settle call removed → P1–P5, P8, P10, P11a1, P8b (16 value failures); m2 the settle AFTER the totals → P3 (+P1 0351, P10); m3 the sibling filter widened → P2, P4; m4 the sibling keeps its confidence → P1, P2, P11a1; m5 the unguarded write → P12; m6 only with apply_to_all → P1–P5, P8; m8 `_decidedLineRow` direct (the rule order) → P7; m9 the settle on the pre-save recipe → the cost e2e `indexes ≤ 1 + reachDecodes`; m10 the cacheOnly mirror dropped → P11a2; m11 R2's callback dropped → P9b; m12 the settle AFTER the apply → P8 (+P1–P5); m13f no `unavailable = true` → P11b, P11c ×2; m14 arm 1 missing → P11a2; m15 any refusal breaks → P12; m16 arm 1 unmarked → P11a2; n1 `|| unskipFailed` dropped → P9b; o24 → P11a3; o29 → P11d; stated survivors m13c (call-site half), o9, o15, o19 (reads), n2 (`foods.addAll(foodsOf(next.fdcId))` removed — EQUIVALENT: the totals never fetch a settled food, measured 0 siblings outside foodsOf(touched)). COST: the whole nutrition_v26_cost_test.dart green at base AND with R1 before any re-pin (+93); NO exact pin and no `indexes` / per-index memo family moved on any PUT; the moved counts are the per-line / per-text families = the compute's own per-sibling cost paid at the PUT (salt lineMentions 2 → 800, water carriedReads 1 → 400, dissolve's 399 siblings derived, …) and absent from the recompute after it. GATE-P (verify3, base worktree 78e9aad vs the tip, fresh snapshot-32 copies, 12 shards, NoNet, calls 0; the fixer and verify1/2/4 reproduced sw11 ± the long sweeps): base sw11 39,760 / 14,070 refused / DIV 1,197 == the archive review073/fix101/sw11_v4/tip.divtags BYTE FOR BYTE (classifier 999 / 6 / 192); tip sw11 DIV 200 = energy-only 200 (inherit 0, other 0), tip ⊂ base, every marker `calls` only; tip sw11c (uncommitted sw11 + confidence + fresh) the same 200 tags, all stale after the PUTs; base sw11c 1,373 ⊇ 1,197; tip sw8c 56,868 / 0 (base 1,648, all confidence-only); sw5 31,713 · sw6 37,400 · sw7 1,872 · sw8 56,868 · sw8r 5,358 · sw9 130 · sw10 156 + 156 typed: 0 divergent, 0 refused, ERR 0, second pass 0, both sides. DOCS: docs/API.md the "Matcher v102 (batch M98 …" section ABOVE v101's (R1, the five arms, R2, receipts + finishes, L1–L5 with figures, GATE-P, pins + RE-PINs, the stated reads, cost, the deploy note) + D2 (the queue `finishes`, `others`, "Decisions travel", the library-wide decision paragraph, the muffins / OWN-recipe sentence, the LINE-hold sentence), the handler and engine doc comments, person_sweeps/README.md the sw11 row's v102 cell + the v102 paragraph, docs/IMPLEMENTATION.md this entry. OWNER GATE (gate102/, archived under m98/fix102/gate102/; run 2026-11-05 10:36–10:53 on mains power, one heavy run at a time): 18 mutants on snapshot copies of engine.dart and nutrition_handlers.dart (the fixer's literal anchors, each count exactly 1, `mut && run`, restored by copy + cmp + md5) — 16 KILLED BY VALUE (m1 20 failures, m2 3, m3 11, m4 6, m5 1, m6 19, m8 3, m9 11 in the cost file, m10 2, m11 1, m12 19, m13f 3, m14 2, m15 1, m16 4, n1 1; 0 compile kills) and the two stated survivors survived exactly as stated (m13 the call-site half — a read; n2 — equivalent); dart analyze apps/server (tool/replay included) and packages/salt_shared No issues found; dart format on the 8 changed Dart files 0 changed; gate.sh on fresh snapshot-32 copies (md5 ffd1cf26… unchanged) main == rev, rows / recs / sections / calls / notes / buckets == v101_* BYTE FOR BYTE (rows differing 0, person rows 0, recs differing 0, calls 0, staleAfter 0, kcalCheck 209) and cmp-IDENTICAL to the verifier's round-4 final-tree set (fix102/v4/gate_tip) in all five TSVs and the buckets → the v102 reference .claude/diag/2026-10-09/v102_* (= v101_*); the full server suite +3114 ~4 All tests passed! on its FIRST run (7:23 = the base's +3085 + the v102 file's 29), salt_shared +216, the app suite +655 All tests passed! (its corpus-gated pins ran under SALT_CORPUS_DIR). Deploy note: matcherVersion 95 unchanged → NO stamp moves, NO stale sweep; the live rows must equal v101_* (digest 763,846.51) after the restart; no migration. DEPLOYED 2026-11-05 11:01 (d3b7924; CI 42059728279 green — Analyze & test + Docker build; dart_frog build; the v101 server 8d2db128… stopped, preview_start salt-server serverId 30e39e05-96fc-4b24-b341-cf0251a37d1d; deploy archived under m98/fix102/deploy/): matcherVersion 95 unchanged → NO stamp moved — bulk counts after the restart missing 0 / stale 0 (1,198 recipes, 144 sections), NO stale sweep run, 0 requests (caches 1,142 / 1,915 / 34,242 unchanged); user_version 21, 0 decisions; the live digest 763,846.51 unchanged (1,342 rows), 0 rows differing from v101_recs / v101_sections (= v102_*) by > 0.01 kcal or status, live buckets == v101_bucket.out == v102_bucket.out; library scan 1,198 files 0 updated; no server errors.
- **2026-11-04 — Matcher v101 (batch fix101; matcherVersion 94 → 95 — the fixes of dual-fleet review Run 073/074 over v70–v82 at the tip 30c1f83, union U1–U16; ONE corpus row moves, in its basis text only (nasi-goreng|9, U13); migration 021 `ingredient_decisions.as_picked`; zero requests).** THE REVIEW (2026-11-03, .claude/diag/2026-11-03/review073/): Run 073 = the Sonnet 5.5 fleet (wf_068af9a7-937; 30 agents, 4,057,021 tokens, 1,090 tool uses, 2 h 05 min; claimed 15 → 14 verified by reproduction, 1 escalated and killed 3/3 — the v76 salt_shared gap, G14-stated; 1 EMPTY lens; 4 MED + 10 LOW; three critics all on the subsection-cap gap) and Run 074 = the Opus 5.5 fleet (wf_f1bae2a1-1b3; 21 agents, 3,073,643 tokens, 808 tool uses, 28.0 min; claimed 9 → 9 verified, 0 killed; 2 EMPTY lenses; 3 MED + 6 LOW; critics: the Infinity share, the exact-yield gate, the root of U1 in `_carriedIdOf`); the union U1–U16 (union_Q.md; MED U1–U6: U1 a pick of a move SOURCE un-skipped / carried as the moved record, both fleets; U2 a subsection's title / servings / prep_notes / body / kind uncapped, v70 F10's gap; U3 the own-section has-lines bit not hashed, both; U4 `skinKeptPart` rescanning every sentence per line, Sonnet; U5 the host document decoded per routed section line, Sonnet; U6 a 0 yield → +Infinity share → the compute throws after writing grams = Infinity, the GET 500, Opus's critic); RUNLOG entry Run 073/074 written the same session (the bundle repo, the owner commits). THE RULINGS (fix101/brief.md R-U1 … R-U16, the orchestrator's under the standing authorization 2026-10-07): a pick is the person's record — migration 021 `as_picked INTEGER NOT NULL DEFAULT 0`, set exactly when no inverse fired AND the line's own moves would move the pick (`pickedMoveSource`); such a decision carried as itself on every line (`carriedFoodOf(asPicked:)`), the un-skip of a decided key = the compute's own derivation extracted into ONE function (`_decidedLineRow`, after the rule rows' `_lineRuleRow`); STATED LIMIT the grams path's per-recipe step moves (skin / shell / can) still apply to a carried decision; U2 by caps alone (title 250, kind 120, servings 200, prep_notes + body 50,000 — the 200-character servings cap bounds `_tokenTrim`'s quadratic; corpus census, every subsection passes); U3 a `section_lines` term under `references` only where a section lists none; U12 the host group headings hashed for a section holding a 'reserved ' line; U13 the 'used' basis names every printing step, at most 8 named + the count — the one corpus row (nasi-goreng|9 '(from step 3)' → '(from steps 3, 4)'), matcherVersion 95; U15 `(share − 1).abs() < 1e-4`; U7 the negation substrings ('not skim', "n't skim", 'without skimming', 'no need to skim'); U8 'vanilla beans' + 'makrut lime leaf'; U4 / U5 / U9 three per-line reads answered once per index (`skinKeptPart` memo + `skinKeptScans`; `childRecipeOf` off `memo.hostRecipe` + `sectionOf`, `hostDecodes` pinned at 24 × 400; `_noteTitlesOf` once per recipe instance and title list, 400 lines × a 50,000 note); U6 `share.isFinite && share > 0` (salt_shared + server pins); U10 / U11 one value pin per arm and alternation on the named real lines; U14 wording only — the onion-ring record 2710042 stays (2710065 tempura REJECTED: a wet batter over eight vegetables; 2710050 a casserole), the false "only coated vegetable" claim corrected; U16 every listed doc line, the person_sweeps README's runner column, sw11 committed. CODE (45 files, +977 / −293 before the owner gate): engine.dart (U1 `pickedMoveSource` public, `carriedFoodOf(asPicked:)`, `_decidedLineRow` / `_lineRuleRow` / `_ruleRowFor` shared by the compute's decided branch and `unskippedRow`, `decisionReach` skipping `_leftOnItsRecord` for a picked decision; U3 `_listsLines`; U12 `host_groups`; U13 the scoped memo's `steps`; U4 the memo; U5 `childRecipeOf` in `referenceChildJson` / `compositeFlagOf` / `_gramBasis` / `recipeReach`; U9 `_noteTitlesOf` read by `noteNamedTitles` and `similarTitles`; U7 `defatsSentence`'s guard; U14 the onion arm's comment), matcher.dart 95 + `_zeroNutrientFlavourings` (U8), salt_database.dart (`IngredientDecisionRow.asPicked`, `putDecision(asPicked:)` with its ON CONFLICT term, `insertDecision`), migrations.dart 021, decision_rekey.dart carrying the flag, nutrition_handlers.dart (the PUT setting the flag, the un-skip through `_decidedLineRow`), nutrition_composite.dart (U5), recipe_edit_service.dart (U2's `_checkLength` on the subsection loop), servings_parser.dart (U6; salt_shared — the app suite joins the gate), cost_bounds.dart (the new counted families), person_sweeps/ (sw11.dart + sw11_classify.py + README), docs/API.md v101 above v100. REACH (the replay on fresh snapshot-32 copies against the v100 rows, both orders byte-identical, 0 person rows, calls 0, staleAfter 0): rows differ on EXACTLY ONE line — 6943 nasi-goreng-indonesian-style-fried-rice|9 "½ cup vegetable oil" 2710180 51.33 g 462.00 kcal, column 12 (the basis) only; recs, sections, calls, notes and the buckets == v100. COST (base 30c1f83 → v101, the verifier's own runs): U4's skin shape compute 16,775 → 813 ms; U5's GET 20,241 → 1,055 ms (401 → 1 host decode); U9's hash at a 49 k note 39,229 → 161 ms, its GET 237 s → 0.39 s; U2's 30,000-character titles 45,556 ms → refused. GATE-P (12 shards, fresh snapshot-32 copies, base and tip): sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 — 0 divergent, 0 refused, calls 0 on both; sw11 (the Run 073 Sonnet fleet's pick-ANOTHER sweep, committed with sw11_classify.py; 39,760 combos): base 1,274 touched-line divergences in 139 recipes incl. 0082|0 / 0091|0 / 0426|0 → tip 6 (none U1's, all present at base, the shared-key class); THE sw11 GATE AS RULED in the owner gate (the brief's "0 divergent at the tip" unmet as written, verify1–4 each stating it): tip ⊂ base (1,197 of the base's 2,405 tags, 0 new) and 0 of U1's class, refusals 14,070 equal on both sides; the `inherit` class (a pick decides its KEY, whose other lines take it at the next compute — stored ≠ compute, the stamp fresh; 1,005 base / 999 tip; outside the union) recorded in API.md as the NEXT person-path batch. FIXER DEVIATIONS (fix.md, each pinned as the tree behaves): a Confirm of 0091|0's MOVED 173128 decides 168657 (the ⅛-inch trim-depth key) on base and tip, not the brief's 168743; U12's three 0591 glazes all print the reserved line (all three stale; the unchanged control on 0070); the stated-limit pin on 0637|0 (0003 cannot compute on the fixtures). GATE: the fixer/verifier workflow fix101_batch.js (wf_c037ebf5-aa8; 8 agents — the fixer, four verifiers, three closers; 15.0 h, 2,172,134 tokens, 954 tool uses; a verifier worktree at the base for step zero each round, byte-identical to v100): verify1 FAIL (a figure + a doc) → closer1; verify2 FAIL (D1 doc, D2 pin gap) → closer2; verify3 FAIL one LOW pin gap (the un-skip's reference gate `uncounted != null && !(decidedKey && foodAlternativeOf(line) != null)` — its own mutant survived) → closer3's pin on 0598 grilled-pork-chops|3 (a STATED synthesized carried decision on 170931; killed by value); verify4 (the cap) FAIL on FOUR LOW missing pins, the code right in each → closed BY THE ORCHESTRATOR (no agent round; nutrition_v101_test.dart `verify4()` + two in `person()`): D1 the upsert's ON CONFLICT `as_picked = excluded.as_picked` (0091|0 picked 168743 then the MOVED 173128: the decision (168657, false), a skip / un-skip / compute land 173128; the mutant (168657, true)); D2 `rekeyDecisions` carrying `asPicked` (the nutrition_decisions_test stale-key form on 790646 'Onions, yellow, raw': 'onion' true; the mutant false); D3 the U13 suffix at its boundary (0523's 14 real lines under 8 and 9 'Heat 1 teaspoon of the reserved oil.' steps: '(from steps 1, 2, 3, 4, 5, 6, 7, 8) —' and '…, 8, … (9 in all))'; the mutant `> 9` drops the 9th); D4 a one-word library title never noted (0467's real note "… A ciabatta of similar size … See this page …" over a library holding 0803 'Ciabatta': `noteNamedTitles` empty; the mutant [0803]). The verifier's PASSED set each round from its own runs: step zero, the replay (one basis row), every fleet repro and critic probe base → tip, GATE-P, 21 + own mutants killed by value, the cap shapes, suites, analyzer, format, hygiene (no worktree left). OWNER GATE (gate101/, archived under fix101/): five mutants KILLED BY VALUE (D1 the ON CONFLICT term, D2 the re-key carry, D3 `> 9`, D4 `>= 1`, E the version 94 — v100 P18), each source restored by snapshot copy + cmp + md5 (tree 48 entries before and after); analyzer clean (apps/server incl. tool/, packages/salt_shared); format 0 of 43 changed; the replay on fresh snapshot-32 copies, both orders: main == rev, rows differing exactly 1 (6943 nasi-goreng|9, column 12 only), recs / sections / calls / notes / buckets == v100, calls 0, staleAfter 0 — cmp-IDENTICAL to the verifier's round-4 final-tree set (fix101/v4/gt) in all five TSVs and the buckets → the v101 reference .claude/diag/2026-10-09/v101_*; the full server suite +3085 ~4 All tests passed! on its FIRST run (7:04 = the base's +3052 + the v101 file's 32 + migration_upgrade's 1), salt_shared +216, the app suite +655 All tests passed! (its corpus-gated pins ran under SALT_CORPUS_DIR). docs/API.md gains the v101 section above v100's (+ the sw11 ruling paragraph), person_sweeps/README.md its v101 paragraph (+ the ruling), docs/IMPLEMENTATION.md this entry. Deploy note: matcherVersion 95 stales every stamp (1,198 + 144), 0 requests expected; the live digest 763,846.51 unchanged (one basis text moves, no grams); migration 021 runs at boot. DEPLOYED 2026-11-04 13:00 (27ceb95; dart_frog build; the v100 server dd96abb2… stopped, preview_start salt-server serverId 8d2db128-c8e2-4587-9830-c436b7a2395c; deploy archived under fix101/deploy/): migration 021 applied at boot (user_version 21; the decision re-key marker 95, 0 decisions); the version bump staled EVERY stamp — stale sweep job 70: 1,198 recipes + 144 sections → 0 in 18 s, 0 failed, 0 requests (caches 1,142 / 1,915 / 34,242 unchanged); the live digest 763,846.51 unchanged (1,342 rows; text only), 0 rows differing from v101_recs / v101_sections by > 0.01 kcal or status, live buckets == v101_bucket.out; no server errors.
- **2026-11-03 — Matcher v100 (batch M97; matcherVersion 93 → 94 — the uncoated SHALLOW-FRY reader (SF-1 the trigger and the figure, SF-2 its precedence over the browning film) and the ROUX guard (RX-1); no new record: the FNDDS 2705972 sauté film on the lifted-out pieces' raw mix as a FLAGGED stand-in by cooking method; three corpus rows).** The batch after M96, under the standing authorization (2026-10-07) and the owner's "go ahead with the shallow-fry reader" of 2026-11-02. DESIGN: a planner workflow (.claude/diag/2026-11-02/m97/m97_design.js — pA grammar, pB figure, pC engine, critique, synthesis, critique2, revision → m97/design/design_v2.md, its §0 carrying the prep51 principles); its two owner questions RULED BY THE ORCHESTRATOR under the authorization — Q1 (a): the shipped `_browningFatShare` (2 g oil per 131.62 g raw breast, printed '1.52') × the pieces' RAW MIX, flagged "a stand-in by cooking method" with the fixed food word "the raw fried pieces"; Q2 (b): an amount-less "for pan-frying" label is admitted (no whole to cap at; the figure is the pieces' uptake, never the oil's mass); crispy-potato-latkes|5 stays deferred (D5). LIVE STEP L54 (2026-11-02, 4 requests — the cap; m97's live54/record.log): BRANCH B — the 'meatballs' search (25 hits, cached) names NO plain uncoated meatball record; FNDDS 2706395 "Meatballs, Puerto Rican style" READ AND REJECTED (its detail cached; inputFoods in live54_raw/2706395.json: 56 g oil shared between the fry and the tomato-onion sauce the dish is served in, ¼ cup flour coating — not an uptake record) and 2706467 "Meatballs, NS as to type of meat, with sauce" (raw JSON only: no oil input, no meatball sub-code) → SNAPSHOT 32 (.claude/diag/2026-11-02/snap32.db, md5 ffd1cf26f94d1af6fe92b4a7a2e790ba = snapshot 31 + that search and detail; foods 1,142 / searches 1,915 / index 34,242); no new `_Fndds`. CODE (engine.dart, 12 hunks): `_skimsFat`'s K2 → `_plainPourOff` (R5's plain pour-off); `discardedBasis()` gains the `_shallowFryBasis` arm; `_browningFatLines` doc rewritten + `_FatLines` / `_fatLinesOf` (one memo `#browningFat`, mentions read once for both scans); RX-1 `!(roux[m] ??= _bindsRoux(index, m))` + `_bindsRoux` / `_rouxFlour` (the film refuses a fat that binds a roux in h or h+1); `_browningFatAt` widened once to the union (six call sites inherit); `_browningFatPlan` `continue`s on a shallow line (SF-2); the SF-1 block — `_shallowFryIn` (R0 no other arm, R1 every mention heats and h = the first, R2 ample by the parsed amounts and the shipped `_stepAmount` print memoised per sentence — DEVIATION stated: the design's `_stepPrintsOf` index files only amount-less heads, so it cannot see the scallops' "2 tablespoons of the vegetable oil"; R3 `_piecesIn`; R4 `_liftsPiecesOut` — v50's `_liftsOut` untouched; R5 `_panReusedAfter`, one backward pass per fry vessel counted `memo:panVerdict`, a cooking sentence naming the fry vessel counting as reuse per pA's census), `shallowFryLinesOf` @visibleForTesting, `_ShallowSteps`, `_fryVesselOf` / `_PanFacts`, `_fryFatObject` (the design's `_fatObject` existed), `_groupOf` lifted, `_shallowPiecesOf` / `_shallowPieceAt` / `_shallowFryPlan` (U = share × P summed once, split over the plan's shallow lines, equal shares beside an amount-less line), `_shallowFryBasis` / `_shallowFryFlag`; the two merges `{...shallow, ...browning, ...solids}`; `_m52Key` gains a ` pieces` term, `_m52KeysAlike` a piece refusal. matcher.dart 94 with its doc line. cost_bounds.dart `'memo:panVerdict': 7` (a new counted family, RULE C). REACH (replayed on snapshot 32 against the v99 rows, both orders byte-identical; each rule reverted alone — norx / nosf / noq2b / nosf2 — puts back exactly its own rows; 0 unattributed, no fourth row, 0 person rows): EXACTLY THREE rows — pasta-with-hearty-italian-meat-sauce-sunday-gravy|20 "½ cup olive oil" 2710186 10.13 → 11.19 g `discarded` (91.17 → 100.71 kcal; P = group 1's |10–|19 raw mix 736.23 g, salt uncounted; per serving 889.33 → 890.52 /8) by SF-1 through SF-2; spaghetti-and-meatballs|10 "Vegetable oil, for pan-frying" 2710180 0.00 `unmeasured` → 10.02 g `discarded` (0 → 90.18; P 659.41 g; 862.32 → 884.87 /4) by SF-1 under Q2 (b); broiled-chicken-with-gravy|12 "2 tablespoons unsalted butter" 173430 20.68 `discarded` → 28.36 g `density` (148.28 → 203.35; 686.70 → 700.46 /4 = the v95 row) by RX-1. ROW column 3,530,208.34 → 3,530,363.13 (+154.79 = the brief); recipe energy 3,381,117.49 → 3,381,272.25 (+154.76 — the brief's +154.80 added 55.07/4 to the rounded 686.70; stated in API.md); sections, notes, buckets, holds, calls (0) identical; staleAfter 0; a recompute writes nothing (1,342 recomputed, 0 moved); text sets over the 1,198 files: shallow {0351|20, 0357|10}, browning 43 lines in 41 files. GATE-P (sw5–sw8 + sw8r + sw8s on base and tip, fresh snapshot-32 copies): sw5 31,757 → 31,713, sw6 37,444 → 37,400, sw7 1,875 → 1,872, sw8 56,943 → 56,868, sw8r 5,433 → 5,358 (each the broiled|12 move), sw8s 48 → 123 (spaghetti|10); 0 divergent / refused / errors, calls 0, a second pass moved 0. CALIBRATION (reported, never fitted): no reached slug in any set; every median / mean |e| unchanged. GATE: the fixer/verifier workflow matcher_batch.js (wf_5671935e-3c5; 12 agents — the fixer, six verifiers, five closers; every round pins and text only but closer4's counter line): verify1 FAIL 5 (2 MED), verify2 FAIL 7 (2 MED), verify3 FAIL 7 (2 MED) — missing pins each time; verify4 FAIL 8 (D1 MED: two real negatives held by the head gate alone; D8 RULE C: the R5 memo uncounted) → RULING ruling4.md (the negatives + V01; D2–D7 as ONE table; `_count('memo:panVerdict')` — the only engine change after the fixer, md5 7c885446 → 9cc591b8); verify5 FAIL 6 LOW (44 one-word alternatives of the new regexes + an overclaiming coverage sentence) → RULING ruling5.md (pin all 44 from the verifier's probe; a MECHANICAL screen of every alternative of every new regex and word list — fix100/c5/screen.tsv, 344 mutants, each PINNED-PRIOR / PINNED-NOW / EQUIVALENT with its census; a stated bound: same-class survivors close in the owner gate); verify6 FAIL 4 LOW — 7 surviving own mutants of new-arm CODE terms (R1's every-mention clause and first mention, R3's heat-clause null branch, R5's discard `now == 1` and the run's `later` carry, the plan's sibling lipid read and `sized` guard), none corpus-reaching → closed BY THE ORCHESTRATOR (closer6, no agent round): all 7 pinned from the verifier's own probe as 8 rows of the one table (224 → 232 rows; one hand value corrected by measurement — the butter row's kcal 406.70 from the engine's unrounded 56.722 g), each mutant re-run on the main engine and killed by value at exactly the verifier's flip (the `sized` one by its thrown null check), engine md5 unchanged. RE-PIN CENSUS: seventeen version literals, three hashes (the base engine with 94 alone gives them), v96's `_beyond` (gravy|20 to this file, broiled|12 to `_unmoved`, "7" → 5) with its per-line and totals (890.60, 700.46), v69's two totals, four cost pins (v81 ONION recompute, v82 RESERVE / QUIET, v26 USED → `indexes`) — each an equality with a RE-PIN (M97 batch, v100) comment, nothing deleted or widened; the sweep-audit census unchanged (553 / 422); the fixtures +3 searches from snapshot 32. PINS (nutrition_v100_test.dart, 21 tests): P1–P19 + P17′ on the real rows and the stated negatives, the one table (232 rows), the three cap shapes (TRUE / QUIET / PIECES exact count maps, `memo:panVerdict` 1 / none / 1; `_capShallow` 399 / 0 / 1), a second compute writes nothing. OWNER GATE (gate100/, archived under m97/): seven mutants KILLED BY VALUE — the reader off (A: gravy|20 back to the film 10.13, spaghetti|10 to `unmeasured` 0.00), the roux guard off (B: broiled|12 back to 20.68 `discarded`), SF-2's `continue` off (C: gravy|20 the film), Q2 (b)'s line term put back (D: spaghetti|10 `unmeasured`, PL_splitU, the 0357 total 862.17), the version (E: 93), the counter line deleted (F: the TRUE shape's exact count map), the head gate dropped (G: smothered-pork-chops|2 171609 414.03 `density` → 260.26 `discarded`, ruling4's V01); engine and matcher restored by snapshot copy + cmp (md5 9cc591b8 / 083c23ba before and after); the control +21; analyzer clean; format 0 of 28 changed; the replay on fresh snapshot-32 copies, both orders: main == rev, rows differing exactly 3 (section 0, person 0; grams moved 3), recs 3 (status changes 0), sections / calls / notes / buckets == v99, calls 0, staleAfter 0 — cmp-IDENTICAL to the verifier's round-6 final-tree set in all five TSVs and the buckets → the v100 reference .claude/diag/2026-10-09/v100_*; the full suite +3052 ~4 All tests passed! (= the base's +3031 + the v100 file's 21) on its second run — the first full run had two ENVIRONMENTAL failures outside the batch (search_isolate_wiring_test: its temp directory not yet empty at deletion; trusted_proxy_test: a local connection closed before the header), each file green alone (+3 / +31) and the suite green on the rerun, both logs kept under gate100/.. STATED EQUIVALENT (named, never counted): R0's medium term by value, `_m52KeysAlike`'s piece refusal, P re-summed per piece, C4 precedence, '1.52' vs 0.015195, the per-pan split on the corpus. docs/API.md gains the v100 section above v99's (v96's two disclosures annotated retired, nothing deleted); person_sweeps/README.md its v100 paragraph; docs/IMPLEMENTATION.md this entry. Deploy note: matcherVersion 94 stales every stamp (1,198 + 144), 0 requests expected; live digest 763,809.01 → 763,846.51 (+1.19 + 13.76 + 22.55 per serving). DEPLOYED 2026-11-03 13:06 (9eff575; the v99 server had been stopped by the app since its deploy — nothing to stop; dart_frog build, preview_start salt-server serverId 75a6bd56-6c8a-4731-9688-28ad92df1a95; m97/deploy/): the version bump staled EVERY stamp — stale sweep job 69: 1,198 recipes + 144 sections → 0 in 21 s, 0 failed, 0 requests (caches 1,142 / 1,915 / 34,242 unchanged); live digest 763,809.01 → 763,846.51 (+37.50 = the three per-serving moves exactly), 1,342 rows, 0 rows differing from v100_recs / v100_sections by > 0.01 kcal or status, live buckets == v100_bucket.out; no server errors.
- **2026-11-02 — Matcher v99 (batch M96; matcherVersion 92 → 93 — the sweet-potato fries' uptake READ from its own record, FNDDS 2709712; FNDDS 2710048 "Fried eggplant" read and REJECTED; one corpus row).** The batch after the prep51 chain, under the standing authorization (2026-10-07) and the owner's "go ahead with M96" of 2026-11-02 (after four rulings the same day: Q9 the fries' record KEEP AS RULED; the thigh's saturated share 1.010 KEEP, no clamp; the 37 Dependabot alerts on main's legacy pip LEFT until the merge; the bundle repo's RUNLOG the owner commits). LIVE STEP L53 (2026-11-02, 4 requests; .claude/diag/2026-11-02/live53/record.log): the L49 recorder on a scratch copy of snapshot 30 with the key ATTACHed in from the live settings (never printed) fetched the details and raw JSONs of 2709712 and 2710048 (live53_raw/), the key deleted and vacuumed → SNAPSHOT 31 (.claude/diag/2026-11-02/snap31.db, md5 7a5b8fddd552d0185afc2f92f7a99de4; foods 1,139 → 1,141); the two details seeded into the live cache the same minute. THE RECORDS: 2709712 "Sweet potato fries, from fresh" lists, per 100 g, 100 g 99997340 "Sweet potato, cooked, as ingredient" (= FDC 2710794, a cached HIT: carbohydrate 18.05), 10 g vegetable oil and 0.4 g salt — the cooked input brought to raw by the carbohydrate tracer (P3's uncoated convention, the v97 form) over SR 168482 "Sweet potato, raw, unprepared" (a hit, 20.1; the record the corpus line lands on): r = 100 × 18.05 / 20.1 = 89.80 g raw, the uptake 10 / 89.80 = 11.14 % of the raw weight (was the potato record's 12.51 % read as a stand-in); the record's profile = its inputs ÷ 110.4 g (carbohydrate 16.35 = its hit's). 2710048 "Fried eggplant" lists 50 g "Breading or batter as ingredient" + 38 g "Eggplant, cooked, as ingredient" (= 2710802) + 12 g oil + 0.5 g salt — a BREADED preparation, NOT a record of the bare fried eggplant (0053: salted, microwaved dry, deep-fried bare): not read; the eggplant keeps the potato's record as a stand-in by cooking method; recorded and not built: 2709930 "Eggplant, cooked, fat added" (a pan-cooked model) and 2710048's 12 g per its 38 g of eggplant. CODE (server only): engine.dart NEW `const _Fndds _sweetFries` (id 2709712, food 'sweet potatoes', o '10', r '89.80') in the `_friesFried` form with its doc; the sweet-potato arm of `_friedClassOf` `_readFig('12.51', _friesFried, standIn: true)` → `_readFig('11.14', _sweetFries)`; the eggplant arm unchanged but for a comment recording the L53 finding; `_uptakeClause`'s tracer gains the sweet potato's clause ("its cooked sweet potato brought to raw by carbohydrate on FNDDS 2710794 / SR 168482"); matcher.dart 93. REACH (replayed on snapshot 31 against the v98 rows, both orders byte-identical; the site reverted alone reproducing v98 byte for byte; 0 unattributed, 0 person rows): EXACTLY ONE row — thick-cut-sweet-potato-fries|4 "3 cups peanut oil" 136.19 → 121.27 g (1,225.71 → 1,091.43 kcal; the shipped arithmetic multiplies the PRINTED figure, 1,088.62 × 11.14 / 100 — the brief's 121.23 used o / r unrounded, a stated difference, not a defect); the recipe per serving 594.49 → 560.92 (partial unchanged); ROW −134.28; sections, calls, notes, buckets, holds identical; the eggplant salad's |10 85.12 g byte-equal. CALIBRATION (reported, never fitted): 0318 is in no recipe-level calibration set; audit 3's LINE sample L129 (hand 65 g for the oil line) moves 136.19 → 121.27 = +109.52 → +86.57 %, TOWARD; every set's median and mean unchanged; the eggplant salad's AWAY gap (+50.79 / +58.11 %) unchanged. GATE: fixer/verifier workflow wf_ba0f22c1-fd0 (matcher_batch.js; 2 agents, 51 min, 520 k tokens), ONE round — verify1 PASS 0 defects (its own worktree at the base for step zero, the diff hunk by hunk, its own replay both orders, attribution, the figures re-derived from the raw JSONs and the snapshot copy's hits, 11 mutants killed by value, the suite alone +3031, analyzer, format, hygiene; recorded: 168482 is a hit under 'sweet potato raw unprepared' only — the brief's wording, not the figure; 2710794 matched to input 99997340 by description + the profile check (a hit carries no food code); 0318's cornstarch-slurried wedges are counted on the uncoated class — predates this batch). RE-PIN CENSUS (step 1, before any pin): 27 = 16 version literals, 3 hashes (seasoning_ci, v47_resolver F2, v83 F5c — the base engine with 93 alone gives the new literals), '136.19' in v53 / v60 / v66 / v69 / v97 and '594.49' in v97; every re-pin an equality with a RE-PIN (M96 batch, v99) comment, nothing deleted or widened; the fixture gains the 2709712 detail only (searches.json byte-identical), the sweep-audit census 552 / 421 → 553 / 422 (2709712's hit 16.35 vs its detail 16.4) re-pinned and stated. PINS (nutrition_v99_test.dart, 8 tests): matcherVersion 93; the engine's own figure through `uptakeFigureForTest` on the real line == ('11.14', 2709712, 10 / 89.80 exactly, standIn false) and the eggplant's converse ('12.51', 2709458, standIn true); the tracer from the fixtures' hits → '89.80' == the engine's r; the identity 16.35 / 9.42 / 1.49; the row on the fixtures = the replay (basis verbatim, no '2709458'); the eggplant row byte-equal; the totals (sweet 560.92, fixture offset 0); the GET basis; a second compute writes nothing. OWNER GATE (gate99/, archived .claude/diag/2026-11-02/m96/gate99/): four mutants KILLED by value (the figure back to '12.51' → 136.19; r '89.80' → '100' → the accessor 0.1 ≠ 0.111359; standIn true put back → the accessor true + the basis suffix; matcherVersion 92), lib md5 unchanged after; analyzer clean; format 0 of 26; suite +3031 ~4 All tests passed! (7:17, full log); replay on fresh snapshot-31 copies main == rev, sections / calls / notes / buckets == v98, rows differing 1, recs 1, calls 0, staleAfter 0, cmp-IDENTICAL to the verifier's final-tree set in all five TSVs and the buckets → the v99 reference set .claude/diag/2026-10-09/v99_*; one text-only change in the owner gate (API.md's profile sentence names the 0.4 g as the cooked sweet potato's own fat, the verifier's recorded wording item). COST (RULE C): no new reader. GATE-P not needed (no plan or person-path hunk). NOT this batch (recorded): the eggplant's uptake stays a stand-in (no bare fried eggplant record exists in USDA); 0318's cornstarch slurry on the uncoated class. DEPLOYED 2026-11-02 15:47 (ebe4b9f; dart_frog build; the live server, stopped by the app on 2026-10-31 20:22, restarted as serverId 650af155-245e-4a0c-943e-a2b3bb4699bb): a version bump stales EVERY stamp (unlike v98's hash-term change) — stale sweep job 68: 1,198 recipes + 144 sections, 0 failed, 21 s, 0 requests (the caches 1,141 / 1,914 / 34,217 unchanged; L53's details were seeded); the live digest 763,842.58 → 763,809.01 = the one per-serving move (−33.57) exactly; 0 rows differing from the v99 set; the live buckets == v99_bucket.out; no server errors. Archive .claude/diag/2026-11-02/m96/ (fix99/ without DB copies, gate99/) and briefs/.
- **2026-10-31 — Matcher v98 (the fixes of dual-fleet review Run 071/072 over the prep51 chain v83–v97; matcherVersion 92 UNCHANGED — an identity batch: the snapshot-30 replay byte-identical to the v97 set, 0 rows moved, 0 requests, server only): shipped with four stated deviations from the fix brief (.claude/diag/2026-10-31/review071/fix98_brief.md), one of them RULED in the owner gate.** The union of the two fleets (union_P.md: P1–P8 + the RECORDED `_m52Key` gap) went to the fixer/verifier workflow fix98_batch.js (one round: verify1 PASS, 0 defects). (1) RULED — P6, the sections' `servings` hash term, sits under `references` (beside the section titles), not on every recipe as the brief ordered: the fixer built the ALWAYS form first and ran the full suite on it — four existing design pins failed (nutrition_v81 F17 ×3: adding a sibling section to 0976 / 0972 staled a HOST none of whose lines routes there, the exact stale scope [section, lemon] widening to [section, host, lemon] — a spurious stale whose recompute moves nothing; v44's chraime stamp) — and every server reader of a section's servings sits behind the reference machinery (`_yieldTailOf` through `isReferenceIn` / `_ownTitles`; a child's own hash carries its own `servings`), so the gated form hashes the input exactly where it is consumed and over-stales no host; the verifier rebuilt ALWAYS independently and reproduced the three F17 failures. Ruled ACCEPT under the standing authorization (the v44 / v47 / v81 stale-scope design is the standing "nothing widened"); the one re-pin v44's chraime stamp isTrue → isFalse (chraime holds a reference line, so its own stamp moves too — stale either way; its scope and the sweep's halving unchanged). (2) P2: a refused count (more than three digits) reads NO counted repeat — pizza|12 53.65 g `portion` / 919.15 kcal (step 9's print × 1), not the brief's "80.47 g", which is N = 2's own figure; pinned at the tree's. (3) P4: the rounds divide by the NEAREST earlier count of the piece noun (the pass being repeated), not the brief's "FIRST pass's count" — equal on all 22 corpus counted repeats (0041 prints the total "12 equal pieces" before "Transfer 6 pieces"; a STATED case separates them); 0314's basis reads "4 teaspoons × 2" = the brief's 8 tsp / 36.28 g. (4) P3: no `!_cutMixAt` gate and no full-key fallback in the new memo arm (a cut entry reads a row as the browning arm does; a fat record is no fried class); `knownFoodReads` pinned EXACTLY (stricter than the brief's "within the families"). Shipped as designed otherwise: P1 every line's `prep` hashed (a prep-only edit stales: creamy-gazpacho-andaluz|7 fresh true → false, the recompute 18.77 → 45.36 g, calls 0); P2 `\d{1,3}` + a null-safe fallback (no throw, wrap or unbounded count — the base failed a recipe's whole compute on a 20-digit count); P3 one M52 plan a matches GET for any number of confirmed browning lines (400 plans / 320,001 food reads / 13.9 s → 1 / 1,599 / 1.1 s at the caps) + the RECORDED gap closed (`_m52Key` writes the browned food over `_brownedRecords`); P8 `skinDiscarded` answered once per index and item text, counted `skinScans` (recompute at the caps 4.7 s → 0.43 s); P5 eleven guards each pinned by a STATED mutant — two of v96's four "EQUIVALENT" C4-copied guards are NOT equivalent off the corpus (the engine-row guard dropped throws on an unmatched browning line; the gate dropped rewrites a below-gate row) and API.md's sentence is corrected; P7 six API.md passages, the `braisedKeptOf` doc, sw8r.dart committed, the sweeps README. Gate: replay byte-identical to v97_* both orders (calls 0, staleAfter 0); GATE-P base == tip on sw5–sw8 + sw8r (31,757 / 37,444 / 1,875 / 56,943 / 5,433 combos; 0 divergent, 0 refused, calls 0) run twice independently (fixer, verifier); suite +3023 ~4 = +2996 + 27 (fixer, verifier and the owner gate — three full logs); the owner gate's own replay on fresh snapshot-30 copies cmp-identical to v97_* and to the verifier's v98_* set; analyzer clean; format 0 changed on the 15 Dart files; the agents' 32 + 35 mutants and the owner gate's six (the P1 term, the P2 bound, the P3 arm off, the P8 memo off, the P6 term, the P4 divide — snapshot copy, anchor count 1, cp + cmp restore) all KILLED by value / count pins; one EQUIVALENT stated (P2's `?.` put back to `!`). The gate set and every log: .claude/diag/2026-10-31/review071/fix98/ (gate/v98_* = v97_* byte for byte). DEPLOYED 2026-10-31 19:42 on 04d3123 (dart_frog build; the preview server restarted, serverId ed8f8d9e-…): the two hash terms staled 1,196 of 1,198 recipes + 144 sections (the two recipes with no ingredient line — best-baked-potatoes, latin-flan — hash no line term and keep their v97 stamp); sweep job 67 recomputed 1,196 + 144 in 21 s, 0 failed, 0 FDC requests (caches 1,139 / 1,914 / 34,217 unchanged); live digest 763,842.58 unchanged, 0 rows differing from the v97 / v98 set, live buckets == v97_bucket.out; no server errors (logs .claude/diag/2026-10-31/review071/fix98/deploy/). Run 071/072's RUNLOG Outcome row is rewritten with this commit.
- **2026-10-31 — CI green again (bdd0c5e, test only): the five corpus-gated server suites load without the corpus.** CI (no ATK corpus) had been red since v85 (2026-10-28; 13 pushes unseen): a group-scope `loadCorpusRecipe` under `skip:` crashed the loader. `late final` reads instead; no rule or pin moved. The commit is Run 071/072's review base and v98's base. Lesson recorded: read CI after every push.
- **2026-10-30 22:42 — DEPLOY of the prep51 ruled chain v90–v97 (matcher batches M86, M87, M89, M91–M95; matcherVersion 85 → 92) as ONE deploy** — the live server had run v89 (387c168) since 2026-10-29; `dart_frog build` on 84df1c4, the server restarted through the preview tools (serverId abf7ed55-8da6-4429-b68d-4bd748be6daa); matcherVersion 92 staled every stamp: the stale sweep (job 66) recomputed 1,198 recipes + 144 sections → 0 stale in 20 s, 0 failed, 0 FDC requests (the caches 1,139 / 1,914 / 34,217 unchanged); live digest 763,842.58 = the v97 replay's predicted digest exactly (every recipe and section equal to the v97_* reference set; live buckets == v97_bucket.out; no server errors). Recorded 2026-10-31 — the fleet review Run 071/072 (Sonnet S14, panelled 0/3 refuted) found this entry missing: the v97 entry below still said the deploy 'follows'. Cross-reference: docs/API.md's v97 section (the deploy note), the v97 gate set .claude/diag/2026-10-09/v97_*, memory of the owner gate.
- **2026-10-30 — Matcher v97 (batch M95, prep51 §1 Q9 / §2 M95, ruled by the owner 2026-10-29 for the record's own input): shipped as designed, exactly the brief's reach; two rounds, verify1's one LOW text item (D1, a comment's "two SR pairs" for a pair whose raw side is Foundation 2346401) closed by closer 1, verify2 PASS with zero defects; the calibration moves ruled in the owner gate (ship as ruled) and the fixer's net-fat alternative corrected there as a misread (API.md text only).** The O4 uptake of a potato fried from raw (M52's `_friedClassOf`, and the sweet-potato / eggplant stand-ins that read it) was DERIVED from analytical SR 170698 "Fast foods, potato, french fried in vegetable oil" (fat 14.7 : carbohydrate 41.4 → 6.0 % of the raw weight); it now READS FNDDS 2709458 "Potato, french fries, from fresh, fried" — its inputFoods (the raw JSON L51 #2 saved, `.claude/diag/2026-10-29/live51_raw/2709458.json`; the cache holds the detail without inputs): 50 g baked flesh-and-skin (11674) + 50 g baked flesh (11363) + 15 g "Vegetable oil, NFS" + 0.4 g salt per 100 g of fries; the 100 g of baked potato brought to raw by the carbohydrate tracer on two cached pairs — 11674 is not cached, so its half reads the russet pair as a stand-in by cultivar, SR 170030 (a hit, 21.4; L52's raw detail NDB 11356, not 11674 — the identity checked by ndbNumber) over SR 170027 (18.1) = 59.12 g, the flesh half 11363 itself, SR 170033 (21.6) over Foundation 2346401 (17.77125, the record the corpus fries lines land on) = 60.77 g; r = 119.89 g raw, 15 / 119.89 = 12.51 % (× 2.085); the single-pair 118.23 g / 12.69 % not built. Code (server only): `_friesSr` removed; `const _Fndds _friesFried` (2709458, o '15', r '119.89') in the `_yucaFries` form; the three O4 sites `_readFig('12.51', _friesFried)` (the stand-ins keep `standIn: true`; the chips branch untouched); `_uptakeClause`'s tracer clause for the fries; `@visibleForTesting uptakeFigureForTest` (the v95 D1 lesson); matcherVersion 91 → 92. M83's B4 split and the cap untouched. **Reach on SNAPSHOT 30 vs the v96 set: 10 rows in 8 recipes, none beyond** (cols 7 / 12 / 17; all `auto` / `discarded`): classic-french-fries|1 53.53 → 111.60 g (+522.63 kcal) and |2 bacon fat 1.59 → 3.31 (+15.43; one 114.91 g uptake split by mass), easier-french-fries|1 65.52 → 136.62 (+639.90) and |2 2.52 → 5.25 (+24.49), fish-and-chips|1 170.78 → 242.53 (+645.75; the cod's 104.64 g unchanged, the chips' 66.13 → 137.89), steak-fries|1 and steak-frites|9 68.04 → 141.86 (+664.38 each), patatas-bravas|12 49.60 → 103.42 (+484.38), thick-cut-sweet-potato-fries|4 65.32 → 136.19 (+637.83), crispy-thai-eggplant-salad|10 40.82 → 85.12 (+398.70; its Fried Shallots oil 56.00 g unmoved); ROW column 3,525,644.75 → 3,530,342.62 = +4,697.87; recipe energy +4,697.82 (per serving classic 309.90 → 444.41, easier 355.98 → 522.08, fish-and-chips 856.27 → 1,017.71, steak-fries 382.59 → 548.68, steak-frites 1,079.57 → 1,245.66, patatas-bravas 423.36 → 544.45, sweet-potato fries 435.03 → 594.49, the eggplant salad 491.27 → 690.62); 0 status / section / person rows; sections, calls, notes, buckets identical to v96; the deploy digest 762,568.45 → 763,842.58 = +1,274.13 (= the 8 per-serving moves exactly). Attribution: the three sites put back alone = v96 byte for byte; the figure alone moves the same rows and recipes byte for byte; the flag alone the bases; 0 unattributed. **Calibration (reported, never fitted): all five reached recipes AWAY** — a6 R06 easier-french-fries +16.71 → +71.16 % (hand 305.02), a6 R07 classic-french-fries −5.32 → +35.77 % (327.32), a5 R05 / a2 R02 crispy-thai-eggplant-salad +7.26 → +50.79 % / +12.47 → +58.11 %, a3 R13 fish-and-chips +4.46 → +24.15 %; audit 6 median 3.23 % unchanged (mean 7.11 → 10.51), audits 2–5 6.87 → 6.95 % (mean 9.71 → 10.80). **The owner gate's ruling:** the gap is the choice of record the owner ruled on in Q9, not the arithmetic — audit 6's calibrator sized the fries' oil on SR 169836's restaurant-fry fat : carbohydrate 0.376, judged 2709458 "a soft-fry composition" and trimmed R06's potatoes 15 % with no source (the audit's own §6 item 7: "Neither is a measurement"); at 2709458's 0.708 the calibrator's own R07 hand is 447 a serving, which v97's 444.41 meets within 0.6 %, and its R06 hand 417.8 still carries the unsourced trim (roughly 492 scaled to the whole potatoes); shipped as ruled, disclosed in API.md; a re-ruling of Q9 is the owner's. The fixer's recorded alternative (the record's 13.1 g fat read as a NET of its 15.1 g inputs, "≈ 10.8 %") is a misread, corrected in API.md: the record's profile is its inputs over their 115.4 g sum — (15 + 50 × 0.13 / 100 + 50 × 0.10 / 100) / 1.154 = 13.10, the record's 13.1 exactly, water / carbohydrate / protein reproducing within the russet stand-in's spread; nothing is netted, and the oil per raw gram does not depend on that base. Cost (RULE C): no new reader; every cap shape keeps its exact counts. GATE-P not needed (no person-path hunk; 0 ingredient_decisions on the snapshot). Re-pin census (step 1): 35 = 14 version literals + 3 hashes (the base engine with 92 alone gives them) + 19 rows / totals in v53 / v54 / v58 / v60 / v63 / v66 / v69 / v71 / v82 / v85 — every re-pin an equality with a RE-PIN (M95 batch, v97) comment, no bound widened, nothing deleted; no fixture recorded. Pins (nutrition_v97_test.dart, 9 tests, every corpus line real): matcherVersion 92; the engine's own figure through the accessor on the four real rows' records (15 / 119.89 exactly; the stand-ins flagged; the plantain and yuca converses); the tracer pairs from the fixtures → 119.89 = the engine's r; the ten rows on the fixtures = the replay (basis verbatim); the uptake by hand (the B4 split, fish-and-chips' two parts); the converses crunchy-kettle-potato-chips|0 (10.9 %) and the Fried Shallots oil; the eight totals (the fixtures' standing offsets stated); the GET basis; a second compute writes nothing. Suite +2996 ~4 (= +2987 + 9); analyzer clean; format 0 on 28 files; no shared file, contract golden or app file moved. Owner gate (gate97/): the v97 file alone +9; four mutants (snapshot copy, anchor count 1, cp + cmp restore, lib md5 unchanged) ALL KILLED by value — the potato site's figure back to '6.0', r '120.44' (the flesh+skin half read on 170033's 21.6), the eggplant's `standIn` dropped, matcherVersion 91; the replay on snapshot 30 cmp-IDENTICAL to verify2's final-tree set (= closer 1's, verify1's and the fixer's gate2) in all five TSVs and the buckets, both orders; the v97 set archived as `.claude/diag/2026-10-09/v97_*` (the deploy's reference). Fleet: 4 agents — fixer, verify1 FAIL on D1 alone (LOW, text), closer 1 (comments only; its suite run 1 an environmental search_isolate_wiring_test tearDown "Directory not empty", the file alone and run 2 clean), verify2 PASS 0 defects. RECORDED: the STATED v63 D1 yield case keeps 56.00 g though the 85.12 g uptake now exceeds the ¼ cup the yield keeps (the yield's part rules); fish-and-chips|1 lands on 2710187 in the v97 suite but 172336 in v58 / v71 (the fixtures' standing record split); `_friesFried.b` an equivalent mutant site (only the cauliflower batter arm reads b). Deploy note: matcherVersion 92 stales every stamp — the chain's single deploy (v90–v97) FOLLOWED 2026-10-30 22:42 (the deploy entry above), with the stale sweep (0 requests); 8 recipes' stored totals moved (no users).
- **2026-10-30 — Matcher v96 (batch M94, prep51 §1 Q3 Part B option (d) / §2 M94, ruled by the owner 2026-10-29): shipped as designed with the reach RULED WIDER than the design's figure; four rounds, D1 (the reach, a STOP) and D5 (two wording deviations) carried to the orchestrator's ruling and ruled ACCEPT in the owner gate (fix96/ruling4.md, no fifth round — the M86 / M87 precedent: a pure ruling), zero new defects after round 4.** The browning fat the steps then skim off a braise or pour off a skillet (no kept part printed) was counted whole; it now keeps the fat USDA's sautéed-breast recipe holds per gram of the raw browned food — FNDDS 2705972 "Chicken breast, sauteed, skin not eaten" (a cached detail; its inputFoods only in the raw JSON L51 #1 saved, `.claude/diag/2026-10-29/live51_raw/2705972.json`): 98 g baked breast (24122131) + 2 g "Vegetable oil, NFS", the 98 g brought to raw by protein on prep47's own pair (FNDDS 2705956 P 30.22, a cached search HIT only — no detail; SR 171077 P 22.5, the cached detail) = 131.62 g, so `_browningFatShare` = 2 / 131.62 = 0.015195 (1.52 %; the design's ≈ 1.43 % was the protein-balance estimate before the inputFoods were read — the read figure replaces it; the record lists an oil input so fallback (c) is not built). The arm: `_browningFatLines` (once per index, `memo:browningFat`) admits a fat line (`_panFatHeads`) whose EVERY own mention lies before the recipe's FIRST non-parenthetical `_skimsFat` sentence that is no `_pourOffAllButFat`, each mention in a heat sentence (`_panOil` or a "repeat with the remaining …" `_repeatWith`); `_browningFatPlan` (beside `_keptSolidsPlan`, merged FIRST into `_m52Plan`'s returns so the C4 arm's own write wins) weighs each admitted row at min(whole, share × the heaviest counted meat row's raw grams ÷ the line's own lipid) PER LINE (closer 1, verify1 D3 — no shared budget), leaves a line the rule keeps whole unplanned (D4), basis "skimmed / poured off — only the fat the browned food keeps counted" + the flag naming 2705972's 2 g per 131.62 g; `derivedFor`'s Confirm arm reads the plan (closer 1, verify1 D2 → GATE-P run: sw5–sw8 base / tip 0 divergent 0 refused, sw8 over the 21 moved recipes 3,858 / 5,433 combos 0 / 0); `_unplannedOf` / `_m52Key` / `_gramBasis` gated (closer 2). matcherVersion 90 → 91. **Reach on SNAPSHOT 30 vs the v95 set: 22 rows in 21 recipes (not the design's 15):** the 15 ALL admitted (ROW −1,439.47) and 7 beyond — sunday-gravy|20 112.00 → 10.13 g (−916.83; the meatballs' separate skillet — the wrong food, far nearer the truth than the whole ½ cup), albondigas-en-chipotle|2 26.82 → 5.17 (−191.42; the sauce's saucepan oil, skimmed with the sauce), broiled-chicken-with-gravy|12 butter 28.36 → 20.68 (−55.07; the gravy's roux — wrong mechanism, RECORDED), hungarian-beef-stew|6 28.00 → 24.12 (−34.92; an onion sweat in the skimmed pot), slow-cooker-beer-braised-short-ribs|3 butter 28.36 → 27.93 (−3.09), and two TRUE joins the hand pass missed, chicken-teriyaki-2|6 9.07 → 8.44 (−5.66) and best-beef-stew|4 28.00 → 27.57 (−3.87) — ROW −1,210.86; ROW column 3,528,295.08 → 3,525,644.75 = −2,650.33; recipe energy 3,379,204.17 → 3,376,553.95 = −2,650.22 (the cents per-serving rounding); sections, calls (0 bytes), notes, buckets identical to v95; 0 status / hold / section / person rows; the deploy digest 763,025.24 → 762,568.45 = −456.79 (= the 21 per-serving moves). **THE RULING (D1):** the trigger built IS the design's; the "15" was a reach figure measured on pD's hand-cleared file, never by running the trigger over the corpus — the figure was wrong, not the rule; refusing the two true joins would ship two known misses; three of the five are fats in the liquid the steps skim (direction right, the film a stand-in); two are wrong-mechanism and small (RECORDED: a shallow-fry absorption for uncoated fried pieces and a roux guard are later candidates); no measured narrowing keeps the 15 (pD's prose browned food 9 of 15; a literal `_panFatAt` exclusion refuses maple|11 — 20 rows; pD's own K2 class 26 rows and a section; a vessel rule refuses old-fashioned-slow-cooker-chicken-noodle-soup|2). D5 ACCEPT: the C4 exclusion as merge order (a literal exclusion refuses maple|11, of the 15; saltimbocca|5 keeps the C4 arm's 23.14 g — pinned, mutant-killed) and the arm as its own functions merged into `_m52Plan`'s returns (the v71 form). The ruling's edits are text only (the engine's doc, the "D1 CARRIED" tags → "D1 RULED", API.md's status phrases); the owner gate ran every check on the final tree. Calibration (reported, never fitted): a6 R11 bulalo +8.47 → +3.81 %, a6 R19 maple +13.01 → +9.56 % (the disclosed per-raw-gram overstatement on a 1,247.38 g tenderloin: it keeps 68 % of its 2 Tbsp), audit 3 R08 +11.95 → +11.48 and R12 +4.60 → +4.52 — all toward; medians unchanged (audit 6 3.23 %, audits 2–5 6.87 %); no AWAY. Cost (RULE C): the reader once per index; two NEW cap shapes (QUIET / TRUE, 399 oil lines under 120 × 10,000-char steps) count-pinned EXACTLY on compute / GET / recompute; clocks QUIET within noise, TRUE +9–10 % on compute (closer 1's probe; the reader's own work, stated in API.md). Re-pin census (step 1): 13 version literals, 3 hashes, cost maps (`memo:browningFat` + 1 in v84 / v86 / v87 / v89 / v94; v82's DECIDED / STRAIN TRUE reads), the 15's rows and totals in v56 / v68 / v71 / v72 / v86, v72 R-E3's balance, v71 pF R2's bulalo variant, v81 F1's sweep 17 → 18, and the 7 beyond's in v69 / v71 / v72 / v54 / the sweep audit (tagged D1 RULED) — every re-pin an equality, no numeric bound on any ± line, nothing deleted (verify3 D7: a removed RE-PIN comment restored); the fixture gains 'tarragon leaves or parsley leaves' (= the snapshot's cached answer). Pins (nutrition_v96_test.dart, 20 tests): the share through `browningFatShareForTest` (the v95 lesson), the tracer pair from the fixtures' hits, the text reader on the real steps (22 named, the K-1 negatives skillet-roasted|2 84.00 and under-a-brick|2 32.53 and steak-au-poivre|0 56.72 refused), the 15 and the 7 on the fixtures = the replay, per line, STATED synthesized cases (a real recipe less one real sentence, named: K1 / K2 triggers, "pour off all but N" and bulalo's "pour off and reserve oil" no trigger, a parenthetical skim, a fat line no sentence names, a mention IN the trigger sentence — closer 3), the person paths (Confirm, typed grams, skip; the M52 key), a third compute and a recompute write nothing, the cap shapes. Suite +2987 ~4 (= +2967 + 20); analyzer clean (tool/replay included); format 0 on the 28 changed Dart files; no salt_shared / app file or contract golden moved. Owner gate (gate96/): the v96 file alone +20; five mutants (snapshot copy, anchor count 1, cp + cmp restore, lib md5 unchanged) ALL KILLED by value — the trigger dropped (hearty|0 Set:[]), "none at or after" dropped (steak-au-poivre|0 named), the heat test dropped (brick|2 named), the share read as `_panFatShare` (0.0371…), matcherVersion 90; the replay on snapshot 30 cmp-IDENTICAL to verify4's final-tree replay (fix96/v4/gate1) in all five TSVs and the buckets, both orders; the v96 set archived as `.claude/diag/2026-10-09/v96_*` (the M95 reference). Fleet: 8 agents, 4 rounds — verify1 D1–D7 (D1 the STOP at 42 rows in the fixer's first form: a shared budget and capped rows planned — D3 / D4 fixed → 22), closer 1 (D2–D4, D6, D7), verify2 (D1 / D5 carried; new skip-path / M52-key / sweep-coverage items), closer 2, verify3 (D6 a boundary pin gap, D7 a deleted RE-PIN comment), closer 3, verify4 FAIL on D1 / D5 alone, 0 new. RECORDED: the two wrong-mechanism rows; the ribs' film counted on sunday-gravy |0 AND |20 (per line, the design's rule); the four C4-copied plan guards unpinned (states no corpus line reaches). Deploy note: matcherVersion 91 stales every stamp — the stale sweep after the chain's single deploy (0 requests) FOLLOWED 2026-10-30 22:42, 21 recipes' stored totals moved (no users).
- **2026-10-30 — Matcher v95 (batch M93, prep51 §1 Q3 Part A option (b) / §2 M93, ruled by the owner 2026-10-29): shipped as designed; two rounds, one pin-strength item and one text item closed, PASS with 0 defects.** The C4 pan-fat share: the sauté fat a flour-dusted, pan-fried piece keeps (M78's `_panFatLines`, the oil the steps pour off or wipe out) read the BAKED coated breast's own oil per raw (FNDDS 2705980: 2 / 125.77 = 1.59 %); the pieces are pan-FRIED, so `_panFatShare` now reads the FRIED coated breast's oil per gram of breading (FNDDS 2705975: 7 g per 15 g) at the stand-in's breading per gram of raw (2705980: 10 g per 125.77 g) = 7 / 15 × 10 / 125.77 = 3.7105 %; `_panFatFlag` names both records with every figure interpolated from the two tuples; the split by the lines' own fat, the cap at the whole line and every reader unchanged; closer 1's `panFatShareForTest` accessor. Both records' inputFoods re-read from the archived raw JSONs (my pre-check, the fixer, both verifiers — each equal to the tree); r stated from prep47's read figures, never re-derived. Zero requests. Reach on snapshot 30 vs v94: exactly the brief's 6 rows (grams + basis; all auto / discarded, none capped — parmesan-crusted|6 the nearest at 0.870 of its whole; every fat record publishes 208, so M86 is not involved): chicken-saltimbocca|5 9.92 → 23.14 g, chicken-francese|13 5.44 → 12.70 and |12 butter 5.51 → 12.87, fish-meunière|3 5.44 → 12.70 and |4 butter 5.51 → 12.87, parmesan-crusted-chicken-cutlets|6 6.76 → 15.78; ROW +436.38 (= the brief exactly); recipe energy +436.36 over the 4 recipes (saltimbocca 417.49 → 447.24 /serving, francese 357.45 → 386.97, meunière 258.01 → 287.54, parmesan-crusted 333.21 → 353.50; the 2 cents per-serving rounding); sections, calls (0 bytes), notes and buckets identical; 0 status / hold / person rows; digest 762,916.15 → 763,025.24 (the owner gate's dumps cmp-identical to the verifier's final-tree replay). Attribution: the engine reverted alone reproduces v94 byte for byte; the share alone moves the same rows' grams and the same four recipes; the flag alone the basis only; 0 unattributed. Stated deviations: recipe energy +436.36 not +436.38 (rounding); a5 R17's base +4.23 % not the design's +1.8 % (M86 moved the Foundation breast first; the batch's own +29.75 a serving = the design's); the fixtures' totals carry the standing 2646170 hit-vs-detail offset (−0.32 / −0.31 / −0.21 a serving; meunière 0), every pan row equal to the replay. Calibration reported, never fitted (audit 5 drew all four): R12 francese −19.49 → −12.84 %, R18 meunière −12.48 → −2.47 % (both the design's), R17 saltimbocca +4.23 → +11.66 % and R21 parmesan-crusted +12.67 → +19.53 % AWAY, disclosed; audit 5 median 5.20 % unchanged (mean 8.30 → 8.20); audits 2–5 median 6.87 % and audit 6 median 3.23 % unchanged. RULE C: no new reader — a constant and a string; every `memo:panFatLines` shape keeps its exact counts (v26's loud shape's per-line grams 0.03 → 0.06 re-pinned); v27 O9 / S8 base == tip by a measured probe (the closer's and verify2's). GATE-P not needed. Census first: 24 failures (12 version literals, 3 hashes = the bump alone, the four recipes' per serving in v61 / v68, v78's six rows / flag / totals / split / GET / EVOO / clamp-name / Confirm cases, v26's loud grams) re-pinned as equalities; no bound moved, nothing deleted. verify1 FAILED on D1 (LOW–MED: the share pinned on literals, never the engine's figure — a share hard-coded at the rounded 3.71 / 100 survived the whole suite) and D2 (LOW text: the Cost sentence did not name v27 O9 / S8); closer 1 added the accessor with an EXACT pin (the hard-coded mutant then dies by value) and named O9 / S8 with its own measured base == tip probe; verify2 PASS 0 defects. Suite +2967 ~4 (= +2958 + nutrition_v95_test's 9), analyzer clean, format 0 on 21 files; no shared file, golden or fixture moved. Four owner mutants killed by value pins (the old share 0.015902; the fried factor dropped 0.079510; the flag's second record id dropped; the version); the fixer's 9, the closer's 2 and the verifier's 7; the cap mutant equivalent on every real row, killed by the STATED capped line. RECORDED: the cap mutant's equivalence; `_thighFried` / `_wingFried` carry the same 7 / 15 (a share reading either would be value-equivalent); the design's "before" figures were priced on v82 / M85 rows. The v95 gate set (.claude/diag/2026-10-09/v95_*) is the M94 reference; deploy once at the end of the chain.
- **2026-10-30 — Matcher v94 (batch M92, prep51 §1 Q8 option (b″) / §2 M92, ruled by the owner 2026-10-29): shipped as designed; two rounds, two LOW text items closed, PASS with 0 defects.** The braised turkey's cooking loss: no braised turkey record is cached, so the ROASTED same-cut SR pairs stand in by cooking method — `braisedKept` gains 171093 (breast, raw → SR 171492 roasted) and 171533 (thigh, raw → SR 171137 roasted), shares by the protein tracer (cooked × P raw ÷ (P cooked × raw) on 208 / 204 / 606 / 645 / 646), the raw side from the cached DETAIL and the cooked side from the cached search HIT (neither twin has a cached detail — my pre-check on a snapshot copy, re-derived by the fixer and the verifier): energy 0.918176 / 0.925419, all ten shares the design's; the thigh's saturated share 1.010031 is above 1 (the tracer's figure, kept — the saturated column gains 1.0 % of the row's: crowd +0.54 g, confit +0.36 g; stated in API.md and the engine doc); trans gross. For these two keys ONLY (NEW `_lineOrderGated`), behind M72's recipe-wide gate, a NEW line-order gate in `braisedKeptOf` (a named `position`): the row's line must be named (`_lineMentionsOf`) strictly BEFORE the recipe's first defatting sentence — NEW `_firstDefatOf` keeps the (step, sentence) where `memo:defatsLiquid`'s one scan already stopped (the same memo key; `_defatsLiquid` = `_firstDefatOf != null`); no new scan, no new regex; the one `recomputeTotals` arm passes `row.position`; the flag path passes none and names no such key. A line first named in that sentence, after it, or never is gross — a served breast is never deducted. M72's keys and M84's D3b pairs carry no gate (their pins unchanged). Rows stay GROSS (no basis flag); the totals deduct. Zero requests. Reach on snapshot 30 vs v93: 0 rows, exactly the brief's 3 recipes' totals — braised-turkey |2 −233.43 + |3 −163.40 (575.75 → 536.07 /serving), turkey-and-gravy-for-a-crowd |12 −270.69 (568.27 → 553.24; its |16 breasts, first named in S6 after S4's fat separator and roasted on a rack with the juices poured into the gravy, stay gross — the recipe-wide gate alone would take 427.96 more), turkey-thigh-confit |5 −178.65 (510.86 → 481.09); the seven other rows on the two records print no defatting sentence (gross); ROW column unchanged; recipe energy −845.96 (the three stored batch deductions sum to −846.16 = the brief's −846.17; per-serving rounding); sections, calls (0 bytes), notes, buckets identical; 0 person rows; digest 763,000.63 → 762,916.15 (the owner gate's dumps cmp-identical to the verifier's final-tree replay). Attribution: the rule reverted alone reproduces v93 byte for byte; 171093 dropped → braised-turkey 559.41; 171533 dropped → 552.41 and the crowd / confit back; the gate dropped → the crowd alone to 529.46; 0 unattributed. Stated deviations: recipe energy −845.96 not −846.17 (rounding); a4 R20's base −4.28 % not −4.6 % (M82 moved the crowd). Calibration reported, never fitted: a6 R12 braised-turkey +10.99 → +3.34 % (the design's ≈ +3.3); a4 R20 the crowd −4.28 → −6.81 % AWAY, disclosed (its hand counts the legs' rendered fat the steps reserve for the gravy, which no ingredient line restores); a6 median 3.23 % unchanged; audits 2–5 6.77 → 6.87 %. RULE C: M72's existing cap shape counts equal base vs tip; two NEW TRUE / QUIET shapes (400 thigh rows under 120 × 10,000-char steps) count-pinned exactly (compute + 1 `memo:defatsLiquid`; the recompute + 1 `memo:defatsLiquid`, + 1 `memo:naming` and the index's word list built once — recompute +2–10 %, noise on ~300 ms, stated). GATE-P not needed. Census first: 19 failures (10 version literals, seasoning_ci's version + three hashes = the bump alone, braised-turkey's / the crowd's totals in v59 / v71 / v73, and the map's key set in v69 / v72 / v74 — the rule's own keys, the M74 / M84 precedent) re-pinned as equalities; no bound moved, nothing deleted. verify1 FAILED on two LOW text items (API.md's "named in S2 / S4" → S4; the test header's census 4 → 5 rows in 3 recipes), closer 1 corrected both and ADDED a census pin (the five rows' first naming steps, killed by value); verify2 PASS 0 defects. Suite +2958 ~4 (= +2941 + nutrition_v94_test's 17), analyzer clean, format 0 on 22 files; no shared file, golden or fixture moved. Five owner mutants killed by value pins (either key dropped → 559.41 / 552.41; the gate dropped → crowd|16 non-null; at-or-before → the IN case kept; the version); the fixer's 12, the closer's 2 and the verifier's 7. RECORDED: the thigh's saturated share > 1; 168743 listed among "M72's keys" (it joined in M74); the M72 shape's base == tip counts are a measured probe, not an in-test pin. The v94 gate set (.claude/diag/2026-10-09/v94_*) is the M93 reference; deploy once at the end of the chain.
- **2026-10-30 — Matcher v93 (batch M91, prep51 §1 Q7 (i) option (a) / §2 M91, ruled by the owner 2026-10-29): shipped as designed; one round, PASS with 0 defects.** Doubanjiang on the miso record: FDC holds no doubanjiang — the corpus's two spellings of "Asian broad(-)bean chili paste" read their own cached answers (25 records each, chili stews and FNDDS 2710309 "Bean paste, sweetened", no miso) and landed SR 172110 "Chili with beans, microwavable bowls" at 0.09, below the gate (0 kcal). Both keys now take the shipped doenjang form — `_rankAs` → ('white miso', 'miso'): the CACHED 'white miso' answer (SR 172442 "Miso" at FDC index 1, its detail cached — 198 kcal at 208, portions tbsp 17 g / cup 275 g; FNDDS 2707439 at index 0 has no cached detail) ranked under 'miso', where 172442 ranks first at 1.000000 for both keys (a rank-as read, never a query rewrite: the v87 lesson) — and `approximationRecords` → 172442, so the basis reads "· approximation (counted as Miso)" through the shipped `isApproximation`. A stand-in by class (a fermented bean paste; mapo tofu's prep notes "also known as doubanjiang or toban djan"); ATK's printed swap (2 teaspoons chili-garlic paste or sriracha, option (b)) is a different amount, not built; [re-point → `item`]. Q7 (ii), the drained white tuna, had already shipped in v84 (M82, C6b). Zero requests (the orchestrator's pre-check, the fixer's and the verifier's, each on a snapshot copy). Reach on snapshot 30 vs v92: exactly the brief's two rows (a third line, in braised-eggplant's variation, is not computed) — sichuan-stir-fried-pork-in-garlic-sauce|15 "2 tablespoons Asian broad-bean chili paste" 30.50 g → 34.00 g `portion` 67.32 kcal; mapo-tofu-sichuan-braised-tofu-with-beef|6 "⅓ cup Asian broad bean chili paste" 81.33 g → 91.67 g 181.50 kcal; ROW +248.82; recipe energy +248.80 (sichuan 400.29 → 417.12 /serving, mapo 528.74 → 574.11; mapo turns complete 15 of 15, sichuan stays partial 18 of 19 — its baking soda has no grams); buckets check 120 → 118, counted 13,428 → 13,430, complete 1,054 → 1,055, partial 144 → 143; sections, calls (0 bytes), notes identical; 0 person rows; digest 762,938.43 → 763,000.63 (the owner gate's dumps cmp-identical to the verifier's final-tree replay). Attribution: the four keys reverted alone reproduce v92 byte for byte; the space spelling's keys alone move exactly mapo|6, the hyphen's exactly sichuan|15. The nine real miso lines (0.575, unflagged) and bulgogi's doenjang (1.0, flagged) unchanged; no 172110 row left. Stated deviations: ROW +248.82 not +248.83 (the design priced mapo at the rounded 91.67 g; the row is 275 ÷ 3 g × 1.98); per-serving 417.12 / 574.11 not 422.23 / 574.97 (the design on v82's bases); energy at 208 (172442 is SR Legacy — M86's order not involved). Calibration reported, never fitted: neither recipe is in an audit 2–6 set; audit 6's blind line sample L010 (sichuan|15, food WRONG) now reads the flagged stand-in. RULE C: no new reader — four entries in two shipped const maps on the shipped rank-as path; no rank-as cap shape exists; every existing shape passes with its counts. GATE-P not needed. Census first: 12 failures, all the bump's (9 version literals, seasoning_ci's version + hash, v47_resolver F2 and v83 F5c hashes — the three hashes pass at their old literals with 87 put back alone), re-pinned as equalities, plus the sweep audit's fixture census 551/420 → 552/421 (the recording of FNDDS 2707359's detail, which differs from its hits in some digits); no bound moved, nothing deleted. Fixtures recorded from a snapshot copy (no network): three of mapo's other answers, the two spellings' own answers (read only by the key-dropped mutants) and 2707359's detail, each equal to the snapshot's cache entry, 0 existing entries changed. Suite +2941 ~4 (= +2934 + nutrition_v93_test's 7, every corpus line real), analyzer clean, format 0 on 15 files; no shared file or golden moved. Five owner mutants killed by value pins (each rank-as key dropped → its row back on 172110 at 0.09 and the recipe at v92's totals; both approximation keys dropped → the bases unflagged; the rank words 'white miso' → 172442 at 0.575; the version); the fixer's 7 and the verifier's 8 (incl. a key reading its own answer → 2710309 at 0.0, the flag on 2707439). RECORDED (not defects): the fixer left 11 replay DB copies in its scratch dirs (the verifier removed them). The v93 gate set (.claude/diag/2026-10-09/v93_*) is the M92 reference; deploy once at the end of the chain.
- **2026-10-30 — Matcher v92 (batch M89, prep51 §1 Q5 option (c) / §2 M89, ruled by the owner 2026-10-29): shipped as designed; two rounds, one LOW item closed, PASS with 0 defects.** A counted step sentence "repeat with (the) remaining <N> <piece>" repeats its step's prints: a NEW step reader `_repeatsOf` (engine.dart; N a digit run or the shipped one–four) counts N when the noun is a piece — a unit of the shipped vocabulary refuses (NEW `isMeasureUnit` in grams.dart, singular or plural, the two-word "fluid ounces" read together: verify1's D1, closed by closer 1), as does a sentence whose other words still multiply; read once per index inside `memo:stepAmounts`. In `_stepAmountsAt` guard (ii) no longer refuses a counted repeat, and the first repeat at or after a print in its step multiplies it × (1 + N) — a repeat printing its own amount counts that print and LEAVES the step's earlier prints (the sheet's ¼ cup base, option (c): the top-up is the take), named in the basis; `_weighPrints` weighs only kept prints; a served print keeps its serves. Reach on snapshot 30 vs v91: exactly the brief's one row — ultimate-grilled-pizza|12 extra-virgin olive oil on 748608 from 0.00 g `unmeasured` to 80.47 g `portion`, 711.35 kcal (basis "from steps 8, 9: 1 tablespoon × 3 + 1 tablespoon × 3 (the ¼ cup base left; …)"); ROW +711.35; recipe energy +711.36 (800.64 → 978.48 /serving); sections, calls, notes and buckets identical; digest 762,760.59 → 762,938.43 (the owner gate's dumps cmp-identical to the verifier's final-tree replay). Corpus census (fixer, verifier, pin): 21 recipes print a unit noun there (the design's K-6 exactly), 26 piece-noun step sentences in 24 recipes, 22 counted repeats in 20 recipes, and exactly one amount-less line reads one (v71's census 5 → 6). Stated deviations: ROW +711.35 not +711.30 (the record's 884, not a rounded row's kcal/g); basis "steps 8, 9" not "7, 8" (the list numbering — 0398 prints two steps "6"); "(the ¼ cup base left; …)" not "(the sheet's …)"; 978.48 /serving not 988.94 (the design on v82's base); the brief's unit-refusal mutant equivalent on short-ribs S1 (its "the remaining meat" refuses anyway), killed on philly-cheesesteaks S4. Calibration reported, never fitted: audit 6 R17 −18.96 → −0.96 %, median 4.35 → 3.23 %; audits 2–5 unchanged. RULE C: the reader's QUIET cap shape keeps base's exact counts and the TRUE shape adds `repeats` 9,705, both count-pinned exactly; the TRUE clock is +16–24 % (the reader's own work, no base equivalent — stated in API.md), far under the backstop. GATE-P not needed. Census first: 16 failures (9 version literals, 3 hashes = the bump alone, v71 ×4 and v85 ×1 on pizza|12) re-pinned as equalities; no bound moved, nothing deleted. Suite +2934 ~4 (= +2916 + nutrition_v92_test's 18), analyzer clean, format 0 on 17 files; no shared file or golden moved. Four owner mutants killed by value pins (× 1 → 26.82 g, the base kept → the reading lists ¼ cup, the unit refusal dropped → philly 1, the version); the fixer's 21 and the verifier's 9. RECORDED: 'tbs' / 'fl oz' spellings outside the two unit tables are not refused (0 corpus reach; the [re-point → measurement] round). The v92 gate set (.claude/diag/2026-10-09/v92_*) is the M91 reference; deploy once at the end of the chain.
- **2026-10-30 — Matcher v91 (batch M87, prep51 §1 Q1 option (b′) / §2 M87, ruled by the owner 2026-10-29): shipped as designed with one census defect fixed in the arm and one stop ruled ACCEPT in the owner gate, no code change.** A cooked-food line names the recipe's OWN section when the title's last two words are the last two of an item of three or more words (`_yieldTailOf`'s per-line `pair`, whole words, a title that is the two words names it; a one-word shared tail refused; the share / yield guard and every reader unchanged). Reach on snapshot 30 vs v90: exactly the brief's one row — fried-rice|9 "5 cups cold cooked white rice" from FNDDS 2708408 (790.00 g, 1,019.10 kcal) to its own Basic White Rice at share 1.0, 402.20 g, 1,486.68 kcal (the section's rice at 958); ROW +467.58 = the brief; recipe energy +467.60 (580.26 → 697.16 /serving; 2 cents of per-serving rounding); the section gains fried-rice as a parent; 3 bucket lines; digest 762,643.69 → 762,760.59 (the gate dumps' sum, the v90 dumps reproducing their figure). The corpus scan over every main line × own section sharing two trailing words beyond M76's reach (49 pairs) hits that one row and no one-word pair at share 1.0, so the floor is pinned on a stated synthesized case (0621's fish sauce vs its Peanut Sauce at a re-printed yield). THE RULING (fix91/ruling4.md): v81 F15's person pick of the whole fried-rice host from red-beans-and-rice|14 is now held `nested_recipe` at 0 g — the shipped `_childRowOf` one-level rule, because fried-rice now reads a sub-recipe (as red-beans-and-rice itself and M76's tart already are when picked); 0 corpus rows, 0 person rows; ACCEPTED, the stated equality re-pin stands, API.md discloses it; RECORDED: each routing batch grows the nested-when-picked class by its host. The fixer's first spelling read the pair for two-word items and flipped v76's "retitled 'Pizza Dough'" equality case — narrowed to items of three or more words (a two-word item's pair is the whole item: M76's test). Deviation: the design's 697.30 /serving was priced on v82's base (580.41); the v90 base is 580.26. Calibration reported, never fitted: audit 6 R14 −14.08 → +3.23 % (the hand at 957), median 5.32 → 4.35 %; audits 2–5 unchanged. RULE C: no new reader; the six existing yield cap shapes keep base's exact counts and a new TRUE-path shape rtail2 (400 "cold pizza dough" lines against "Classic Pizza Dough") is count-pinned exactly. GATE-P not needed. Census first: 19 failures in 15 files (8 version literals, 3 hashes = the bump alone, 7 fried-rice / section re-pins as equalities, v76's defect, v81's D1); no bound moved, nothing deleted. Suite +2916 ~4 (= +2904 + nutrition_v91_test's 11 + the rtail2 case), analyzer clean, format 0; no shared file or golden moved. Three owner mutants killed by value pins (the floor at one word, the arm dropped, the version); the fixer's 6 and the verifier's 5. The v91 gate set (.claude/diag/2026-10-09/v91_*, the owner gate's dumps = the verifier's and fixer's final-tree replays) is the M89 reference; deploy once at the end of the chain.
- **2026-10-30 — Matcher v90 (batch M86, prep51 §1 Q2 option (b) / §2 M86, ruled by the owner 2026-10-29, ALONE — the one-way door): shipped as designed; two stops ruled ACCEPT in the owner gate, no code change.** The energy def reads 208, then the Atwater SPECIFIC 958, then the General 957 (`nutrients.dart` `fdcNumbers`); every ordered energy reader walks that one list (`kcalPer100g`, the totals' `add`, the braised arm, `ethanolKcalPer100g`, the replay's `kcalOf`), so the rule is one line plus the version bump. Census by data type on snapshot 30: only Foundation records publish 957 / 958, never beside 208, none 958 without 957 (186 both, 24 957-only — those fall back unchanged), so a per-dataType switch would be byte-identical (not built). Reach on the replay: 1,299 food rows on 107 records (every row on a 958 record with kcal, none unmoved, none outside; new = old × 958 ÷ 957), ROW −9,044.14 (down 79 records / 1,053 rows −17,870.15, up 28 / 246 +8,826.01), plus 30 routed parents whose kcal is the child's × share and whose basis quotes it (−228.50); recipe energy −8,877.24 over 758 recipes, 37 sections by batch kcal only, 0 status / hold / gram / fdc / person changes; digest 764,596.77 → 762,643.69 (−1,953.08; the gate dumps' sum, the v89 and v88 dumps reproducing their deployed digests). Ten largest record moves: heavy cream 2346386 −2,322.55, chicken breast 2646170 +1,950.43, pecans −1,852.39, thigh +1,153.27, crushed tomatoes −951.42, flank +732.07, walnuts −729.20, whole canned tomatoes −640.36, NY strip +608.24, tenderloin +598.62. THE RULING (fix90/ruling4.md): the fleet stopped at gate (1) in round 1 and carried two items through four rounds — (D1) the 30 routed parents beyond the brief's "exactly the rows whose record publishes 958", ACCEPTED as the rule's own reach (the M82 ruling4 R1 / M90 ruling4 precedent; the verifier's parents check: 0 mismatches, all 30 back with the list reverted alone); (D2) the re-pins naming 19 records outside the brief's "66", ACCEPTED as a brief error — the 66 counted 4325a3d's foods.json details only; the fixtures hold 68 such details + 99 958-publishing search hits with no detail (2685575 Brussels sprouts among them), every named record a Foundation 958 record. Stated deviations: Foundation 746784 sugar publishes 208, so none of M90's sugar rows moves (the brief said they would) — only 8 rows move in both batches (chili-con-carne|13's masa harina + 7 parents); the ROW / recipe cents vs the design (−9,044.8 / −8,877.6 on the v82 rows) are one M90-re-weighed row (45 cents) + the planner's rounding. Calibration reported, never fitted and CIRCULAR (the audit hands were drawn at 957; calibrator 2's 958 re-hands agree, R23 137.67 = the replay): audit 6 median 3.59 → 5.32 % (bias +3.67 → +2.86; R23 0.00 → −10.64, R21 → −20.06 away; R06, R18 closer), the audits 2–5 set 6.25 → 6.77 % (31 closer / 35 away). No new reader; GATE-P not needed. RE-PIN CENSUS first: 98 server + 3 app failures on the changed tree, exactly 9 with the list reverted (the version literals and three hashes) — 42 server + 2 app test files re-pinned (RE-PIN M86), 12 contract goldens re-captured (values only), no tolerance or bound changed, nothing deleted; v72 gains `_m86Moved` and an `m86` identity term; a second autopin pass's 5 stray re-applications restored by hand (stated). Suite +2904 ~4 (= +2899 + nutrition_v90_test's 5), salt_shared +215, app +655, analyzer clean, format 0 on 48 files. Three owner mutants killed by value pins (the list restored, 957 dropped — the 957-only converse moves to the 4/9/4 fallback —, the version); the fixer's 2 and the verifier's 4. The v90 gate set (.claude/diag/2026-10-09/v90_*) is the M87 reference; deploy once at the end of the chain (matcherVersion 85 stales every stamp; 758 recipes' totals move; no users).
- **2026-10-29 — Matcher v89 (batch M90, prep51 §1 Q6 option (b), ruled under the standing authorization): shipped as designed; the reach beyond the brief's census ruled ACCEPT in the owner gate, no code change.** Six density keys weigh the corpus's printed cup ahead of the record's own volume figure (`_approximateDensities` recordFirst false, v49's tapioca form), each figure oz × 28.3495 ÷ 236.588 and each row flagged with its print: packed brown sugar 7 ounces a cup (86 of 88 prints; was 0.93), cornstarch 4 (4 of 4; was 0.54), sugar / granulated sugar 7 (225 of 237; was 0.85), cornmeal 5 (8 of 9; was 0.66), confectioners' / powdered sugar 4 (34 of 34; was 0.51), bread flour 5½ (21 of 31 exactly; was 0.52). A record's portion in the line's own unit still wins first, so sugar's cup and teaspoon lines stay on Foundation 746784 and the print reaches its 112 tablespoon lines. 423 rows move: the brief's 347 (ROW −2,710.75), 28 routed parents (10 K-5 dough parents −10.85, 18 section-routed hosts −147.91), 20 coat / medium re-solves (−70.68) and 28 rows beyond the brief's census (−87.53); ROW −3,027.72, recipe energy −1,882.47 over 283 recipes, 0 status / hold / gram-source changes, 0 person rows; digest 766,098.68 → 764,596.77 (−1,501.91; the gate dumps' sum, the v88 dumps reproducing the deployed figure). Every row attributed to one key by reverting that key alone (brown 119, cornstarch 128, sugar 159, cornmeal 10, powdered 7, bread flour 3; 0 unattributed); three routed / batter rows hold two keys, split by each key's revert. THE RULING (fix89/ruling4.md): the fleet stopped at gate (1) in round 1 — the brief's census took only density rows on each key's own records — and carried the stop through four rounds while building every pin; I ruled ACCEPT on all three defects as the keys' own consequences (the M82 ruling4 precedent): 21 "plus" spoon parts and one step print at the key's figure, five turbinado rows on SR 170674 sized by 'sugar' as a word (−5.63 kcal, 1.3 % away from the record's own cup and the corpus's 8-ounce turbinado print — RECORDED: a 'turbinado sugar' key for the next design pass), chili-con-carne|13's masa harina sized by its alternative's 'cornstarch' (RECORDED [re-point → field]), the two-key rows, the 18 section hosts and the 14 coat co-parts / oil rows (buffalo-cauliflower-bites|4's frying oil −68.04, which moves audit 4 R14 to −15.80 %, 3.1 points beyond the brief's disclosed −12.7). RULE B's thresholds read the same figures (¼ cup cornstarch 28.35 g, sugar 49.61 g; 0 classification changes). Stated deviations: ROW (a) 1 cent off the planner's model on 67 rows; cornstarch's fourth print is ½ cup (2 ounces); the K-9 figures the brief quoted for fish-and-chips|3 and crispy-fish|7 were v82's; SR 169697's cup is 0.516, not the table's 0.66. Calibration reported, never fitted: audit 6 median 4.44 → 3.59 % (cranberry-chutney +8.48 → +2.19), audit 2 median 2.74 → 2.17, audit 5 5.41 → 5.20, audit 4 11.22 → 11.51 (worse: R14 away, R07 shrimp-tempura away by its co-parts). No new reader; the cap-shape counts md5-identical base vs tip. GATE-P not needed. Suite +2899 ~4 (= +2887 + 12), salt_shared +215, app +655 (13 contract goldens re-captured), analyzer clean, format 0 on 46 files; 39 server + 3 app test files re-pinned (RE-PIN M90), no bound widened. Ten owner mutants killed by value pins (each key's old figure, two recordFirst flips, the version); the verifier's 20. The v89 gate set (.claude/diag/2026-10-09/v89_*) is the deploy's and L51's reference; the prep51 ruled chain M81–M85, M88, M90 is complete — next the deploy with its stale sweep, then L51. DEPLOYED 2026-10-29 (dart_frog build + restart; the stale sweep, job 65: 1,198 recipes + 144 sections in 14 s, 0 failed, 0 requests — the three FDC cache tables at snapshot 29's counts; live digest 764,596.77 = the replay's, every recipe and section row equal to the v89 recs / sections set, live buckets == the replay buckets). L51 DONE the same day on a scratch copy of snapshot 29: FNDDS 2705972 "Chicken breast, sauteed, skin not eaten" and 2709458 "Potato, french fries, from fresh, fried" — detail into the cache + raw JSON each (4 HTTP requests, the L49 recorder, key never printed) → SNAPSHOT 30 (.claude/diag/2026-10-29/snap30.db, md5 b62caeff5ef1483a5521fcda94a03747, key-stripped + VACUUMed, sessions 0; foods 1,139 / searches 1,914 / index 34,217 — the next replay base; raw JSON in live51_raw/); the live caches seeded with the two rows (foods 1,139).
- **2026-10-29 — Matcher v88 (batch M88, prep51 §1 Q4 option (b), ruled under the standing authorization): shipped as designed with three stated deviations and one survivor deleted.** The breaded-chicken coat budget under FNDDS 2706442 is read as the record prints it — the `Flour,` parts are the DREDGE at f_d = min(1, 3.55 × raw ÷ 100 ÷ Σ flour dredge × carbohydrate), every other part the CRUMB layer at f_c = min(1, 11.905 × raw ÷ 100 ÷ Σ w), a `Bread,` part brought to dry crumbs by the shipped carbohydrate tracer (SR 174928's 0.7198), nuts and cheese by mass; B, W and the dips unchanged; no fallback to the one f (a part-less group counts nothing — only the person path reaches it). (1) The brief's "at its cap" is wrong for chicken-kiev|7 and stuffed-chicken-cutlets|13: their shares measure 0.8128 and 0.5961, and no corpus row sits at the min(1, …) cap — the cap is pinned on typed grams on the almonds instead. (2) The brief's "Nuts by carbohydrate" mutant figure (132.55) was option (a)'s; under (b) the tracer gives 132.54 at the unrounded 8.5692. (3) stuffed|13 reads 108.15, not the brief's 108.14 — the spec's rounded 11.905 against the planner's unrounded 81 ÷ 680.4. One equivalent mutant (the share's by > 0 guard: no group with a part sums to 0, a part-less group's share is never read) — the guard DELETED, the final gate re-run byte-identical. Exactly the brief's 10 rows in 4 recipes (the 4 flour rows by f_d, the 6 crumb parts by f_c), ROW −234.72, recipe energy −234.70 (kiev +17.12, lighter −59.58, nut-crusted −201.32, stuffed +9.08; the brief's ≈ −231.8 was the design's composed estimate), all four complete, the dips byte-equal; digest 766,152.39 → 766,098.68 (−53.71; the gate dumps' sum, the v87 dumps reproducing the deployed digest). `_m52Key` unchanged — everything the split reads is already keyed — the 24 count maps identical at the caps. GATE-P on base and tip by the fixer and again by the verifier on their own copies: sw5 31,229 / sw6 36,916 / sw7 1,839 / sw8 56,043 combos, 0 divergent (sw8's 1,542 combos on the four recipes include typed grams on each flour line — the brief's Q7 person path: a typed flour line leaves the parts, so the crumbs then read their own 81 g budget). Calibration reported, never fitted: a6 R05 chicken-kiev +11.67 → +12.38 % (away: the slice), R09 stuffed +5.87 → +6.24, a5 R11 nut-crusted +3.30 → −5.88, a5 R23 lighter +14.03 → +10.23. Three rounds: verify1 and verify2 LOW pin gaps (closers 1–2), verify3 PASS with 0 defects. Two observations recorded for the owner, not defects: a batter under 2706442 would not stay at its one f (no corpus batter reaches that read; API.md states it), and the dredge group is keyed on the `Flour,` description prefix — a person's pick of an SR "Wheat flour, …" record on a flour line would join the crumbs by mass (Q7). The v88 gate set (.claude/diag/2026-10-09/v88_*) is the M90 reference.
- **2026-10-29 — Matcher v87 (batch M85, prep51 §2): shipped with two rulings and two stated deviations.** (1) RULED (D1): the brief's "13 'parmesan cheese' rows NOT on 325036 that do not move" was a census error — all 105 sit on 325036 at v86 (design_v2 itself counts 98 of 111); the 13 are amount-less 0 g rows and change record with the rest (columns 4–6 only, no total moves), because a rank-as key is keyed by item and a 'parmesan cheese' line reading the block record IS the rule, amount or not. The reach is 115 = 111 record moves (98 counted + 13 amount-less) + 4 re-solved coat parts. (2) RULED (D2): the brief's literal mechanism does not build — a new 'parmesan cheese' rank-as key fails nutrition_v21's M2 because 'parmesan cheese' was the Asiago rewrite's target, and re-pointing `approximationRecords` alone moves neither Asiago nor Montasio (both stay on 325036, flag dropped). The v49 Thai-chile precedent: the `'asiago cheese' → 'parmesan cheese'` query rewrite becomes a rank-as entry on the line's own answer, and Montasio's entry ranks under 'cheese parmesan hard' too. Side effect accepted and pinned: an admin's typed search "asiago cheese" now searches those words. (3) The brief's ROW −1,252.27 priced the two coat Parmesan parts at pre-M82 grams (the swap at v86 grams is −1,250.29), and the four re-solved parts add +14.85, not the one-f model's +10.81 — ROW −1,232.82, recipe energy −1,216.45 over 93 recipes, two sections moving by their Parmesan row alone. (4) Per-recipe DBs in the whole-recipe test: in one shared DB, kale's second compute moved its totals by a fraction of a milligram (stated in the test). Sodium −32.8 % and carbohydrate −74.0 % on the 111 rows; digest 766,425.62 → 766,152.39 (−273.23; the gate dumps' sum, the v86 dumps reproducing the deployed digest). Calibration reported, never fitted: a5 R21 +15.0 → +10.4 %, a3 R06 +6.2 → +5.6, R17 +4.4 → +4.1; AWAY: a5 R23 +13.7 → +14.0 (its two other re-solved parts +1.40 /serving, its Parmesan part −0.61), a4 R25 −11.4 → −11.5, a6 R17 −18.0 → −18.6 (until the pending Q5); the audits 2–5 set median 6.25 → 6.25 %, bias +2.30 → +2.25 %. Four rounds and the owner gate: the fixer measured the reach first and STOPPED at gate (1) with both items named; closers 1–3 closed the verifiers' LOW pin gaps; verify4 found nothing new and failed only on the two unruled items — ruled ACCEPT by the orchestrator (fix87/ruling4.md, archived), no code change, the owner gate run on the fleet's final tree. The v87 gate set (.claude/diag/2026-10-09/v87_*) is the M88 reference.
- **2026-10-28 — Matcher v86 (batch M84, prep51 §2): shipped with five stated deviations.** (1) The brief's literal head 'bones' moves 0 rows: `headNounOf` returns the key form 'bone' (as M83's B5 found for "mushrooms"), so the marrow guard reads 'bone'. (2) The guard's basis needed one hunk outside `lineGrams`: `_gramBasis` returns null for every null-grams row, so the brief's basis could be shown nowhere; `gramBasisFor`'s head returns it before the flags that dereference the grams (typed grams still read "entered by hand"). (3) The brief's fact on the lamb pair is wrong: SR 172514 does print trans (605: 0.642 against the raw 0.524, a kept share of 0.8097) — trans stays gross either way, as M72's five columns. (4) The brief's "same lines on a non-marrow record" cap shape is unreachable through the compute (the cached 'marrow bones' answer holds only 169800), so QUIET is the corpus's other 'bone'-head line (tortilla-soup|3) on its own record; "the other 172513 rows" do not exist at v85 (lamb|0 is its only row); 167854 and 172514 have no detail in snapshot 29 (hits only) — the answer holding 167854 recorded, the census unmoved. (5) D3b carries no basis flag: the deduction is invisible on the two rows' basis, unlike 170827's clause — RECORDED for the owner, not ruled. Exactly the brief's reach: 1 row (simple-pot-au-feu|2 680.39 g `weight` → none, 0 kcal either way — held below the gate by the 'alaska native' dock; its latent Confirm 5,347.87 → 0 kcal) and 2 recipe deductions (chinese-style-barbecued-spareribs 991.75 → 832.71 /serving, braised-lamb-shanks 613.48 → 575.08; ROW +0.00, recipe energy −1,184.64 = the brief's total, the per-recipe cents from the rounded per-serving × 6), digest 766,623.06 → 766,425.62 (−197.44; the gate dumps' sum, the v85 dumps reproducing the deployed digest). Four rounds and the owner gate: verify1–3 each one to three LOW pin gaps (closed by closers 1–3 — pins only, no lib change after round 1); verify4 one LOW pin gap — every negative of the head gate had the head 'marrow', so a gate refusing only 'marrow' survived the full suite; non-equivalent on six real lines whose cached answer holds 169800 — closed by the orchestrator in the owner gate (0133|0's bone-in chicken pieces on 169800 weighed 2267.96 g, from its own probe, the mutant killed), no fifth round. The v86 gate set (.claude/diag/2026-10-09/v86_*) is the M85 reference.
- **2026-10-28 — Matcher v85 (batch M83, prep51 §2): shipped with six stated deviations.** (1) B1a counts the served print × `Recipe.serves.min` (the lower printed number), not the stored per-serving basis the brief's "the engine's servings" could also name: the label divisor only divides the batch, so after a servings edit half a teaspoon per label serving is the right figure, and a rebase moves no row without a re-match; the verifier's round-1 MED (a servings edit left gazpacho's stamp fresh) is closed by a `serves` hash term gated on a step printing the phrase (closer 1's step scan: 34 main recipes + 3 subsections hash it; every other recipe hashes as before). (2) B4's classic fries read 1.59 g, not the brief's 1.54: "2 quarts peanut oil" is weighed by density (1,741.29 g), not 8 × 2710187's 224 g cup. (3) B5's literal `words[at − 1]` at `lastIndexOf(head)` moved 0 rows — normalizeItem keeps "mushrooms" plural against the head `mushroom`; the head's written forms (`_formsOf`) find it, then exactly the brief's 2 rows; the M73 stand-in flag stays on the discarded rows (a record's flag does on every discarded row) and the bucket report counts a 0 g `discarded` row as `counted`, so the status the brief said the report would show it does not. (4) RULE C: once a per-serving sentence no longer ends guard (ii)'s walk, the B1a TRUE cap shape walked every multiplying sentence (353 ms against 165 at base); the guard now walks the shorter of the head's naming and the multiplying set (219 / 156 ms), the counts pinned exactly. (5) The brief's B5 cap shape ("400 amount-less mushroom lines") cannot reach the fallback — `_strainedOut` returns for an amount-less line at its first gate — so it is measured as the AMOUNTLESS shape and the TRUE path on lines with amounts. (6) A sentence printing the serving phrase twice is REFUSED (ruled in the owner gate: a second phrase is another multiplier under the brief's "only multiplying word is that phrase"; no corpus sentence prints it twice). Exactly the brief's 7 rows, ROW +253.18 (the brief's +253.06 priced 35.76 g at a v82 row's kcal/g; the engine prices the unrounded 35.7643 g at 884 kcal/100 g), recipe energy +253.22 over 5 recipes, digest 766,591.23 → 766,623.06 (+31.83; the gate dumps' recipe per-serving sum plus the section batch energies, the v84 dumps reproducing the deployed digest). Four rounds and the owner gate: verify1 one MED (the serves unhashed), two LOW pins and a false comment; verify2 three LOW pins (`at < 1`'s boundary, the hash's `.min`, the own word before the LAST head); verify3 four LOW pins (which prints count × serves, the phrase's trailing word boundary, the per-line item words, the own word read as a food); verify4 four LOW pin gaps on B1a mutants that survived the full suite (guard (ii)'s walk past the served sentence, every print served "with", the phrase printed twice, its leading word boundary) and one false test comment (guay-tiew|2's own word IS reached by the fallback and refused) — closed by the orchestrator in the owner gate (four STATED pins from its own probe of the tip, each proven by its mutant), no fifth round. The v85 gate set (.claude/diag/2026-10-09/v85_*) is the M84 reference.
- **2026-10-28 — Matcher v84 (batch M82, prep51 §2): shipped with five stated deviations.** (1) The brief's literal keys over-reached its census by 170 rows: 'oil' record-first turns every FNDDS oil record's rounded spoon portion (2710180 '1 tablespoon' 14 g = 0.947 g/mL) into a density — 145 oil rows, +308.28 — and reads "oil-cured black olives" on the olive's cup; the key is `'virgin olive oil'` alone, record-first standing given only to the precise per-100-mL portion (748608 90.7 g), and both over-reaches are RECORDED FOR THE OWNER in API.md (whether a rounded spoon portion should serve as a density on non-matching units; the 'oil' key matching "oil-cured" / "oil-packed" items). (2) The unsourced `('sandwich bread', 28)` is deleted rather than kept beside the printed loaves: its one corpus reader (french-toast-casserole|5's potato loaf) reads SR 167943's own 32 g slice (280 → 320 g), as the berry pudding did at v82 (verified on the v82 rows before ruling). (3) 23 consequence rows beyond the brief's enumerated list are the named rules on their own lines (the five bounded flour shapes with their batter co-parts, three "plus" parts, a 26th coat row, falafel's uptake, two dip parts, chicken-francese-2's two frying oils whose uptake total is unchanged — |8 + |9 = 53.02 g, pinned at both versions) — accepted, not gated: any gate keeps an unsourced figure on the rule's own food. (4) Three of the four K-8 bacon-pan rows do not move: `_panOilGrams` weighs the pan oil food-free, the one figure the bacon row reads too; moving it is a new cross-row read for 4 kcal — K-8 = pollo|2 alone. (5) `gramsFor`'s sibling fetch gains C3a's clove predicate (the cold-cache twin of `lineGrams`'s): the TRUE cap shape fetches 169230 once more (food calls 1 → 2, clock +7–14 %), the step-reader counts pinned exactly. 614 rows, 424 recipes, digest +948.46 (the REACH in API.md). Six rounds: the first run stopped at gate (1) on the over-reach; closer 1 re-keyed; verifiers 2–4 carried the three rulings (fix84/ruling4.md); closer 4 built them; verify5 one LOW (a stale comment); verify6 two LOW — the plain 'flour' record-first mark had no pin (closed with a STATED synthesized line, every corpus line that key reads prints its weight) and the `_cloves` doc named a false mutant figure — closed by the orchestrator in the owner gate, no seventh round. The v84 gate set (.claude/diag/2026-10-09/v84_*) is the M83 reference.
- **2026-10-28 — Matcher v83 (batch M81, prep51 §2): shipped as designed with four stated deviations.** (1) 168322 (the bacon part record) cannot be recorded from snapshot 29 — the snapshot holds no detail for it, only its hit in the 'thin-sliced cooked deli ham' answer — so the F2 test serves it from that recorded hit; 2514744 and 2710835 were recorded instead for the whole-recipe computes (census 548 / 418). (2) The PUT passes the DERIVED row's gram source to `decisionRecordOf`, not the edited row's as the brief said: a pick clears the edited row's source, and the literal form made every pick of a moved record decide the meat-only record (reproduced, pinned). (3) A typed row (`override`) is no weigh of its own: its term is the line's own weigh on the row's food (`lineGrams(db, line, food)`), read WITHOUT the recipe's step readers — the verifier measured the recipe form at +180 % on the TRUE cap shape (the `skinDiscarded` scans run per call; the sentences alone are memoized), and the step readers change no `weight` term on any corpus table-gated line (147 line × pair cases); the one class they could (an amount-less line whose steps print a weight, typed over on a table record) reads "not weighed" — stated, unguarded (Q7). (4) sw9 evicts only part records no library row counts as its food (168322); the lemon, lime, orange and chickpea keys' part records are row foods, so their 74 combos run with nothing evicted. Recorded for the engine-cost round (an O-batch, not this series): memoize `skinDiscarded` / `skinKeptPart` per (index, item) — the base TRUE cap GET is 4.5 s and the compute 29 s on the 400-line shape; it needs a counted family in `cost_bounds.dart` and its own pin. Six rounds: the verifier's first four found the typed-grams gap, the section lines in sw9, three text defects and two missing gate pins, then the cap-shape cost (ruled: fix83/ruling4.md); the fifth round's closer dropped the step readers and pinned both cap shapes; the sixth found one LOW pin gap (the GET's offer on a `piece` row ignored its source — a stated pin on 0150 stored twice closed it) and the seventh verifier passed with 0 defects. Two stale sweep ranges in tool/replay/README.md and person_sweeps/run.sh (the verifier's observation) corrected in the same commit.
- **2026-10-27 — the prep51 design pass (after audit 6 on snapshot 29 and the simplification series; the owner's standing authorization of 2026-10-07; the three owner questions pending since 2026-10-26 restated with figures).** Workflow wf_aa7c435a-333 (10 Opus 5.5 agents, 88 min, read-only on 4325a3d; snapshot copies only in the scratchpad, deleted; no probe file left): six planner lenses (pA coats and dips + the U1 dip-pin gap + ledger Q16; pB the step readers — "each portion", "a dollop", "plus N for <purpose>", the joined bacon fat, the porcini a strain discards, the maple hold, the brushing oil; pC piece weights, the corpus-printed cup per ingredient, the one-directional figures; pD the C4 pan share, skims and pour-offs, the braised turkey's loss, alcohol after a reduction, the unshipped same-cut pairs; pE the Foundation 957/958 energy order, doubanjiang, the marrow guard, the class stand-ins, Parmesan and thigh records; pF the own-section rice route, ledger Q13 / Q14 reproduced, Q17, the v70 observations, the carried gaps) → a critic (23 findings re-measured) → a synthesizer (design.md) → a second critic (K-1…K-12; 16 figures re-measured, 14 reproduced) → a reviser (design_v2.md, every finding disposed in §5b / §6). The spec = `.claude/diag/2026-10-27/prep51/design_v2.md`: §0 the ten principles (the matcherVersion policy restated — a batch that moves a corpus row bumps one step in build order and its gate is ATTRIBUTION against the predecessor's TSVs, 0 unattributed, 0 person rows; byte identity only where a batch names 0 rows), §0.5 the order rows (the six coat budgets re-solve under M82 → M85 → M88, pinned only at the replay's figure; the 748608 rows; the routed rice's 957/958 interplay), §1 nine questions, §2 the batches M81–M95 + the live step L51 (2 firm FNDDS details: 2705972 sautéed breast, 2709458 fries from fresh; the lumpia / marrow / thigh searches named as NOT spent), §3 the re-score (report, never fit: the authorization batches barely move the calibration sets — audit 6 4.44 % median either way; the owner questions carry it — 3.23 % at every recommendation; Q2's effect is circular because the hands read 957), §4 the one-way doors (M86 library-wide; the person paths unguarded under Q7), the known USDA-vs-judgment gaps. Where the critics overturned a planner the design follows the critic: C1b (crusts removed) ships WITH C1 as a `prep`-field read (C1 alone would push ten rows +801.67 the wrong way); the lumpia wrapper and the stand-in searches are struck from L51 (L49 already read the labels: no sheet size printed); FNDDS 2705972 "Chicken breast, sauteed, skin not eaten" is the record of the physics no planner named (Q3's option (d)); Q3 Part A needs no request (both coated-breast records are in the tree); Q3 Part B's option figures are re-measured on the 15 rows the trigger itself admits (K-1); M86 must re-pin the EXISTING suite (66 of the 549 fixture records publish 957 + 958 without 208, named 414 times in 54 server files — K-3). Decided here under the authorization, with the reason: (1) the five zero-request batches build now in the design's order — M81 (person paths: the apply path resolves parts, the skin / shell / can inverses gate on the weight source, the yield-oil hash term, the two `_dipsOf` pins; 0 rows, byte identity), M82 (pieces and densities: the sandwich-bread slice at the corpus prints with the hearty key and the crust-not-eaten share, the poblano print, a counted garlic clove's own volume on its sibling, the AP / whole-wheat flour prints, EVOO at its record's 90.7 g per 100 mL; 571 rows), M83 (the step readers: "each portion" × servings, the joined bacon fat's uptake share, the porcini by its own word; 7 rows), M84 (two gated braised pairs + the marrow-bones guard), M85 (grated Parmesan on SR 170848 "hard", alone — a record choice, the M68 / M77 precedent); (2) Q4 (b) — the dredge and the crumbs read FNDDS 2706442's two inputs as printed (31.25 g flour, 81 g dry crumbs per 680.4 g raw), the crumbs by dry mass — builds as M88 after M85: it reads a record more faithfully and touches no ruling; (3) Q6 (b) — the corpus-printed cup over a record's own cup for brown sugar, cornstarch, sugar, confectioners', bread flour and cornmeal — builds as M90 after M82: the print-over-record form already exists (v49's tapioca starch, the grated-Parmesan cup) and CP9 Q6 ruled corpus prints first; v37's "never over a record's portion" was an engineering rule of the queue sweep, not an owner ruling, and keeps its own eight keys; (4) Q7 (ii) (b) — the drained oil-packed white tuna at SR 173708's 0.906, the owner's 2026-10-06 cross-record drained-share method applied to one more record — rides in M82 (pC's lens). Put to the owner, each with the recommended option and its figures: Q1 the own-section rice route ((b′) a two-word shared tail + the yield equal to the line's amount; +423.61, R14 −14.1 → +1.6 %), Q2 the Foundation energy order ((b) 958 before 957, one list, ALONE with the suite census: 1,299 rows on 107 records, recipe energy −8,877.6 on 758 recipes; 7 of 9 clean SR twins nearer 958), Q3 Part A the C4 pan-fat share ((b) 3.71 % = 2705975's oil per breading at 2705980's coat, +436.38; the owner's prep50 Q7 (c) record stays) and Part B the browning fat a skim or pour-off removes ((d) 2705972's own oil per raw after L51 #1, ≈ −1,580 on 15 rows; never 0 g for a fat the food holds), Q5 the grilled pizza's sheet pool ((c) the top-up is the take, 80.47 g, +711.30; a served-or-not convention), Q7 (i) doubanjiang ((a) Miso 172442 flagged, +248.83 — a stand-in by class, CP9's group-by-group rule), Q8 the braised turkey ((b″) the roasted same-cut SR pairs behind a NEW line-order gate, −846.17, R12 +11.5 → +3.3 %; a pair of a different cooking method is a stand-in under §0.3); Q9 (the fries' uptake from 2709458) only after L51 #2 reads it. Deferred to the YAML structured fields (the owner's 2026-10-09 constraint): "plus N … for <purpose>", the Morello jar and the container-volume lines, the thin-piece dusting; closed on evidence: "a dollop" (no portion in 8,431 records), the onion rings' adherence (every candidate record analytical), the marinade pat-dry (the parent rows are 0 g already), the ethanol Atwater fusion (0 records change), the Kiev wash shape, fresh sage, the thigh record pair, the 2-minute bourbon. Mechanics of the build: one generic workflow (`matcher_batch.js`, archived under prep51/briefs/) per batch — a fixer on the main checkout, a verifier in a worktree at the base (step zero, the diff hunk by hunk, its own attributed replay rule by rule, its own suite and mutants), closers until PASS; the owner's gate before each commit (the replay on fresh snapshot-29 copies both orders, the gate TSVs archived as the next reference set, analyzer / format, owner mutants, the full suites on the live corpus); commit names continue v83, v84, … while matcherVersion bumps only where rows move (78 at M81, 79 at M82, …); the deploy after the chain (every bump stales every stamp — the stale sweep, then the digest against the replay); then L51 → snapshot 30; the ruled batches as the rulings arrive.
- **2026-10-27 — the simplification series reviewed (Run 069/070 at the R5 tip 12b3dfa) and its two LOW items fixed (batch F, this commit).** The dual-fleet evidence-gated review of fcdb825..12b3dfa (6 lenses, ground G1–G16, sentinel docs/MATCHER_HISTORY.md; args archived .claude/diag/2026-10-27/simp_series/review069_args/): the Sonnet 5.5 fleet (Run 069: 11 agents, 63 min) claimed one item, verified — seven of the eight `recordFirst` marks in grams.dart's `_approximateDensities` were pinned by nothing (the marks flipped to false left the full suite green and the snapshot-29 replay byte-identical; the gap pre-exists at 13d45cc, R5 did not widen it; the corpus exercises the mark's TRUE path for lentil only); the Opus 5.5 fleet (Run 070: 10 agents, 45 min) claimed nothing through its lenses — one critic ran the GATE-P sweep the ledger exempted R1–R5 from (an sw8 variant printing every combo's post-PUT state, base fab9f0f vs tip 12b3dfa on fresh snapshot-29 copies: 55,893 combos, byte-identical), another found the doc comments of `yieldNamesOwnSection` / `proseSectionsReadBy` (engine.dart) still naming production readers after R3 made both `@visibleForTesting` (the production readers are `_yieldTailOf` / `_proseReadsOf`). Union = 2 LOW (review069/union_R.md). Batch F (fixer/verifier workflow wf_04f542e7-139, brief review069/F_brief.md): F1 seven STATED record-first value pins (one `test(` block over a `_recordFirst` table — a real corpus line at its position on a real recorded record carrying its own volume figure, the pairing SYNTHESIZED and said so: no corpus landing of the seven keys reaches the mark's TRUE path, every one lands on a volume-less record, which the verifier proved by flipping all seven marks on the main tree and replaying snapshot 29 byte-identical; each pin asserts fdcId, grams to 2 dp and the exact basis; roasted red pepper and crushed tomato coincide in grams with the key's own figure, so their basis string is the proof) plus the converse F1b (ghee, not record-first, keeps its figure over butter's tablespoon: 40.81 vs 42.60); SR 170054 and 167694 recorded from a snapshot-29 copy with the fixture recorder (foods.json 547 → 549, the recording byte-reproduced by the verifier) and the recorded-foods census in nutrition_sweep_audit_test re-pinned 544 → 546 / 415 → 416; every mark's mutant (true → false; ghee false → true) killed by a VALUE pin — the fixer's 8, the verifier's 8, the owner's 8; F2 four engine.dart doc sentences re-pointed to `_yieldTailOf` / `_proseReadsOf`, the public names called the rule's TEST entry points (comments only — the comment-stripped diff against 12b3dfa is empty, the negative control not); the other four R3 entry points (`rankAsKeys`, `queryRewriteKeys`, `parenWeightGrams`, `bulkJobRunning`) claim no production reader and are unchanged; docs/API.md's one mention (the v76 history section naming the rule by `yieldNamesOwnSection`) describes where the rule is read, still true, left as written. Gate: the replay of snapshot 29 byte-identical to the v82 TSVs on both parent orders (the fixer's, the verifier's, the closer's and the owner's runs; 14,567 rows, calls 0, kcalCheck 208, sections 144, notes 17); the full server suite on the live corpus +2779 ~4 = the R5 tip's +2777 ~4 plus exactly the two `test(` blocks; analyzer and format clean; grams.dart, matcher.dart and bulk_job.dart byte-identical to 12b3dfa. No corpus row moves; matcherVersion 78. Deviations: the turkey key is pinned on a FOOD-MISMATCHED record (SR 167694 turkey-and-pork sausage: of the 61 chicken- or turkey-named records in the fixtures and snapshot 29 only it, chicken fat 173564 and the broths 171609 / 174536 reach the mark, the FNDDS '1 cup …' records serve a cup line before the mark is read, the other 45 carry no volume — kept on my recommendation and stated in the test, since dropping the row leaves the mark unpinned); strawberries on FNDDS 2709271 "Berries, NFS" (no strawberry record carries a volume); nutrition_sweep_audit_test.dart touched outside the brief's file list (the census consequence of the sanctioned recording; equality replaced by equality); verifier round 1 FAIL on two LOWs — the turkey comment's "the only record that reaches the mark" claim (false by 408 records on the closer's probe of all 1,138 records; rewritten with the measured facts, the pin unchanged and re-killed) and the fixer's replay DB copies left in the scratchpad (deleted) — round 2 PASS, 0 defects. Not fixed (recorded): the test comments naming vanished symbols, the pointer's version counting vs API.md headings, the R2 unpinned `_before` sites, the rack per-key value pins (T-batches); the `_family` doc's "first field" for a hypothetical 5-field key. RUNLOG Run 069/070 written (the bundle repo). Next: the prep51 design pass.
- **2026-10-27 — the simplification series R1–R5 shipped (one entry for the five batches; the owner's ruling "go with your recommendations, run R0 through R5 first")** — fcdb825 (R1), 341aad0 (R2), 0335bc8 (R3), 13d45cc (R4), this commit (R5); each base = the previous tip, each replay byte-identical to the v82 TSVs on both parent orders, matcherVersion 78 throughout, no corpus row moved; suite +2804 ~4 at v82 → +2773 (R1's 31 pins gone) → +2777 (R3's four RULE C tests) → +2777 ~4 (R5 adds and deletes none). (1) R1 (L7-1, Q1): the 31 matcherVersion pin tests deleted from the v-files (−597 test lines; the CI pin in nutrition_seasoning_ci_test.dart stays) — test only; the owner's first suite run hit the known trusted_proxy port flake, re-run green. (2) R2 (L2-1, L2-2, S3 = L2-3 ⊃ L5-9; engine.dart only, +139 −151): the unread `steps` parameter dropped from eleven readers and their twenty call sites, `_stepsOf` deleted (its doc paragraph moved onto `_StepIndex.raw` — a deviation from the brief's plain deletion, so the index's provenance survives); one `_before(a, b)` (a strictly before b, exactly the inline tuple comparisons it replaced) for five step-order copies; 24 constant inline RegExps hoisted to file-level finals and six duplicate sources merged (Dart's RegExp is stateless for hasMatch / firstMatch / allMatches, so a hoist is an identity). Leftovers recorded, not defects: two `_dipsOf` `_before` sites are unpinned (pre-existing; need a two-dip shape — the matcher series), `_panOilAt`'s `part` pattern is hoistable, a sixth order copy at v82 F1's strain guard. (3) R3 (L8-3a, L8-3b, L8-6, S1 = L8-8, S2 = L8-5; lib +89 −132): `keptOilFries` (0 lib callers — M52's own fried-food arm does the work) and `driedForFresh` (a wrapper of `freshHoldOf(raw, d) != null`) deleted; `_family`'s unreachable 5-field arm deleted (memo-key census: 0 five-field keys); 21 of 26 file-local publics made private — the FIVE TYPES SKIPPED (`LibraryTitle`, `AlcoholReading`, `SecondFoodRule`, `Ah102Part`, `NutrientDef`) flow out through public APIs other files read, so a private spelling trips library_private_types_in_public_api; privatising those APIs is a later O-batch; six test-only entry points annotated `@visibleForTesting` (not `bulkScopeIds`, which the replay tool reads). The v51 MARK test kept three of its seven expects under the keep-unless-pinned rule, so no test went and lib netted −43 (the brief's −49 / −29 assumed the test deleted whole). S2 settled by MEASUREMENT, option (b): the two uncounted memo families (`memo:setsOut`, `memo:coatsWithCrumbs`) buy 5–38× at the editor caps on their TRUE paths, so they stay, enter cost_bounds and are pinned with exact counts and value pins (four RULE C tests). docs/API.md's MARK sentence now names the arm that does the work. (4) R4 (L8-1 = Q3, L8-9; comments only — the comment-stripped diff is empty by three independent proofs): matcher.dart's 894-line history block moved VERBATIM to `docs/MATCHER_HISTORY.md` (cmp-identical after re-prefixing, three times) behind one pointer line inside the kept contract; the doc is CLOSED — new history goes to API.md's "matcher vNN" sections; the header states that entries v47–v78 name their commit and v1–v46 none (the fixer's universal claim was the one verifier defect, LOW, closed). Ten version tombstones (pre-vNN states, `derivedAll`, `braisedEnergyShare`) deleted from engine / grams / matcher comments (40 − / 20 +); the v7 reading under `lineItemOf` stays (L8-2a). Stated, not changed: the pointer's "from v79 on" counts matcherVersion values while API.md's headings count commits (v82 = matcherVersion 78). (5) R5 (L1-3, L3-5, L1-6, L1-5; grams.dart +67 −91, engine.dart +29 −30, net −25; this commit): `ah102Meats`' three identical rack entries (172641, 174414, 174377: share 0.73 + the item-1364 flag) point at one `_lambRack` const; one `_edible(first, share, flag)` builds the `× S edible · approximate (<flag>)` basis at the four template sites (the AH-102 shell site's other branch — `× S edible (USDA ready-to-cook yield | <shell label> | USDA refuse)`, 49 corpus rows — untouched byte for byte; 234 template rows byte-identical in the replay); the three citrus maps become one `_citrus` map `fruit → (juice, fruit, peel)` behind its SIX readers (the critic-found sixth, `withParts`' `.values.any` over peel ids, now tests the record's peel field; `_zestPlusFruit` still calls the map); the density triplet folds to a pair — `_approximateDensities`' value becomes `(label, recordFirst)` with `true` on exactly the eight former `_recordFirstDensities` keys and that set deleted; `_densities` keeps its list type. Net −25 against the brief's ≈ −40…−45 (estimates: the const block, the shell ternary's +1, dart format's five lines per citrus fruit, the kept record comments). Every brief-named mutant died on a VALUE pin (the rack share 0.73 → 0.72 on v43's basis pin 1241.71 vs 1224.70; the lemon juice ↔ peel swap on v49's ruled-record pin; the lentil record-first mark dropped on v37's 144.00 vs 148.83) — the fixer's 11, the verifier's 17 and the owner's 3. Observed, pre-existing, not changed: 172641 and 174414 have no corpus rows, so their rack values are pinned only through the equality pins to 174377 (a T-batch candidate: two stated real-line pins). Next: one combined dual-fleet evidence-gated review over fcdb825..this commit, at the R5 tip (Run 069/070, the catch-up-pair precedent), its fixes a follow-up commit; then the prep51 design pass (audit 6 §7, the three owner questions, Q13 / Q14 / Q16 and the dip-pin gap); R6–R20, T2–T4 and the O-batches after.
- **2026-10-27 — the simplification series opens: R0, the proof kit** (owner ruling 2026-10-27 on the audit ledger, `docs/simplification-ledger-2026-10-27.md`: go with the synthesizer's recommendations, run R0–R5 first; its §5 Q1–Q20 stand as rulings). R0 changes no lib or test code: (1) Q18 — the replay harness (`rp43.dart`, `bucket_v12.sql`, `attr.py`, the gate and digest runners) and the six person-path sweeps of the v82 review (sw3–sw8, with a README of each sweep's spec and base / tip figures) are committed as `apps/server/tool/replay/` — the series' only proof had lived in a scratchpad that was wiped once (2026-10-15); the snapshot stays local. (2) The synthesizer's own correction of the lenses: the replay dumps no hold notes, so four ledger items (L2-6, L5-3, L5-10, L6-2) were not covered by the byte-identical rows — `rp43.dart` gains `--notes=<tsv>` (one line per note-bearing row: host slug, position, section, hold, `holdNoteOf`) and GATE-N reads it against the fab9f0f baseline `v82_notes.tsv` (17 rows: ambiguous_medium 2, partial_pour_away 15 — the ledger's 23 counted note-bearing HOLDS; the six coating-held rows' notes are null); the rows / recs / sections / calls TSVs are unchanged by the flag (cmp-identical to the v82 set on both parent orders). (3) The series' mechanics, fixed here: every batch's base = the previous tip; the reference TSVs stay the v82 set throughout because every batch must be byte-identical; matcherVersion stays 78; a fixer edits the main checkout, a verifier works in a worktree at the base and verifies by diff and its own runs; the owner's gate (replay both orders, full suites on the live corpus, analyzer / format, owner mutants, symbol grep) precedes each commit; one dual-fleet review over R1–R5 at the R5 tip (the catch-up-pair precedent), its fixes a follow-up commit. The raw-line readers wait for the YAML fields (ledger §1f); behaviour items (§1e) go to the matcher series, never a refactor batch.
- **2026-10-27 — matcher v82: the fixes of dual-fleet review Run 067/068
  (pair B, the catch-up review of matcher v55–v62 at the tip of v81).**
  Eleven items from the two fleets and their critics, every one reproduced
  before and after; no corpus row moves, so the version stays 78 and the
  deploy moves nothing. Both fleets: three step readers that rescanned the
  rest of the recipe per sentence or per line (the strain-the-liquid guard,
  the reserved-frying-oil check, the rinsed plus part — minutes at the
  editor caps on the compute, the GET and the PUT), each now read once per
  index. Sonnet alone: a dip sentence read as a mixing sentence through an
  unterminated verb prefix; a dip taken off the batter budget on one path
  only; the coated food itself mixed into its coat and stored 0 g for good;
  confirmed coat parts keying one plan each; and (critic) the fried
  cauliflower's batter re-reading every row per cauliflower row. Opus
  alone: a confirmed plan row escaping the plan once its food was skipped
  or picked (the stale window with it); and (critic) a line-conditioned
  move travelling as the decision — one function now maps every move of the
  ranked path back to the record bought, and the compute's carried decision
  re-applies the chain. The verifier's sweeps then found two pre-existing
  siblings of the escape — a picked plan row, and a coat part confirmed
  while held — closed in the follow-up: the revert pass reads a coat's
  mixture line in either plan form, and the person paths total the same
  rows as a compute on every combination swept (55,893, 519 divergent at
  base). Six verifier rounds across two workflows; the last was a cost
  sentence restated from both measurements.
- **2026-10-26 — matcher v81: the fixes of dual-fleet review Run 065/066
  (pair A, the catch-up review of matcher v47–v54 at the tip of v80).**
  Seventeen items from the two fleets and their critics, every one
  reproduced before and after. Both fleets: an un-skip re-deriving a 0 g
  discarded cured-pork row as counted bacon, and the alcohol retention
  reader rescanning the steps per alcohol line (minutes at the editor caps;
  the member GET too). Sonnet alone: prep notes read by two readers but
  hashed only behind a reference line; v80's onion-ring rule taking any
  onion named in a "coat" sentence as the coated food; the strained-solids
  check keyed by head noun, so a stock's aromatics stayed counted when the
  soup re-added the vegetable (the one fix that moves corpus rows: six
  stock aromatics, −171 kcal); a 500 on the matches GET in the stale
  window; a per-call zest-strain reader; a picked section emptied of its
  lines; garlic strained from an infused oil; a per-call can regex; and
  (critic) unbounded digits crashing the parser. Opus alone: the fried-food
  scan per counted row (14.5 s a plan at the caps, now 0.8 s); the cubic
  alcohol-stop regex; the "others" offer disagreeing with the apply-to-all
  write; and (critics, missed on the first reading of the run and carried
  in a follow-up) an amount-less reference pick refused by the PUT where
  the engine routed it, a section's failure counted as the recipe's, and
  the prose-reference base read by no hash term. One share function now
  serves the route, the pick gate and every reader of a reference's share.
  Eight verifier rounds across three workflows; the last three rounds were
  pin gaps in the new memo keys and hash terms, now stated pins. The
  version moves to 78 for the six rows; eleven more recipes re-stamp once
  on identical rows for the two new hash terms.

- **2026-10-25 — exit measurement of the prep50 round (M71–M80 shipped as
  matcher v71–v80, 2026-10-17 to 2026-10-25).** Re-calibration against the
  auditors' hand figures (the four calibration sets, 100 recipes): on the
  audit-5 set that drove the round, the median error fell from 8.5 % to
  5.3 % (the design's expected exit was 5.3 %), the mean from 16.4 % to
  9.0 %, the recipes beyond 15 % from 7 to 3; the bias went +6.8 % → +0.9 %
  by v78 and back to +3.3 % at v80, because the crumb-crust rule reads two
  recipes higher than the auditors judged their coats (USDA-read figures
  against judgment, the pattern to check in the next audit). Over all 100
  recipes the median moved 6.6 → 6.2 % and the bias +3.3 → +2.3 %; the
  earlier sets are unchanged, as expected for rules that did not target
  them. Snapshot 29 is the post-v80 library (key-stripped, session-free; the
  next replay base). Audit 6, a blind review of 238 lines across the nine
  batch strata and the controls plus 25 recipes calibrated by hand,
  found no wrong food among the 232 counted lines (audit 5: 1 of 197), mass LOW 5.0 % and HIGH 4.2 % (11.5 / 8.0), should-not-count 7.1 % (13.7 %), and a calibration median of 4.4 % (8.5 %) with the engine a signed +3.8 % high; its ranked patterns for the next design pass: coat parts sized at one share (the shaken-off dredge at the crust's figure, the egg wash on rolled pieces, the onion rings' coat whole — engine high), amount-less and served lines the steps measure (a drizzled oil, a dollop — engine low), piece weights against the corpus print (the sandwich-bread slice at 28 g where the corpus prints 45 g), the C4 pan-fat share (about half the auditors' kept film), and three owner rulings to put (the own-section rice route, the Foundation energy order, the kept share of a braise skim). Next: the two evidence-gated review pairs over the unreviewed
  spans v47–v54 and v55–v62, then the read-only simplification audit the
  owner added on 2026-10-15, then the next design pass from audit 6.

- **2026-10-25 — matcher v80 (batch M80): the coats read in live step L50
  (prep50 §2 M80 as corrected by the planner; my Q11 (b) ruling and the
  k = 12.12 ruling).** Two rules; the round's last batch. The oven-fried
  onion rings' coat budget, held since the first coat batches because no
  USDA coated-onion recipe exists, now reads the fried-cauliflower recipe
  as a flagged stand-in: every coat line counts whole (the dredge and dip
  margins are 5.5 % and 1.0 %, disclosed), eight rows, the recipe complete.
  A crumb crust over a baked chicken breast reads its own figure from the
  FNDDS parmigiana recipe's separate inputs (crumbs and flour over the raw
  chicken; the Parmesan is a topping by the record's input order; the egg
  is the wash), 12.12 g of carbohydrate per 100 g, for the lighter parmesan,
  the kiev and the stuffed cutlets, with the nut-crusted breasts reading it
  as a flagged stand-in. The batter-ethanol rule stays unbuilt (the live
  tempura record carries no alcohol). 25 rows, +3,284 kcal of recipe
  energy. One rule lost its last corpus example to the onion rings and is
  tested on a stated synthesized fried copy. Verifier PASS at round 2 after
  three LOW documentation and gate-pin items. The prep50 batches M71–M80
  are all shipped; the exit measurement follows.

- **2026-10-25 — matcher v79 (batch M79): the records read in live step L50
  (prep50 §2 M79 as corrected by the planner; my Q9 (a) and Q10 (b′)
  rulings; the replay base moves to snapshot 28).** Three rules. Crystallized
  ginger leaves the raw-root record for Candied fruit at a density read
  from the Branded labels (the modal ¼ cup, 30 g), flagged with the labels'
  spread (4 rows, 4 recipes complete); candied peel stays held (no source
  for its weight). The watermelon salad's seedless-flesh record, which
  publishes no energy or portions, reads both through the SR watermelon
  sibling (918 g, the recipe complete). The two racks of lamb move from the
  imported ⅛-inch records to the domestic choice rib via an appended trim
  entry (the plain rank-as would have landed on the ¼-inch record) and
  deduct their drippings through a new cooking-keyed dry-heat pair map and
  a once-per-index step reader (a grill heat → broiled; an oven heat with a
  fat pour-off → roasted; else gross). Seven rows, +1,431 kcal of recipe
  energy, five recipes complete. The racks' compute and GET got 30–40 %
  faster (a 3-record answer ranked instead of 14); the roasted recompute
  runs 5–7 % over base, count-pinned and stated. Four verifier rounds: a
  write-path rule that lost its only corpus example (restored with a
  stated synthesized pair), the new regexes' own gates, a cost figure.
  The owner-side gate added a real corpus pin for the grill regex's false
  side (0656, a grill named but never heated). The run was paused by the
  owner on 2026-10-18 after the fixer and resumed on 2026-10-25.

- **2026-10-18 — matcher v78 (batch M78): the C4 recipes — the Parmesan
  crust counted whole (the owner's Q6) and the sauté pan fat in fat grams
  (my Q7 (c)); prep50 §2 M78, under the standing authorization.** Two
  rules. The parmesan-crusted chicken's "plus 6 ounces" cheese crust leaves
  the coat hold and counts whole at the line's own weighing (184 g,
  +776 kcal; the recipe completes). A sautéed C4 piece keeps only the fat it
  takes up when the steps pour off or wipe out the skillet afterwards; the
  pan's butter and oil lines count that kept fat in fat grams (saltimbocca,
  meunière, parmesan-crusted). The faithful build reached seven rows, not
  the design's five: chicken francese also wipes out its skillet after each
  batch, and its sauce is made in a saucepan from its own butter line, so
  the design's "the fat makes the sauce" misread it. Ruling: the rule's
  reach stands (seven rows, −475 kcal); a gate excluding one recipe would
  be fitted to the auditors' judgment, which moves that calibration recipe
  from −1 % to −22 % and is disclosed. Four verifier rounds, every one
  blocked on that ruling alone by the end; the rounds also forced the
  version bump, the test file, two gate pins and two corrected statements.

- **2026-10-18 — matcher v77 (batch M77): extra-virgin olive oil's energy
  (prep50 §2 M77; the owner's Q5 ruling of 2026-10-15, shipped alone).**
  One map entry. Foundation's extra-virgin olive oil record publishes only
  its labelled fat and no energy, so the engine had counted it at 9 kcal
  per gram of that fat (843 kcal per 100 g); it now reads its nutrients
  from the SR salad-or-cooking olive oil sibling (884 kcal, fat 100 g),
  keeping its own record, grams and 90.7 g per 100 mL. 245 rows gain
  about 4.8 % of energy, five routed parents follow their sections, six
  unmeasured rows stay at 0 g; recipe energy +4,543 kcal over 214 recipes
  and 10 sections, no status moves. The basis of a discarded sibling row
  with grams now names the sibling too. Plain "olive oil" lines stay on
  the FNDDS record at 900 kcal, 1.8 % apart, disclosed. The brief's
  figures were computed on rounded grams; the measured ones differ in the
  cents. Verifier PASS at round 1. The shared contract goldens moved, so
  the app suite joined the gate.

- **2026-10-18 — matcher v76 (batch M76): eaten foods below the gate
  (prep50 §2 M76; my Q3 (a) and Q4 (a) rulings under the standing
  authorization).** Two rules. A tart's "1 pound pizza dough" line now
  routes to the recipe's own "Classic Pizza Dough" section because the
  item is the tail of the section's title and the printed pound equals the
  section's MAKES 1 POUND (an unmarked yield-named own section, a new form
  beside v47's title forms); the section's five lines join the library and
  the recipe completes. Kasseri lands on provolone with a flag that says
  so. Two rows plus five new section rows, +1,712 kcal of recipe energy,
  two recipes complete. The share reader in the shared package was
  refactored so a line's own reads happen once against many sections (equal
  to the old reader on 4.3 million corpus pairs); the mark and share reads
  are memoised per line and request. The longest verification of the round:
  six verifier rounds across two workflows, each finding an unpinned gate
  or an unmeasured path (the tail's word boundary, its end anchor, the
  predicate's cost at the caps, the has-lines gate, the routing path's
  reads, a provenance header), the sixth PASS. Lesson recorded: a cost
  shape must exercise the predicate's true path.

- **2026-10-18 — matcher v74 (batch M74): the brisket flats (prep50 §2 M74;
  the owner's Q1 ruling of 2026-10-15, shipped alone).** Two rows. The
  home-corned brisket 0091, whose steps print "trim fat to ⅛ inch", moves
  from the 0-inch flat to the ⅛-inch flat and deducts its braised pair with
  no skim gate (the owner's ruling: most of the cap renders); a new step
  reader finds the printed trim once per step index and is linear, and the
  GET ranks the candidates in the same recipe as the compute so the three
  readers of the row agree. Onion-braised brisket keeps its 0-inch record
  and deducts its own braised pair behind M72's printed-skim gate. 0090's
  corned flat is untouched (its step skims scum, not fat). Recipe energy
  −212 kcal; the row column +2,348 (0091's record carries more energy per
  gram, its pair deducts more). Cost: the new reader is within ±2 % of base
  on every path; the quiet recompute shape runs 3–4 % over because M72's
  skim gate is now read once per index on the 168743 rows, a stated
  residual in the M71 precedent. Verifier rounds two (one LOW: five test
  titles contradicted their re-pinned bodies), the second PASS.

- **2026-10-18 — matcher v73 (batch M73): flags and flavourings (prep50 §2
  M73, under the standing authorization).** Four rules plus one ruling:
  makrut lime leaves and the Lapsang smoking tea join the zero-nutrient
  flavourings class (three lines leave a wrong "drumstick leaves" record
  for the rule row at 0 g; two recipes complete); the Dijon and porcini
  stand-ins say so in their bases (70 and 15 rows, basis only); the
  lumpia row says it counts an egg-roll sheet's weight; the "raspberries
  and/or blackberries" line leaves a berry-pie record for raspberries at
  0 g. My ruling after the verifier passed: the design's condition for
  whole-grain mustard ("no whole-grain record") means no whole-grain
  MUSTARD record, and the build showed none exists in the cache, so its 16
  rows join the flag — a follow-up closer and verifier round added one
  guarded arm. 106 rows and 0 kcal; statuses 1,045 complete / 153 partial.
  Two facts the design had wrong and the build corrected: the flavouring
  keys are the normalised plurals (the singular keys reach nothing), and
  the cached lime-leaf answer holds 25 leaf records of 14 plants, none a
  lime leaf (not "twelve other leaves"). The attribution script counts the
  three rule rows as person rows because the rule-row shape stores
  "confirmed"; the decisions table holds no rows.

- **2026-10-17 — matcher v72 (batch M72): records, yields and rendered fat
  (prep50 §2 M72, under the standing authorization).** Six rules: cold
  cooked white rice lands on the cooked-rice record instead of glutinous;
  cassava is pared at the AH-102 figure (74 %) without a "peeled" word on
  the line; peaches (76 %) and Brussels sprouts (90 %) read their AH-102
  yields; the braised-pair share becomes a five-column map (energy and the
  four fat columns) read through one function that the totals, the basis
  and the GET share; the whole brisket's rendered fat is now deducted; the
  boneless short ribs deduct behind a step gate that fires only where the
  steps print a skim, a fat separator or a defatting. 18 rows (10 in
  grams, 8 basis-only) and −3,977 kcal of recipe energy, equal to the
  design; statuses, holds and buckets unchanged. The gate's regex from the
  design had a quadratic shape; it ships as substring tests within a
  period-free piece, fuzz-pinned equivalent on 100,000 sentences and timed
  linear. Stated gaps: neither brisket pair publishes trans fat and the
  short-rib pair does, yet its trans stays gross (at most 1.5 g a recipe;
  the design's five columns stand); the AH-102 page renders are not on
  disk, so the two appended transcription rows copy the design's reading.
  Verifier rounds three (two LOW rounds: a doc claim about trans, a v69
  pin the fixer had widened and restored, an unpinned depth guard; then
  the gate's linearity unpinned), the third PASS.

- **2026-10-17 — matcher v71 (batch M71): the step readers of the prep50
  round (§2 M71, under the standing authorization).** Seven rules: an
  amount-less line reads the amount a step prints for it (scoped to its
  group's labelled steps, with three guards — one line of that head in
  the scope, no multiplying word near it, no hedged print); a strain whose
  next sentences press the solids and discard them counts those solids
  0 g; the one kept tablespoon of strained solids shares pro rata; galangal
  joins the strained vegetable heads; a reserved frying oil counts only the
  spoonfuls the steps use again; bacon fat a step adds to a zeroed frying
  oil joins it; a line a step mixes with a held coat joins the hold. 28
  rows and −2,801 kcal of recipe energy (the design's 27 and −2,843: the
  porcini line's head is "mushroom", so the strain reader cannot see it and
  the widening that would have reached it also moves an unplanned soup —
  left counted; two thyme-sprig rows move basis-only). The build took the
  longest verification of the series — eight rounds across a usage-limit
  interruption, a pause and a follow-up workflow — and each round found a
  real class: a reader scanning per call instead of once per step index
  (minutes per GET at the editor caps), a basis text joining every print
  with no cap (a 490 MB GET body), unpinned guards, and finally a
  cache-luck dependency the verifier proved on fresh libraries: the step
  amounts were weighed on the search hit unless another line had fetched
  the record's detail first, so recipe order changed the grams. One
  expression in the gram resolver makes the prints decide the fetch; a pin
  computes three recipes alone in fresh libraries. A latent bug the cap
  shapes exposed is fixed with no corpus row moving: two identical lines
  in different groups collapsed onto one position. Standing rule added to
  every staged brief: a basis that joins a list is capped at eight named
  entries, with a cost pin on the basis length and the GET body.

- **2026-10-15 — a simplification pass added to the matcher plan (the
  owner's decision).** After the prep50 round's exit measurement, a
  read-only over-engineering audit of the nutrition engine (engine.dart,
  grams.dart, matcher.dart and the per-batch test files) produces a ranked
  ledger: the record-keyed tables (rank-as entries, flag arms, pair-share
  maps) as one data-driven reader; one sentence-scan utility for the step
  readers that enforces the linear-regex and per-index-memo rules the
  review Run 063/064 showed are not structural today; basis and flag
  texts generated from one place; superseded arms and dead constants; the
  per-batch test files folded into per-mechanism suites. The refactor
  itself runs as a series of small batches only after the YAML
  restructuring's structured fields land (the raw-line readers they
  supersede go first), each gated by the byte-identical replay on the
  current snapshot, the full suite, the owner's mutants, and a dual-fleet
  review at the end of the series. The replay harness makes "no intended
  functionality lost" a byte-level test, which is what makes the pass
  safe.
- **2026-10-15 — live step L50 and SNAPSHOT 28 (prep50 §2 L50; the
  standing authorization; run in tandem with the M71 build on a scratch
  copy of snapshot 27).** 15 requests, each named before it was spent
  (`.claude/diag/2026-10-15/live62/m62_list.md`, the raw JSON in
  `live62_raw/`). Read: FNDDS 2706442 "Chicken or turkey parmigiana" lists
  raw chicken with its crumbs, flour, egg and Parmesan as separate inputs,
  so a crumb-crust figure is readable for M80; FNDDS 2706445 "Chicken
  kiev" lists one pre-coated fast-food input and gives nothing; FNDDS
  2710065 "Vegetable tempura" batters with water, flour and egg yolk and
  no beer or spirit, so the live step gives no USDA evidence on ethanol in
  a fried batter and the Q8 (b) ruling stands with its gap; SR 167781
  "Candied fruit" prints no portion, so the crystallized-ginger volume
  comes from labels (25 read: ¼ cup 28–50 g with 30 g the mode, 1 Tbsp 15
  g, 1 tsp 3.5 g — M79 picks the printed volume nearest each line's unit
  and states the spread); SR 167765 "Watermelon, raw" ('cup, diced' 152 g)
  is the sibling for the seedless-flesh record; the lamb rib search now
  holds SR 174377 in a real answer for the rack's rank-as; the onion-ring
  search returned only restaurant products, so Q11 falls to the
  fried-cauliflower stand-in; no battered-fish recipe exists in FNDDS.
  SNAPSHOT 28 = `.claude/diag/2026-10-15/snap28.db` (foods 1,137,
  searches 1,914; 0 key rows, 0 sessions), the replay base for M79–M80;
  the live caches are seeded from it at the next deploy.
- **2026-10-15 — the owner's rulings on the prep50 design's four open
  questions.** Q1: the home-corned brisket 0091 moves to the ⅛-inch flat
  record (SR 173128) at USDA's braised pair, the rendered fat deducted and
  the served cup of broth stated as a gap; the cure stays uncounted and the
  corned flag stays (M74, alone). Q2: optional sub-recipe references KEEP
  counting whole — the design's served-with convention is declined, so
  batch M75 is dropped and the tom yum soup's optional chili jam keeps its
  routed share (M71's reserved-oil read still applies to it). Q5: the
  extra-virgin olive oil rows read SR 171413's nutrients through the
  sibling mechanism (M77, alone; the record and grams stay; plain olive
  oil stays on the FNDDS record, 1.8 % apart, disclosed). Q6: the Parmesan
  crust line is counted whole and flagged (M78, with the C4 pan-fat rule).
  Order unchanged otherwise: M71–M73 under the standing authorization,
  then M74, M76, M77, M78, the live step L50, M79–M80.
- **2026-10-09 — matcher v70: the fixes of the dual-fleet evidence-gated
  review Run 063/064 on v63–v69 (Run 063 Sonnet 5.5: 8 claimed, 8
  survived; Run 064 Opus 5.5: 2 claimed, 2 survived; the union's eleven
  items, fixed after both; every fleet reproduction re-run before and
  after; no corpus row moves — the replay on snapshot 26 is byte-identical
  to v69; matcherVersion stays 68).** Both fleets found the giblet reader
  (v69) rescanning every section sentence and re-decoding the whole host
  document on every call, and Opus's critic found its stir gate's regex
  cubic (6.4 s a section scan at the caps): the gate is now three anchored
  linear finds memoised per step index and the host's bird weight is read
  once per section. Opus found the cut-dough rows (v66) left at their cut
  share after a person skips, picks or types grams on the frying oil, so a
  PUT and a full compute disagreed by 111 kcal a serving: `recomputeTotals`
  now hands an auto row the plan no longer covers back to its engine form.
  Sonnet's seven LOWs are fixed: the ingredient groups' layout joins the
  freshness hash (320 recipes and 9 sections read stale once on deploy and
  re-stamp on identical rows); the ⅛-inch and ⅛-to-¼ spellings of a flat
  brisket's trim now carry the same flag and braised-pair deduction as the
  ¼-inch one; the doughnut cutter and sheet regexes read an ASCII mixed
  number; the chopped-basil note appears only where the chopped portion
  sized the line; a set-aside half reduces one line, not every line of
  the head, and its loop tests the cheap guard first; the amount-less 0 g
  exemption is gated on the giblet reader itself; the reader keeps looking
  for a turkey line that prints a weight. Beyond the three reviewed files,
  the recipe editor's caps (400 lines, 120 steps of 10,000 characters) now
  apply to each subsection, which only the 2 MB body bounded before. Three
  cap shapes pin the giblet section, the set-aside loop and the PUT
  revert; the full server suite is green on the live corpus.
- **2026-10-09 — the prep50 design pass (audit 5's patterns; six planners,
  a synthesizer, a critic; `.claude/diag/2026-10-09/prep50/design_v2.md`).**
  Eight zero-request batches and one live step: M71 (step readers: a
  printed step amount for an amount-less line, a pressed-and-discarded
  strain, a kept tablespoon of strained solids, galangal, reserved-oil
  spoonfuls, bacon fat in the frying medium, held-coat mixture parts;
  −2,843 kcal of recipe energy), M72 (the cooked white rice record, cassava
  pared at AH-102 item 496's 74 %, the whole brisket's and the short ribs'
  braised pairs with the fat columns deducted behind a printed skim,
  peaches 76 % and Brussels sprouts 90 % from AH-102; −3,977), M73
  (flavourings and stand-in flags; 0 kcal), then the owner-gated M74–M78
  (the brisket flats; optional sub-recipes served with the dish; the
  tart's own pizza dough and kasseri on provolone; extra-virgin olive oil
  on SR 171413's analytical energy; the Parmesan crust whole and the C4
  pan fat), the live step L50 (≤ 13 named requests → snapshot 28) and
  M79–M80 on its records. Decided under the standing authorization: Q3
  (a), Q4 (a), Q7 (c), Q8 (a) keep, Q9 (a)+(b) conditional on a printed
  volume, Q10 (b′) the domestic rack at its own dry-heat pair, Q11 (c) then
  (b), Q12 keep Q8 (b) and spend the two conditional searches, Q13 (a).
  Put to the owner: Q1 (the home-corned brisket 0091 onto the ⅛-inch flat
  record at its braised pair — its steps print the trim; the owner's Q2
  (c) wording kept it on the fresh 0-inch flat), Q2 (optional sub-recipe
  references served with the dish: 0 g accounted, −5,485 kcal, four
  recipes complete), Q5 (re-opens the 2026-10-08 "not a defect": the
  Foundation olive-oil record carries no energy and is credited at 843
  kcal/100 g against SR's 884; 251 rows, +4,537), Q6 (the Parmesan crust,
  the owner's Q5 (d): count the printed line whole, +776). Expected at the
  recommendations: audit 5's calibration set median 8.5 → 5.3 %, all 100
  recipes' signed mean +3.3 → +0.9 %. The YAML-restructuring constraint is
  binding: nothing parses the raw line's measurement, item or alternative
  grammar beyond what ships; each trigger that will move onto a structured
  field is marked, and the line-grammar cases (the Morello jar's reserved
  juice, three container-volume lines) wait for the fields.
- **2026-10-09 — exit of the prep49 round: re-calibration on v69 and blind
  audit 5 (snapshot 27; `.claude/diag/2026-10-09/audit5/report.md`,
  `exit49/recalibration_v62_v67_v69.txt`).** Audit 4's 25 hand-counted
  recipes re-measured on the v69 library: median error 11.1 → 9.1 %, mean
  14.5 → 11.4 %, bias +5.8 → +4.2 %, recipes beyond 15 %: 10 → 8 (the
  doughnuts +64 → +19 %, the struffoli +20 → +7 %, the eggplant parmesan
  −29 → −11 %); audit 2's and 3's sets unchanged (not targeted). Audit 5:
  226 lines (137 from the seven batches' reaches, capped at 36 a stratum;
  89 controls), two blind auditors a chunk and an adjudicator; 25 recipes
  recomputed by hand. The batch strata carry 0 food WRONG (fried doughs
  9/9 clean, the L49 records 34/36 — the two misses the yuca's peel and
  its uptake on the unpeeled weight); overall food WRONG 4.0 %, all in
  the controls (eight below-gate lines are eaten foods on near-name
  records: a "1 pound pizza dough" line not linked to the recipe's own
  "Classic Pizza Dough" section, crystallized ginger on raw ginger root
  three times, kasseri on Monterey); mass LOW 11.5 %, HIGH 8.0 %.
  Calibration: median 8.5 %, mean 16.4 %, the engine higher on 16 of 25
  (median +3.3 %; without the optional sub-recipe counted whole, 7.4 %).
  Ranked patterns by kcal on the sample: (A) a record variant the recipe
  TEXT overrides — the home-corned brisket's steps trim the cap to ⅛ inch
  while its line prints no trim, so it sits on the 0-inch record; jarred
  Morellos on the water pack with the reserved syrup unused; cooked white
  rice on the glutinous record; (B) edible yield (the yuca's peel and
  core; the ham's 0.70 too deep); (C) uncounted eaten foods; (D) held
  coats (the Parmesan crust — the owner's Q5 (d); the potato-chip crumb);
  (E) discarded or partly used liquids counted whole — a marinade oil in
  a step-less subsection (Q18), strained garlic solids, scraped-off salt
  cures; (F) THICK pressed crusts at the thin-dredge budget (0.34× the
  auditors: nut-crusted, the lighter parmesan, the eggplant's bread);
  (G) wet batters 1.2–2.1× with their water and alcohol counted; (H)
  amount-less lines whose amount the steps print; (I, J) dredges and dips
  within ±50 %. These set the next round's design. In parallel the
  dual-fleet evidence-gated review of v63–v69 runs (Run 063 Sonnet 5.5,
  Run 064 Opus 5.5); its fixes ship as one batch after both.
- **2026-10-09 — matcher v69 (batch M70): the records read in live step
  L49 — the pomegranate flat on USDA's braised pair, the giblets weighed
  off the host's bird, yuca on the cassava record with a read frying
  uptake, the Parmesan rind as a discarded whole piece, chopped basil on
  the SR chopped portion, Hershey's Kisses and Sure-Jell pectin weighed
  from their labels (prep49 §2 M70; Q1 flat (b′); the owner's Q11; Q13
  G2).** The braised pomegranate brisket reads the ⅛-inch flat record and
  keeps 67.6 % of its energy — USDA's own raw-to-braised pair for the
  same cut, trim and grade, by the protein tracer (+387 kcal; the fat
  column is not deducted, 202 g stated). The Giblet Pan Gravy's reserved
  giblets weigh 291 g off the host bird's printed weight by AH-102's
  turkey dressing data (12 lb and over: 85 with, 78 without neck and
  giblets; item 2590's neck 4, giblets 6), matched to the raw giblets
  record (+361 kcal to each of the two turkeys). Yuca lands on cassava
  (+1,451 kcal) and its frying oil reads the Yuca fries recipe's 15 g oil
  per 100 g raw cassava (+1,225). The rind lines move to the hard
  Parmesan record and count 0 g as a fished-out piece (two soups
  complete; the dumpling soup's combined line stays held). A chopped or
  minced basil volume reads SR 172232's chopped tablespoon, 2.65 g (50
  rows, +35 kcal; 22 up, 28 down). Sixty-two Kisses weigh 41/9 g each
  from five Hershey labels (+1,511 kcal; the cookies complete). Five
  pectin rows move to the dry pectin record at the Sure-Jell label's
  0.5 g per ⅛ teaspoon (+306 kcal, five recipes complete; FDC holds no
  label of the low-sugar box the lines name, so the regular box's figure
  is used and flagged). The 8-inch lumpia wrappers are reported, not
  scaled: no label prints the size. 66 rows, +5,275 kcal of recipe
  energy, eight recipes complete. Live step L49 closed at 30 requests.
- **2026-10-09 — matcher v68 (batch M69): the sautéed dredge of a thin
  piece counted at the baked-breast stand-in; the eggplant coat read
  from the casserole record; the onion rings held (prep49 §2 M69; Q4 —
  THE OWNER'S RULING (b); Q6 (a) for eggplant only).** A flour dredge
  on a cutlet the steps pound to ⅛–½ inch, or a fillet printed ⅜ inch
  thick, now counts at the C2 figure of 3.18 g coat carbohydrate per
  100 g raw food — 11 rows in seven recipes (piccata, next-level
  piccata, marsala, francese, saltimbocca, meunière, parmesan-crusted),
  +725 kcal, six recipes complete. Put to the owner with the twin
  contrast: the Veal Marsala recipe read in L49 gives 7.82, but FNDDS
  counts the dish's whole half cup of flour (the shaken-off excess and
  the sauce's thickening included) and that would price a dusting 36 %
  above the fried twin's breading (chicken-francese-2 at 5.73); the
  owner chose the stand-in. The 7.82 read is disclosed in the flag's
  stand-in clause and in API.md; audit 4's hand counts, which sit below
  3.18, are disclosed, not fitted. The eggplant parmesan's three-layer
  coat budgets at 7.93 read from FNDDS 2710050 (4 g flour and a 9.2 g
  egg-water batter, 8.3 g of it water, per 41.4 g raw eggplant; four
  rows, +560 kcal; the Parmesan layer joins by M66's crumb gate). The
  oven-fried onion rings stay held: their FNDDS record lists only two
  prepared products, and a two-tracer balance on the SR product is
  ill-conditioned (k 1.08–5.48 by the onion record chosen), not
  sourced. 15 rows, +1,285 kcal; the thick-piece dustings and the
  parmesan-crusted cheese crust stay held.
- **2026-10-09 — live step L49 and SNAPSHOT 26 (prep49 §2 L49; the
  owner's Q11 accepted 2026-10-09 — a manufacturer's label through an FDC
  Branded record supplies GRAMS for a size or count the corpus line
  prints, never composition; the 2026-10-07 standing authorization for
  live requests).** 27 requests, spent on a scratch copy of snapshot 25
  (the planned cap of 22 was exceeded by five — two FDC 400s on
  fraction-written queries, a hyphen re-spelling, a second wrapper label
  and the Kisses search — each named in the list before it was spent;
  `.claude/diag/2026-10-09/live61/m61_list.md`, the raw JSON in
  `live61_raw/`). Read: FNDDS 2706416 "Veal Marsala" (0.5 cup flour 62.5 g
  per 1 lb COOKED grilled veal loin 453.6 g — the raw/cooked pair SR
  173826 / 172644 cached for the protein tracer); FNDDS 2710050 "Eggplant
  parmesan casserole" (flour 4 g and a 9.2 g egg-water batter per 41.4 g
  raw eggplant); FNDDS 2710055 "Fried onion rings" (two PREPARED products,
  no coat separated — SR 170415 cached for a composition balance); SR
  169985 cassava, 170848 Parmesan, 172232 basil, 167587 milk chocolate (no
  piece portion); the braised flat ⅛-inch choice brisket 173130 as a hit
  (203 28.7 / 204 19.5 / 208 298) of a fraction-free query. Labels:
  Wei-Chuan lumpia wrappers 2623420 (25 g = 2 wrappers) and Frieda's
  eggroll wrappers 2412362 (23 g = 1) — NEITHER prints a size, so the
  8-inch lumpia line keeps SR 172802's 7-inch 32 g portion (Q11's rule);
  Sure-Jell 2596757 ("1/8 tsp (0.5g)", 1.75 oz); Hershey's Kisses — five
  Hershey Company labels print "9 PIECES" = 41 g (4.5556 g a piece; three
  newer sizes "7 pieces (32g)", 4.5714). SNAPSHOT 26 =
  `.claude/diag/2026-10-09/snap26.db` (foods 1,132, searches 1,909; 0 key
  rows, 0 sessions); the live caches seeded from it with the server
  stopped (foods 1,124 → 1,132, searches 1,905 → 1,909). Baseline: the
  unchanged v67 tree reproduces the v67 TSVs byte for byte on snapshot
  26, which is the replay base for M69 and M70.
- **2026-10-09 — matcher v67 (batch M68): the whole brisket at its
  printed trim; the two home-corned briskets flagged (prep49 §2 M68;
  Q1 whole (a); the owner's Q2 (c); shipped alone).** A whole brisket
  printed "fat trimmed to ¼ inch" now reads USDA's ⅛-inch whole-brisket
  record, the deepest trim it publishes for the cut (one row, +4,354
  kcal; the fat that renders into the separator is not deducted —
  USDA's own braised pair keeps 93 % of the energy, stated in the flag).
  The two home-corned briskets stay on the fresh flat and carry a flag
  that the steps cure and rinse the brisket and the cure's sodium is not
  counted, the owner's ruling keeping CP9's rinsed cure 0 g and the
  brine co-solute ruling literal; the corned-beef record's higher
  figure is mostly its fat level and was not adopted. The braised flat
  (the pomegranate brisket) keeps its 0-inch record until the live step
  reads the matching braised pair. Three rows, one in energy.

- **2026-10-09 — matcher v66 (batch M67): fried doughs — the doughnut's
  printed cut share, the struffoli uptake on the cake doughnut's
  composition (prep49 §2 M67; Q9 A2, Q10 a; built under the standing
  authorization; the step read labelled pre-Q18).** A fried dough whose
  steps print the sheet, the count and the cutter (1105: a 10 by 13-inch
  sheet, 12 rounds, a 3-inch cutter) now counts the cut share of the dough
  (65.25 %) and its oil on the cut grams; the rest, cut only "if desired",
  is not counted — the design's reversal of the "if desired" keep
  precedent for pieces outside the served count. The struffoli's uptake
  moves from the plain fritter's batter rate (23.32 %) to a composition
  balance on the SR cake doughnut the FNDDS record lists (14.15 % by
  carbohydrate; 30.62 % by protein and the fritter's figure stated in the
  flag). Disclosed and pinned: one figure lands 0.01 off the design's
  truncation; the dough rows change gram source without a bucket move;
  the fixer's own memo oracle caught an eight-plan compute on confirmed
  dough rows and closed it in the plan key. Nine rows, −2,458 kcal (the
  doughnuts 600 → 433 kcal per serving, the struffoli 716 → 641), no
  status, hold or person-row move.

- **2026-10-09 — matcher v65 (batch M66): coat parts and dips — the
  gated nut or cheese layer joins the coat, the dip sized by the coated
  food, a dip line's part used elsewhere, the shared-head split, dips
  alone open a budget, the alcohol and batter basis texts (prep49 §2 M66;
  Q5, Q7, Q8; built under the standing authorization; the owner's Q7
  ruling applied without a deploy gate; reach labelled pre-Q18).** A nut
  or cheese layer that a step mixes into a crumb coat now joins the coat's
  budget (gated on the crumb word in the same sentence, so a Parmesan
  crust with a flour binder stays held); an egg dip is sized by the
  coated food's own breading figure rather than the smaller of that and
  the counted carbohydrate; the printed part of a dip line a later step
  uses elsewhere counts whole; a shared head is split by its own modifier
  word; a recipe with dips but no counted coat still opens a budget; the
  three fried-batter alcohol rows name USDA's missing frying row and the
  fifteen batter rows say which breading figure is applied. Disclosed and
  pinned: three recipes turn complete because the released layer was
  their only uncounted line (the design said none would); four figures
  land 0.01 off the design's rounded fractions; "orange zest" is read by
  its last word as well as its head. 33 rows (18 in grams or hold, 15 in
  basis text), +536 kcal, three holds released and one added.

- **2026-10-09 — the owner's rulings on the prep49 design's three open
  questions (the other twelve decided under the standing authorization as
  recommended; `.claude/diag/2026-10-09/prep49/design_v2.md`).** Q2, the
  home-corned briskets: option (c) for both — they stay on the fresh
  0-inch flat and a flag states that the steps cure and rinse the brisket
  and the cure's sodium is not counted (CP9's rinsed cure 0 g and the
  brine co-solute ruling kept literal); M68 becomes the whole brisket at
  its printed trim plus two flags. Q7, the one-way door on person
  decisions: accepted without a count-before-deploy gate — no one is
  using the app and will not for some time, so changes are not limited by
  an established user base; a Confirm on a reached coat, dip or dough row
  reads the engine's share, and the pins state the new meaning. Q11,
  manufacturer labels through FDC Branded records: accepted as a standing
  rule — a label supplies grams for a size or volume the corpus line
  prints (the 8-inch wrapper, a per-piece candy, a per-volume pectin
  serving), never composition and never an unprinted size; the reads are
  one-off requests in the live step and the engine's search never
  includes Branded on its own.

- **2026-10-09 — matcher v64 (batch M65): landings on records the cache
  already held — jarred Morello cherries, corn husks, kombu, gel food dye,
  ricotta salata on feta (prep49 §2 M65; Q14; built under the standing
  authorization).** A volume line whose tail reads "from N (W-ounce) jars"
  now weighs its volume rather than the jars' printed weight, which lets
  the long-commented Morello landing ship (the cobbler's cherries 680 →
  1,344 g on the drained sour-cherry record, +564 kcal, the recipe
  complete); corn husks join the non-food class (tamales complete); kombu
  reads the dried-seaweed record, still strained to 0 g; gel food dye is a
  zero-nutrient flavouring; ricotta salata, which FDC does not hold, reads
  feta flagged with feta's sodium and fat (two recipes complete, +526
  kcal). Six rows, +1,090 kcal; four recipes partial → complete; no person
  row. Noted for a later batch: a can count written as a word with no
  paren ("from one 28-ounce can") still counts the whole can.

- **2026-10-09 — matcher v63 (batch M64): corpus prints — kosher salt at
  half table salt's weight, the set-aside pear half, "remove the bay
  leaf", the pour-off window, the fried-shallot oil yield (prep49 §2 M64;
  built under the standing authorization; the step readers' reach
  labelled pre-Q18).** Kosher salt's density was a round kitchen figure;
  the corpus prints "1 tablespoon kosher salt or 1½ teaspoons table salt"
  and the SR table-salt portion gives 6.0 g a teaspoon, so kosher salt now
  weighs half of table salt by volume (90 rows, 0 kcal, about 59 g of
  sodium less across the library; flake and coarse sea salt keep the old
  figure under their own names). A step that sets aside a pear half "for
  other use" counts the rest; "remove the bay leaf" zeroes the leaf (bay
  only — the same verb on peppers or garlic would zero eaten food); a
  pour-off now binds to the last oil-naming sentence before it, not only
  the step before; a section whose yield prints its oil in and out ("2
  cups" in, "about 1¾ cups" out) keeps the printed difference as eaten,
  flagged approximate; a "remove solids … and discard" sentence is read
  as a strain. Disclosed and pinned: a routed parent's spice-rub salt moves
  with its section (one row beyond the design's count, 0 kcal); the
  shallot parent lands 0.01 g off the design (the stored section total is
  one decimal); the strain reaches the lemongrass only (galangal is not a
  strained head — left as a gap). The verifier's three closer rounds were
  text and two synthesized edge cases (a printed yield beside an
  oil-absorbing food would have counted the oil twice). 127 rows, +243
  kcal of row energy, no status, hold or person-row move.

- **2026-10-09 — re-calibration on v62 and blind audit 4 (snapshot 25) —
  the prep48 series' exit measurement.** Audit 3's 25 hand-counted recipes
  re-measured on the v62 library: median error 8.7 → 6.9 %, mean 10.7 →
  7.6 %, the engine's bias +4.9 → +1.1 %, 18 of 25 within ±10 %
  (`.claude/diag/2026-10-08/recalibration_audit3_v62.tsv`). Audit 4
  (`.claude/diag/2026-10-09/audit4/report.md`; 232 lines — the eight
  batches' 130 moved rows plus 102 controls, two blind auditors per chunk,
  adjudicated; 25 fresh batch-heavy recipes hand-counted): the counted
  food is right on every counted line; the meat-record, strained-liquid,
  reserved-oil and pita/crab/sirloin rules audit with no mass error; the
  errors concentrate in the batter and dip shares (batters 50 % high at one
  breading ratio; the read wet share undersizes dips on nut and panko coats)
  and in the held coats, every one of which the auditors would count
  (17 of 17, ≈ 1,210 kcal in the sample); the largest kcal pattern is a
  right-grams wrong-state record (the brisket priced at 0-inch trim where
  the auditors want ⅛ inch, a home-cured corned beef priced fresh, a vegan
  mayonnaise on a light product). Calibration on the 25 hardest recipes:
  median 11.1 %, bias +5.8 % (fried doughs +19.9 %: the doughnut uptake
  charged on the whole dough where two thirds is cut). These findings feed
  the next design round; no rule changed in this entry.

- **2026-10-09 — matcher v62 (batch M63): the 8-inch pita by FDC's
  per-area portion, the crab cake's own oil, the sirloin stand-in flag,
  the rack's retired hit read (prep48 §2 M63; Q3, Q6, Q11, Q16; the live
  step L's records; built under the standing authorization).** The SR pita
  record names only 4-inch and 6½-inch pitas, but the FNDDS pita the rows
  sit on carries a "1 surface inch" portion of 2 g, so a line printing an
  8-inch pita now weighs the record's own portion times the printed
  diameter's area (100.53 g each, flagged "derived", the baguette
  precedent) — the owner's ruling over the design's demand for a portion
  naming 8 inches, which predates the read; the unnamed "large" 85 g is a
  stated alternative (four rows, +1,676 kcal). The crab-cake record lists
  its crumbs as a binder, so no coat figure follows and the stand-in
  suffix stays; its own frying oil (5 g per 65 g of crab) is read as a
  crab arm (one row, +41 kcal). FDC has no lean-and-fat petite sirloin
  roast, so the three rows keep the lean-only record with an explicit
  stand-in flag. The rack of lamb keeps its Australian record, byte-equal,
  and the search-hit workaround is retired now that its detail is cached;
  the domestic rib is rejected as an unfrenched cut of different
  composition. The plan's two late text defects (a test-count touch, a
  wording) were fixed by hand; the fixer keyed the per-area map to the
  record's id rather than a description prefix, so a person's pick of
  another pita record keeps its own weighing. Eight rows, +1,717 kcal per
  batch, no status, hold or bucket move. This closes the prep48 series
  (M56–M63); re-calibration and audit 4 follow.

- **2026-10-08 — matcher v61 (batch M62): egg dips sized by the read wet
  share, held-coat dips held, no crumb rule (prep48 §2 M62; Q9; the live
  step L's breading record; built under the standing authorization; reach
  labelled pre-Q18).** The FNDDS "breading or batter" record (flour 125 g,
  crumbs 25, egg 15, water 120) confirmed the coat budget's carbohydrate
  constant and gave the dip's size: 1.17 g of wet dip per gram of coat
  carbohydrate. Egg and buttermilk dip lines whose sentence says the excess
  drips off are now sized by that share on the recipe's own coat budget
  (28 rows, −1,414 kcal), the coat parts' split unchanged — the owner's
  ruling in place of the design's "dips join the coat's one fraction",
  which was measured too (45 rows, −1,488) and lands farther on four of
  five calibration recipes. No crumb rule: the record's crumb share drives
  crumb lines further down, against the audit, and the pork-crumb stand-in
  overrides chicken's own read coats; the eight low crumb coats stay a
  stated gap. The dips of a held coat take the coat's hold (nine rows, −647
  kcal counted; the design's tenth is beyond the line rule's reach); a
  person's Confirm on one counts 0 g, a pick keeps the hold, typed grams
  stand. Two no-coat recipes gain the left-in-bowl flag only. The verifier
  found the compute re-planning the coat budget once per person-confirmed
  dip (16 s at the editor caps) and the GET once per confirmed no-coat dip;
  the closer gave every M52 kind one compute-scoped plan keyed on exactly
  the rows the plan reads, invalidated by any cache write, proved exact by a
  seven-mode whole-corpus oracle. Forty-four rows, −2,060 kcal per batch, no
  status move, nine new coating holds.

- **2026-10-08 — matcher v60 (batch M61): fried doughs, fritters, rolls
  and falafel take an uptake (prep48 §2 M61; Q12; the live step L's
  records; built under the standing authorization; reach labelled
  pre-Q18).** A frying oil whose recipe fries a named product (pakoras,
  lumpia, falafel, doughnuts, struffoli, a bare batter or dough) now
  carries the oil that product absorbs, read from the USDA record for its
  class on the raw mix before the oil (the dipping sauce and the glaze
  excluded). Figures decided by the owner from the planner's verified
  arithmetic: the pakora, egg roll and plain fritter records by the
  design's formula (the latter two flagged stand-ins for lumpia and
  struffoli); the yeast doughnut derived by a protein balance on its own SR
  doughnut record, because both FNDDS doughnut records list no oil input
  and the design's fallback would give nothing; the falafel derived by a
  carbohydrate balance on the SR home-prepared record, because the FNDDS
  falafel lists a whole cup of frying oil as an input (a 60 % reading that
  is the medium, not an uptake). Beyond the design, disclosed and pinned: a
  roll takes its figure only when the mix counts a pork, beef or chicken
  row (the meatless record was never read); a dough reads the yeast
  figure only with a yeast row, else the fritter; the verifier found M61
  opened the shipped matches GET's quadratic re-planning to a new shape
  (636 s at the editor caps), so the GET now plans once per request on
  both its paths and the skin sentences are read once per recipe, with
  cost pins. Five rows, +5,107 kcal per batch, no status move.

- **2026-10-08 — matcher v59 (batch M60): the bone-in turkey breast, a peel
  written in the steps, bacon that drips (prep48 Y + P7a + P7b; Q14 a,
  Q15 a; built under the standing authorization; P7a and P7b reach
  labelled pre-Q18).** ATK's bone-in turkey breast reads a figure derived
  from USDA AH-102 (the breast's meat and skin, 87 % of its 33 of 43 parts
  of the breast-plus-rib retail cut, 66.8 %) in place of the chicken class
  figure (eight rows, +2,319 kcal); a produce line whose tail prints no
  prep word reads the record's peeled figure when a step pares it (three
  rows, −351 kcal); bacon laid over or wrapped around a food and then
  baked, roasted, grilled or broiled keeps no fat (two rows, −1,275 kcal;
  the oven-fried bacon waits for its missing steps, Q18). Deviations from
  the design, disclosed and pinned: a line saying "unpeeled" never takes
  the step read (the shipped "never unpeeled" promise); the drip rule is
  recipe-wide, as bacon's kept-fat signal is; the paring and bacon readers
  were rebuilt as one-pass token scans with per-recipe memos after the
  verifier measured the first build at seven seconds a line at the editor
  caps; a synthetic whole-bird line on the breast record now reads AH-102's
  whole turkey rather than the deleted class figure. One figure lands
  0.01 off the design's (rounded replay grams). The design's Q14 miscounted
  the recipes that cut the back away (five of eight; the corpus says six),
  corrected in API.md. Thirteen rows, +693 kcal per batch, no status move.

- **2026-10-08 — matcher v58 (batch M59): the frying oil the steps keep or
  rinse off, and a battered vegetable's uptake (prep48 C + F1 + D; Q13 b;
  built under the standing authorization; reach labelled pre-Q18).** A
  frying oil's "reserve N tablespoons frying oil" is a kept part only when
  a later sentence heats the reserved oil (two recipes); the ¼ cup
  fish-and-chips tosses with its fries and then drains and rinses is not
  eaten (CP9's rinsed-cure precedent, 0 g); the fried cauliflower's read
  uptake scales to the carbohydrate its ingredient group holds against the
  FNDDS recipe's batter (c_b 0.40 from the six read breadings), flagged
  "derived". Deviations from the design, disclosed and pinned: F1 sits
  where the engine reads a frying oil's eaten part, not in the fat's
  one-sentence pour-off reader (the kept part is the line's "plus ¼ cup",
  not a sentence); F1 matches no food — the step stands in for the tossed
  one (0255's rinse names none); its basis names a kept pour-off beside the
  uptake and never the rinsed part; D reads a batter left in the bowl (M58
  W) at its whole line grams on every path (the plan writes those rows
  `discarded`, so the stored row read nothing after the first compute — a
  non-idempotent compute the verifier found; no corpus row reaches it). Two
  figures land 0.01 g off the design's (rounded replay grams, as for v57).
  Four rows, −578 kcal per batch, no status move.

- **2026-10-08 — matcher v57 (batch M58): a batter left in the bowl joins
  the coat budget (prep48 W + S; Q8, Q10; built under the standing
  authorization; reach labelled pre-Q18).** The M50 Q21 lines reached
  through the dip word "batter" are now parts of M52's coat budget at one
  fraction per mixture, battered shrimp on its own FNDDS fried-shrimp figure;
  glaze and confection coats stay whole (negimaki's flag states its printed
  split). Kept additions, disclosed and pinned: a person's Confirm of a
  batter line keeps the plan's grams and is written `discarded` (the shipped
  Confirm rule for coats); a batter part below the confidence gate is left
  out of the carbohydrate sum (no corpus row reaches it). Three pins land
  0.01 g off the design's figures because the planner worked from rounded
  replay grams. Twenty-six rows (17 moving grams), −1,376 kcal per batch,
  no status move.
- **2026-10-08 — matcher v56 (batch M57): a strain of "the liquid" whose
  solids nothing uses (prep48 S1; Q19 NO; built under the standing
  authorization; reach labelled pre-Q18).** The one strained-solids case
  M50's readers missed: "strain the (braising/cooking/poaching) liquid"
  counts as the strain only when no later sentence uses the solids. Kept
  deviations, disclosed and re-measured: the arm is its own regular
  expression (a shipped name collision; the guard and the never-null scan
  need it); a 'solids' widening is an equivalent mutant by construction
  (the guard includes the strain sentence), re-spelled and killed. Four
  rows, −591 kcal per batch, two recipes' kcal per serving; the short ribs
  land at +14.3 % against the calibrator (the prunes stay counted by the
  recipe's own words).
- **2026-10-08 — matcher v55 (batch M56): meat records at the right animal,
  cut and fat level (prep48 Q1–Q7; built under the standing
  authorization).** Kept deviations, each disclosed and re-measured: (1)
  the rack of lamb's record 174414 has no cached detail and the engine would
  have fetched it (one request, the recipe blocked), so a narrow
  `ah102MeatsOnHit` reads the AH-102 row from the search hit for that key
  alone (the broad form broke a v11 pin and three goldens); the rack counts
  on the hit's nutrients until its detail is read at the live step; (2) the
  verifier found two DOMESTIC lamb rib records cached (SR 174377 at 342
  kcal/100 g, 1/8" choice; 174321 1/4"), contradicting the design's premise
  that none was — they sit only in unrelated answers, so M56 stands on the
  Australian 174414 as decided and the live step gains a named search and
  detail to let M63 decide the rack's record (+44 % on that row if domestic);
  (3) R1e's rank words tie Foundation 2646168 with the tenderloin 2646169
  at 1.0 and FDC's order breaks the tie (pinned; the known FDC-order
  ceiling); (4) the verifier's round-4 finding was two comments claiming
  facts the cache contradicts — fixed by hand as worded. The library moves
  −3,992 kcal per batch on 26 rows, grams unchanged, no status move.
- **2026-10-08 — Q18 SKIPPED for this session (the owner: the focus is the
  matcher, not corpus completeness).** The extraction left 269 of the 403
  subsections that carry ingredient lines (in 160 host recipes) and 26
  whole recipes without their direction paragraph, although the EPUB prints
  it (the pupusas' Curtido: "Toss slaw, then drain" is in the book, not in
  the YAML). This is a corpus-completeness gap, not a matcher defect: no
  step-reading rule can fire inside such a section, so its lines count on
  the ingredient data alone. The batches proceed unchanged, each
  step-reading commit labelled "pre-Q18"; future audit samples mark lines
  in step-less sections "no steps in the corpus" so they are not scored as
  engine errors. Reopen when the corpus is re-extracted (the guards of
  design_v2 §1 Q18 apply then).
- **2026-10-08 — the prep48 design pass on audit 3's patterns
  (`.claude/diag/2026-10-08/prep48/design_v2.md`; five planners, a critic
  with 16 findings all folded) — the owner questions DECIDED under the
  standing authorization, every one as recommended except Q18, which is the
  owner's:** Q1 strip steaks and the top loin roast on Foundation 2727572
  (a); Q2 brisket on the raw flat 168743, pomegranate|0 flagged as a
  stand-in for its printed ¼-inch cap, the trim-depth item deferred; Q3 the
  rack of lamb on 174414, listed as a gap; Q4 thighs stay Foundation; Q5
  the boneless center-cut pork loin on Foundation 2646168 (a); Q6 one
  search for a lean-and-fat top sirloin; Q7 "fat caps removed" → 171751,
  contingent on Q1 (a); Q8 batters budgeted by carbohydrate, battered
  shrimp on 2706364; Q9 read FNDDS "Breading or batter" first, then the egg
  dips, the held-coat dips (H — a one-way door, taken: a dip of a held coat
  is held) and the crumb figure together; Q10 glaze and confection coats
  stay whole; Q11 read the crab-cake record; Q12 the fried-dough uptake
  with 14 named requests and every conditional request named and approved
  before it is spent; Q13 no C2 oil on the browned-then-baked rolls, the
  cauliflower scaling on O5 only and flagged derived, the shell-on shrimp
  keeps the squid figure; Q14 the bone-in turkey breast at 66.77 %, derived
  from AH-102 items 2591 and 2593 (the breast's 33 of the breast-plus-rib
  43 parts × 87 %), the back not counted; Q15 bacon draped over or wrapped
  round a baked or grilled food takes B1's cooked part with no kept fat;
  Q16 the 8-inch pita only on a printed 8-inch weight (one record read);
  Q17 leave the unsourced prep losses; Q19 NO 'prune' in the strained
  heads (the corpus says they melt into the sauce); Q20 the 51 below-gate
  rows (36 recipes partial on one each) are a later item. **Q18 — DEFERRED
  TO THE OWNER:** re-extracting the direction paragraphs of 269 subsections
  (160 hosts, 152 person rows) in the Recipe Extraction project, with the
  critic's guards (a dry-run diff proving every ingredient line byte-equal;
  a pin that the person rows survive; its own attributed replay); until
  then every step-reading batch is labelled "pre-Q18". Build order: M56
  meat records → M57 strained liquid → M58 batters → M59 reserved and
  rinsed oil and the cauliflower → M60 turkey breast, step peel, bacon drip
  (all zero requests, −5,844 kcal in all) → the live step L (23 named
  requests) → M61 fried doughs → M62 dips and crumbs → M63 pita, crab cake,
  sirloin. Not a defect, closed: the EVOO energy fallback; held two-part
  bacon rows do enter totals.
- **2026-10-08 — BLIND AUDIT 3 on the deployed v54 library (snapshot 23;
  `.claude/diag/2026-10-08/audit3/report.md`; 272 lines drawn from the
  prep47 batches' reaches plus controls, two blind auditors per line and an
  adjudicator per chunk; 25 NEW recipes recomputed by hand).** Counted food
  WRONG 1 of 212 (a beef top loin roast on the pork top-loin record); once
  the bacon stratum is set aside (a sampling artefact: the blind sheet showed
  the two-part rows' raw record, not the cooked bacon and grease the engine
  counts — re-costed on the parts, 7 of 10 within 1 %), state WRONG 1.5 %,
  should-have-counted 4 %, mass LOW 5.7 % and HIGH 11.1 %; the alcohol
  (40/40), shellfish (7/7), density and portion lines carry no mass fault;
  discards right on 38 of 40. Ranked patterns by kcal: P9 wrong cut or fat
  level on four meat records (−2,084: pork for beef; "lean only" for a
  trimmed strip steak and a blade roast; the frenched lamb record); P1 the
  M50 Q21 lines flagged "excess left in the bowl" counted whole — 13 of 16
  HIGH at 1.9× (+1,355); P3 deep-fry oil at 0 on fritters and wrapped rolls
  (−1,226); P4 four uptake percentages off; P2 all eight bread and panko
  crumb coats LOW at 0.44× (the USDA breading ratio against the auditors'
  pressed layers — a USDA-vs-judgment gap); the turkey-breast yield 0.61
  8 % low on four lines (inside tolerance, −1,173); P7 printed weights with
  a printed prep loss. Calibration on the 25 new, batch-heavy recipes:
  median |diff| 8.7 % (51 kcal a serving), the engine +4.9 % high (14 high,
  11 low), driven by meat fat-level records, strained solids the hand count
  excluded, and the whole-counted wet coats. Not a defect: the EVOO record
  748608 carries no energy nutrient but the engine's fallback counts 9 × its
  fat (843 kcal/100 g) on all 251 rows. NEXT: the prep48 design pass on
  these patterns (five planners, a critic), then batches on snapshot 23
  against the v54 rows.
- **2026-10-08 — RE-CALIBRATION after the prep47 series (audit 2's 25
  hand-computed recipes against the v54 replay on snapshot 22;
  `.claude/diag/2026-10-07/recalibration_v54.tsv`).** Median absolute error
  per serving 6.3 % (v46) → 2.7 % (v54) over the 25; like for like (without
  R12 and R15, whose hand figures are of a different dish) 6.3 % → 2.2 %,
  mean 13.9 % → 4.9 %, signed mean −3.7 % → +1.0 %. The design forecast
  2.7 % / 9.6 % / 0.0 %; measured 2.7 % / 9.8 % / −0.3 % on the 25. The
  largest closures: the plum pie −72.7 % → +1.3 %, lemon meringue −44.9 →
  −1.0, the crispy Thai eggplant −45.9 → −3.9, panna cotta −16.5 → +1.8,
  the beer-can chicken +13.1 → +0.1, salade lyonnaise +22.1 → −9.3. Left
  as ruled: R03 +14.1 % (the optional salsa counted by the ruled practice
  for optional lines with an amount), R06 +26.1 % (the satay marinade the
  hand count took at a share; the engine counts it whole, flag only), R15
  +51.2 % (the rice the hand count left out of "Red Beans and Rice"), R12
  (the hand figure is the plate, the engine's the sauce). Eleven of the 25
  are within 2 %.
- **2026-10-08 — matcher v54 (the Q25 alcohol batch): ethanol energy
  reduced by USDA retention factors read from the line's cooking shape
  (design_q25_v2.md; the owner's decisions Q-a..Q-h of 2026-10-07; built
  under the standing authorization).** Energy-only: no record, grams,
  status, bucket, hold, child or part moves. OWNER CONFIRMATION at the gate
  (design §0; closer 1's ruling, the verifier's round 1): the fixer stopped
  with 4 of 255 rows off the amended table, and five rows are amended from
  the corpus text by the brief's own rules — shrimp-scampi|5 85 (Q-f's exact
  shape, left off the Q-f list), modern-beef-burgundy|9 17.92 (the split
  weighted volume by volume), broiled-chicken-with-gravy|11 40 (the stock is
  strained into a bowl before the roux), strawberry-rhubarb-pie|5 35 (the
  55-minute bake at the range's low end), summer-peach-cake|1 the 29.0 %
  split — net −17.8 kcal per batch; beef-wellington|14 and the
  tenderloin stuffing stay at the table's 85 (a roast taken to rare never
  simmers; the layer-into-bake precedents are dishes baked bubbling or set;
  roundings err toward more kept). The final table is archived as
  prep47/q25_factors_v54_final.tsv. The library loses 14,584 kcal per batch
  on main rows (sections −1,094; parents −1,042) across 201 recipes, kcal
  per serving only; the largest −132 a serving (daube provençale). Noted:
  mahogany-chicken|2 (held) reads 56 minutes where design P35 said 55, the
  same 35 %; one equivalent mutant stated (a clause no corpus row reaches).
  Closes the prep47 series: M53, M48, M47, M50, M49, M51, M55, M52, Q25.
  NEXT: re-calibration against audit 2's hand figures, then a second blind
  audit, then the deferred widenings (the pour-off window, marbella's oil
  binder, D5's spelling, the kombu record).
- **2026-10-08 — matcher v53 (batch M52): coats and frying-oil uptake on
  the READ FNDDS figures (prep47 Q2 (a), Q3 (a), Q24 (b); built under the
  standing authorization).** RE-RULES CP9 Q2 and the 2026-10-03 (1) held
  dredges, and amends the discarded-media zero for frying oil. Every k and u
  is the figure of p3_read_figures.md (the inputFoods read at M53/M55 with
  a protein-conservation raw basis); the SR analytical shapes stay derived
  and are flagged so. OWNER CONFIRMATION at the gate (closer 1's ruling,
  the verifier's round 1 D2): the brief's Q24 gate said "exactly four oils
  plus two cascade rows" but the data gives FIVE oils and ONE cascade row —
  best-chicken-parmesan|19 meets the trigger as worded (coated cutlets
  browned in ⅓ cup oil) exactly as chicken-katsu does, and
  easy-salmon-cakes|0's panko is not a shipped dredge (and would land at
  the same grams held); the trigger is the rule, the design's list was a
  search result. Other kept deviations, each disclosed: budgeted coat rows
  are written `gram_source: discarded` so the recompute finds the plan's
  rows (grams unaffected); easier-fried-chicken|8 reads C2 by the last-cook
  rule (45.60 g, not P3's C1 82.0); fish-and-chips|1 lands a different oil
  record on a fresh DB than in the snapshot (the uptake the same). The
  library gains +18,400.6 kcal per batch on 70 rows; 16 recipes complete
  (1,006 → 1,022); the coating holds fall 51 → 20. Unpinned because no
  corpus row reaches them: the wing coat k 5.66 and eight record fields no
  flag prints. DEPLOY FINDING: the live DB still carried snapshot 20's
  caches (never seeded with snapshots 21 and 22) — the M47 sibling reads and
  every v53 coat figure need those details, so the live caches are seeded
  from snapshot 22 (INSERT OR IGNORE, the key untouched) before the v53
  sweep; the v49–v52 sweeps ran at 0 requests on search-hit nutrients where
  a detail was missing, which the bucket comparison cannot see — the v53
  sweep's full recompute settles every row on the detail figures.
- **2026-10-08 — matcher v52 (batch M51): references with no amount, server
  + app (prep47 Q8, Q8b, Q9, Q22, Q15 (iii); built under the standing
  authorization; both copy deltas approved 2026-10-07).** RE-RULES prep41
  A3 (a) and CP3 for these lines: a served-with reference is accounted (0 g,
  the label says "Served with {name} — not counted."), a whole-batch
  reference routes at share 1.0 flagged, a prose variation routes to its
  base flagged. Kept deviations, each disclosed and re-measured: (1) D7's
  title rule is served by the shipped resolver order's own served-with
  answer, not a marker arm (no corpus line could test one); (2) the
  served-with `name` is the first alternative, as the mockup prints it;
  (3) the group headings of a recipe with a reference fold into its hash
  (SW reads CONDIMENTS) — no library hash moves today; (4) RA1 needed no
  code (v49's rank-as; WB makes the coulis a child, so its line is read).
  The verifier's round 4 found two LOW documentation defects — the
  matcherVersion doc entry inverted the amount scope of PV and D7 (PV
  applies to lines WITH an amount; D7 with or without), and API.md labelled
  Foundation 2512381 "SR" — fixed by the owner by hand as worded, comment
  and docs only. The library gains +7,113 kcal per batch on 5 main rows and
  11 new section rows (sections 140 → 143); 9 recipes complete (997 →
  1,006); the partial-with-nothing-to-review count is 0. Noted: a PV
  answer can move only when a host's section is added or renamed (the
  shipped resolver-index class); a person's typed share of 1 on an
  amount-less routed line carries the WB flag.
- **2026-10-07 — matcher v51 (batch M49): the bacon package and fat poured
  off to a stated amount (prep47 Q4 (b), Q19 (a); built under the standing
  authorization).** RE-RULES Y11 (2026-10-06 "bacon keeps 0.403") — the
  cooked yield is USDA AH-102 item 1981's 0.33 (18–43) — and v40's "the
  wider bacon lines a person's", amended by the slice weight only (28 g,
  FDC 168277's slice; thick-cut 35.44 g, the median of the corpus's three
  prints, flagged; Canadian 28.5 g). Kept deviations and owner items, each
  disclosed and re-measured: (1) a kept amount is weighed as the library
  weighs a line of that amount (1 tsp oil 4.53 g, 1 tbsp 14.00 g), so two
  pins land 4.53 / 23.07 against the brief's volume-scaled 4.7 / 23.3
  (≈ 2 kcal); (2) the pour-off cap reaches 4 browning oils, not P1's 7:
  skillet-jambalaya|2 is right uncut (its other 3 tsp go in after the pour-
  off); crispy-skinned-chicken-breasts|2 sits outside the design's window
  (oil in at step 2, pour-off at step 4; widening would take −168 kcal —
  LEFT, a later widening if wanted); chicken-marbella|12's "Heat oil"
  binds neither of its two oil lines (a group-aware binder could cut it,
  −41 kcal — LEFT: uncut errs toward counting eaten oil); (3) a non-whole
  piece weight of 10 g or more prints its figure in the basis (2 rows,
  basis only). The library moves −2,328.5 kcal per batch on 35 rows, no
  status, hold or bucket move; M50's four cured-pork rows byte-equal.
- **2026-10-07 — matcher v50 (batch M50): discards and partial use (prep47
  Q16, Q17, Q18, Q20, Q21, Q7's flag; built under the standing
  authorization).** AMENDS the 2026-09-28 "poured-away media HELD" ruling:
  strained solids and removed whole aromatics are 0 g, flagged (CP9 Q4's
  partial pour-away stays HELD). Kept deviations, each disclosed and
  re-measured: (1) cuban-style-black-beans-and-rice|4 and |5 are
  PARTITIONED (178.50 g, 1 of 4 halves; 75.00 g, 1 of 2) rather than the
  design's "at 0" — the corpus text under the Q18 count-partition ruling,
  the verifier concurring; (2) sprig lines are not skipped: a 0 g sprig row
  in a strained pot or a discard moves from `unmeasured` to `discarded`
  with the M50 basis (≈ 40 rows, 0 kcal); (3) Q21's flag follows P1's
  "excess egg/batter/glaze" spelling — 18 lines in 9 recipes; the same
  breading shape without the noun ("allowing excess to drip off", about 15
  to 18 recipes) stays counted unflagged — a later widening if wanted, 0
  kcal; Q7 flags 4 recipes (beef-satay prints no removal sentence); (4) the
  Q18 basis is the design's flag text; (5) the gnocchi figure reads the
  potato detail's carbohydrate (551.32 g; a cold line would read 550.43);
  (6) french-omelets|2 not built (the design dropped it). The library moves
  −14,714 kcal per batch on 333 rows (203 zeroed, 117 flag or basis only),
  5 recipes complete → partial for holds a person must answer, 6 new
  holds. Noted for later: nikujaga|1 kombu leaves the check queue at 0 g on
  a wrong below-gate record; a person-decided 0 g row on an M50 line reads
  the shipped "poured away" text. Environment: the ATK corpus checkout
  carries another session's uncommitted removal of the dessert tags (HEAD
  has 214 dessert tag blocks, the working copy none) — 28 tag tests fail on
  the live corpus on any tree; the gate ran the suite on a clean archive of
  the corpus repo's HEAD; not M50's and not touched.
- **2026-10-07 — the owner approved the two-part-row role copy delta
  (`docs/mockups/v49-two-part-rows-copy.html`, "i approve M51"):** the
  headers and part suffixes ship verbatim — bacon unchanged; zest and juice
  "matched to two records, the zest and the juice:" with " · the zest" /
  " · the juice"; a can drained and a can kept with its liquid "matched to
  two records, drained and with its liquid:" with " · drained" / " · with
  its liquid"; any other pair the plain header. Keyed on the part's `role`
  from the wire. Rides with M51's app half (one app commit for both deltas).
- **2026-10-07 — matcher v49 (batch M47): records and published figures
  (prep47 Q5, Q6, Q11–Q15, Q23, Q26; built under the standing
  authorization).** Kept deviations, each disclosed and re-measured: (1)
  'jarred hot cherry peppers' reads its record by RANK-AS, not the brief's
  rewrite — as a rewrite key the phrase broke the rewrite-target stability
  invariant for the four Thai-chile rewrites that read that cached answer,
  so those four became rank-as reads with the same landing (byte-identical
  rows); a person's "Search live" on a Thai chile row now re-asks the
  pickled answer, as 'thai' and 'green thai' already did; (2) the Q23 veto
  reaches 8 rows (5 curry paste, 3 Old Bay), not the 3 section rows the
  brief named — P6's measured reach; (3) the tapioca density rides the
  shipped precedence (a key outside `_recordFirstDensities` outranks the
  record's own cup) — the fixer's report named a third set that the final
  tree does not have, caught by the pre-commit symbol grep; (4) the kiwi "large" flag uses P6's wording (the brief
  gave none); (5) the `in_shell` hold has no corpus vehicle after v49 —
  tests and the rules contract sample use a STATED synthesized "1 pound
  oysters, scrubbed"; (6) the APP changed in a "server only" batch: the
  two-record copy "matched to two records, cooked and drained:" is now the
  bacon's only (role `kept_fat`); a zest-and-juice or half-drained can row
  reads "matched to two records:" — an interim guard against a mislabel,
  not new copy; role-specific wording is a later mockup; (7) the owner's
  ruling on the open item: pasta-e-fagioli|14 sat below the gate at 0.0125
  after its sibling lifted the hold, so 'pasta such as ditalini' reads its
  own cached answer under "pasta dry enriched" (SR 169736, the right food,
  no flag): +841.41 kcal, 17/18; the batch lands 61 rows, +926.9 kcal. Noted for later: palak-dal|9 "15 curry
  leaves" on "Beef curry" (0.465, check) is outside Q23; two `withParts`
  guards (typed grams, held rows) have no real path and stay unpinned.
- **2026-10-07 — the owner approved the M51 references copy delta
  (`docs/mockups/v51-references-copy.html`, "i approve the M51 copy"):**
  the three new strings ship verbatim — the label's non-partial line
  "Served with {name} — not counted."; the whole-batch row flag
  "approximate (no amount on the line — the whole batch counted)"; the
  prose-variation row flag "approximation (counted as {base title}; the
  variation's changes are not read)". M51 builds the server and app halves
  in one run and ships them as two commits (the v44 precedent).
- **2026-10-07 — matcher v48 (batch M48): every printed weight range reads
  its midpoint (prep47 Q1 = (c), re-ruling checkpoint 9 Q5 "upper bound in
  parentheses, midpoint bare" and B2's 2026-07-28 "won't fix, upper bound
  intended"; built under the standing authorization).** Kept deviations
  from the brief, each disclosed by its author and re-measured by the
  verifier: (1) a spaced mixed number inside a parenthesis is folded
  ("(3 ½- to 4-pound)" → 3½; without it the regex read "½- to 4" and
  Pressure-Cooker Pot Roast landed at 2.25 lb — the only such line in the
  library, so the replay still moves exactly the forecast 200 rows); (2)
  the reversed-bounds guard lives in the one range reader, so a bare
  reversed amount, count or volume keeps the larger too (0 corpus rows;
  pinned on stated synthesized inputs); (3) the paren weight's bound token
  accepts an ASCII mixed number ("(3 1/2- to 4-pound)", as the editor
  prints it) — verify round 2's one defect, 0 corpus reach, closed with a
  pin; (4) **matcherVersion is 47, not 48**: the brief said "the v47
  commit's + 1" and the v47 commit kept 46 — from here the stamp trails the
  commit name by one, stated in API.md and the matcher doc entry (re-pinning
  the seasoning and chraime hashes for a cosmetic 48 was not worth a cycle).
  Known and left: "(1-1/2-pound)" (a HYPHENATED ASCII mixed number) reads
  1.0 lb — the reversed pair "1"–"1/2" keeps the larger — because the
  spelling is ambiguous with a range; no corpus line prints it. Deploy:
  the version bump stales every recipe; the zero-request sweep recomputes
  the library (185 recipes change kcal per serving, median −6.5 %).
- **2026-10-07 — M55, the live step for M52's figures, and the coat/oil
  figures RE-STATED on read FNDDS recipes (design_v2 line 404, critic F8;
  under the standing authorization for new live matches).** The M53
  `inputFoods` list COOKED meat for the chicken, beef and pork recipes (raw
  only for cod and shrimp), so P3's "raw food, coat, fat" could not be read
  off directly; the raw basis is now protein conservation between each
  recipe's named cooked ingredient and the raw record (USDA's own retention
  convention), and the coat's carbohydrate per gram (0.40) is read off the
  six recipes whose other inputs are cooked (0.397–0.401). M55 spent 20
  requests on a scratch copy of snapshot 21 (5 searches, one an HTTP 400 for
  a slash FDC rejects; 7 details with raw JSON — the baked breast and legs,
  the baked cod, the fried haddock, the fried cauliflower, the two skin-on
  fried records; the potato-chips raw answer, a bare SR pass-through) →
  **snapshot 22** (`.claude/diag/2026-10-07/snap22.db`, user_version 20,
  1,111 foods / 1,898 searches, key- and session-free; raw answers in
  `live55_raw/`); the running live total 117 → 137. The table is
  `.claude/diag/2026-10-07/prep47/p3_read_figures.md`: the chicken coats
  land on P3 to 0.02 (breast 5.73, thigh 6.10, wing 5.66 g carbohydrate per
  100 g raw), the beef coat rises (8.19 → 8.79), the fish and shrimp coats
  fall (17.55/23.7 → 15.38: P3 solved a 40 % batter as 77 % flour), the
  baked coats fall a little (chicken 3.63 → 3.18, legs 3.25 → 3.10, fish
  8.58 → 7.41; pork 6.42 → 6.61); the fragile oil figures move most: thigh
  9.5 → 7.11 %, beef 18.1 → 9.89 %, shrimp 23.6 → 15.38 %, cod 17.7 →
  15.38 %, the battered cauliflower 16.1 → 30.32 % (FNDDS's recipe is half
  batter by weight); skin-on parts stay 0 on a read fat balance (2705996
  adds 7 g oil per 100 g yet carries 17.2 g fat against 18.2–20.9 g in the
  raw skin-on legs the engine counts; 2705949's inputs are fast-food
  composites, no longer a basis). The SR analytical records (squid, fries,
  chips, plantains, tostadas) have no recipe and stay derived, flagged so.
  M52's brief (`scratchpad/batch17/v53_m52_brief.md`, archived) builds on
  the read figures only, with STEP ZERO = the M51 tree byte-identical on
  snapshot 22 (the one existing row on a new id, the broiled salmon's
  potato chips, kept its cached detail). Also written today for M51's app
  half: `docs/mockups/v51-references-copy.html` (the served-with label line,
  the whole-batch and prose-variation flags) — awaiting the owner's
  approval; the server half does not wait.
- **2026-10-07 — alcohol after cooking (prep47 Q25; the planner pass's
  design `.claude/diag/2026-10-07/prep47/design_q25_v2.md`; decided under
  the standing authorization):** an alcohol line's ethanol energy is
  reduced by USDA's Table of Nutrient Retention Factors, Release 6 (2007),
  food group 14, read from the line's own cooking shape in its recipe's
  steps — 85 % stirred into a hot liquid (code 5002), 75 % flamed (5003),
  40 / 35 / 25 / 20 / 10 / 5 % stirred in and simmered or baked 15 / 30 / 60 /
  90 / 120 / 150+ minutes (5004–5009); the non-ethanol energy (protein, fat
  and carbohydrate by Atwater) is kept; grams, records and statuses never
  move. The design's own questions: under 15 minutes reads 85 (no
  extrapolation below the table's first row); a cooking-time range reads its
  low end (a time, not the weight-midpoint ruling); the 70 % "stored
  overnight" row is unused (no line's printed minimum hold is overnight);
  covered braises and slow cookers read the open-pot rows (the table does
  not distinguish); vanilla extract stays out; the flag and basis strings as
  designed; the 45 % "not stirred, baked 25 min" row is dropped (no line
  reaches it; a pour-over reads 85); marinades, drained liquids and beer
  cans stay with the mass rulings. One decision AGAINST the design's
  recommendation: an alcohol stirred into a hot dish off the heat reads row
  5002's 85 %, not 100 % — the row's verbatim text is "stirred into hot
  liquid", and a published figure beats the safe side (seven lines, 66.5
  kcal in all). The transcription is
  `prep47/usda_retn06_alcohol.md`; the 16 alcohol records' raw answers
  (nutrient 221) came from the live step M54 (16 requests).

- **2026-10-07 — matcher v47, the sections-batch review fixes (the union of
  the dual-fleet review Runs 061 and 062; decided under the standing
  authorization; deviations kept):** (1) a person's section pick now keeps
  the section alive — the child set every reader shares is the engine's
  routes plus every decided pick whose host still carries the title; (2) a
  duplicate subsection title is refused on create, update, import and
  rescan alike (the brief had asked for a documented limitation on imported
  YAML; the validator is the import's and the scan's gate, and review B13
  forbids ingesting what the editor then refuses — kept); (3) a section's
  line that names its own host is a 0 g rule row with the new wire reason
  `self`, which the app shows as the raw code on a section's own sheet (7
  corpus lines, all in sections nobody routes to; the copy waits for a
  mockup); (4) bulk totals and counts count recipes only and the counts
  gain a `sections` figure — a scope whose only work is sections counts 0
  and the Settings button stays disabled for it (no label depends on such a
  section); (5) two recipes whose reference targets a prose section
  (lemon-meringue-pie, fresh-plum-ginger-pie) read stale once after this
  deploys, because their hash now folds the prose section — a zero-request
  sweep restores them; (6) client/server version skew across a deploy (an
  old browser tab picking a section with the pre-v44 payload) stays a
  documented gap: deploy both halves together and reload open admin tabs; a
  version handshake is a later design. No landing moves: the replay is
  byte-identical to v46.

- **2026-10-07 — standing authorization (the owner): "you can continue to go
  with your recommendations regarding the matcher unless there is a problem
  that you determine would really benefit from my decision … I am okay with
  you doing new live matches as needed."** From here, matcher design
  questions are decided on the recommendation and logged here as decided
  under this authorization, with the evidence; the owner is told in the
  report and can veto. Live FDC requests stay named in advance, spent on a
  scratch copy of the current snapshot, counted, with the raw answers kept
  where the cache would trim them. First use: the prep47 design's 27
  questions (`.claude/diag/2026-10-07/prep47/design_v2.md` §1) are all
  decided as recommended — Q1 ranges at the midpoint everywhere (re-rules
  checkpoint 9 Q5), Q2 USDA coat budgets per shape (re-rules checkpoint 9
  Q2), Q3 per-food frying-oil uptake, Q4 bacon at AH-102 item 1981's 0.33 on
  a 28 g slice (re-rules Y11), Q5 tapioca by ATK's print, Q6 zest plus juice
  as two parts, Q7 marinades flagged only, Q8/Q8b served-with references
  accounted at 0 g, Q9 prose variations routed to their base, Q10 partial
  pour-away kept held, Q11 shell-on shrimp and mussels at AH-102's shares,
  Q12 kiwi at FNDDS's fruit, Q13 raw leek and rhubarb records, Q14/Q14b
  canned-bean liquid, Q15 four record fixes, Q16 strained solids 0 g, Q17
  strained cured pork by the skim test, Q18 removed aromatics 0 g, Q19 fat
  poured off capped, Q20 kept parts counted, Q21 bowl leftovers counted
  whole, Q22 plated no-amount references at one batch, Q23 curry paste and
  Old Bay uncounted, Q24 shallow-fry oils with uptake, Q25 an alcohol
  retention planner pass authorised, Q26 halloumi flagged on Monterey. Build
  order as the design's §2: the v47 review fixes, the 9-detail live step
  (snapshot 21), then ranges, records, discards, bacon, references, coats.

- **2026-10-07 — option A's six failed answers (the owner: "go with your
  recommendations" on the six-row table):** stand-ins, each as recommended —
  mascarpone (no FDC record; three lines) counts as heavy cream 2346386,
  flagged; potato starch as cornstarch 169698, flagged; brown rice flour as
  white rice flour 790214 (the plan's own fallback), flagged — the gluten-free
  flour blend then completes and its two parents count it; nutritional yeast
  keeps FNDDS "Yeast" 2710005, now flagged; frozen cranberries read the raw
  cranberry record 171722 and frozen pineapple chunks the raw pineapple
  2346398, both unflagged (the same food, frozen). Built as matcher v46; the
  held library sweep follows it, then the re-calibration, then the
  evidence-gated dual-fleet review of the sections batch (a18da27 onward;
  the last fleet review was Run 060 on v29) and a second blind nutrition
  audit on a fresh, stratified sample (the first predates sub-recipe
  routing). Image thumbnails stay deferred by the earlier decision.

- **2026-10-06 — matcher v44, the server half built (deviations from
  `prep43/design_v2.md` §2, each disclosed by a fixer or verifier and kept):**
  (1) a child section not yet swept ROUTES with no stamp (the v41 F6 shape:
  the row reads its recipe stale and the stale sweep appends the parent)
  instead of the design's `section` rule row, which would have left the
  parent fresh at 0 g for good once the section computed (no child id for the
  readers' query, no stamp to read as underived); the wire reason `section`
  is therefore unreachable and a section with no ingredient lines answers
  `no_ingredients`. (2) The replay's `sectionsStale` is 13, not the design's
  0: the thirteen sections whose lines ask option A's unanswered queries keep
  a retry row, which RULE A reads as underived — the same rule every recipe
  obeys; it holds only until the owner spends option A (every parent is
  fresh, `staleAfter` 0). (3) A section key's stored totals are per batch
  (serving basis 1): the first build inherited the host's serves (verify
  round 2's V1), restored to P3 §3.4 at the one compute function. (4) The
  queue's credit under-promises: a recipe with an incomplete routed child is
  never credited by its own group (verify round 1's D2 — the gluten-free
  pizza while its flour blend waits on option A); 279 groups, the sum of
  `finishes` 72 = `finishable` 72. (5) Two app TEST files are re-pinned in
  the server commit because S14 (a) removed the three non-child sections from
  the shared golden the app tests read (the "a section stages nothing" pin
  moves to the app commit's section goldens); a third app pin, the C1 widget
  test's ham and chicken-pieces figures, was red since v43's golden move —
  that gate ran the server and salt_shared suites but not the app suite.
  Gate rule from here: a server commit that regenerates a shared golden runs
  the app suite too. (6) The server is NOT deployed to the local :8080 until
  the app commit: the shipped app gates a pick on `slug == null`, and a v44
  section candidate carries its host's slug, so an old app would store
  another host's whole recipe as the child. (7) The FK on the generated
  `host_id` is accepted by this Mac's SQLite 3.54.0; Debian bookworm's 3.40.1
  (the Dockerfile) is unverified and the trigger fallback unbuilt — the
  migration test runs on the deploy image before the first deploy. (8) Two
  new rule notes ("Reserved from the main recipe — no amount on the line,
  counts as zero" / "… counted in the main recipe's spice rub") are row text
  not on the S13 copy sheet; they go on the app mockup delta. The v44
  section of this document lands with the app commit, as v41's did.

- **2026-10-06 — the phase-2 package, part 2 (the owner: "go with your
  recommendations" on S1–S15 of `prep43/design_v2.md`):** a section becomes a
  recipe keyed `<host id>#<title>` in the same tables (migration 019; a
  retitle is a new key, the parent's pick then held with the old title
  named); only REFERENCED sections compute (140), with the live step's option
  A (at most 22 requests, named in advance, under the 2026-09-30 standing
  approval), the mascarpone search and the conditional brown-rice-flour
  search; the 23 zero-request reads and stand-in extensions and the 16
  normaliser-defect rules adopted; the citrus rule extended to a counted
  fruit; a "(recipes follow)" line lists the own sections no other reference
  routes to; a section pick is line-local; the marinade sections become
  pickable but a pick needs a typed eaten share; a bare count of one on an
  unmarked reference reads one recipe; section rows enter the review queue
  keyed to the host, their finishes credited to the parents routed to them;
  the nine new strings as designed, approved on a mockup delta before the app
  commit (`docs/mockups/v44-sections-copy.html`, approved the same day:
  "approved"); other hosts' sections outside the child set are not listed.
  Build order: v43 (the yields) first, then v44 (server commit, mockup delta,
  app commit, the live step).

- **2026-10-06 — the phase-2 package, part 1 (the owner: "go with your
  recommendation" on B1, then "go with your recommendations" on Y1–Y13 of
  `.claude/diag/2026-10-06/prep43/design_v2.md`):** two batches, the USDA
  Agriculture Handbook 102 yields first as matcher v43 (server only, zero
  requests), then sections as children as v44. The yields: chicken parts with
  the skin kept read the part's own raw yield (breast 74, thigh 70, drumstick
  63, wing 50 — items 584–586, 590) instead of the whole bird's 0.608; a leg
  and mixed pieces read figures derived from those by item 583's carcass
  shares (66.7, 69.8), flagged as derived with the leg-quarter caveat (the
  handbook has no leg-quarter row); breasts whose skin is discarded move to
  the Foundation skinless breast record at item 584's meat 65 in one step;
  whole chickens keep FDC's own 0.608 / 0.434; whole turkeys read 0.652 (the
  "12 lb and over" neck-and-giblets step 78/85 × the fryer-roaster carcass
  yield 71, item 2592), turkey parts their own rows (thigh 82, leg 75, leg
  quarter 71, skinned thigh 77, wings 43); the bone-in turkey breast stays at
  0.608 (item 2593's "Breast" is a breast without the back ATK's carries);
  produce prep losses on a printed weight (potatoes 81, apples 78 or cored 90,
  sweet potatoes 80, pears 78, carrots 82, onions 90, leeks 44, savoy 93,
  cauliflower 92, butternut 84, zucchini 93, summer squash 95, strawberries
  94), scallion parts on a piece read (white 37, green 59); bone-in beef, pork
  and lamb where the handbook names the cut (spareribs 0.58, standing rib
  0.82, fore shank 0.61, lamb rack 0.73 flagged as unfrenched, lamb foreshank
  0.70, cured spiral ham 0.70, fresh ham shank half 0.78 derived) with FDC's
  own refuse portions kept where they exist; bacon keeps 0.403. REVERSED, with
  the handbook's numbers in hand (the same morning's "keep 0.795" was made
  conditional on sourcing a part bone share): a skin-discarded thigh or leg
  reads the handbook's one-step meat figure (thigh 59, item 586; leg 57.1
  derived) from the printed weight, and the SR skin share is retired for
  chicken parts — Chicken Provençal's thighs 658 → 803 g against the blind
  auditors' 790. A person's pick of a meat-only record reads the meat figure
  (composition over the skin trip), pinned both ways.

- **2026-10-06 — canned beans (the owner: option (b)):** the drained share is
  read per bean from FDC's own can pairs, fetched in a five-request live step
  the same day (kidney 174285/175195: 266 of 436 g = 0.610; pinto
  174286/175201: 277 of 442 g = 0.627; the rinsed kidney record 175243 gives a
  cup figure only, so rinsing adds no factor) beside the chickpea pair already
  in hand (253 of 448 g = 0.565) — the result snapshot 18. The 22 canned-bean
  lines counted by the can's printed weight on a drained record take their
  bean's share, flagged; black, cannellini and navy beans, which have no cached
  pair, take the three pairs' median (0.610) flagged as such; a line that keeps
  the liquid ("undrained", "do not drain", "liquid reserved", "1 can drained, 1
  can undrained") keeps the can whole for that part. Not chosen: the chickpea
  share for every bean (a), or leaving the liquid counted (c).

- **2026-10-05 — the composite-row design (matcher v41; the owner: "go with your
  recommendations" on the ten items of `.claude/diag/2026-10-05/prep41/design_v3.md`
  §1.1):** a recipe pick never enters the item-key decisions and travels only by
  the explicit apply-to-all, its targets written as the person's own rows (a
  re-imported parent falls back to its engine default); `choose_recipe`,
  `nested_recipe` and `discarded_recipe` are LINE holds (groups of one); a
  reference row that stays a 0 g rule row until phase 2 drops out of the matched
  count and the label names it, out of the queue; the copy the mockup leaves open
  as the design writes it (parent kind pie/tart/quiche else recipe; no why-line
  on exact-title routes); the three reference marinades keep Q7's poured-away
  meaning under their own hold code `discarded_recipe` (Skip, Confirm, Choose a
  recipe — typed grams need a food) rather than the literal `discarded_medium`;
  a Confirm keeps the flags that state a fact (the bacon rendering, "child is
  partial") and clears only the default-dough flag; the three un-noted
  single-crust lines are HELD `choose_recipe`, not routed on Foolproof All-Butter
  as plan.md §2 counted (the book's own links name a section) — R1 therefore
  routes 13 lines, not 16; buffalo-wings' blue cheese dressing is held
  `choose_recipe` (missing) instead of plan.md's silent rule row; the three
  unmarked own-section references (a cilantro sauce, a tapenade, harissa) wait
  for phase 2; a food pick is accepted on a reference line whose printed
  alternative carries an amount, weighed on that alternative and keyed on the
  row's own item key (three lines), refused where it carries none. Also
  recorded: R3 (an unrouted reference makes the label partial) moves 87 complete
  recipes to partial on the v40 replay, not plan.md's "about 60", which read
  snapshot 16's stale stored labels; 51 of them have nothing to review until
  phase 2.

- **2026-10-05 — the edible-yields live step, spent (13 requests on a scratch
  copy of snapshot 16, the key attached read-only and deleted after; the
  result snapshot 17):** the plan's conditions decided every item. The
  search for a meat-only broiler ranks SR 171052 first, whose own
  ready-to-cook yield is 197 g a pound (171447's meat-and-skin figure is
  276 g), so the whole-bird and pieces skin lines can move to it; the SR clam
  record publishes "lb (with shell), yield after shell removed" 68 g, so the
  six clam lines bought by weight can count. Not enabled, by FDC's own
  answers: the skinless breast record publishes no half-breast portion
  comparable to the skin-on half (its "piece" is 272 g against a 145 g half
  breast), so the breast lines stay at the bone yield; the turkey leg and
  wing publish ready-to-cook shares (105 g, 33 g; the cached breast 146 g)
  but FDC has no raw meat-and-skin back or neck record and the meat-only
  ones publish no share, so no bird yield can be summed (the three parts
  alone are 0.626) and the interim 0.608 stays; the mussel record publishes
  no with-shell portion, so the five mussel lines stay held; the chickpea
  pair (253 g "can drained"; 448 g "can (total can contents)") names no can
  size, so the plan's same-can condition is undetermined, the other bean
  pairs were not fetched and no bean line changes — an open question for
  the owner (0.565 drained ÷ whole if the same-can reading is accepted on
  manufacturers' drained weights). Version naming: the enable batch is
  matcher v40; the composite-row batch the mockup calls v40 ships as
  matcher v41.

- **2026-10-05 — the v40 composite-row mockup (the owner: "go with the
  recommendations"):** all five open questions as recommended. The
  `choose_recipe` hold gets its own queue chip (its fix is a recipe, not a
  USDA food); a person's Confirm on a defaulted dough clears the
  approximation flag; no "count as rendered" action in v40 for the wider
  bacon lines (oven-fried bacon, quiche Lorraine, carbonara — typed grams
  correct them); section candidates are listed but not pickable until phase
  2; the label's "Includes N recipe" line is shown to members too. The
  mockup (`docs/mockups/v41-composite-rows.html`) is the specification for
  the v40 build.

- **2026-10-05 — the edible-yields plan (the owner: "go with your
  recommendation on the edible yields batch", then "go with your
  recommendations" on the plan's nine items):** the blind accuracy audit
  (`.claude/diag/2026-10-05/audit1/`) found the engine's food choice right
  and its mass high where a line's weight is what was bought rather than
  what is eaten; bone-in cuts at gross weight were 83 % of the sample's
  calorie error. Two earlier rulings are REVERSED by this one: checkpoint 6's
  #11 and #5 (meats and birds at gross weight, approximate; turkeys gross)
  become class edible yields from FDC's own refuse portions, flagged; and the
  2026-09-27 #9 ruling (no sub-recipe routing) becomes phase-1 routing of
  "1 recipe X" references to library recipes in v40 (variations still never
  routed). The nine items: Q1 the per-class yield table in full, keyed on
  the matched record (pork bone-in chops 0.662, pork ribs 0.653, pork
  bone-in roasts and hams 0.758, beef bone-in rib roast 0.758, chicken and
  turkey parts 0.608, whole turkey 0.608 interim, bony beef/lamb/veal
  0.657, oxtails 0.564; either-bone steaks and ham hocks stay gross); Q2 no
  refuse-sibling map; Q3 five shellfish lines un-held (per-piece mussel and
  oyster meat, shell-on shrimp eaten whole, two live lobsters at FDC's
  one-lobster portion), thirteen stay held; Q4 skin removed in the
  directions → the cached skinless thigh and leg records at the SR meat
  share (0.795, 0.770) stacked on the bone yield, the breast and whole-bird
  cases after a three-request live step; Q5 rendered bacon and pancetta as a
  two-part row in v40 (cooked at 0.403 plus the kept fat as bacon grease),
  the wider bacon lines a person's; Q6 only the two ATK-printed prep losses
  (a peeled banana 115 g; drained canned tomatoes × 0.54), a cited USDA
  yield table acceptable later; Q7 sub-recipe routing phase 1 with a mockup
  first; Q8 canned coconut milk on the SR record, unflagged; Q9 the SR
  records' own size portions for small and large onions, carrots and
  tomatoes, the plum tomato at 62 g, unsized onions later. Build order: v39
  part 1 at zero requests, then a live step of nine to eighteen requests,
  then v40.

- **2026-10-04 — the review queue (the owner: "option two — make as many things
  accurately auto mapped as possible", then "go with your recommendations" on the
  approval table):** the engine-side queue lines are swept by the engine where a
  cached answer names the right food or a sourced figure exists; the held lines
  stay a person's call. Approved: 24 right-record lines; 53 flagged stand-ins
  and figures on existing precedents; the six asks (canning salt counted on
  table salt; a sea scallop 34 g flagged; nonpareils at sugar's density flagged;
  crème fraîche on heavy cream flagged; ya cai on salted mustard cabbage
  flagged; farro searched before a label); all 30 requests; a class rule
  counting 14 zero-nutrient flavourings as 0 g. Left for a person: 49 lines
  (foods FDC lacks, discarded infusions) and two corpus typos to edit by hand.

- **2026-10-04 — the portobello cap (the owner, "go with option 1"):** spend two live
  requests for FDC's own per-cap figure rather than a reference figure or no
  grams. Spent the same day (the SR raw portabella record and its detail: 84 g a
  piece); built as v35. Also 2026-10-04 (the owner): there is NO production host
  and never has been — every run so far was local development on this machine;
  the first real run uses the swept snapshot as its database, locally, with the
  one exit-review finding an ordinary sweep reaches (an engine line's good match
  overwritten by one transient failure) fixed first; the other exit-review
  findings stay deferred.

- **2026-10-03 (night) — v33's two follow-ups (the owner: "the narrow version for
  both lists"):** (1) the four fried dredges the survey reads with no excess
  sentence (0288, 0149, 0525, 0042's panko) STAY HELD by the frying ruling — no
  change. (2) A coat layer outside the head set (nuts, cheese, crackers, chips,
  Melba toast) is held only when the same recipe already holds a dredge (or its
  directions leave an excess of the coat) AND the coating step names the layer
  in the coat's dish or with its crumbs; cheese in a filling or a sauce, nuts in
  a filling, chips on the side and a crust with no excess stay counted; a row
  with no food gets no hold. Built as v34 (eight rows: the brief's six plus the
  Parmesan stirred into the held crumbs of 0407 and 0416, judged within the rule).

- **2026-10-03 (evening) — the dredge-reach ruling (the owner, on the survey's
  option 1):** a reachable coating line (flour, starch, crumbs or panko at a
  quarter cup or more, plus the bread or crumbs of the same coat) is HELD
  whenever the directions leave an excess of the coat, in every cooking class
  (sautéed and baked included); a coat wholly eaten (a toss, a binder, a
  pressed-on crust with no excess sentence, a batter) is counted; no blanket
  coating fraction. The checkpoint 9 frying ruling stands as a sufficient
  condition (no held dredge is un-held). Left for the owner: the four fried
  dredges the survey reads as leaving no excess; the coat components outside
  the head set (nuts, cheese, Melba toast, saltines, chips). Built as v33.

- **2026-10-03 — after Run 060 (the exit review): the engine loop STOPS at v29;
  the effort moves to accuracy.** Run 060's engine findings are deferred (none is
  reached by the corpus or a healthy sweep). The same evening the owner ruled the
  open accuracy questions ("go with your recommendations, including the sourced
  lasagna figures"): Q6 (a) a corpus-printed VOLUME counts as a printed weight
  (ginger 8 g/inch, chipotle 4.6 g/pod, orange zest strip 0.8 g/inch, flagged);
  (b) ginger 8 g not 6; (c) counted whole spices get per-piece reference figures
  flagged approximate; (d) star anise on anise seed, flagged; (e) ancho stays on
  FDC's 17 g; lemon zest strips 0.8 g/inch; lasagna figures SOURCED from
  manufacturers' box specs (17 g a no-boil sheet, 25 g a curly noodle); a
  scallion bunch 7 × 15 g; lemongrass 10 g a stalk (reference); dried jujubes
  and the per-inch mild chile stay at no grams. Q7: the bone-in group built now
  (v30); the eight small groups and the anchovy-paste figure approved; Spanish
  chorizo only on the real dry-cured record (one live request — the cached
  record is fresh Mexican chorizo); the misc group after a full read (35 keep,
  5 small modifications, 0 reject). R2: dredges stay held, no blanket fraction.
  The dredge REACH (sautéed, baked) is NOT ruled: a zero-request survey per
  class first, then the owner rules per class. R4: 0488's poaching set is held
  as a part-kept medium like 0129. 0042's two eaten tablespoons of oil count;
  0288's quarter cup of pan-fry oil and 0674/0675's fritter oil are held
  ambiguous. Air-fry stays a non-frying verb; shimmering/smoking stays
  non-evidence. The live step is spent by the owner on a scratch copy under the
  2026-09-30 standing approval, every request counted. Constraint recorded: the
  owner cannot weigh ingredients — figures come from manufacturer specs, FDC
  portions or the corpus, or the line stays at no grams.

- 2026-07-14 — Backend must be deployable as a Docker container (user):
  already covered by P7 single-container design; noted ARM multi-arch as a
  P7 consideration.
- 2026-07-14 — Search semantics (user decision): keep modern conventions over
  old-app parity — scope prefixes bind a single term/phrase, adjacent terms
  AND everywhere; the P4 search-help UI must document both, since old-app
  queries return different results.
- 2026-07-14 — Container hardening specifics added after user question: SPA
  deep-link fallback route, X-Forwarded-Proto trust for Secure cookies,
  non-root user, SIGTERM graceful shutdown, HEALTHCHECK, env-var runtime
  config, local-fs-only /data caveat, domain-root serving assumption
  (sub-path support deferred).
- 2026-07-15 — Backups exclude image files by default (plan said "tar.gz of
  `library/`"): images are 461 MB of the 472 MB library, are never touched
  by destructive operations, and self-heal on re-import — including them in
  the automatic before-delete/daily backups would cost ~0.5 GB×14 retention
  for no recovery value. `POST /api/v1/backups {include_images: true}`
  still produces the full archive. `package:archive` chosen for pure-Dart
  tar.gz (no `tar` binary in the slim Docker runtime; no real alternative
  package, so no user package-decision was needed).
- 2026-07-15 — PAT scope semantics refined per the P3-documented model:
  `read` PATs may write **personal** data (favorites, private notes) —
  they affect only the token's owner — while every shared-state mutation
  keeps requiring `full`. Recorded in docs/API.md.
- 2026-07-15 — Recipe `PUT` uses merge semantics (present keys replace,
  explicit null clears, absent keys untouched) rather than full-document
  replacement: single-field script updates can't accidentally wipe data;
  the editor always sends full documents so UI behavior is identical.
- 2026-07-15 — Legacy v0 `calories` values are dropped on import (with a
  per-file warning + extraction warning) rather than seeded into the DB:
  P6 recomputes nutrition from FDC with per-ingredient provenance, and old
  Edamam numbers would be indistinguishable from computed ones.
- 2026-07-16 — **`parseServings` split in two** (plan had one parser): a
  yield is not a serving count, but `MAKES ENOUGH FOR ONE 9-INCH PIE` was
  reading as `serves: 1`. `parseServings` now returns null for a bare yield
  and `parseYieldCount` reads the count separately; only `parseServings`
  reaches `Recipe.serves`. 173 of the 1,198 corpus recipes are yield-only,
  pinned by the corpus `servings coverage` gate.
- 2026-07-16 — **One-shot `serves` backfill on boot** (not in the plan; no
  migration hook exists — `PRAGMA user_version` migrations are SQL-only).
  `serves_backfill.dart` runs from `initServer()`, guarded by a `settings`
  marker, and skips any row whose hash shows a hand edit. **Ran against the
  live library on 2026-07-16: 173 of 1,198 recipes corrected**, YAML
  re-exported. This rewrote real user data, so it is recorded here rather
  than only in the code.
- 2026-07-16 — **Per-recipe nutrition compute is a background job**
  (`202 {job_id}` + poll), replacing the synchronous response: a cold
  compute takes ~20s, and the client would cancel on navigation while the
  server kept working — the user saw "couldn't reach server" on a compute
  that in fact succeeded. Single-flight per recipe. `computing_job_id` is
  sent only to admins: the poll endpoint is admin-only, so a member handed
  the id would 403 on every poll and see a false error.
- 2026-07-16 — **Serving basis falls back to the yield count** before 1
  (`servingBasis ?? stored ?? serves.min ?? parseYieldCount(...).min ?? 1`):
  post-split, a yield-only recipe has no `serves`, and dividing by 1 would
  report a 16-cookie batch as one serving. A yield still never populates
  `serves`; this is only a starting divisor, and the admin can override it.
- 2026-07-16 — **Admin lockout recovery** (user request): `salt_server:recover`
  prints a single-use 15-minute code, redeemed unauthenticated at `/recover`.
  Local access is the authorization, as with the first-boot setup code. The
  endpoint is rate-limited per IP and logs every failure (it is
  unauthenticated, grants admin, and a code check is only a SHA-256), and
  recovery revokes the account's API tokens as well as its sessions — a PAT
  would otherwise outlive the reset. The CLI is compiled into the Docker
  image as `/app/recover`; without that the feature was unusable in the
  deployment it was documented for.
- 2026-07-16 — **PDF export replaces the recipe page's YAML download** (user
  request); YAML moves to an admin-only View YAML dialog. All PDF prose sets
  `overflow: TextOverflow.span` — the only thing in the `pdf` package that
  can split across a page break — and the numbered step badge rides inline as
  a `WidgetSpan` because a `Row` can never span. Fractions the bundled fonts
  cannot draw (⅕ ⅖ ⅗ ⅘ ⅙ ⅚ ⅐ ⅑ ⅒) are spelled out; an uncovered rune renders
  as a crossed-out box, and the package only warns behind an `assert`, so a
  release build would corrupt an amount silently.
- 2026-07-16 — **Grids reconcile favorites from a repository stream** rather
  than reloading on return: the tile heart became an indicator (user
  request), which removed the in-place unfavorite, and a favorites grid left
  alive under the detail page went stale. `setFavorite` is the only place a
  favorite changes, so it broadcasts; reloading instead would lose scroll and
  paging on a 1,198-recipe library.
- 2026-07-16 — **Tag input rebuilt on Forui's `FAutocomplete`**, approved
  mockup `docs/mockups/p9-tag-input.html`. Chips moved ABOVE the field: the
  approved P5 design had chips and cursor sharing one bordered box, and
  `FAutocomplete` renders its own bordered field, so the old shape would nest a
  border in a border. Forui's default filter is `startsWith`; overridden to
  substring to keep the old field's behaviour. Enter takes the matching tag
  rather than the raw text — the vocabulary is shared across 1,198 recipes, so
  `des` beside `dessert` is the failure worth designing against; creating a
  near-miss needs the explicit `Create "x"` row. `FMultiSelect` was rejected:
  it is a closed-set picker and tags must be creatable.
- 2026-07-16 — **Enter resolves against the WHOLE tag vocabulary, not the
  popover's filtered list.** The popover hides a tag the recipe already has
  (offering it is noise), and `_onSubmit` reused that same filtered list to
  decide what Enter meant — so once `dessert` was on the recipe it became
  invisible to the matcher, and typing `des` + Enter minted `des` beside it:
  the exact junk near-duplicate the widget exists to prevent, through its
  primary path. Display and resolution are now separate (`_suggestions` vs
  `_matches`). Resolving to a tag already present is a harmless no-op —
  `EditorCubit.addTag` ignores duplicates. Found by the review's completeness
  critic; none of the eight finder lenses covered it.
- 2026-07-16 — **The `Create "x"` row is built from what the user TYPED**, not
  from the live field text. Forui previews a highlighted row by writing its
  value into the field, and hands `contentBuilder` that live text as the query
  — so arrowing onto `dessert` to look at it made the query `dessert`, tripped
  the exact-match guard, and deleted `Create "des"` from under the keyboard.
  The escape hatch was mouse-only. `_typed` is recorded from the managed
  control's `onChange`, gated on the FIELD having focus, which is what
  separates a keystroke from a preview.

- 2026-07-16 — **A tag is committed only by an explicit act** (user's call).
  Enter, or pressing a popover row (including `Create "x"`). Blur commits
  nothing. The field previously added whatever was typed when focus left it,
  reasoning that clicking Save should not silently drop a half-typed tag — but
  that made blur the last surviving route to the junk near-duplicate the widget
  exists to prevent: Enter resolves `des` to `dessert` while blur took `des`
  literally, so the same keystrokes meant different things depending on how you
  left the field. Text left behind now stays visible in the field and unsaved,
  which trades an invisible write for a visible no-op.

- 2026-07-16 — **The tag input waits for its vocabulary via an async `filter`,
  and carries no sentinel.** Both come from reading forui's source rather than
  guessing at its contract, and both were live defects:
  (1) `FAutocomplete` re-runs `filter` ONLY when the field text changes
  (autocomplete.dart:1250 returns early otherwise), so a `setState` landing the
  tags could not refresh an open popover — type before the fetch lands and the
  popover offered `Create "des"` and nothing else, permanently. Returning a
  `Future` from `filter` hands the waiting to forui: `Content` parks a pending
  future behind a FutureBuilder and calls `contentBuilder` only once it
  resolves, so no row can be offered against a vocabulary we do not know yet.
  A `Create` row shown then is a lie — it claims no such tag exists when the
  truth is that the tags have not arrived.
  (2) An item's `value` is not a private channel: merely arrowing onto a row
  writes it into the visible field (autocomplete.dart:1531-1535). The
  `Create` row's `\x00create:` sentinel was therefore displayed verbatim and
  committed as a literal tag name on blur. The row now carries the plain typed
  text; adding it IS creating it, since the row only appears when nothing
  matches exactly.
- 2026-07-16 — **The PDF release-hang is fixed per-site, by rule. The
  `_boundedBlock` container ceiling was REVERTED** (it replaces an earlier
  entry here that recommended it — that recommendation was wrong). A height
  ceiling does not clip in the `pdf` package, it DROPS: `Flex` adds each
  child's height and `break`s once the total exceeds the constraint *without
  incrementing its index* (flex.dart:280-286), so the child is never painted
  while its height is still reserved. The 420pt ceiling silently deleted every
  tag chip from the header, and the byte-length test that "proved" it worked
  was measuring coordinate shift, not drawn content. Silently dropping a user's
  content is worse than the hang it fixed.
  The rule that replaced it, applied to all ~20 text sites rather than to
  whichever instance was reported: a text that is a DIRECT MultiPage child gets
  `overflow: TextOverflow.span` (only 9 pdf types can span at all; `Text extends
  RichText`, which spans only with that flag); a text NESTED in a Row/Wrap
  cannot span at any depth, so it gets a measured `maxLines`. Where the content
  is countable rather than textual, the overflow is STATED, not dropped — the
  header prints at most 12 tag chips plus a `+N more`.
  Verification is by counting `TJ` operators in an uncompressed content stream
  (one per word), which observes what was actually painted; byte length does
  not.
  **That rule is necessary but NOT sufficient, and on its own it made things
  worse** (found by the adversarial review of the fix; two independent lenses,
  no dissent across six refuters). A non-spanning CONTAINER's height is the SUM
  of its children's caps, and capping the children lowered the header's sum
  *into* the hang band (699.8pt, 720pt] instead of over it: input that threw a
  clean PdfException at `0d655dd` began hanging the tab instead. A sweep of 216
  header combinations measured 10 hangs and 73 throws. Enumerating the leaves
  cannot see this — each field alone saturates safely; only combinations reach
  the band.
  So the caps are now chosen to keep ONE invariant: **the saturated header must
  fit a page**, which makes the band unreachable rather than merely unlikely.
  Caps are set from measurement against both the corpus and the API's limits
  (title 10 lines — a legal 250-char title needs 9; category 3 — a legal
  120-char one needs 3; yield 14 — a legal 200-char one needs 12; chips one
  line each, text ellipsized at the API's own 60-char tag cap). The same sweep
  now measures 343/343 clean. The invariant lives in a test that sweeps
  combinations, because that is the only thing that can hold it.
- 2026-07-16 — **PDF steps hang-indent, via `Partitions`** (user-approved
  design, chosen from two rendered candidates). The number sits in its own
  column and the text hangs-indented beside it, spanning as many pages as it
  needs. It took three attempts, and the two failures are the lesson:
  1. **Row + `maxLines: 40`.** A Row cannot span (flex.dart:
     `canSpan => direction == Axis.vertical`), so it must fit one page. A LINE
     cap does bound height honestly — but `maxLines` truncates INVISIBLY (pdf's
     `TextOverflow` has no ellipsis member), silently eating ~44% of an
     API-legal 10,000-char step, which `0d655dd` had printed in full.
  2. **Row gated on `text.length > 3000`.** Strictly worse, and it shipped: a
     CHAR COUNT CANNOT BOUND A HEIGHT. Measured inside that gate, so routed to
     the Row: `'MMM ' * 700` (2,799 chars) and a **1,397-char checklist of 44
     short newline-separated lines** both landed in the (699.8pt, 720pt] band —
     reintroducing the exact release-build hang the work existed to prevent,
     reachable by typing an ordinary multi-line step into the editor's own
     multiline field. Found by the review's completeness critics; no finder lens
     covered it.
  3. **`Partitions` for everything.** It spans (`canSpan => children.any(...)`,
     partitions.dart:116), so nothing truncates — but a spanning widget is
     ALWAYS SPLIT and never moved whole (multi_page.dart:376-393), so a SHORT
     step at a page boundary had its badge placed on the old page and its text
     on the next. The number was orphaned. Caught by the user on a real export
     (Basic Double-Crust Pie Dough, step 3) — no test saw it.
  4. **Both, chosen per step.** MultiPage MOVES a non-spanning widget whole to
     the next page when it does not fit (multi_page.dart:379), which is exactly
     what a numbered step wants. So a step takes the non-spanning Row when it
     PROVABLY fits a page, and Partitions only when it cannot. The gate is
     `stepLineBound` — a real bound, not a guess: within a hard-break-free run,
     greedy wrapping leaves every line at least half full unless a word is wider
     than half the column, so the run needs at most `2 * totalWidth /
     columnWidth` lines; a too-wide word returns null and takes the safe branch.
     Measured over all 5,881 corpus steps: the worst bounds at under 35 lines
     against a 43-line page, so no real step ever spans, and the adversarial
     shapes (44 hard breaks, wide glyphs, 10,000 chars) all route to spanning.
  The generalisable rule, learned twice in one day: **bound a height with a
  height (or with a line count), never with a character count** — and the same
  error is why the header's `_maxTitleLines`/`_maxCategoryLines`/`_maxChipChars`
  comments are wrong about what they guarantee (open, see the deferred list).

- 2026-07-16 — **Process**: the user made auto-review a standing order after
  three prompts in one day. Reviews now run at every finish point, before
  deploying for them to test. Evidence for why: a batch of four "small" UI
  items shipped with two HIGH defects (a transition that never ran; a PDF
  release-hang), and the fixes for those findings — committed in `0d655dd`
  without their own review — themselves carried 12 defects. Fixing a review's
  findings does not review the fixes.
- 2026-07-24 — **The added-species matcher nudge is deliberately SMALL** (user
  chose "small turkey/deli nudge" from the options): turkey/chicken are
  legitimate meats, just not the default for a generic query, so the dock only
  needs to break a tie — over-docking would sink a legitimate turkey/chicken
  match below the review gate. It later proved too small in one case (see the
  breakfast-sausage entry below), which split it into its own −0.12 bucket
  rather than raising the shared off-form penalty.
- 2026-07-26 — **breakfast sausage matched a turkey link / a breakfast
  biscuit.** FDC's "breakfast sausage" results carry no pork option; the best
  available is a beef Foundation entry (nutrition close to the pork default,
  unlike lean turkey). The −0.06 species nudge was overwhelmed by the raw/cooked
  form swing (the turkey link was "raw", +0.02; the beef "pre-cooked", −0.06),
  so the meat qualifiers were split into `_offMeatTokens` at −0.12 (wrong meat >
  wrong cook-state), and "biscuit" added to the dish markers (a "…breakfast
  biscuit" is a sandwich). Live-verified no regression: turkey bacon / chicken
  sausage / deli ham still match (query names the qualifier).
- 2026-07-26 — **A trailing parenthetical weight is the line TOTAL, not
  per-unit.** `_parenWeightGrams` treated every printed weight as per counted
  unit and scaled by the count, so "5 slices bread (9 ounces)" (9 oz = the
  total) read as 5× (~1276 g vs 255 g). `_parenWeight` now marks a weight
  per-unit only when it is adjectival — nothing but the count precedes it
  ("4 (5-ounce) breasts") or it says "each" — and leaves a trailing total
  unscaled. Only changes counts >1; found while resolving rustic-bread grams.
- 2026-07-26 — **Ground spices resolve via the density table, not the FDC
  portion.** FDC *does* carry tsp/tbsp portions for "Spices, X", but their
  `measureUnit` is "undetermined" and the unit sits in an amount-less
  description ("tsp"), which `_portionGramsPerUnit` can't use — so a volume
  spice line fell through to nothing. Filled the density table (the designed
  fallback) with 26 spice/dried-herb densities back-derived from FDC's own 1-tsp
  gram weight, rather than reworking the shared portion matcher (riskier; some
  foods list two tsp portions, e.g. oregano leaves 1.0 g vs ground 1.8 g). Keys
  beat existing shorter entries by length (`ground ginger` over fresh `ginger`),
  and herbs with a fresh form are gated to "dried …".
- 2026-07-26 — **The editor reorder drop-flicker is a Bloc-vs-reorderable timing
  bug, fixed with an optimistic local list.** A `ReorderableListView` never
  reorders its own children — on drop it zeroes the drag-gap offsets in the same
  frame, snapping items back to the ORIGINAL order — while the real reorder
  arrives one microtask later over Bloc's async broadcast stream, so the drop
  frame paints the old order for a frame. `_OptimisticReorderableList` mirrors
  the list locally and reorders it synchronously in `onReorderItem` before
  notifying the cubit. Not reproducible in a widget test (`tester.pump` drains
  the very microtask that causes it), so the on-device flicker is verified by
  eye; the test asserts the synchronous local path instead.
- 2026-07-26 — **A ReorderableListView drag proxy rebuilds the item OUTSIDE its
  ancestor scopes.** The editor's ingredient/step rows read a per-list
  `InheritedWidget` scope via a `.of(context)!`; in the drag overlay that scope
  is absent, the `!` throws, and a release-build `ErrorWidget` paints a blank
  grey box stretched to the overlay — read as a styling bug, and two symptom-only
  fixes shipped before the thrown-error root cause was found. Each scoped list's
  `proxyDecorator` now re-provides its scope around the lifted child. Bordered
  cards carry a bottom margin, so their opaque lift is laid behind the card and
  inset by that margin (an opaque fill over the whole item painted the margin as
  a padding strip).
- 2026-07-28 — **The 2026-07-27 whole-branch review's defect and refactor
  batches landed** (the full findings document with severities and evidence
  lives locally in `.claude/reviews/2026-07-27-whole-branch-review.md`).
  Fixed: FTS now indexes subsection/technique content (migration 008 +
  Dart-side reindex at open); the nutrition match override passes `raw:` so
  printed-weight grams survive a re-pick; editor saves preserve meaningful
  duplicate step numbers (valid-run rule, app + server); the guided review
  flow advances by list-shrink alone and failed overrides surface their
  error on both admin surfaces instead of silently advancing; the triage
  bucketing rule is now ONE shared function (salt_shared `matchBucketFor`,
  SQL parity-pinned) with decided corners (overridden+no-grams stays
  flagged; un-skip returns to `auto`, not confirmed); path params are
  percent-decoded (multi-word tags stylable); `serves` derives at decode
  time for all schema versions and unrelated edits preserve a hand-set
  value (plus a `serves_mismatch` review check); hand-added YAML lines
  without an `amounts` key parse their `raw`; `kind_needs_review` left the
  canonical format; `images.credit` is pinned as free-text and rendered;
  imports take the documented before-import backup; recipe PUT gained an
  optional `base_hash` 409 precondition (editor echoes it; browser
  beforeunload guard added); scan/import validate documents at ingest;
  backup retention is per-trigger with a `BACKUP_RETENTION` knob; FDC and
  image-fetch failures are 422s with real messages; log timestamps are
  UTC-with-Z and every surface renders viewer-local times; favorites
  paging is count-derived (no skipped cards); corpus-free tests were
  hoisted out of whole-file corpus gates (CI now runs the SSRF, validation,
  containment, and PDF-spanning pins); simplifications: `Paged<T>` deleted,
  slugify derives from `vulgarFractionAscii`, dead `formatQuantity`
  removed, `invalidateReviewCount` wired, one shared tag-colour rule and
  error-envelope decoder. Ranged parenthetical weights resolving to the
  upper bound was ruled INTENDED (won't fix). Suites: 196/491/210 green
  with corpus (baseline 192/473/201).
- 2026-09-07 — Ingredient decisions (user): build the human-only
  `ingredient_decisions` table (design review D3's third design), NOT the
  full dictionary; no seed (only test data existed); the review queue will
  group by ingredient by default for the food buckets with a lines view behind
  a toggle for amount problems, a group opening the EXISTING fix panel on its
  example line with apply-to-all spreading (mockup first); fix canned
  "tomatoes" and fold plural keys BEFORE the first library sweep. The first
  sweep runs on a database COPY with the real key to baseline the buckets.
- 2026-09-07 — Evidence-gated reviews stay at Find effort `high` (user);
  Run 036 measured `xhigh` as not a superset for either model. Every review
  runs a Sonnet fleet then an Opus fleet and the RUNLOG records the nature of
  each fleet's catches; the user reviews the accumulated log later.
- 2026-09-08 — Ranker (user, after design review D4): ship the head-noun dock,
  the composite/brand docks and the verified rewrites; drop R2 and IDF; put the
  "juice from N lemon" rule in the normalizer; add the no-match flag to the
  matches body and the fix panel; keep the judge's switched harness only as a
  saved diff (ship unconditional code); record a cookie answer to pin the
  sandwich guard; a second recorded mini-sweep for the still-wrong lines. The
  count-noun coverage cap is the NEXT design round, not this one. Subagents
  run on Opus 5 from 2026-09-08 (session-limit reasons), except the Sonnet
  fleet of the dual-fleet reviews.
- 2026-09-09 — Grouped queue (user, on the approved mockup): six calls —
  (1) widen `others`/`apply_to_all` to be food-agnostic (refined during the
  build: a sibling already on the food at confidence 1 is excluded); (2) row
  label = the example line's parsed item via `itemLabel`, key as fallback;
  (3) no group-scoped Skip; (4) no inline members this pass; (5) toggle
  remembered per bucket for the session; (6) chips always count lines.
- 2026-10-01 — Checkpoint 9 rulings (user: "go with your recommendations"):
  the v21 stand-ins are approved as flagged approximations (dried pinto /
  unspecified / small white beans on navy raw, spicy greens on arugula,
  All-Bran on bran flakes, seven-grain on whole-wheat hot cereal, fingerling
  on red potato raw, ghee at oil density, Aleppo at paprika density,
  pecorino at the grated-hard-cheese 0.42, tapioca starch on the tapioca
  pearl cup). Q1 the sourdough starter's flour lines (0799) are HELD as a
  poured-away medium; Q2 dredging flour and crumbs (the 8 lines counted at
  checkpoint 9; 11 held when built, 16 after Run 053) are HELD until
  a coating fraction is set; Q3 a rinsed dry cure (0090) is 0 g discarded —
  the brine / degorging ruling extended; Q4 the soy braise (0129) is HELD
  under poured-away media; Q5 range amounts stay as they are (upper bound in
  parentheses, midpoint bare); Q6 piece figures FDC lacks (ginger per inch,
  counted whole spices, chile pods, zest strips, lasagna noodles, lemongrass)
  use a weight ATK prints in the corpus where one exists and otherwise a
  user-set figure flagged approximate (a figure table drafted from the
  corpus's printed weights awaits approval); Q7 the 151-line stand-in list
  is approved group by group once each group's target record is listed
  (bone-in parts are already covered by the meats-and-birds ruling); Q8
  water chestnuts keep the raw record.
