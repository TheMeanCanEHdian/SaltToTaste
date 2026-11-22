# Person-path sweeps (the v82 review series, Runs 067/068) — archived 2026-10-27

The ONLY proof of every person-path (M52 Confirm / pick / skip / typed-grams) invariant:
stored == recomputeTotals == a full matchAndCompute, and the GET's grams and hold == stored, through the
REAL PUT. The corpus replay (rp43) holds 0 decisions and 0 person M52 rows, so it proves nothing here.
Each script settles a FRESH copy of the batch's replay snapshot (snapshot 29 .claude/diag/2026-10-25/snap29.db
for v82–v89, snapshot 30 .claude/diag/2026-10-29/snap30.db for v90–v98, snapshot 32
.claude/diag/2026-11-02/snap32.db from v100) by two computes of the recipes holding an `auto` M52-class row
(268 on each), then sweeps under a NoNet provider (every FDC request throws; `calls` must stay 0). Run them
with `run.sh <swN.dart> <tree> <snap> <workdir> <nshards>` (12 shards; each shard reads its own APFS clone of
the settled DB); sw3 has its own `run_sw3.sh`, sw10 runs alone (below). The per-script runners the table's
second column once named (run_sw4/run_sw5/shard_sw5/run_sw6_sw7/run_sw8.sh) were never archived (v101 U16).

