import 'package:dart_mappable/dart_mappable.dart' show MapperException;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/nutrition/engine.dart'
    show cardLabelsOf, saveRecipe, syncCardFigures;
import 'package:salt_server/src/services/library_io.dart';
import 'package:salt_server/src/services/slugify.dart';
import 'package:salt_shared/salt_shared.dart';

final Logger _log = Logger('edit');

/// Source directory (and sources-table slug) grouping recipes created in the
/// app, as opposed to imported ones which keep their import source.
const String manualSourceSlug = 'my-recipes';

/// v111 Y5 (1): the longest slug the editor mints an id from (`manual-
/// <yyyymmdd>-<slug>[-<n>]`), cut before [_availableId] and
/// [SaltDatabase.availableSlug] read it — a 250-character title folds to a
/// slug of up to 750 (`½` → `1-2`), and the id is a FILE NAME: NAME_MAX is
/// 255 bytes, and the longest names derived from an id add `.yaml.tmp` (9,
/// `writeAtomically`), `.conflict-<yyyyMMddTHHmmss>[-<n>].yaml.tmp` (34;
/// 36 with `-2`…`-9`, 37 with `-10`…`-99`: `_conflictPathFor`) and
/// `-<yyyyMMdd-HHmmss>-<8 hex>.<jpg|png|webp>.tmp` (33 / 34, image_ingest) —
/// every name fits for an id of at most 218. 16 (`manual-YYYYMMDD-`) + 190
/// + a two-digit `-<n>` = 209, so every derived name is at most 246 bytes.
const int maxMintedSlugLength = 190;

/// Recipe-document keys a client submission may set.
///
/// Everything else (`id`, `slug`, `schema_version`, `extraction`) is
/// server-owned: preserved on update, generated on create. `source` is
/// special-cased — only its `name` and `url` are client-editable.
const Set<String> editableRecipeKeys = {
  'title',
  'servings',
  'category',
  'tags',
  'times',
  'background',
  'prep_notes',
  'ingredients',
  'steps',
  'subsections',
  'techniques',
  'images',
  'notes',
};

/// What a create/update returned: the stored recipe plus its source slug
/// (the detail-response shape is built from this) and whether anything
/// actually changed.
typedef EditResult = ({Recipe recipe, String sourceSlug, bool changed});

/// The `recipe` object of a create/update request body, or a 422.
Map<String, Object?> recipeObjectOf(Map<String, Object?> body) {
  final recipe = body['recipe'];
  if (recipe is! Map<String, Object?>) {
    throw const ValidationException(
      "Request body must carry a 'recipe' object.",
    );
  }
  return recipe;
}

/// Creates a recipe from a client [submission] (the `recipe` object of the
/// request body), stores it, and exports its canonical YAML.
///
/// Server-generated identity: id `manual-<yyyymmdd>-<slug>` (uniqued),
/// slug from the title (uniqued), source document `{name, type: manual,
/// url?}` grouped under the [manualSourceSlug] library directory.
EditResult createRecipe(
  SaltDatabase db,
  ServerConfig config,
  Map<String, Object?> submission,
) {
  final base = <String, Object?>{
    'schema_version': 2,
    'id': 'pending',
    'title': '',
    'slug': 'pending',
    'source': {'name': 'My Recipes', 'type': 'manual'},
  };
  final merged = _overlay(base, submission);
  var recipe = _recipeFromMap(merged);
  _validateRecipe(recipe);

  final full = slugify(recipe.title);
  var desiredSlug = full.length <= maxMintedSlugLength
      ? full
      : full.substring(0, maxMintedSlugLength).replaceFirst(RegExp(r'-+$'), '');
  // Run 095 U54: a title in a script [slugify] does not fold ("Борщ",
  // "麻婆豆腐") holds letters — it gets the base `recipe`.
  if (desiredSlug.isEmpty &&
      RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(recipe.title)) {
    desiredSlug = 'recipe';
  }
  if (desiredSlug.isEmpty) {
    throw const ValidationException(
      'Title must contain at least one letter or digit.',
    );
  }
  final id = _availableId(db, desiredSlug);
  final slug = db.availableSlug(desiredSlug, ownerId: id);
  recipe = _normalized(recipe).copyWith(id: id, slug: slug);

  db.transaction(() {
    db.upsertSource(
      slug: manualSourceSlug,
      name: 'My Recipes',
      type: 'manual',
    );
    _store(
      db,
      config,
      recipe,
      sourceSlug: manualSourceSlug,
      previousHash: null,
    );
  });
  _log.info('Created recipe ${recipe.id}');
  return (recipe: recipe, sourceSlug: manualSourceSlug, changed: true);
}

