import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salt_app/core/api/auth_repository.dart';
import 'package:salt_app/core/api/import_repository.dart';
import 'package:salt_app/core/api/library_repository.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/api/tags_repository.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';
import 'package:salt_shared/salt_shared.dart' show ApiErrorCodes;

import 'support/contract_goldens.dart';

/// Parses the committed contract goldens — real `/api/v1` bodies captured
/// from the real server routes — with the real repositories and models.
///
/// This half of the pin needs NO corpus: it reads only the committed files.
/// The generating half (`apps/server/test/contract_golden_test.dart`) now
/// regenerates every corpus-free body in CI too, so a server-side key rename
/// fails there while the app-side cast that would swallow it fails here.
void main() {
  group('auth contract', () {
    test('/auth/me carries must_change_password through as TRUE', () async {
      final raw = golden('auth_me_must_change');
      final user = raw['user']! as Map<String, dynamic>;
      // The claim the whole fixture exists for: this key is what forces the
      // password change, so a server-side rename must be caught here rather
      // than in production (review T5). The parse now fails closed too —
      // pinned by the next test.
      expect(
        user['must_change_password'],
        isTrue,
        reason: 'the golden itself must describe a forced-change account',
      );

      final parsed = await AuthRepository(goldenDio(raw)).me();
      expect(parsed, isNotNull);
      expect(parsed!.mustChangePassword, isTrue);
      expect(parsed.mustChangePassword, user['must_change_password']);
      expect(parsed.id, user['id']);
      expect(parsed.username, user['username']);
      expect(parsed.role, user['role']);
      expect(parsed.isAdmin, isFalse, reason: "the golden's role is member");
    });

    test('a renamed must_change_password key fails CLOSED', () async {
      // The golden body minus the one key a server-side rename would move —
      // the only way to exercise the failure mode is to mutate the real
      // body. The safe answer is "still required", never "signed in".
      final raw = golden('auth_me_must_change');
      final user = Map<String, dynamic>.from(raw['user']! as Map);
      expect(user.remove('must_change_password'), isTrue);
      expect(AuthUserInfo.fromJson(user).mustChangePassword, isTrue);

      final parsed = await AuthRepository(goldenDio({'user': user})).me();
      expect(
        parsed!.mustChangePassword,
        isTrue,
        reason: 'a dropped key must not retire the forced change',
      );

      // /auth/login builds the same object from the same key.
      final loginRaw = Map<String, dynamic>.from(golden('auth_login_admin'));
      final loginUser = Map<String, dynamic>.from(loginRaw['user']! as Map)
        ..remove('must_change_password');
      loginRaw['user'] = loginUser;
      final loggedIn = await AuthRepository(goldenDio(loginRaw)).login(
        username: '${loginUser['username']}',
        password: 'unused-by-the-adapter',
        remember: false,
      );
      expect(loggedIn.mustChangePassword, isTrue);
    });

    test('a non-bool must_change_password is an error, not a sign-in', () {
      final user = Map<String, dynamic>.from(
        golden('auth_me_must_change')['user']! as Map,
      )..['must_change_password'] = 'true';
      return expectLater(
        AuthRepository(goldenDio({'user': user})).me(),
        throwsA(isA<RepositoryException>()),
        reason: 'an unparseable flag is surfaced, never guessed at',
      );
    });

    test('UserAccount reads the same key the same way', () {
      // The admin Users tab parses the same flag off its own row shape; the
      // two parses must not disagree about a missing key. Built from the
      // captured user object plus the `disabled` the users list adds.
      final row = Map<String, dynamic>.from(
        golden('auth_me_admin')['user']! as Map,
      )..['disabled'] = false;
      expect(UserAccount.fromJson(row).mustChangePassword, isFalse);
      row.remove('must_change_password');
      expect(
        UserAccount.fromJson(row).mustChangePassword,
        isTrue,
        reason: 'absent means "must change" on both parses',
      );
    });

    test(
      '/auth/setup and /auth/recover are the deliberate exemption',
      () async {
        // Those two bodies never carry the flag (auth_handlers.dart:162,295)
        // and their caller just chose the password, so failing closed there
        // would strand a fresh admin on a change screen the server rejects.
        final body = Map<String, dynamic>.from(golden('auth_login_admin'));
        final user = Map<String, dynamic>.from(body['user']! as Map)
          ..remove('must_change_password');
        body['user'] = user;
        final repository = AuthRepository(goldenDio(body));
        await expectLater(
          repository.setup(
            setupCode: 'unused-by-the-adapter',
            username: '${user['username']}',
            password: 'unused-by-the-adapter',
          ),
          completion(
            isA<AuthUserInfo>().having(
              (info) => info.mustChangePassword,
              'mustChangePassword',
              isFalse,
            ),
          ),
        );
        await expectLater(
          repository.recover(
            code: 'unused-by-the-adapter',
            username: '${user['username']}',
            newPassword: 'unused-by-the-adapter',
          ),
          completion(
            isA<AuthUserInfo>().having(
              (info) => info.mustChangePassword,
              'mustChangePassword',
              isFalse,
            ),
          ),
        );
      },
    );

    test('/auth/me for an ordinary admin', () async {
      final raw = golden('auth_me_admin');
      final user = raw['user']! as Map<String, dynamic>;
      final parsed = await AuthRepository(goldenDio(raw)).me();
      expect(parsed!.mustChangePassword, isFalse);
      expect(parsed.mustChangePassword, user['must_change_password']);
      expect(parsed.isAdmin, isTrue);
      expect(parsed.role, user['role']);
    });

    test('/auth/login reports the forced change too', () async {
      final raw = golden('auth_login_must_change');
      final user = raw['user']! as Map<String, dynamic>;
      expect(user['must_change_password'], isTrue);
      final parsed = await AuthRepository(goldenDio(raw)).login(
        username: '${user['username']}',
        password: 'unused-by-the-adapter',
        remember: false,
      );
      expect(parsed.mustChangePassword, isTrue);
      expect(parsed.id, user['id']);
      expect(parsed.role, user['role']);
    });

    test('/auth/login for an admin, and /auth/change_password', () async {
      final loginRaw = golden('auth_login_admin');
      final parsed = await AuthRepository(goldenDio(loginRaw)).login(
        username: 'admin',
        password: 'unused-by-the-adapter',
        remember: true,
      );
      expect(parsed.mustChangePassword, isFalse);
      expect(parsed.isAdmin, isTrue);

      final changeRaw = golden('auth_change_password');
      expect(changeRaw['ok'], isTrue, reason: 'the success envelope');
      // The app ignores the body but must not choke on it.
      await expectLater(
        AuthRepository(
          goldenDio(changeRaw),
        ).changePassword(currentPassword: 'old', newPassword: 'new'),
        completes,
      );
    });
  });

  group('tags contract', () {
    test('an unstyled tag parses with a null style', () async {
      final raw = golden('tags_unstyled');
      final items = raw['items']! as List<dynamic>;
      final tags = await TagsRepository(goldenDio(raw)).listTags();
      expect(tags, hasLength(items.length));
      for (final (index, tag) in tags.indexed) {
        final row = items[index]! as Map<String, dynamic>;
        expect(tag.name, row['name']);
        expect(tag.count, row['count']);
        expect(tag.style.isEmpty, isTrue);
      }
    });

    test('a styled tag parses icon and both colors', () async {
      final raw = golden('tags_styled');
      final rows = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final row = rows.firstWhere((entry) => entry['icon'] != null);
      final tags = await TagsRepository(goldenDio(raw)).listTags();
      final tag = tags.firstWhere((entry) => entry.name == row['name']);
      expect(tag.style.isEmpty, isFalse);
      expect(tag.style.icon, row['icon']);
      expect(tag.style.color, row['color']);
      // bg_color -> bgColor is exactly the kind of rename this pins.
      expect(tag.style.bgColor, row['bg_color']);
      expect(tag.style.bgColor, isNotNull);
      // The same body still carries unstyled rows, so both branches of the
      // style parse run against one real response.
      final plain = rows.firstWhere((entry) => entry['icon'] == null);
      expect(
        tags.firstWhere((entry) => entry.name == plain['name']).style.isEmpty,
        isTrue,
      );
    });
  });

  group('recipe contract', () {
    test('a page of cards parses every card field', () async {
      final raw = golden('recipes_page');
      final items = raw['items']! as List<dynamic>;
      final page = await RecipeRepository(
        dio: goldenDio(raw),
      ).listRecipes(page: 1);
      expect(page.total, raw['total']);
      expect(page.items, hasLength(items.length));
      expect(page.items, isNotEmpty);
      for (final (index, card) in page.items.indexed) {
        final row = items[index]! as Map<String, dynamic>;
        expect(card.id, row['id']);
        expect(card.slug, row['slug']);
        expect(card.title, row['title']);
        expect(card.category, row['category']);
        expect(card.heroImage, row['hero_image']);
        expect(card.tags, row['tags']);
        expect(card.servingsText, row['servings_text']);
        expect(card.totalMinutes, row['total_minutes']);
        expect(card.caloriesPerServing, row['calories_per_serving']);
        expect(card.favorite, row['favorite']);
        expect(card.variationCount, row['variation_count']);
      }
    });

    test('a search page carries the favorite flag as true', () async {
      // Captured from the ranked `?q=` path after the recipe was favorited,
      // so the card's `favorite` is pinned in BOTH states across the two
      // goldens instead of only its default.
      final raw = golden('recipes_search');
      final row =
          (raw['items']! as List<dynamic>).first as Map<String, dynamic>;
      expect(
        row['favorite'],
        isTrue,
        reason: 'the search golden is captured after the favorite is set',
      );
      expect(
        (golden('recipes_page')['items']! as List<dynamic>).first
            as Map<String, dynamic>,
        containsPair('favorite', false),
      );
      final page = await RecipeRepository(
        dio: goldenDio(raw),
      ).listRecipes(page: 1, query: 'asparagus');
      expect(page.items.single.favorite, isTrue);
      expect(page.items.single.slug, row['slug']);
    });

    test('the detail body parses the recipe and the personal data', () async {
      final raw = golden('recipe_detail');
      final recipe = raw['recipe']! as Map<String, dynamic>;
      final detail = await RecipeRepository(
        dio: goldenDio(raw),
      ).getRecipe('${recipe['slug']}');
      expect(detail.sourceSlug, raw['source_slug']);
      expect(detail.heroImageUrl, raw['hero_image_url']);
      expect(detail.baseHash, raw['base_hash']);
      expect(detail.baseHash, isNotNull, reason: 'the editor echoes this');
      expect(detail.favorite, raw['favorite']);
      expect(detail.note, raw['note']);
      expect(detail.note, isNotNull, reason: 'the golden carries a note');
      expect(detail.recipe.id, recipe['id']);
      expect(detail.recipe.slug, recipe['slug']);
      expect(detail.recipe.title, recipe['title']);
      expect(detail.recipe.tags, recipe['tags']);
      expect(
        detail.recipe.ingredients,
        hasLength((recipe['ingredients']! as List).length),
      );
      expect(detail.recipe.steps, hasLength((recipe['steps']! as List).length));
      expect(detail.recipe.ingredients, isNotEmpty);
      expect(detail.recipe.steps, isNotEmpty);
    });
  });

  group('library contract', () {
    test('a scan report parses every branch the server can report', () async {
      final raw = golden('library_last_scan');
      final scan = raw['last_scan']! as Map<String, dynamic>;
      final report = await LibraryRepository(goldenDio(raw)).lastScan();
      expect(report, isNotNull);
      expect(report!.startedAt, scan['started_at']);
      expect(report.filesSeen, scan['files_seen']);
      expect(report.elapsedMs, scan['elapsed_ms']);
      expect(report.updatedFromDisk, scan['updated_from_disk']);
      expect(report.added, scan['added']);
      expect(report.reExported, scan['re_exported']);
      expect(report.conflictFiles, scan['conflict_files']);

      final skipped = scan['skipped']! as List<dynamic>;
      expect(report.skipped, hasLength(skipped.length));
      for (final (index, entry) in report.skipped.indexed) {
        final row = skipped[index]! as Map<String, dynamic>;
        expect(entry.file, row['file']);
        expect(entry.reason, row['reason']);
        expect(entry.file, isNotEmpty);
        expect(entry.reason, isNotEmpty);
      }
      // The golden deliberately exercises all five lists, so a report that
      // parsed them away would read as "clean".
      expect(report.clean, isFalse);
    });
  });

  group('import contract', () {
    test('candidates parse the import dir and each source folder', () async {
      final raw = golden('import_candidates');
      final items = raw['items']! as List<dynamic>;
      final parsed = await ImportRepository(goldenDio(raw)).candidates();
      expect(parsed.importDir, raw['import_dir']);
      expect(parsed.items, hasLength(items.length));
      for (final (index, candidate) in parsed.items.indexed) {
        final row = items[index]! as Map<String, dynamic>;
        expect(candidate.path, row['path']);
        expect(candidate.kind, row['kind']);
        expect(candidate.fileCount, row['file_count']);
      }
    });

    test('a finished import job parses its counters and log', () async {
      final raw = golden('import_job');
      final parsed = await ImportRepository(
        goldenDio(raw),
      ).job((raw['id']! as num).toInt());
      expect(parsed.id, raw['id']);
      expect(parsed.status, raw['status']);
      expect(parsed.running, isFalse);
      expect(parsed.legacy, raw['legacy']);
      expect(parsed.sourcePath, raw['source_path']);
      expect(parsed.total, raw['total']);
      expect(parsed.done, raw['done']);
      expect(parsed.imported, raw['imported']);
      expect(parsed.updated, raw['updated']);
      expect(parsed.skipped, raw['skipped']);
      expect(parsed.failed, raw['failed']);
      expect(parsed.log, hasLength((raw['log']! as List).length));
      expect(parsed.log, isNotEmpty, reason: 'the golden records a failure');
    });
  });

  group('nutrition contract', () {
    test('v128 (YL1): a section label body parses its unit and its words', () {
      final raw = golden('nutrition_section_label');
      final parsed = RecipeNutrition.fromJson(raw);
      expect(
        (raw['basis_unit'], raw['yield_words']),
        ('batch', 'enough for one 9-inch pie'),
      );
      expect(
        (parsed.basisUnit, parsed.yieldWords),
        ('batch', 'enough for one 9-inch pie'),
      );
      expect(parsed.perBatch, isTrue);
    });

    test('the label body parses totals and every nutrient row', () async {
      final raw = golden('nutrition');
      final perServing = raw['per_serving']! as Map<String, dynamic>;
      final parsed = await NutritionRepository(
        goldenDio(raw),
      ).nutrition('rich-chocolate-bundt-cake');
      expect(parsed.status, raw['status']);
      expect(parsed.exists, isTrue);
      expect(parsed.servingBasis, raw['serving_basis']);
      expect(raw['basis_kind'], 'per_serving');
      expect(parsed.basisKind, raw['basis_kind']);
      expect(parsed.perBatch, isFalse);
      // v128 (YL1): the two additive keys, null on a serves recipe.
      expect(raw.containsKey('basis_unit'), isTrue);
      expect(raw.containsKey('yield_words'), isTrue);
      expect(parsed.basisUnit, raw['basis_unit']);
      expect(parsed.yieldWords, raw['yield_words']);
      expect(parsed.caloriesPerServing, raw['calories_per_serving']);
      expect(parsed.totalGrams, raw['total_grams']);
      expect(parsed.matchedCount, raw['matched_count']);
      expect(parsed.totalCount, raw['total_count']);
      expect(parsed.lowConfidence, raw['low_confidence']);
      expect(raw['no_amount_count'], isA<int>());
      expect(parsed.noAmountCount, raw['no_amount_count']);
      expect(parsed.computedAt, raw['computed_at']);
      expect(parsed.computingJobId, isNull, reason: 'no compute in flight');

      expect(parsed.perServing.keys, perServing.keys);
      for (final entry in perServing.entries) {
        final row = entry.value! as Map<String, dynamic>;
        final value = parsed.perServing[entry.key]!;
        expect(value.label, row['label']);
        expect(value.amount, row['amount']);
        expect(value.unit, row['unit']);
        expect(value.dvPercent, row['dv_percent']);
      }
      // This real body is honestly partial — fewer lines contribute
      // nutrients than the recipe has — so the amber badge must be lit.
      expect(
        raw['matched_count']! as num,
        lessThan(raw['total_count']! as num),
        reason: 'the golden is a partially-matched recipe',
      );
      expect(parsed.needsReview, isTrue);
    });

    test(
      'the match list parses matches, grams basis, and candidates',
      () async {
        final raw = golden('nutrition_matches');
        final items = raw['items']! as List<dynamic>;
        final parsed = await NutritionRepository(
          goldenDio(raw),
        ).matches('rich-chocolate-bundt-cake');
        expect(parsed, hasLength(items.length));
        expect(parsed, isNotEmpty);

        var withGramBasis = 0;
        var withoutGrams = 0;
        for (final (index, line) in parsed.indexed) {
          final row = items[index]! as Map<String, dynamic>;
          expect(line.position, row['position']);
          expect(line.raw, row['raw']);
          // The apply-to-all reach, in both units.
          expect(line.others, row['others']);
          expect(line.othersLines, row['others_lines']);

          final candidates = (row['candidates'] as List<dynamic>?) ?? const [];
          expect(line.candidates, hasLength(candidates.length));
          for (final (slot, candidate) in line.candidates.indexed) {
            final entry = candidates[slot]! as Map<String, dynamic>;
            expect(candidate.fdcId, entry['fdc_id']);
            expect(candidate.description, entry['description']);
            expect(candidate.dataType, entry['data_type']);
            expect(candidate.kcalPer100g, entry['kcal_per_100g']);
            expect(candidate.confidence, entry['confidence']);
          }

          // Every line of a computed recipe carries a match; the null-match
          // branch has its own golden below.
          final match = row['match']! as Map<String, dynamic>;
          expect(line.fdcId, match['fdc_id']);
          expect(line.description, match['description']);
          expect(line.dataType, match['data_type']);
          expect(line.confidence, match['confidence']);
          expect(line.grams, match['grams']);
          expect(line.gramSource, match['gram_source']);
          expect(line.gramBasis, match['gram_basis']);
          expect(line.status, match['status']);
          if (match['gram_basis'] != null) {
            withGramBasis += 1;
          }
          if (match['grams'] == null) {
            withoutGrams += 1;
          }
        }
        // The golden is a real, honestly-partial recipe, so both sides of the
        // nullable fields are actually exercised above rather than assumed.
        expect(withGramBasis, greaterThan(0));
        expect(
          withoutGrams,
          greaterThan(0),
          reason: 'the un-resolvable lines keep the null-grams branch alive',
        );
        expect(withGramBasis, lessThan(parsed.length));
      },
    );

    test('the matcher-v8 bases and holds parse and read in words', () async {
      // Real corpus lines computed over the recorded FDC answers: the
      // citrus-juice and egg-sum second foods, a pinch, bird pieces on the
      // whole-bird record and a fresh ham (v14: on the fresh shank half,
      // no longer held off the cured record — checkpoint 8, B7).
      final raw = golden('nutrition_matches_rules');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final parsed = await NutritionRepository(
        goldenDio(raw),
      ).matches('nutrition-rules-sample');
      expect(parsed, hasLength(items.length));
      for (final (index, line) in parsed.indexed) {
        final match = items[index]['match']! as Map<String, dynamic>;
        expect(line.gramBasis, match['gram_basis']);
        expect(line.hold, match['hold']);
      }
      expect(
        [for (final line in parsed) line.gramBasis],
        containsAll(<Matcher>[
          contains('juice only (the zest is dropped)'),
          // RE-PIN (M101 batch, v114): was 'summed on the whole egg'.
          contains('each on its own record'),
          contains('1/16 tsp (USDA tsp portion)'),
          contains('approximate (gross weight, no USDA refuse portion)'),
          contains('× 0.61 edible (USDA ready-to-cook yield)'),
          contains('nutrients of "Cabbage, chinese (pe-tsai), raw"'),
          // Matcher v11: napa grams entered by hand, and the pasta water's
          // salt whose eaten "plus" part is its grams.
          equals(
            'entered by hand · nutrients of "Cabbage, chinese (pe-tsai), raw"',
          ),
          // RE-PIN (M112 batch, v130): counted unheld, its basis gains v121's
          // clause (was 'discarded in cooking — only "plus 1 teaspoon table
          // salt" counted').
          equals(
            'discarded in cooking — only "plus 1 teaspoon table salt" counted'
            ' · not counted: 1 tablespoon the steps drain off or discard',
          ),
        ]),
      );
      final held = {
        for (final line in parsed)
          if (line.hold != null) line.hold!: holdReason(line.hold),
      };
      // RE-PIN (M112 batch, v130): the salt is counted, so the rules golden
      // holds `in_shell` alone (was {'in_shell', 'discarded_medium'}); the
      // held liquid is the held-liquid golden's lemon juice (Q10, RULED (a)).
      expect(held.keys, {'in_shell'});
      // No golden line carries it since v14: the reason is read directly.
      expect(holdReason('cured_for_fresh'), contains('a preserved record'));
      expect(held['in_shell'], contains('Bought in the shell'));
      final liquid = [
        for (final item
            in golden('nutrition_matches_held_liquid')['items'] as List)
          IngredientMatch.fromJson(item as Map<String, dynamic>),
      ].singleWhere((m) => m.position == 1);
      expect(liquid.hold, 'discarded_medium');
      expect(holdReason(liquid.hold), contains('drained cooking water'));
    });

    test('a line on a food typed from its package counts, the food offered '
        'first among its candidates, and its label is complete', () {
      final line = IngredientMatch.fromJson(
        (golden('nutrition_matches_typed_food')['items'] as List)[1]
            as Map<String, dynamic>,
      );
      expect(
        (line.description, line.dataType, line.grams, line.gramSource),
        ('Red curry paste', 'Typed from a package', 15, 'package'),
      );
      expect(line.candidates.first.fdcId, line.fdcId);
      expect(matchBucketOf(line), isNot(MatchBucket.noAmount));
      final raw = golden('nutrition_typed_food');
      expect(raw['typed_figures'], isTrue);
      expect(RecipeNutrition.fromJson(raw).status, 'complete');
      expect(RecipeNutrition.fromJson(raw).typedFigures, isTrue);
      expect(
        RecipeNutrition.fromJson(
          golden('nutrition_section_label'),
        ).typedFigures,
        isFalse,
      );
      // What the form edits: a line the package does not print is absent.
      expect((line.onTypedFood, line.candidates.first.isTyped), (true, true));
      expect(line.typed!.toJson(), {
        'id': line.fdcId,
        'name': 'Red curry paste',
        'serving': '1 Tbsp (15 g)',
        'figures': {'energy': 20.0, 'fat': 0.5, 'sodium': 570.0, 'carbs': 4.0},
      });
      final oil = IngredientMatch.fromJson(
        (golden('nutrition_matches_typed_food')['items'] as List)[0]
            as Map<String, dynamic>,
      );
      expect((oil.onTypedFood, oil.typed), (false, null));
      expect(oil.candidates.first.isTyped, isFalse);
    });

    test('the food search answers the foods typed before beside the reason '
        'USDA gave nothing', () async {
      final raw = golden('nutrition_search_usda_error');
      final found = await NutritionRepository(
        goldenDio(raw),
      ).searchFoods('curry paste');
      expect(found.items.single.description, 'Red curry paste');
      expect(found.items.single.isTyped, isTrue);
      expect(found.usdaError, (raw['usda_error'] as Map)['message']);
      expect(
        (found.query, found.cached, found.cachedAt),
        ('curry paste', false, null),
      );
    });

    test('what a line counts on a serving size being typed, in every state '
        'the server answers', () async {
      Future<ServingPreview?> ask(String name) => NutritionRepository(
        goldenDio(golden('nutrition_serving_$name')),
      ).servingPreview('roast', 1, raw: 'line', serving: '1 Tbsp (15 g)');
      const none = (
        state: ServingState.noAmount,
        grams: 0.0,
        lineAmount: '',
        servings: '',
        one: false,
        mlAsGrams: false,
      );
      expect(await ask('counts'), (
        state: ServingState.counts,
        grams: 15.0,
        lineAmount: '1 tablespoon',
        servings: '1',
        one: true,
        mlAsGrams: false,
      ));
      expect(await ask('ml'), (
        state: ServingState.counts,
        grams: 15.0,
        lineAmount: '1 tablespoon',
        servings: '3',
        one: false,
        mlAsGrams: true,
      ));
      expect(await ask('weight'), (
        state: ServingState.weight,
        grams: 283.495,
        lineAmount: '10 ounces',
        servings: '',
        one: false,
        mlAsGrams: false,
      ));
      expect((await ask('can'))!.lineAmount, 'printed weight');
      expect(await ask('unreadable'), (
        state: ServingState.unreadable,
        grams: 0.0,
        lineAmount: '1 tablespoon',
        servings: '',
        one: false,
        mlAsGrams: false,
      ));
      expect(await ask('no_amount'), none);
      expect(await ask('silent'), isNull);
      // The real body with its grams gone (SYNTHESIZED): no half sentence.
      await expectLater(
        NutritionRepository(
          goldenDio(golden('nutrition_serving_counts')..remove('grams')),
        ).servingPreview('roast', 1, raw: 'line', serving: '1 Tbsp (15 g)'),
        throwsA(isA<RepositoryException>()),
      );
    });

    test('the two refusals of a typed food are told apart by their code, and '
        'neither prints the server\'s words', () async {
      for (final (name, code) in [
        ('refused', ApiErrorCodes.typedFood),
        ('name_taken', ApiErrorCodes.typedFoodNameTaken),
      ]) {
        await expectLater(
          NutritionRepository(
            goldenDio(golden('nutrition_typed_food_$name'), statusCode: 422),
          ).saveTypedFood(
            'roast',
            1,
            raw: 'line',
            food: const TypedFood(name: '', serving: '', figures: {}),
          ),
          throwsA(
            isA<RepositoryException>()
                .having((e) => e.code, 'code', code)
                .having(
                  (e) => e.message,
                  'message',
                  'Something went wrong on the server. Please try again.',
                ),
          ),
        );
      }
    });

    // Run 054 S5/O6: the server's real answer after a pick alone on 0799's
    // starter feeding — overridden, no grams, the hold kept — buckets No
    // grams, and the line still says why it is held, with its ways out.
    testWidgets('a pick alone on a held line reads its hold in No grams', (
      tester,
    ) async {
      final raw = golden('nutrition_matches_held_pick');
      final parsed = await tester.runAsync(
        () => NutritionRepository(goldenDio(raw)).matches('sourdough-starter'),
      );
      final row = parsed!.first;
      expect(
        (row.status, row.grams, row.hold),
        ('overridden', null, 'starter_discard'),
      );
      expect(matchBucketOf(row), MatchBucket.noAmount);
      expect(confirmsWithAmount(row), isFalse);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WhyLine(match: row, bucket: matchBucketOf(row)),
          ),
        ),
      );
      expect(
        find.textContaining(
          '${holdReason(row.hold)!} — held out of the totals. Skip if it is '
          'poured away, or enter the grams that are eaten; picking another '
          'food keeps it held',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('no amount found'), findsNothing);
    });

    test('an uncomputed recipe parses as unmatched lines', () async {
      // A real GET .../nutrition/matches on a recipe nobody has computed:
      // every item is `"match": null`, which is the branch that turns into
      // fdcId == null / status == 'unmatched'.
      final raw = golden('nutrition_matches_uncomputed');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(items, isNotEmpty);
      expect(
        items.every((row) => row['match'] == null),
        isTrue,
        reason: 'this golden exists to carry null matches',
      );
      final parsed = await NutritionRepository(goldenDio(raw)).matches(
        'brown-butter-gemelli-with-asparagus-walnuts-and-lemony-ricotta',
      );
      expect(parsed, hasLength(items.length));
      for (final (index, line) in parsed.indexed) {
        expect(line.position, items[index]['position']);
        expect(line.raw, items[index]['raw']);
        expect(line.fdcId, isNull);
        expect(line.status, 'unmatched');
        expect(line.grams, isNull);
        expect(line.candidates, isEmpty);
        // The uncached branch keeps the line's own amount (S3: a bare
        // count reads as the count, "1 unit Lemon" -> "1").
        expect(line.lineAmount, items[index]['line_amount']);
        expect(line.kcalPer100g, items[index]['kcal_per_100g']);
        expect(line.portions, hasLength(0));
      }
      expect(
        [for (final line in parsed.take(2)) line.lineAmount],
        ['8 ounce', '1'],
      );
      expect(parsed.last.lineAmount, isNull);
    });

    test('the foods a line offers a choice of parse in its order; without the '
        'key, or without a match, too', () async {
      final raw = golden('nutrition_matches_choice');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final parsed = await NutritionRepository(goldenDio(raw)).matches('slug');
      expect(parsed, hasLength(5));
      for (final (index, line) in parsed.indexed) {
        final choice = (items[index]['choice']! as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(line.choice, hasLength(choice.length));
        for (final (i, food) in line.choice.indexed) {
          expect(food.words, choice[i]['words']);
          final match = choice[i]['match'] as Map<String, dynamic>?;
          expect(food.match?.fdcId, match?['fdc_id']);
          expect(food.match?.description, match?['description']);
          expect(food.match?.dataType, match?['data_type']);
          expect(food.match?.confidence, match?['confidence']);
          expect(food.match?.kcalPer100g, match?['kcal_per_100g']);
        }
      }
      expect(
        [for (final food in parsed[1].choice) (food.words, food.match?.fdcId)],
        [('bucatini, linguine', 169736), ('perciatelli', null)],
      );
      // The other branch of fromJson, for a row whose `match` is null, reads
      // the key too. EDITED: no golden holds such a row with `choice`.
      expect(
        IngredientMatch.fromJson({...items[1], 'match': null}).choice,
        hasLength(2),
      );
      // An older server, and every line the rule does not let in: no key.
      expect(
        IngredientMatch.fromJson({...items[0]}..remove('choice')).choice,
        isEmpty,
      );
    });

    test('Run 046: every line_amount, kcal_per_100g and portion field of '
        'the matches golden parses, a portion unit included', () async {
      final raw = golden('nutrition_matches');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final parsed = await NutritionRepository(
        goldenDio(raw),
      ).matches('nutrition-sample');
      var units = 0;
      for (final (index, line) in parsed.indexed) {
        final row = items[index];
        expect(line.lineAmount, row['line_amount']);
        expect(line.kcalPer100g, row['kcal_per_100g']);
        final portions = (row['portions'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
        expect(line.portions, hasLength(portions.length));
        for (final (i, portion) in line.portions.indexed) {
          expect(portion.unit, portions[i]['unit']);
          expect(portion.grams, portions[i]['grams']);
          if (portion.unit != null) {
            units += 1;
          }
        }
      }
      // The sour cream and the flour carry an FDC "racc" portion.
      expect(units, greaterThan(0));
    });

    test('the bulk counts parse every scope and fail CLOSED', () async {
      final raw = golden('nutrition_bulk_counts');
      final dio = goldenDio(raw);
      final counts = await NutritionRepository(dio).bulkCounts();
      expect(counts.missing, raw['missing']);
      expect(counts.stale, raw['stale']);
      expect(counts.all, raw['all']);
      for (final scope in BulkScope.values) {
        expect(counts.of(scope), raw[scope.wireName]);
      }
      expect(
        (dio.httpClientAdapter as GoldenAdapter).requests.single.path,
        '/api/v1/nutrition/bulk/counts',
      );
      // A dropped key must be an error, never 0 — a 0 here disables the
      // compute button (a Stale of 0 reads as "nothing is stale").
      for (final scope in BulkScope.values) {
        final mutated = Map<String, dynamic>.from(raw)..remove(scope.wireName);
        await expectLater(
          NutritionRepository(goldenDio(mutated)).bulkCounts(),
          throwsA(isA<RepositoryException>()),
          reason: 'a missing ${scope.wireName} count must not read as 0',
        );
      }
    });

    test('the review queue parses buckets, rows, and their recipes', () async {
      final raw = golden('nutrition_review');
      final buckets = (raw['buckets']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final report = await RecipeRepository(
        dio: goldenDio(raw),
      ).getNutritionReview(page: 1);
      expect(report.total, raw['total']);
      expect(report.page, raw['page']);
      expect(report.limit, raw['limit']);

      expect(report.buckets, hasLength(buckets.length));
      expect(report.buckets, isNotEmpty);
      for (final (index, bucket) in report.buckets.indexed) {
        expect(bucket.id, buckets[index]['id']);
        expect(bucket.label, buckets[index]['label']);
        expect(bucket.count, buckets[index]['count']);
      }

      expect(report.items, hasLength(items.length));
      expect(report.items, isNotEmpty, reason: 'the golden flags a line');
      expect(
        report.items.map((line) => line.finishes),
        contains(1),
        reason: 'the golden holds a last open line',
      );
      for (final (index, line) in report.items.indexed) {
        final row = items[index];
        final recipe = row['recipe']! as Map<String, dynamic>;
        expect(line.position, row['position']);
        expect(line.raw, row['raw']);
        expect(line.bucket, row['bucket']);
        expect(line.recipe.id, recipe['id']);
        expect(line.recipe.slug, recipe['slug']);
        expect(line.recipe.title, recipe['title']);
        expect(line.key, '${recipe['slug']}#${row['position']}');
        // A line item's `finishes`: 1 on its recipe's last open line.
        expect(line.finishes, row['finishes']);
        final match = row['match']! as Map<String, dynamic>;
        expect(line.match, isNotNull);
        expect(line.match!.fdcId, match['fdc_id']);
        expect(line.match!.description, match['description']);
        expect(line.match!.dataType, match['data_type']);
        expect(line.match!.confidence, match['confidence']);
        expect(line.match!.grams, match['grams']);
        expect(line.match!.gramSource, match['gram_source']);
        expect(line.match!.status, match['status']);
        expect(line.match!.hold, match['hold']);
      }
    });

    test('the grouped queue parses the group fields', () async {
      final raw = golden('nutrition_review_grouped');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final dio = goldenDio(raw);
      final report = await RecipeRepository(
        dio: dio,
      ).getNutritionReview(page: 1, grouped: true);

      // Grouped mode is a MODE on the same endpoint, not a new one.
      final sent = (dio.httpClientAdapter as GoldenAdapter).requests.single;
      expect(sent.path, '/api/v1/admin/nutrition_review');
      expect(sent.queryParameters['group'], 'item');

      // `total` stays a LINE count in both modes; `groups` is the new one.
      expect(report.total, raw['total']);
      expect(report.groups, raw['groups']);
      expect(report.groups, isNotNull);
      for (final (index, bucket) in report.buckets.indexed) {
        final b =
            (raw['buckets']! as List<dynamic>)[index] as Map<String, dynamic>;
        expect(bucket.count, b['count']);
        expect(bucket.groups, b['groups']);
      }

      expect(report.items, hasLength(items.length));
      expect(report.items, isNotEmpty, reason: 'the golden flags a group');
      for (final (index, group) in report.items.indexed) {
        final row = items[index];
        final grams = (row['grams']! as Map).cast<String, dynamic>();
        // The example line is at TOP LEVEL, so the key, the fix pane and
        // queueShouldAdvance are untouched by grouping.
        expect(
          group.key,
          '${(row['recipe']! as Map)['slug']}#'
          '${row['position']}',
        );
        expect(group.raw, row['raw']);
        expect(group.itemKey, row['item_key']);
        expect(group.item, row['item']);
        expect(group.lines, row['lines']);
        expect(group.recipes, row['recipes']);
        expect(group.decided, row['decided']);
        expect(group.gramsMin, grams['min']);
        expect(group.gramsMax, grams['max']);
        expect(group.gramsMissing, grams['missing']);
        expect(group.finishes, row['finishes']);
        expect(group.lastOpen, row['last_open']);
        expect([
          for (final r in group.finishesRecipes) {'id': r.id, 'title': r.title},
        ], row['finishes_recipes']);
      }
      // The whole-library banner.
      expect(report.finishable, raw['finishable']);
      expect(report.openRecipes, raw['open_recipes']);
      expect(report.finishable, greaterThan(0));
      expect(
        report.items.any((group) => group.finishes > 0),
        isTrue,
        reason: 'the golden carries a group that finishes a recipe',
      );

      // The order rides as `sort`, and only in grouped mode.
      final sorted = goldenDio(raw);
      await RecipeRepository(
        dio: sorted,
      ).getNutritionReview(page: 1, grouped: true, sort: 'worst');
      expect(
        (sorted.httpClientAdapter as GoldenAdapter)
            .requests
            .single
            .queryParameters['sort'],
        'worst',
      );
    });

    test(
      'C1: the confirm-with-amount receipt parses applied.completed',
      () async {
        final raw = golden('nutrition_confirm_applied');
        final applied = raw['applied']! as Map<String, dynamic>;
        expect(applied.keys, containsAll(['recipes', 'lines', 'failed']));
        expect(applied, contains('completed'));
        final dio = goldenDio(raw);
        final result = await NutritionRepository(dio).overrideMatch(
          'nutrition-rules-sample',
          12,
          confirmed: true,
          grams: 452,
          applyToAll: true,
        );
        expect(result.applied!.completed, applied['completed']);
        expect(result.applied!.completedRecipes, applied['completed_recipes']);
        expect(result.applied!.recipes, applied['recipes']);
        expect(applied, contains('moved'));
        expect(result.applied!.moved, applied['moved']);
        expect(
          applied.keys,
          containsAll(['decided', 'gone', 'failed_lines', 'unavailable']),
        );
        // The butter line took its amount with the confirm.
        final butter = result.matches.singleWhere((m) => m.position == 12);
        expect(butter.status, 'confirmed');
        expect(butter.grams, 452);
        expect((dio.httpClientAdapter as GoldenAdapter).requests.single.data, {
          'grams': 452.0,
          'confirmed': true,
          'apply_to_all': true,
        });
      },
    );

    test(
      "the receipt's decided, gone, failed_lines and unavailable parse "
      "(the golden's keys, non-zero counts so a default 0 cannot pass)",
      () async {
        final raw = golden('nutrition_confirm_applied');
        final applied = Map<String, dynamic>.of(
          raw['applied']! as Map<String, dynamic>,
        );
        for (final key in [
          'moved',
          'decided',
          'gone',
          'failed_lines',
          'unavailable',
        ]) {
          expect(applied, contains(key));
        }
        applied.addAll({
          'moved': 1,
          'decided': 2,
          'gone': 3,
          'failed_lines': 4,
          'unavailable': 5,
        });
        final result = await NutritionRepository(
          goldenDio({...raw, 'applied': applied}),
        ).overrideMatch('nutrition-rules-sample', 12, applyToAll: true);
        final got = result.applied!;
        expect(
          (got.moved, got.decided, got.gone, got.failedLines, got.unavailable),
          (1, 2, 3, 4, 5),
        );
      },
    );

    test('v41: child, parts, flag, includes, partial and the slim queue '
        'child parse from the new goldens (non-default)', () async {
      final subrecipe = await NutritionRepository(
        goldenDio(golden('nutrition_matches_subrecipe')),
      ).matches('blueberry-pie');
      final dough = subrecipe.first;
      final child = dough.child!;
      expect(
        (child.state, child.slug, child.title, child.shareText, child.why),
        (
          'routed',
          'all-butter-double-crust-pie-dough',
          'All-Butter Double-Crust Pie Dough',
          '1',
          'default',
        ),
      );
      expect(child.isDefault, isTrue);
      expect(child.name, 'double-crust pie dough');
      expect(child.yieldText, 'MAKES ENOUGH FOR ONE 9-INCH PIE');
      expect(child.yieldUnits, [(unit: 'recipe', perRecipe: 1.0)]);
      expect(
        (child.grams, child.kcal, child.kcalPerServing),
        // RE-PIN (M90 batch, v89, sugar): the re-captured golden's dough at
        // the corpus's printed cup (was 642.9, 3056.69, 382.09).
        // RE-PIN (M86 batch, v90, 958: the dough's 2346387 sour cream): was
        // 3056.05, 382.01.
        // RE-PIN (M102 batch, v115: the dough's 354.37 g of unbleached flour
        // on 789951, × 3.58 for × 3.66 = −28.35): was 3054.47, 381.81.
        (642.7, 3026.12, 378.27),
      );
      expect((child.kind, child.parentKind), ('dough', 'pie'));
      expect(
        [for (final c in child.candidates) c.group],
        ['note_named', 'note_named', 'note_named', 'similar'],
        reason: 'v44 S14 a: other_section lists child sections only',
      );
      final first = child.candidates.first;
      expect(
        (first.note, first.current, first.isDefault, first.pickable),
        ('named first', true, true, true),
      );
      final similar = child.candidates.last;
      expect(
        (similar.slug, similar.pickable, similar.hostTitle),
        ('foolproof-all-butter-dough-for-double-crust-pie', false, null),
      );
      expect(dough.flag, startsWith('approximation (the first dough'));
      expect(subrecipe[2].child, isNull);
      expect(subrecipe[2].parts, isEmpty);

      final held = (await NutritionRepository(
        goldenDio(golden('nutrition_matches_choose_recipe')),
      ).matches('free-form-apple-tart')).last;
      expect(
        (held.hold, held.child!.state, held.child!.reason),
        ('choose_recipe', 'held', 'missing'),
      );
      expect(matchBucketOf(held), MatchBucket.chooseRecipe);

      final rules = await NutritionRepository(
        goldenDio(golden('nutrition_matches_rules')),
      ).matches('nutrition-rules-sample');
      final bacon = rules.singleWhere((m) => m.position == 13);
      expect(
        [for (final p in bacon.parts) (p.fdcId, p.grams, p.role)],
        // Matcher v51 (M49): AH-102 item 1981's 0.33 (was 114.25).
        [(168322, 93.55, 'cooked'), (172345, 38.7, 'kept_fat')],
      );
      expect(bacon.parts.last.description, 'Animal fat, bacon grease');
      expect(bacon.parts.last.dataType, 'SR Legacy');
      expect(
        bacon.flag,
        'approximate (USDA AH-102 item 1981: bacon, sliced, all methods → '
        'cooked 33 % (18–43))',
      );

      final label = await NutritionRepository(
        goldenDio(golden('nutrition_subrecipe')),
      ).nutrition('blueberry-pie');
      expect(label.includes, [
        (
          slug: 'all-butter-double-crust-pie-dough',
          title: 'All-Butter Double-Crust Pie Dough',
          section: null,
          hostTitle: null,
          flag: 'approximation',
        ),
      ]);
      expect(label.partial, isEmpty);
      final partial = await NutritionRepository(
        goldenDio(golden('nutrition_choose_recipe')),
      ).nutrition('free-form-apple-tart');
      expect(partial.partial, [
        (
          position: 5,
          kind: 'held',
          name: 'Rustic Tart Dough',
          title: null,
          matched: null,
          total: null,
          reason: 'missing',
        ),
      ]);

      final queue = await RecipeRepository(
        dio: goldenDio(golden('nutrition_review_choose_recipe')),
      ).getNutritionReview(page: 1);
      expect([
        for (final b in queue.buckets) b.label,
      ], contains('Choose recipe'));
      final slim = queue.items.single.match!.child!;
      expect(
        (slim.state, slim.reason, slim.name, slim.shareText, slim.why),
        ('held', 'missing', 'Rustic Tart Dough', '1', 'none'),
      );
      expect(slim.candidates, isEmpty);
    });

    test('v44: section, state and host_title parse NON-default from the '
        'section goldens; the queue item carries its section', () async {
      Future<IngredientMatch> row(String name, String slug, int at) async =>
          (await NutritionRepository(
            goldenDio(golden(name)),
          ).matches(slug)).singleWhere((m) => m.position == at);

      // Two OWN sections share their host's slug: two keys, both ready.
      final pick = (await row(
        'nutrition_matches_section_pick',
        'glazed-spiral-sliced-ham',
        2,
      )).child!;
      expect(
        [
          for (final c in pick.candidates)
            (c.group, c.slug, c.section, c.state, c.pickable, c.hostTitle),
        ],
        [
          (
            'own_section',
            'glazed-spiral-sliced-ham',
            'Maple-Orange Glaze',
            'ready',
            true,
            null,
          ),
          (
            'own_section',
            'glazed-spiral-sliced-ham',
            'Cherry-Port Glaze',
            'ready',
            true,
            null,
          ),
        ],
      );
      expect({for (final c in pick.candidates) c.key}, hasLength(2));

      final other = (await row(
        'nutrition_matches_section_other',
        'pumpkin-pie',
        0,
      )).child!;
      expect(
        (other.state, other.slug, other.title, other.section, other.hostTitle),
        (
          'routed',
          'basic-double-crust-pie-dough',
          'Basic Single-Crust Pie Dough',
          'Basic Single-Crust Pie Dough',
          'Basic Double-Crust Pie Dough',
        ),
      );
      final sibling = other.candidates.single;
      expect(
        (sibling.group, sibling.section, sibling.state, sibling.hostTitle),
        (
          'other_section',
          'Basic Single-Crust Pie Dough',
          'ready',
          'Basic Double-Crust Pie Dough',
        ),
      );

      final own = (await row(
        'nutrition_matches_section_own',
        'chraime',
        7,
      )).child!;
      expect(
        (own.slug, own.title, own.section, own.hostTitle),
        ('chraime', 'Tabil', 'Tabil', null),
      );

      // RE-PIN (M51 batch, v52, rule PV): the prose dough counts its base,
      // the sibling Basic Single-Crust Pie Dough (was not_routed,
      // no_ingredients, section "Single-Crust Pie Dough for Custard Pies").
      final prose = (await row(
        'nutrition_matches_section_prose',
        'lemon-meringue-pie',
        0,
      )).child!;
      expect(
        (prose.state, prose.reason, prose.section, prose.hostTitle),
        (
          'routed',
          null,
          'Basic Single-Crust Pie Dough',
          'Basic Double-Crust Pie Dough',
        ),
      );

      // A library candidate keeps both at null.
      final library = (await row(
        'nutrition_matches_subrecipe',
        'blueberry-pie',
        0,
      )).child!.candidates.first;
      expect((library.section, library.state), (null, null));

      Future<RecipeNutrition> label(String name, String slug) =>
          NutritionRepository(goldenDio(golden(name))).nutrition(slug);
      expect((await label('nutrition_section_own', 'chraime')).includes, [
        (
          slug: 'chraime',
          title: 'Tabil',
          section: 'Tabil',
          hostTitle: null,
          flag: null,
        ),
      ]);
      expect((await label('nutrition_section_other', 'pumpkin-pie')).includes, [
        (
          slug: 'basic-double-crust-pie-dough',
          title: 'Basic Single-Crust Pie Dough',
          section: 'Basic Single-Crust Pie Dough',
          hostTitle: 'Basic Double-Crust Pie Dough',
          flag: null,
        ),
      ]);
      // RE-PIN (M51 batch, v52, rule PV): no partial line (was
      // [('not_routed', 'no_ingredients')]); the base is included, flagged.
      final lemon = await label(
        'nutrition_section_prose',
        'lemon-meringue-pie',
      );
      expect(lemon.partial, isEmpty);
      expect(lemon.includes, [
        (
          slug: 'basic-double-crust-pie-dough',
          title: 'Basic Single-Crust Pie Dough',
          section: 'Basic Single-Crust Pie Dough',
          hostTitle: 'Basic Double-Crust Pie Dough',
          flag: 'approximation',
        ),
      ]);

      final queue = await RecipeRepository(
        dio: goldenDio(golden('nutrition_review_section')),
      ).getNutritionReview(page: 1);
      // RE-PIN (M112 batch, v130): found by its section — the oysters group
      // sorts first since v130 (it finishes the rules sample).
      final satay = queue.items.singleWhere((i) => i.section == 'Satay Glaze');
      expect(
        (satay.recipe.slug, satay.recipe.title, satay.section, satay.position),
        (
          'grilled-glazed-pork-tenderloin-roast',
          'Grilled Glazed Pork Tenderloin Roast',
          'Satay Glaze',
          1,
        ),
      );
      // RE-PIN (M47 batch, v49 Q23 (a)): the golden is captured over every
      // flagged bucket since the Satay line went No match (was the Check
      // bucket alone: 3 other lines); its 5 other lines carry no section.
      // RE-PIN (M112 batch, v130): 4 other lines (was 5: the 0300 salt left
      // the queue), every other line but the Satay one.
      expect(
        [
          for (final i in queue.items)
            if (!identical(i, satay)) i.section,
        ],
        [null, null, null, null],
      );
    });

    test('v52: served_with, the whole-batch and prose-variation flags parse '
        'from the real captured bodies', () async {
      Future<RecipeNutrition> label(String name, String slug) =>
          NutritionRepository(goldenDio(golden(name))).nutrition(slug);
      Future<IngredientMatch> row(String name, String slug, int at) async =>
          (await NutritionRepository(
            goldenDio(golden(name)),
          ).matches(slug)).singleWhere((m) => m.position == at);

      // SW: Pan-Seared Salmon is complete; its chutney is served with it.
      final salmon = await label('nutrition_served_with', 'pan-seared-salmon');
      expect(
        (salmon.status, salmon.matchedCount, salmon.totalCount),
        ('complete', 4, 4),
      );
      expect(salmon.servedWith, [
        (position: 3, name: 'Sweet-and-Sour Chutney'),
      ]);
      expect(salmon.partial, isEmpty);
      expect(servedWithLines(salmon), [
        'Served with Sweet-and-Sour Chutney — not counted.',
      ]);
      expect(partialLines(salmon), isEmpty);

      // WB: Panna Cotta's coulis, one whole batch, flagged; the label
      // includes it as an approximation.
      final coulis = await row('nutrition_matches_wb', 'panna-cotta', 6);
      expect(
        (
          coulis.child!.state,
          coulis.child!.section,
          coulis.child!.share,
          coulis.grams,
          coulis.flag,
        ),
        (
          'routed',
          'Raspberry Coulis',
          1.0,
          748.2,
          'approximate (no amount on the line — the whole batch counted)',
        ),
      );
      final panna = await label('nutrition_wb', 'panna-cotta');
      expect(panna.status, 'complete');
      expect(
        includesLine(panna),
        'Includes 1 recipe: Raspberry Coulis (approximation)',
      );
      expect(panna.servedWith, isEmpty);

      // PV: Lemon Meringue Pie's prose dough, counted as its base.
      final dough = await row(
        'nutrition_matches_section_prose',
        'lemon-meringue-pie',
        0,
      );
      expect(
        dough.flag,
        "approximation (counted as Basic Single-Crust Pie Dough; the "
        "variation's changes are not read)",
      );
      expect(
        includesLine(
          await label('nutrition_section_prose', 'lemon-meringue-pie'),
        ),
        'Includes 1 recipe: Basic Single-Crust Pie Dough (a section of Basic '
        'Double-Crust Pie Dough; approximation)',
      );
      // Every other label body carries an empty served_with.
      expect(
        (await label('nutrition_subrecipe', 'blueberry-pie')).servedWith,
        isEmpty,
      );
    });

    test('C1: line_amount, portions (with fill) and the approximation basis '
        'parse from the rules golden', () async {
      final raw = golden('nutrition_matches_rules');
      final items = (raw['items']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final parsed = await NutritionRepository(
        goldenDio(raw),
      ).matches('nutrition-rules-sample');
      for (final (index, line) in parsed.indexed) {
        final row = items[index];
        expect(line.lineAmount, row['line_amount']);
        expect(line.kcalPer100g, row['kcal_per_100g']);
        final portions = (row['portions']! as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(line.portions, hasLength(portions.length));
        for (final (i, portion) in line.portions.indexed) {
          expect(portion.grams, portions[i]['grams']);
          expect(portion.amount, portions[i]['amount']);
          expect(portion.unit, portions[i]['unit']);
          expect(portion.description, portions[i]['description']);
          expect(portion.fill, portions[i]['fill']);
        }
      }
      final butter = parsed.singleWhere((m) => m.position == 12);
      expect(butter.lineAmount, '4 stick');
      // "Butter, without salt" (173430): its energy, 717 kcal per 100 g.
      expect(butter.kcalPer100g, 717);
      expect(
        [
          for (final p in butter.portions)
            if (p.fill != null) (p.description, p.fill),
        ],
        [('stick', 452.0)],
      );
      final pancetta = parsed.singleWhere((m) => m.position == 11);
      expect(
        pancetta.gramBasis,
        endsWith(
          ' · approximation (counted as Pork, cured, bacon, unprepared)',
        ),
      );
    });
  });
}