| script | written by | spec | base 6ede11c (v81) | tip fab9f0f (v82) |
|---|---|---|---|---|
| sw3.dart (+ run_sw3.sh) | verify3 | the fleet's F7 combos: each M52 row c / p × the two largest foods × skip / un-skip / pick-same / typed / confirm, orders A / B; the pick-another verb skipped on 304 combos (no other cached detail under NoNet) | — | 4,740 combos, 0 divergent |
| sw4.dart (+ run.sh) | verify4 | settle + sweep split; c / all × 5 verbs, p × skip / pick-same, orders A / B | 195 divergent (c 101, all 52, p 42) | 41 of 21,368 — every one "pick the plan row, then skip the food" → closer 4 (D1 MED) |
| sw5.dart (+ run.sh) | closer 4 | sw4 extended: the plan-row PICK takes every food verb; order C (food skip → plan-row op → food un-skip) on every spec | named 28,310: 196; order C 2,831: 46 | named 0; order C: all 5 (0255\|all\|9, 0149\|all\|7, 0304\|all\|7, 1084\|all\|5, 0254\|all\|11) → closer 5 (D1 MED) |
| sw6.dart (+ run.sh) | verify5 (c5 and v5 copies identical) | sw5 + spec `pall` (every M52 row of the recipe picked on its own record) | 250 of 36,828 (named 196, order C 46, pall 8) | 0 of 36,828 after closer 5 (A 16,740, B 16,740, C 3,348) |
| sw7.dart (+ run.sh) | closer 5 | sw6 re-specced: a person's SKIP / typed 77 g / skip + un-skip of a PLAN ROW itself (no food op) — 611 rows × 3 | — | 1,833 combos, 0 divergent |
| sw8.dart (+ run.sh) | verify6 | sw6 + specs cp / pc (the plan row confirmed then picked / picked then confirmed) + order D (food skipped → plan-row op → food PICKED on its own record) | 519 of 55,893 (reproduces verify4's 195 and sw6's 250 exactly) | 0 of 55,893, 0 refused, 0 errors, calls 0 |
| sw8r.dart (+ run.sh) | v96 closer 2 (verify2 D4; committed at v98) | sw8 with `planned()` = the 21 recipes the v96 browning arm moves (8 hold no M52 row on snapshot 30, so sw5–sw8 never settle them); snapshot 30 | base f912190 (v95): 3,858 combos, 0 divergent | v96: 5,433 combos, 0 divergent, 0 refused, calls 0 |
| sw9.dart (+ run.sh) | fix83 (v83 F2, ledger Q13) | the cold-cache apply: settle the 128 recipes and child sections (bulkScopeIds(all), closer 1: 124 recipes + 4 sections) of the 8 keys holding a Rule B1 row (bacon, thick-cut bacon, pancetta, pancetta or bacon, lemon / lime zest plus juice, orange peel plus juice, chickpea); from EACH auto food line of a key (130: 126 recipe lines + 4 section lines, each through its own recipe as the `?section=` PUT), evict the key's part records no library row counts as its food from both caches (168322 for the four bacon keys; none for the other four — each of their part records is a row food, cached by that row's compute), serve them from the provider (NoNet otherwise), pick another cached record then the line's own, each apply_to_all; every recipe of the key: stale_reason null, stored == a full matchAndCompute (0 requests), requests == the evicted parts the key's rows read, each once | base 4325a3d: 54 of 130 divergent (every line of a key whose rows read 168322 — 52 recipe lines + 2 section lines: requests [] and these left `underived`, stored != compute (each line's own recipe or section excepted): from the 28 bacon lines (2 of them section lines) the 8 B1 recipes and 0158's stuffing section; the 18 pancetta lines 0333 pasta-alla-gricia and 0434 salade-lyonnaise; the 6 thick-cut bacon lines 0040 wilted-spinach-salad, 0446 potato-casserole and 1134 tartiflette; the 2 pancetta or bacon lines 0332 pasta-with-tomato-bacon-and-onion — by key 14 recipes and 0158's section (closer 2); before closer 1 the sweep read main recipes only: 52 of 126) | v83: 0 of 130, 0 refused, 0 skipped; those 54 lines ask 168322 once |
| sw10.dart (one process) | fix83 (v83 F3, ledger Q14) | the Confirm round trip: every snapshot-29 row whose UNGATED move inverse names another record (156: 155 `weight`, 1 `piece`) Confirmed through the real PUT, the row removed (stands in for a text edit) and the recipe computed; the landed row == the row (record, grams, source), stored == a second full compute, calls 0; closer 1: each row also Confirmed with its own grams TYPED (`override`), which must decide what the bare Confirm decides | base 4325a3d: 155 of 156, bare and typed (0150\|6 decides 172378, lands on 172378 at 1,376.00 g, 958.56 /serving); before closer 1: 156 bare, 125 of 156 typed (the 31 gated `weight` rows decided their moved record) | v83: 156 of 156, bare and typed |
| sw11.dart (+ run.sh; classes: sw11_classify.py) | the Run 073 Sonnet fleet (archived review073/sw11_sonnet), adapted by fix101 (v101 U1) | pick ANOTHER candidate: sw8's plan with the pick-same verb replaced by pickOther / pickOtherSkip (pick, skip, un-skip) and their apply_to_all twins pickOtherAll / pickOtherSkipAll; the 'o' specs pick another record on a plan row (then skip, un-skip; 'all' = apply_to_all); spec 'n' = the food verbs alone on every recipe holding an auto row on a move TARGET ('separable lean and fat', a trimDepthRecords target, 173128); order D once per spec and food; the pick prefers a move SOURCE ('separable lean only', a trimDepthRecords key, 168743 — a hit of a cached answer allowed for a source) else a record whose detail is cached; snapshot 32 | base 30c1f83: settled 363, 39,760 combos, 2,405 divergent — touched-line (U1) 1,274 in 139 recipes (0082\|n\|0 169566 → 168661, 0091\|n\|0 168743 → 173128, 0426\|0 …), inherit 1,005, calls-only 126 | v101: 39,760 combos, 1,197 divergent, 0 errors — 'other' (touched-line) 6, all order B and present at base, the shared-key class not U1's (the food line and the plan row share a key and the later pick re-decides it — 0002 onion, 1105 table salt, 0466 unsalted butter), inherit 999, calls-only 192 (a decided un-skip on a hit-only record asks its detail once, as the compute does); calls 0 on every other combo; v102 (M98): 200 divergent, all energy-only (the 192 + the 8 0249\|o2\|0 tags, rows equal to the compute), inherit 0, other 0, 0 errors, tip ⊂ base — v104 (U22): sw11_classify.py classes a rows-equal DIV by its REASON field: `calls-only` (reason `calls` alone, the NoNet artefact) or `real` (any get / recompute / compute reason, E-only included); GATE-P requires real 0, inherit 0, other 0, tip ⊂ base on (tag, reason) |
| sw12.dart (+ run.sh; classes in each ROW line) | fix104 (v104 U7) | the decision's reach vs the compute's decided arm: every item key holding a shell-bought row or an M52 plan row (`discarded`, no hold); one combo per distinct food on the key's undecided auto rows × {its own food, another candidate whose detail is cached}; PUT apply_to_all (NoNet), every same-key row stored vs the next compute (`defect` = moved by the compute, not the apply) + every other row of the touched recipes (`PARTNER`) | base 9836d4e: 1,176 settled, 79 × 2 combos (29 no other), U7 classes 14 divergent (shell 3, plan 6, coat partners 5) | v104: U7 classes 0 — outside U7 (reported, base == tip): 47 line-held rows the query never reaches, 5 routed pie parents (the deferred cross-recipe carry) |
| sw13.dart (+ run.sh; classes in each DIV line) | fix106 (v106 U9) | the two person arms sw3–sw12 never ran: (a) the RECIPE-PICK APPLY — per routed item key (its first main-recipe row with child_recipe_id) a PUT {raw, child[, section], apply_to_all} ('pick') and the same with share 0.5 ('share'), then for every target recipe stored vs `recomputeTotals` vs a fresh compute vs the GET's rows (classes recompute- / compute- / get-ne-stored); (b) the DECIDED MULTI-PART HOLD — per auto row with parts, per part: PUT {raw, confirmed}, the part dropped from both caches (sw9's form), 3 computes under NoNet (a `food_unavailable` hold forms), the caches restored, compute, compute again (classes held-on-ne-part, not-healed, again-moved); snapshot 32 | base eb9614c and 5e6b4d7: settled 97 (a second pass moves 0), 170 combos (apply 128 = 64 keys × 2 — 126 reach no other row (applied 0/0), 2 the pie-dough key's 3 recipes / 3 lines; hold 42 = 21 rows × 2 parts), 0 divergent, 0 refused, 0 errors; calls 0 on (a), (b)'s held pass asks the dropped part (the deliberate fault: 3 or 6) | v106: the same 170 COMBO / ROW / DIV lines byte-identical to both bases; its own negative (a scratch copy of eb9614c's engine: the apply's share halved and its totals write skipped, `_heldOnOf` ignoring the caches) → 23 divergent (A recompute-ne-stored 2, B held-on-ne-part 21); v107 (fix107, U4) adds (b′) THE PAIR RULE'S DECIDED PARTIAL — per auto row whose parts carry role 'juice' (rule B1's peel plus juice: 0142\|8, 0536\|3, 0860\|2, 0861\|5, 0989\|1), its juice: (b)'s sequence, the juice ARRIVING through `cachedFood` (the real `unholdOn` path) and read before the next compute (classes held-not-no-record, not-reopened; tags `P\|…`): base 069fe70 and 5e6b4d7 175 combos (identical line sets), 1 divergent (P 0536\|3: held `second_food`, never re-opened); v107 175, 0 divergent — the 170 (a) / (b) combos 0 divergent both, their lines identical but B 0536\|3's held pass (second_food / calls 0 → food_unavailable on 169098 / calls 3, the deliberate fault asked); v108 (fix108, V3) adds (b″) THE PICK ON A PAIR LINE with its measured control: 180 combos = 175 + 5 picks, base b885baf 5 divergent (all Q), v108 0 — the v108 paragraph below |
| sw14.dart (one process, no run.sh; v128 YL1) | fix128 (the YL1 kit's sw14_basis.dart, lint-clean) | THE ADMIN'S SERVING-COUNT STEPPER: on a `.backup` copy of the tree's own replay database, per main recipe × N in {1, stored + 1}: the PUT's `rebaseNutrition`, the GET body, two plain recomputes and their bodies (basis/kind/unit/kcal), checks SURVIVES (all three bases N), TOTALS (byte-identical), KCAL (= energy / N at 2 dp), ROWS (ingredient_matches unchanged), then the row restored from its saved copy | base cb09510 (v127) on its G0: 2,396 combos, failing 0 | v128 on its G1: 2,396 combos, failing 0; base vs tip with the unit field masked: equal on every recipe but the nine G5 moves (their N sets differ: base {1, 3/4/5}, tip {1, 2}); tip units: per_batch 'batch' 1,184, per_batch 'loaf' 12 (the 11 one-loaf recipes and lemon-pound-cake at N 1), null 1,200; both copies' recipe_nutrition and ingredient_matches equal their source after the sweep |

GATE-P of the simplification ledger (.claude/diag/2026-10-26/simplification/audit/ledger.md) = sw5 + sw6 + sw7 +
sw8 on base and tip of every person-path refactor batch: 0 divergent on both, and the owner's two v82 mutants
(`held: plan?.held ?? false` → `false`; `_readsCoatHold` without `!_coatedFoodRow`) still die.
Round reports: .claude/diag/2026-10-26/review67/v82_fixer_reports/{verify3..verify6,closer4,closer5}.md.

v83 (batch M81, 2026-10-27): GATE-P on base 4325a3d and on v83 — sw5 31,141, sw6 36,828, sw7 1,833, sw8
55,893 combos, 0 divergent, 0 refused, 0 errors on both (12 shards each, run.sh); + sw9 and sw10 above.
sw9 runs as sw4–sw8 (`run.sh sw9.dart <tree> <snap> <workdir> 12`); sw10 alone
(`dart --packages=<tree>/.dart_tool/package_config.json sw10.dart <snap> <workdir>`, ~20 s with the typed pass).

v88 (batch M88, 2026-10-29; docs/API.md "Matcher v88"): GATE-P on base dbb6092 and on v88 (12 shards, fresh
snapshot-29 copies) — sw5 31,229, sw6 36,916, sw7 1,839, sw8 56,043 combos, 0 divergent, 0 refused, 0 errors on
both, calls 0.

v96 (batch M94, 2026-10-30; docs/API.md "Matcher v96"): GATE-P on base f912190 and on v96 (12 shards, fresh
snapshot-30 copies, .claude/diag/2026-10-29/snap30.db) — base sw5 31,229,
sw6 36,916, sw7 1,839, sw8 56,043; the tip sw5 31,757, sw6 37,444, sw7 1,875, sw8 56,943 combos; 0 divergent, 0
refused, calls 0 on both. Those sweeps reach 13 of the 21 moved recipes; sw8r.dart (above) the 21: settled 21, a
second pass moves 0, base 3,858 / tip 5,433 combos, 0 / 0, calls 0.

v98 (the Run 071/072 fixes, 2026-10-31; docs/API.md "Matcher v98"): GATE-P on base bdd0c5e and on v98 (12 shards,
fresh snapshot-30 copies) — sw5 31,757, sw6 37,444, sw7 1,875, sw8 56,943 and sw8r 5,433 combos, 0 divergent, 0
refused on both, calls 0; settled 268 (sw8r 21), a second pass moves 0.

v100 (batch M97, 2026-11-02; docs/API.md "Matcher v100"): GATE-P on base e3a4ed2 and on v100 (12 shards, fresh
snapshot-32 copies, .claude/diag/2026-11-02/snap32.db) — base sw5 31,757, sw6 37,444, sw7 1,875, sw8 56,943, sw8r
5,433; the tip sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358 combos; plus sw8s = sw8r.dart with its
`_v96Slugs` = ['spaghetti-and-meatballs'] and the `!= 21` check `!= 1` (the one v100 reach recipe outside the 21;
not committed — the two-line edit above): base 48, tip 123. 0 divergent, 0 refused, 0 errors, calls 0 on both;
settled 268 (sw8r 21, sw8s 1), a second pass moves 0. The deltas are exactly broiled-chicken-with-gravy|12's specs
(the roux guard leaves it no plan row) and spaghetti-and-meatballs|10's +75 (its new shallow-fry plan row).

v101 (batch fix101, 2026-11-04; docs/API.md "Matcher v101"): GATE-P on base 30c1f83 and on v101 (12 shards, fresh
snapshot-32 copies) — sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 (bare and typed) on
both: 0 divergent, 0 refused, calls 0; settled 268 (sw8r 13 of its 21 on snapshot 32), a second pass moves 0. Plus sw11
(the row above), classed by sw11_classify.py: base 'other' (touched-line) 1,274 in 139 recipes → v101 6 — all order B,
all present at base, none U1's: 0002|o2|7 and 0002|c2|7 (170000 kept vs 790646 computed), 0466|c4|5 and 0466|o4|5
(172469 vs 173430), 1105|o5|10 and 1105|c5|10 (746775 vs 173468) — the food pick runs first, then a plan-row pick on a
SAME-KEY line re-decides the key and the touched row keeps the earlier pick until the next compute (the shared-key
class); inherit 999 (base 1,005), energy-only 192 (base 126); 6 + 999 + 192 = the 1,197 divergent (closer 2, verify2 D1). Refused 14,070 on both sides (the pick-another verb found no other cached candidate). The gate as RULED in the owner
gate (the brief's "0 divergent at the tip" is unmet as written, verify1–4): tip ⊂ base (0 tags at the tip absent at
the base) and 0 of U1's class; the `inherit` class (stored ≠ compute on the recipe's other lines of a picked key) is
the next person-path batch, recorded in docs/API.md.

v102 (batch M98, 2026-11-04; docs/API.md "Matcher v102": a decision PUT settles its own recipe): GATE-P on base 78e9aad
and on v102 (12 shards, fresh snapshot-32 copies) — sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130,
sw10 156 (bare and typed) on both: 0 divergent, 0 refused, calls 0; settled 268 (sw8r 21, sw9 128), a second pass moves
0 — the expectation measured, since every repeated-key decision PUT there now runs the settle. sw11: base 78e9aad = the
v101 census byte for byte (fix101/sw11_v4/tip.divtags, 1,197; sw11_classify.py output identical); v102 200, all
energy-only = the base's 192 + the 8 atk-tv-2023-0249-roast-fresh-ham|o2|0 tags; inherit 0, other 0, err 0, 14,070
refused on both, the tip's tags ⊂ the base's. NOT committed (the L4 oracle): sw11c / sw8c = sw11 / sw8 with `state()`
writing each row's `:${r.confidence.toStringAsFixed(2)}` and the E token `E=…|fresh=${nutritionIsFresh(…)}` (a
two-line edit) — sw11c base 1,373 divergent (1,215 fresh after the PUTs), v102 the same 200 tags as sw11, every one stale
after its PUTs; sw8c base 1,648 (all confidence-only: the Confirm class), v102 0.