/// Applies a client [submission] to the recipe matching [key] (id or slug)
/// and re-exports its canonical YAML.
///
/// Merge semantics: editable keys *present* in the submission replace the
/// stored value (an explicit null clears an optional field); absent keys are
/// left untouched, so a script can update a single field safely. The slug is
/// deliberately stable across renames so shared links keep working.
EditResult updateRecipe(
  SaltDatabase db,
  ServerConfig config,
  String key,
  Map<String, Object?> submission, {
  String? baseHash,
}) {
  final existing = db.recipeByIdOrSlug(key);
  if (existing == null) {
    throw NotFoundException('recipe not found: $key');
  }
  final previousHash = db.contentHashOf(existing.recipe.id);
  // Optimistic concurrency (review B11): a client that echoes the
  // `base_hash` it loaded gets a 409 instead of silently obliterating a
  // concurrent save (two admins, or one editor open in two tabs). Clients
  // that send no hash (scripted merge-PUTs) keep last-write-wins.
  if (baseHash != null && baseHash != previousHash) {
    throw const ConflictException(
      'This recipe changed since you loaded it (another save landed). '
      'Reload to pick up those changes, then re-apply yours.',
    );
  }

  final merged = _overlay(existing.recipe.toMap(), submission);
  var recipe = _recipeFromMap(merged);
  _validateRecipe(recipe);
  recipe = _normalized(recipe, previous: existing.recipe).copyWith(
    id: existing.recipe.id,
    slug: existing.recipe.slug,
    schemaVersion: existing.recipe.schemaVersion,
    extraction: existing.recipe.extraction,
  );

  final canonical = RecipeYamlCodec.encode(recipe);
  if (contentHashOfText(canonical) == previousHash) {
    return (
      recipe: existing.recipe,
      sourceSlug: existing.sourceSlug,
      changed: false,
    );
  }
  _store(
    db,
    config,
    recipe,
    sourceSlug: existing.sourceSlug,
    previousHash: previousHash,
  );
  _log.info('Updated recipe ${recipe.id}');
  return (recipe: recipe, sourceSlug: existing.sourceSlug, changed: true);
}

/// Throws unless [role] names a place an image can attach. Routes call
/// this BEFORE saving the uploaded bytes, so an invalid role never leaves
/// an orphan file on disk.
void requireImageRole(String role) {
  if (role != 'hero' && role != 'gallery') {
    throw const ValidationException("'role' must be 'hero' or 'gallery'.");
  }
}

/// Attaches an already-stored library image (a `images/<file>` reference
/// from `saveRecipeImage`) to the recipe as its hero image or a gallery
/// entry, and re-exports the YAML like any other edit. The updated document
/// passes the same validation as a PUT — the gallery cap cannot be
/// bypassed upload-by-upload (which would leave the recipe uneditable).
EditResult attachRecipeImage(
  SaltDatabase db,
  ServerConfig config,
  String key, {
  required String reference,
  required String role,
  String? creditIfEmpty,
}) {
  requireImageRole(role);
  final existing = db.recipeByIdOrSlug(key);
  if (existing == null) {
    throw NotFoundException('recipe not found: $key');
  }
  var images = role == 'hero'
      ? existing.recipe.images.copyWith(hero: reference)
      : existing.recipe.images.copyWith(
          gallery: [...existing.recipe.images.gallery, reference],
        );
  // A web-fetched photo defaults the free-text credit to its download URL —
  // but only when no credit was ever written; an authored credit is never
  // touched (review Y6).
  if (creditIfEmpty != null &&
      (existing.recipe.images.credit?.trim() ?? '').isEmpty) {
    images = images.copyWith(credit: creditIfEmpty);
  }
  final previousHash = db.contentHashOf(existing.recipe.id);
  final recipe = existing.recipe.copyWith(images: images);
  _validateRecipe(recipe);
  _store(
    db,
    config,
    recipe,
    sourceSlug: existing.sourceSlug,
    previousHash: previousHash,
  );
  _log.info('Attached $role image to ${recipe.id}');
  return (recipe: recipe, sourceSlug: existing.sourceSlug, changed: true);
}