v103 (batch fix103, 2026-11-05; docs/API.md "Matcher v103"): GATE-P on base 63e4315 and on v103 (12 shards, fresh
snapshot-32 copies) — sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 (bare and typed) on
both: 0 divergent, 0 refused, calls 0; settled 268 (sw8r 21, sw9 128), a second pass moves 0. sw11: 39,760 combos,
200 divergent on both, all energy-only, inherit 0, other 0, err 0, 14,070 refused; the tip's tags identical to the base's.

v104 (batch fix104, 2026-11-06; docs/API.md "Matcher v104"): sw11_classify.py now classes a rows-equal divergence by
its REASON (U22): the v102 / v103 "energy-only" 200 are `calls-only` (re-run on snapshot 32: base 9836d4e and v104 both
39,760 combos, 200 divergent, Counter({'calls-only': 200}) — real 0, inherit 0, other 0, err 0, 14,070 refused; the
(tag, reason) lists identical). GATE-P = real 0, inherit 0, other 0, the tip's tags ⊂ the base's. v104 (12 shards,
fresh snapshot-32 copies): sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 (bare and
typed) — 0 divergent, 0 refused, calls 0, settled 268 (sw8r 13 of its 21, sw9 128), a second pass moves 0: v103's
figures. sw12 (new, U7; the row above): base 9836d4e 14 divergent in the U7 classes, v104 0 (129 combos run, 29 with no
other cached candidate, calls 0, 0 errors); outside U7, base == tip: 47 line-held rows, 5 routed pie parents; and one
row the raw `decisionReach` lists that nothing moves (0105 paella|14's counted mussels on 2706350 under cioppino|14's
own-food 174216 decision): the apply writes and counts nothing (the PUT apply_to_all receipt moved 0 / lines 0), the
GET offers others 0, sw12 classes it reached/shell none; stored == compute == before; base == tip (v105 U11 — this
sentence said "one row the tip offers" and "the apply counts it `moved`", neither measured).

v107 (batch fix107, 2026-11-08; docs/API.md "Matcher v107"): GATE-P on fresh snapshot-32 copies (12 shards), base
069fe70 vs v107: sw5 31,713, sw6 37,400, sw7 1,872, sw8 56,868, sw8r 5,358, sw9 130, sw10 156 (bare and typed) — 0
divergent, 0 refused, calls 0 both, every line set identical base vs tip; settled 268 (sw8r 13 of its 21, sw9 128), a
second pass moves 0. sw11 39,760 combos, 200 divergent, Counter({'calls-only': 200}) both, the DIV lines identical
(14,070 refused). sw12 129 combos, 52 (the 47 line-held rows + 5 routed pie parents) both, identical. sw13 175 (the row
above). run.sh sets `null_glob` (zsh printed "no matches found" on a fresh workdir's `settled.db*`).

v108 (batch fix108, 2026-11-09; docs/API.md "Matcher v108"): CORRECTED — the v107 `setopt null_glob` also emptied the
SUMMARY `grep`'s file list (it then read stdin); run.sh now scopes the `(N)` qualifier to the `settled.db*` rm and exits 1
with a message naming the shard logs when no `sw_*.tsv` was written. sw13 gains (b″) THE PICK ON A PAIR LINE (V3): per
(b′) row, its juice dropped from both caches, then PUT {raw, fdc_id: the row's own peel record} under NoNet and compute ×3
(classes pick-asks, pick-not-derived; tags `Q|…`) — divergent on the base only. 'pick-asks' is judged against a
CONTROL on a fresh copy (the same drop, the row SKIPPED — a skip reads no food on either tree — and compute ×3), so a
recipe's OTHER rows asking the dropped juice (0860 / 0861 print it as their own line) are not the pick's (closer 1, verify
1 D2: `calls > 0` read those 3 as the pick's); the COMBO line carries `control=N`. GATE-P base b885baf vs the tip, the
tip's sweep scripts on both, 12 shards, calls 0 at every settle, second pass moved 0: sw5 31,713 / sw6 37,400 / sw7 1,872
/ sw8 56,868 / sw8r 5,358 / sw9 130 combos, 0 divergent 0 refused both; sw10 0 divergent both; sw11 39,760, 200
divergent Counter({'calls-only': 200}) both, 14,070 refused, the lines identical; sw12 129, 52 (the 47 + 5) both,
identical; sw13 180 = 175 + 5 picks — base 5 divergent (all Q, `pick-asks,pick-not-derived`: calls 4 / 4 / 7 / 7 / 4
against control 0 / 0 / 3 / 3 / 0, the pick held `food_unavailable` with no grams), tip 0 divergent (0142|8 8.00 g,
0536|3 24.00 g, 0860|2 18.00 g, 0861|5 12.00 g, 0989|1 8.00 g, each `overridden`, unheld, derived; calls == control);
every non-Q line identical base vs tip.

v109 (batch fix109, 2026-11-13; docs/API.md "Matcher v109"): run.sh REFUSES a broken sweep (W15) — it clears `sw_*.tsv`
with the settled DB at the start (a reused workdir's earlier shard output never survives), requires the settle to exit 0
and leave a non-empty settled.db, waits each shard's pid and keeps its status, and requires exactly N SUMMARY lines —
otherwise exit 1 with a message naming the logs (measured: a planted stale `sw_7.tsv` removed, EXIT 0; a shard killed →
"FAILED: 3 of 4 SUMMARY lines, 1 shard(s) exited non-zero", EXIT 1; a missing snapshot → "settle failed", EXIT 1, no
settled.db). sw13 gains (b‴) THE UN-SKIP ON A PAIR LINE (tags `U|…`: PUT skipped, the juice dropped, PUT un-skip under
NoNet, compute ×3, the juice ARRIVING through `cachedFood`; classes unskip-asks / -partial / -not-reopened) and (b⁗) THE
CONFIRM WITH A GONE JUICE (tags `G|…`: the juice dropped, PUT confirmed and compute ×4 under `Gone` — FDC answers "no such
food" for the juice, NoNet's fault for any other id; classes gone-asks / -partial / -not-reopened), each judged against a
CONTROL as (b″) is (the same drop, the row skipped, the same computes; "asks" = more than control + the PUT's one ask).
GATE-P base b3d19f0 (a worktree) vs the tip, the tip's sweep scripts on both, 12 shards, fresh snapshot-32 copies, calls
0 at every settle, second pass moved 0: sw5 31,713 / sw6 37,400 / sw7 1,872 / sw8 56,868 / sw8r 5,358 / sw9 130 combos,
0 divergent 0 refused both; sw10 156 (bare and typed) 0 divergent both; sw11 39,760, 200 divergent, 14,070 refused
both; sw12 129, 52 both; every line set identical base vs tip. sw13 190 = 180 + 5 un-skips + 5 gone confirms — base 10
divergent (all U `unskip-asks`: calls 3 / 6 vs control 0 / 3; all G `gone-asks,gone-partial`, 0536|3 also
`gone-not-reopened`: the partial `second_food` / underived, calls 5 / 8), tip 0 (U: `food_unavailable` ON the juice;
G: `food_gone` ON the juice; calls = control + 1; the arrival reads stale); every other sw13 line identical.

v111 (batch fix111, 2026-11-15; docs/API.md "Matcher v111"): sw13 gains (b⁶) THE PEEL STAND-IN (Y1), the mirror of (b⁵):
per (b′) row, its PEEL's (the row's own record) detail dropped alone (every search answer listing it kept), the stamp
cleared, compute ×3 under NoNet, the peel ARRIVING through `cachedFood`, one compute (classes peel-counted / -asks /
-not-reopened / -not-healed / -vacuous; tags `K|…`), judged against a CONTROL (the same drop, the row skipped, compute
×3). GATE-P base 5beedc4 (a worktree) vs the tip, the tip's sweep scripts on both, 12 shards, fresh snapshot-32 copies,
calls 0 at every settle, second pass moved 0: sw5 31,713 / sw6 37,400 / sw7 1,872 / sw8 56,868 / sw8r 5,358 / sw9 130
combos, 0 divergent 0 refused both; sw10 156 (bare and typed) 0 divergent both, sw10.tsv cmp-identical; sw11 39,760, 0
divergent, 14,070 refused both; sw12 129, 52 both; every line set identical base vs tip. sw13 200 = 195 + 5 K — base 5
divergent (all K `peel-counted,peel-not-reopened`: the unheld NULL-grams row, calls 0), tip 0 (K: held
`food_unavailable` on the row's OWN record, held_on null, calls 3 = control 0 + one per compute; the arrival reads
stale; one compute heals the stored pair — 68.92 / 86.00 / 63.69 / 22.15 / 129.84 g); every other sw13 line identical.

v114 (batch M101, 2026-11-17; docs/API.md "Matcher v114"): sw9's settle is a FIXPOINT. It read the Rule B1 keys ONCE
from the snapshot's stored rows, which misses a key whose rows gain parts only on the swept tree (v114's egg pairs:
snapshot 33 stores v111's rows, no egg row with parts) — the sweep's own key list, read on the settled DB, then reached
35 never-settled recipes, stale before any PUT: tip 175 combos, 45 divergent, every one on an egg key. The settle now
computes, re-reads the keys and repeats until a compute adds none. GATE-P base 2318767 (a worktree) vs the tip, the
tip's sweep scripts on both, 12 shards, fresh snapshot-33 copies (the replay base since v112; its stored rows are
v111's, so sw10 shows moroccan-chicken|8, a row v112 moved, divergent on BOTH sides), calls 0 — sw9 the owner gate's
run of the committed script, the others the batch's fixer's and verifier's (each its own run, the same figures): sw5
31,757 / sw6 37,444 / sw7 1,875 / sw8 56,943 / sw8r 5,358 combos, 0 divergent 0 refused both, line sets identical; sw9
base 130 (settled 128 recipes of 8 keys) / tip 176 (163 of 11 — egg plus white, egg plus yolk, egg yolk plus white
added: the 46 egg rows), 0 divergent 0 refused both, second pass moved 0, the base's 130 lines all in the tip's set;
sw10 156 (bare and typed), 1 divergent both, sw10.tsv differing only at beef-wellington|0's per-serving (961.40 →
965.35, its |17 egg line); sw11 39,816, 200 divergent, 12,772 refused both, identical; sw12 131, 54 both, identical;
sw13 base 200 / tip 210 (+ the decided multi-part hold on 5 egg pair rows × 2 parts), 0 divergent both. THE SAME LIMIT
IN EVERY SETTLE (stated; sw9's fixpoint only finds a key through a recipe an earlier key holds, and sw13's plans are read
on a DB whose unsettled recipes still store the snapshot's rows — 5 of the 46 egg rows): the form that spans is to hand a
sweep the tree's OWN replayed database (gate.sh's rp_main.db, copied with sqlite3 `.backup`) as its snapshot, every
stored row then that tree's own. The owner gate's runs so: sw9 the same 176 / 130 line sets as on the snapshot; sw13 tip
294 combos (apply 130, hold 134 = the 67 two-part rows × 2 parts, all 46 egg rows; the six pair arms 5 each) / base 202
(hold 42), 0 divergent 0 refused 0 errors both, settled 139 / 98 recipes, second pass moved 0, calls 0.

v116 (batch M103, 2026-11-17; docs/API.md "Matcher v116"): the decision key of a line naming `unbleached` carries the
word, so sw12's flour key no longer has a second representative: the two flour representatives v115 added (0005
best-beef-stew|7 on 789951, 0006 hearty-beef-and-vegetable-stew|7 on 789890) sit under 'unbleached all-purpose flour'
and 'all-purpose flour', one each. GATE-P on each tree's own replayed snapshot-33 database (12 shards, NoNet, calls 0),
base ec9d489 vs v116: sw5 32,395 / sw6 38,280 / sw7 1,905 / sw8 58,125 / sw8r 5,358 / sw9 176 / sw13 294, 0 divergent
0 refused both, line sets identical; sw10 158 bare and typed, 0 divergent both, sw10.tsv identical; sw11 40,186, 200
divergent, 12,880 refused both, identical; sw12 133 combos both, 56 → 54 divergent — the two line-held flour rows
(0799 sourdough-starter|1, 0077 skillet-chicken-and-rice|2) are no longer reached ACROSS kinds (0077|2 is still reached
by its own kind's representative); every v116 sw12 block, its tag renamed, is a v115 block.