/// Deletes the recipe matching [key] (id or slug) and its library export.
///
/// [beforeDestructive] runs first (the caller passes the backup hook), so
/// the delete is recoverable while its `before-delete` backup survives
/// retention — the newest `BACKUP_RETENTION` per trigger are kept (see
/// pruneBackups), so a burst of deletes can age the earliest ones out.
/// Conflict copies and image files are left in place — they may be shared
/// or hand-managed.
void deleteRecipe(
  SaltDatabase db,
  ServerConfig config,
  String key, {
  void Function()? beforeDestructive,
}) {
  // Identity only: a recipe whose stored document no longer decodes must
  // still be deletable, or the reindex warning's "delete it" is unreachable.
  final existing = db.recipeIdentityByIdOrSlug(key);
  if (existing == null) {
    throw NotFoundException('recipe not found: $key');
  }
  beforeDestructive?.call();
  // Run 095 S2: a deleted library child leaves its readers stale (their
  // `child_stamp` names a label no longer there) — their figures go too.
  db.transaction(() {
    final labels = cardLabelsOf(db, existing.id);
    db.deleteRecipe(existing.id);
    syncCardFigures(db, labels);
  });
  deleteExport(config, existing.sourceSlug, existing.id);
  _log.info('Deleted recipe ${existing.id}');
}

/// Encodes, hashes, upserts, and exports [recipe] (whose slug is already
/// final). A hand-edited library file that would be overwritten is preserved
/// as a `.conflict-<timestamp>.yaml` copy by [exportRecipeYaml].
/// v111 Y5 (2): the upsert and the export in ONE transaction — an export
/// that throws (an I/O failure: the 500) leaves the database as it was (a
/// create: no row; an update: the old row).
void _store(
  SaltDatabase db,
  ServerConfig config,
  Recipe recipe, {
  required String sourceSlug,
  required String? previousHash,
}) {
  final canonical = RecipeYamlCodec.encode(recipe);
  db.transaction(() {
    saveRecipe(
      db,
      recipe,
      sourceSlug: sourceSlug,
      contentHash: contentHashOfText(canonical),
    );
    exportRecipeYaml(
      config: config,
      sourceSlug: sourceSlug,
      recipeId: recipe.id,
      canonical: canonical,
      previousHash: previousHash,
    );
  });
}

/// `manual-<yyyymmdd>-<slug>`, suffixed `-2`, `-3`, ... until unused.
String _availableId(SaltDatabase db, String desiredSlug) {
  final now = DateTime.now().toUtc();
  final date =
      '${now.year}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
  final base = 'manual-$date-$desiredSlug';
  var candidate = base;
  var suffix = 2;
  while (db.recipeExists(candidate)) {
    candidate = '$base-$suffix';
    suffix += 1;
  }
  return candidate;
}

/// Overlays the editable keys of [submission] onto [base]. `source` merges
/// only `name` and `url` into the stored source object.
Map<String, Object?> _overlay(
  Map<String, Object?> base,
  Map<String, Object?> submission,
) {
  final merged = <String, Object?>{...base};
  for (final key in editableRecipeKeys) {
    if (submission.containsKey(key)) {
      merged[key] = submission[key];
    }
  }
  final source = submission['source'];
  if (source is Map<String, Object?>) {
    final baseSource = merged['source'];
    final mergedSource = <String, Object?>{
      if (baseSource is Map<String, Object?>) ...baseSource,
    };
    for (final key in const ['name', 'url']) {
      if (source.containsKey(key)) {
        mergedSource[key] = source[key];
      }
    }
    merged['source'] = mergedSource;
  }
  return merged;
}

/// Decodes the merged document map into a [Recipe], translating mapper
/// errors (wrong types, missing required fields) into 422s the client can
/// act on rather than 500s.
Recipe _recipeFromMap(Map<String, Object?> map) {
  try {
    return RecipeMapper.fromMap(map);
  } on MapperException catch (error) {
    throw ValidationException('Invalid recipe document: ${error.message}');
  }
}

/// Normalizes step numbering (top level, subsections, techniques) and
/// keeps `serves` in step with the verbatim servings text, so a round-trip
/// through the editor is a no-op. The YAML decode path preserves authored
/// numbers; so does this, as long as they form a valid run
/// (see [_renumbered]).
Recipe _normalized(Recipe recipe, {Recipe? previous}) {
  final tags = <String>[];
  for (final tag in recipe.tags) {
    final normalized = tag.trim().toLowerCase();
    if (normalized.isNotEmpty && !tags.contains(normalized)) {
      tags.add(normalized);
    }
  }
  return recipe.copyWith(
    schemaVersion: 2,
    serves: _servesFor(recipe, previous),
    tags: tags,
    steps: _renumbered(recipe.steps),
    subsections: [
      for (final subsection in recipe.subsections)
        subsection.steps == null
            ? subsection
            : subsection.copyWith(steps: _renumbered(subsection.steps!)),
    ],
    techniques: [
      for (final technique in recipe.techniques)
        technique.copyWith(
          steps: [
            for (final (i, step) in technique.steps.indexed)
              step.copyWith(number: i + 1),
          ],
        ),
    ],
  );
}

/// `serves` is derived from the servings text — but a hand-set `serves`
/// (imported from a hand-edited file, e.g. on a yield-only recipe whose
/// servings string parses to nothing) must survive UNRELATED edits: an
/// update recomputes it only when the servings text itself changed, else
/// the stored value stands (review B9 — a category-typo fix once silently
/// reverted a hand-maintained serves to null). Creates always derive: there
/// is no stored value to preserve. The decode path applies the same
/// derive-only-when-absent rule (RecipeYamlCodec._deriveServes).
Serves? _servesFor(Recipe recipe, Recipe? previous) {
  if (previous != null && previous.servings == recipe.servings) {
    return previous.serves;
  }
  return parseServings(recipe.servings);
}

/// Keeps authored step numbers when they form a valid run — non-decreasing
/// from 1 with no gaps. Duplicate numbers are meaningful in real cookbook
/// data (~103 corpus recipes encode alternate branches as two steps sharing
/// a number: charcoal step 2 vs gas step 2), so a routine save must not
/// linearize them. Anything else (gaps, zeros, out-of-order — e.g. after a
/// reorder or insert) is renumbered sequentially.
List<RecipeStep> _renumbered(List<RecipeStep> steps) {
  if (_isValidNumbering([for (final step in steps) step.number])) {
    return steps;
  }
  return [for (final (i, step) in steps.indexed) step.copyWith(number: i + 1)];
}

bool _isValidNumbering(List<int> numbers) {
  if (numbers.isEmpty) {
    return true;
  }
  if (numbers.first != 1) {
    return false;
  }
  for (var i = 1; i < numbers.length; i++) {
    final delta = numbers[i] - numbers[i - 1];
    if (delta != 0 && delta != 1) {
      return false;
    }
  }
  return true;
}

// ---------------------------------------------------------------------
// Validation. Caps are generous for real cookbook content but low enough
// that a malicious document cannot balloon the database or the YAML file.
// ---------------------------------------------------------------------

const int _maxTextField = 50000;

/// The editor's document caps, callable by every ingest path. The scan and
/// importer must enforce the SAME rule at decode time: a document that
/// bypasses validation on the way in becomes uneditable later — every
/// subsequent in-app save 422s on content the admin never touched
/// (review B13).
void validateRecipeDocument(Recipe recipe) => _validateRecipe(recipe);

/// The 422 for two subsections of one recipe sharing [title] (v47, F11).
String duplicateSectionTitleMessage(String title) =>
    'Two sections share the title "$title" — give each its own title.';

void _validateRecipe(Recipe recipe) {
  _requireLength('title', recipe.title, min: 1, max: 250);
  _checkLength('servings', recipe.servings, 200);
  _checkLength('category', recipe.category, 120);
  _checkLength('background', recipe.background, _maxTextField);
  _checkLength('prep_notes', recipe.prepNotes, _maxTextField);
  _checkLength('notes', recipe.notes, _maxTextField);

  if (recipe.tags.length > 50) {
    throw const ValidationException('At most 50 tags.');
  }
  for (final tag in recipe.tags) {
    final normalized = tag.trim();
    if (normalized.isEmpty || normalized.length > 60) {
      throw const ValidationException('Tags must be 1-60 characters.');
    }
  }

  _checkIngredients(recipe.ingredients);

  for (final (field, minutes) in [
    ('times.prep', recipe.times.prep),
    ('times.cook', recipe.times.cook),
    ('times.total', recipe.times.total),
  ]) {
    if (minutes != null && (minutes < 0 || minutes > 100000)) {
      throw ValidationException("'$field' must be 0-100000 minutes.");
    }
  }

  _checkSteps(recipe.steps);
  if (recipe.subsections.length > 60) {
    throw const ValidationException('At most 60 subsections.');
  }
  // v70 (Run 064 critic, F10): a subsection's lines and steps under the
  // recipe's own caps — nutrition computes each titled one as a recipe of
  // its own (a section), whose cost the caps bound; only the 2 MB body
  // bounded them before.
  // v101 (Run 073/074 U2): and its text fields under the recipe's own caps
  // for the same fields — the readers loop over them per line.
  for (final subsection in recipe.subsections) {
    _checkLength('subsections.title', subsection.title, 250);
    _checkLength('subsections.kind', subsection.kind, 120);
    _checkLength('subsections.servings', subsection.servings, 200);
    _checkLength('subsections.prep_notes', subsection.prepNotes, _maxTextField);
    _checkLength('subsections.body', subsection.body, _maxTextField);
    _checkIngredients(subsection.ingredients ?? const []);
    _checkSteps(subsection.steps ?? const []);
  }
  // v47 (F11, Run 061 critic): a section is keyed by its exact title
  // (nutrition's `<host id>#<title>`), so a second section of one title
  // would read the first's lines. Here, so the import and the library scan
  // refuse it too (B13: never ingest what the editor then refuses).
  final titles = <String>{};
  for (final subsection in recipe.subsections) {
    final title = subsection.title;
    if (title != null && !titles.add(title)) {
      throw ValidationException(duplicateSectionTitleMessage(title));
    }
  }
  if (recipe.techniques.length > 60) {
    throw const ValidationException('At most 60 techniques.');
  }

  _checkImagePath('images.hero', recipe.images.hero);
  if (recipe.images.gallery.length > 40) {
    throw const ValidationException('At most 40 gallery images.');
  }
  for (final image in recipe.images.gallery) {
    _checkImagePath('images.gallery', image);
  }
  _checkLength('images.credit', recipe.images.credit, 500);
  for (final technique in recipe.techniques) {
    for (final step in technique.steps) {
      _checkImagePath('technique image', step.image);
    }
  }
}

/// A digit run of ten or more: a number the editor refuses in a quantity.
final RegExp _longDigitRun = RegExp(r'\d{10,}');

/// The ingredient caps of a recipe and of each subsection: 60 groups, 400
/// lines, each line's fields and amounts.
void _checkIngredients(List<IngredientGroup> groups) {
  if (groups.length > 60) {
    throw const ValidationException('At most 60 ingredient groups.');
  }
  var lines = 0;
  for (final group in groups) {
    _checkLength('ingredient group', group.group, 200);
    for (final line in group.items) {
      lines += 1;
      _requireLength('ingredient raw', line.raw, min: 1, max: 1000);
      _checkLength('ingredient item', line.item, 500);
      _checkLength('ingredient prep', line.prep, 500);
      if (line.amounts.length > 8) {
        throw const ValidationException(
          'At most 8 amounts per ingredient line.',
        );
      }
      for (final amount in line.amounts) {
        _requireLength('amount quantity', amount.quantity, min: 0, max: 40);
        // v81 (Run 065/066 F14): no number past parseQuantity's bound
        // (maxQuantity, 1e9) — a 20-digit quantity crashed the compute.
        if (_longDigitRun.hasMatch(amount.quantity)) {
          throw const ValidationException(
            "'amount quantity' must print numbers of at most 9 digits.",
          );
        }
        _checkLength('amount unit', amount.unit, 40);
      }
    }
  }
  if (lines > 400) {
    throw const ValidationException('At most 400 ingredient lines.');
  }
}

/// The step caps of a recipe and of each subsection: 120 steps of 1–10,000
/// characters. A step needs a heading or a text: with a heading its text may
/// be empty.
void _checkSteps(List<RecipeStep> steps) {
  if (steps.length > 120) {
    throw const ValidationException('At most 120 steps.');
  }
  for (final step in steps) {
    final headingOnly =
        step.text.isEmpty && (step.label ?? '').trim().isNotEmpty;
    if (!headingOnly) {
      _requireLength('step text', step.text, min: 1, max: 10000);
    }
    _checkLength('step label', step.label, 200);
  }
}

void _requireLength(
  String field,
  String value, {
  required int min,
  required int max,
}) {
  if (value.length < min || value.length > max) {
    throw ValidationException(
      min > 0
          ? "'$field' must be $min-$max characters."
          : "'$field' must be at most $max characters.",
    );
  }
}

void _checkLength(String field, String? value, int max) {
  if (value != null && value.length > max) {
    throw ValidationException("'$field' must be at most $max characters.");
  }
}

/// Image references are doc-relative (`images/<file>`); anything that could
/// address outside the recipe's library directory is rejected.
void _checkImagePath(String field, String? path) {
  if (path == null) {
    return;
  }
  if (path.isEmpty ||
      path.length > 300 ||
      path.startsWith('/') ||
      path.contains(r'\') ||
      path.split('/').contains('..')) {
    throw ValidationException("'$field' must be a document-relative path.");
  }
}
