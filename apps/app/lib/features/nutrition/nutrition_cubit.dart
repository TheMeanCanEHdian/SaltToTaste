import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart'
    show RepositoryException;
import 'package:salt_shared/salt_shared.dart'
    show ApiErrorCodes, holdActionsOf, parsePackageServing;

/// An offer to push a decision just made on one line out to every other
/// undecided line of the same ingredient item (the same kind of it — server
/// matcher v116 keys "unbleached" flour apart from plain): what to resend
/// (the pick, or the confirm), and how many recipes and lines it would
/// change.
///
/// The reach is food-agnostic: the others are the undecided lines of this
/// ingredient, whatever food they happen to sit on — so the strip tells one
/// sentence, about lines waiting on this decision.
///
/// [raw] is the text of the line the offer was raised on, captured with the
/// offer and never re-read: every resend names that line, and a reload that
/// moves the lines moves (or withdraws) the offer by it (Run 051 A1 — a
/// retry that re-read the row at [position] wrote the food onto whatever
/// line a save had put there).
///
/// [child] and [share] are a recipe pick on a reference line (v41): the
/// resend carries them as the pick did — and [childSection], the picked
/// section of [child] (v44; v103 U9: the resend sends it in the body). [recipe] is a recipe decision — a
/// pick with [child], or a Confirm on a routed row (whose resend carries no
/// child: the server picks the recipe twin by the row) — so the strip reads
/// the recipe wording.
typedef ApplyOffer = ({
  int position,
  String raw,
  String label,
  int? fdcId,
  bool confirmed,
  double? grams,
  int others,
  int lines,
  String? child,
  double? share,
  String? childSection,
  bool recipe,
});

/// The receipt of an apply-to-all, shown in place of the offer: what it
/// reached, what failed, how many reached recipes it completed (and which:
/// the queue's receipt names a shortfall against its promise), and how many
/// targets it left because their recipe changed meanwhile ([moved]), was
/// decided meanwhile ([decided]), is another ingredient now or gone
/// ([gone]), sat in a recipe that failed ([failedLines]), or could not be
/// weighed while USDA was unavailable ([unavailable]). [raw]
/// is the offer's line text: the receipt stands under the row that reads it,
/// as the offer did ([receiptIsFor]).
typedef ApplyReceipt = ({
  // Null once a save since has edited or removed the line the person acted
  // on: the receipt still stands (what the apply wrote across the library
  // is not undone by it), shown unanchored ([receiptOnReload]).
  int? position,
  String raw,
  int recipes,
  int lines,
  int failed,
  int completed,
  List<String> completedRecipes,
  int moved,
  int decided,
  int gone,
  int failedLines,
  int unavailable,
});

/// The parsed ingredient item as a person would name it: parentheticals
/// dropped ("(1 1/2 sticks) unsalted butter" → "unsalted butter"), trimmed;
/// null when nothing is left.
String? itemLabel(String? item) {
  if (item == null) {
    return null;
  }
  final cleaned = item
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}

/// State of one recipe's nutrition panel + review sheet.
final class NutritionState {
  const NutritionState({
    this.loading = true,
    this.nutrition,
    this.matches,
    this.computing = false,
    this.savingBasis = false,
    this.overridingPosition,
    this.offer,
    this.applied,
    this.applying = false,
    this.withdrawing,
    this.withdrawn = false,
    this.nameTaken = false,
    this.error,
  });

  final bool loading;

  /// Null only while loading or after a failed initial load.
  final RecipeNutrition? nutrition;

  /// Loaded lazily when the review sheet opens.
  final List<IngredientMatch>? matches;

  /// A compute request is in flight (can take ~20s cold).
  final bool computing;
  final bool savingBasis;

  /// Position of the row whose override is in flight, or null.
  final int? overridingPosition;

  /// A pending apply-to-all offer for a line just decided, or null.
  final ApplyOffer? offer;

  /// The receipt of the last apply-to-all, until dismissed.
  final ApplyReceipt? applied;

  /// An apply-to-all request is in flight.
  final bool applying;

  /// Run 095 U30: a "stop using it" in flight — the line it was asked from
  /// and the lines the person was told it re-matches; null otherwise.
  final ({int position, String raw, int lines})? withdrawing;

  /// Run 095 U30: the shown receipt ([applied]) is a withdrawal's ("Back on
  /// the engine's own match"), not an apply's.
  final bool withdrawn;

  /// The last save was refused for its typed food's name
  /// (`typed_food_name_taken`) and its form is still open: it says so under
  /// its Name box ([TypedDraft.refused]), and no [error] goes with it.
  final bool nameTaken;

  /// Last failure message (surfaced inline; cleared on the next action).
  final String? error;

  NutritionState copyWith({
    bool? loading,
    RecipeNutrition? nutrition,
    List<IngredientMatch>? matches,
    bool? computing,
    bool? savingBasis,
    int? overridingPosition,
    bool clearOverriding = false,
    ApplyOffer? offer,
    bool clearOffer = false,
    ApplyReceipt? applied,
    bool clearApplied = false,
    bool? applying,
    ({int position, String raw, int lines})? withdrawing,
    bool clearWithdrawing = false,
    bool? withdrawn,
    bool? nameTaken,
    String? error,
    bool clearError = false,
  }) => NutritionState(
    loading: loading ?? this.loading,
    nutrition: nutrition ?? this.nutrition,
    matches: matches ?? this.matches,
    computing: computing ?? this.computing,
    savingBasis: savingBasis ?? this.savingBasis,
    overridingPosition: clearOverriding
        ? null
        : (overridingPosition ?? this.overridingPosition),
    offer: clearOffer ? null : (offer ?? this.offer),
    applied: clearApplied ? null : (applied ?? this.applied),
    applying: applying ?? this.applying,
    withdrawing: clearWithdrawing ? null : (withdrawing ?? this.withdrawing),
    // A receipt gone is no withdrawal's; a new apply receipt says false.
    withdrawn: clearApplied ? false : (withdrawn ?? this.withdrawn),
    nameTaken: nameTaken ?? this.nameTaken,
    error: clearError ? null : (error ?? this.error),
  );
}

/// [offer] on freshly reloaded [matches]: kept while the row at its
/// position still reads its line's text, moved to the one row that does when
/// a save shifted the line, and null — withdrawn — when no row, or more than
/// one (twin lines: which one it was is unknowable), reads it.
ApplyOffer? offerOnReload(ApplyOffer offer, List<IngredientMatch> matches) {
  final at = rowReading(matches, offer.raw, offer.position);
  if (at == null) {
    return null;
  }
  if (at.position == offer.position) {
    return offer;
  }
  return (
    position: at.position,
    raw: offer.raw,
    label: offer.label,
    fdcId: offer.fdcId,
    confirmed: offer.confirmed,
    grams: offer.grams,
    others: offer.others,
    lines: offer.lines,
    child: offer.child,
    share: offer.share,
    childSection: offer.childSection,
    recipe: offer.recipe,
  );
}

/// The pending [offer] once a save that decides no food — an EDIT of a typed
/// food, or an eaten part — answered with [matches]: kept on its line
/// ([offerOnReload]) with the row's own fresh counts, and null when nothing
/// waits on it any more — the edit computes the recipes of the ingredient's
/// undecided lines too, and most take the food there. [partAt]: the line the
/// part was saved on. On the offer's own line the offer's typed grams go: sent
/// again, they would end the part.
ApplyOffer? offerAfterEdit(
  ApplyOffer offer,
  List<IngredientMatch> matches, {
  int? partAt,
}) {
  final at = rowReading(matches, offer.raw, offer.position);
  return at == null || at.others == 0
      ? null
      : (
          position: at.position,
          raw: offer.raw,
          label: offer.label,
          fdcId: offer.fdcId,
          confirmed: offer.confirmed,
          grams: at.position == partAt ? null : offer.grams,
          others: at.others,
          lines: at.othersLines,
          child: offer.child,
          share: offer.share,
          childSection: offer.childSection,
          recipe: offer.recipe,
        );
}

/// The row of [matches] that is the line reading [raw] last seen at
/// [position]: the row at [position] when it still reads [raw], else the one
/// row that does (a save shifted the line), else null — no row, or twins
/// none of which stands at [position] (which one it was is unknowable).
/// Every place the app names "the line the person acted on" goes through
/// here, never through a position alone (Run 052 O7/S6).
IngredientMatch? rowReading(
  List<IngredientMatch> matches,
  String raw,
  int position,
) {
  final reading = [
    for (final m in matches)
      if (m.raw == raw) m,
  ];
  for (final m in reading) {
    if (m.position == position) {
      return m;
    }
  }
  return reading.length == 1 ? reading.single : null;
}

/// [receipt] on freshly reloaded [matches], placed by its line's text as
/// [offerOnReload] places an offer. One whose line cannot be placed (a save
/// since edited or removed it, or twins none of which stands where it was)
/// is KEPT, unanchored (position null): the apply wrote across the library
/// all the same, and its counts must reach the person (Run 053 O17).
ApplyReceipt receiptOnReload(
  ApplyReceipt receipt,
  List<IngredientMatch> matches,
) {
  final last = receipt.position;
  final at = last == null ? null : rowReading(matches, receipt.raw, last);
  if (at?.position == last) {
    return receipt;
  }
  return (
    position: at?.position,
    raw: receipt.raw,
    recipes: receipt.recipes,
    lines: receipt.lines,
    failed: receipt.failed,
    completed: receipt.completed,
    completedRecipes: receipt.completedRecipes,
    moved: receipt.moved,
    decided: receipt.decided,
    gone: receipt.gone,
    failedLines: receipt.failedLines,
    unavailable: receipt.unavailable,
  );
}

/// Whether [receipt] belongs under row [m]: as [offerIsFor].
bool receiptIsFor(ApplyReceipt? receipt, IngredientMatch m) =>
    receipt != null && receipt.position == m.position && receipt.raw == m.raw;

/// Whether [offer] belongs under row [m]: the row at its position that
/// still reads the text it was raised on (position alone showed the strip
/// under whatever line a save had moved there; text alone doubles it on
/// twin lines).
bool offerIsFor(ApplyOffer? offer, IngredientMatch m) =>
    offer != null && offer.position == m.position && offer.raw == m.raw;

/// Run 095 U30: the lines a "stop using it" asked from row [m] re-matches,
/// while it runs; null for any other row (placed as [offerIsFor] places).
int? withdrawingFrom(NutritionState state, IngredientMatch m) {
  final w = state.withdrawing;
  return w != null && w.position == m.position && w.raw == m.raw
      ? w.lines
      : null;
}

/// Drives one recipe's label: load, compute, serving basis, and the review
/// sheet's match overrides.
class NutritionCubit extends Cubit<NutritionState> {
  NutritionCubit(this._repository, this.idOrSlug, {this.section})
    : super(const NutritionState());

  final NutritionRepository _repository;

  /// The recipe this cubit serves.
  final String idOrSlug;

  /// The section of [idOrSlug] this cubit serves instead (v44): its own
  /// lines and per-batch totals; null for the recipe itself.
  final String? section;

  /// The compute job currently being polled, so load()'s re-attach and a
  /// fresh compute() don't spin up two poll loops for the same job.
  int? _watchingJob;

  Future<void> load() async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      final nutrition = await _repository.nutrition(idOrSlug, section: section);
      if (isClosed) {
        return;
      }
      emit(state.copyWith(loading: false, nutrition: nutrition));
      // Re-attach to a compute still running server-side — e.g. one started
      // before the page was navigated away and reopened. Without this the
      // page would show an enabled Compute button over a running job.
      final jobId = nutrition.computingJobId;
      if (jobId != null) {
        unawaited(_watchJob(jobId));
      }
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(loading: false, error: exception.message));
    }
  }

  /// Starts a background match+compute (admin) and polls it to completion.
  /// The POST returns immediately with a job id, so navigating away just
  /// stops the poll — the server finishes regardless and the fresh label is
  /// picked up on the next load (no erroring-while-succeeding).
  Future<void> compute() async {
    if (state.computing) {
      return;
    }
    emit(state.copyWith(computing: true, clearError: true));
    final int jobId;
    try {
      jobId = await _repository.startCompute(idOrSlug);
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(computing: false, error: exception.message));
      return;
    }
    if (isClosed) {
      return;
    }
    await _watchJob(jobId);
  }

  /// Polls [jobId] to completion, then reloads the label. Shared by compute()
  /// and load()'s re-attach; a second call for the same job is a no-op.
  Future<void> _watchJob(int jobId) async {
    if (_watchingJob == jobId) {
      return;
    }
    _watchingJob = jobId;
    emit(state.copyWith(computing: true, clearError: true));
    var failures = 0;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (isClosed) {
          return;
        }
        final NutritionJob job;
        try {
          job = await _repository.job(jobId);
          failures = 0;
        } on RepositoryException catch (exception) {
          // A transient blip: the job runs on the server regardless. Give up
          // only after several consecutive failures (e.g. session expired).
          failures += 1;
          if (failures < 8) {
            continue;
          }
          if (isClosed) {
            return;
          }
          emit(
            state.copyWith(
              computing: false,
              error:
                  'Lost track of the compute (${exception.message}). '
                  'Reload to check.',
            ),
          );
          return;
        }
        if (isClosed) {
          return;
        }
        if (job.status == 'running') {
          continue;
        }
        if (job.status == 'failed') {
          emit(
            state.copyWith(
              computing: false,
              error: job.log.isNotEmpty ? job.log.first : 'Compute failed.',
            ),
          );
          return;
        }
        await reread(computed: true);
        return;
      }
    } finally {
      if (_watchingJob == jobId) {
        _watchingJob = null;
      }
    }
  }

  /// Reads the label again, then the rows when a review sheet has loaded some:
  /// the server changed both, by a compute that ended ([computed]), by a save
  /// of the recipe or by a write in the sheet of a recipe this one is made
  /// with. The old rows stay shown until then: dropping them took an open
  /// sheet's panels down with whatever was typed there. A label that cannot be
  /// read is an error only after a compute, which the person asked for; else
  /// both stay as they were and are read when the sheet next opens
  /// ([loadMatches]).
  Future<void> reread({bool computed = false}) async {
    _rowsStale = true;
    try {
      if (!await _readLabel(computed: computed)) {
        return;
      }
    } on RepositoryException catch (exception) {
      if (!computed) {
        _labelStale = true;
      } else if (!isClosed) {
        emit(state.copyWith(computing: false, error: exception.message));
      }
      return;
    }
    final shown = state.matches;
    if (shown == null) {
      return;
    }
    try {
      final matches = await _repository.matches(idOrSlug, section: section);
      // Rows that came meanwhile (a save's answer) are newer than these.
      if (!isClosed && identical(state.matches, shown)) {
        _emitRows(matches);
      }
    } on RepositoryException {
      // The label is fresh and no action failed: the old rows stay, and
      // [loadMatches] reads them again when the sheet next opens.
    }
  }

  /// Reads the label again and shows it; false when the page is gone.
  Future<bool> _readLabel({bool computed = false}) async {
    RecipeNutrition? before;
    RecipeNutrition nutrition;
    do {
      before = state.nutrition;
      nutrition = await _repository.nutrition(idOrSlug, section: section);
      if (isClosed) {
        return false;
      }
      // Another label came up meanwhile (a save's): nothing says which of
      // the two is newer, so the server is asked once more.
    } while (!identical(state.nutrition, before));
    _labelStale = false;
    emit(
      state.copyWith(computing: computed ? false : null, nutrition: nutrition),
    );
    return true;
  }

  /// Changes the per-serving divisor (instant server-side).
  Future<void> setServingBasis(int basis) async {
    if (state.savingBasis) {
      return;
    }
    emit(state.copyWith(savingBasis: true, clearError: true));
    try {
      final nutrition = await _repository.setServingBasis(idOrSlug, basis);
      if (isClosed) {
        return;
      }
      emit(state.copyWith(savingBasis: false, nutrition: nutrition));
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(savingBasis: false, error: exception.message));
    }
  }

  /// The server changed the rows ([reread]), or may have ([_afterFailed]), and
  /// they have not been read since.
  bool _rowsStale = false;

  /// Whether the rows shown are known to be old.
  bool get rowsStale => _rowsStale;

  /// The same for the label.
  bool _labelStale = false;

  /// The message [loadMatches] put back over rows it could not read, until
  /// they are read (by an opening on its way as well) or a write is sent.
  String? _putBack;

  /// The rows a request just brought, on their way to the screen. A line that
  /// has left the food a kept correction is about takes that text with it:
  /// back on the food one day, it would open on a figure given up long ago.
  List<IngredientMatch> _fresh(List<IngredientMatch> rows) {
    _rowsStale = false;
    _repository.typedDrafts.removeWhere((d) {
      final row = d.recipe == idOrSlug && d.section == section
          ? rowReading(rows, d.raw, d.position)
          : null;
      return d.editing != null && row != null && row.typed?.id != d.editing!.id;
    });
    return rows;
  }

  /// Loads the review sheet's rows (cached after first open, until they are
  /// known to be old; [force] refetches — the sheet's retry path).
  Future<void> loadMatches({bool force = false}) async {
    // The label is asked for on its own: the rows may have been read again
    // since, and not it.
    if (!force && state.matches != null && !_rowsStale && !_labelStale) {
      return;
    }
    // A stale error from an earlier action must not headline the sheet.
    final told = state.error;
    final rowsOld = _rowsStale;
    final write = _write;
    emit(state.copyWith(clearError: true));
    if (_labelStale) {
      await reread();
      // What it was about could not be read: the message still stands, or old
      // rows and an old label would stand there as if they were not. Not once
      // another write was sent or other rows came: they speak for themselves.
      if (!isClosed &&
          state.matches != null &&
          _rowsStale &&
          (rowsOld || _labelStale) &&
          identical(write, _write) &&
          state.error == null) {
        emit(state.copyWith(error: _putBack = told));
      }
      // [reread] stops before the rows when the page holds none: this opening
      // then reads them, as any first one does.
      if (isClosed || state.matches != null) {
        return;
      }
    }
    try {
      final matches = await _repository.matches(idOrSlug, section: section);
      if (isClosed) {
        return;
      }
      _emitRows(matches);
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(error: exception.message));
    }
  }

  /// Applies one row override, then refreshes the label totals. [raw] is
  /// the line's text as shown: when a save since moved that line, the
  /// server refuses (`line_moved`, nothing written) and the rows and the label
  /// are reloaded, so the screen finds the line where it is now. It is also the
  /// offer's text — the line the person acted on and the server guarded on.
  Future<void> override(
    int position, {
    required String raw,
    int? fdcId,
    double? grams,
    bool? confirmed,
    bool? skipped,
  }) => _decide(
    position,
    raw: raw,
    fdcId: fdcId,
    grams: grams,
    confirmed: confirmed,
    skipped: skipped,
  );

  /// Puts library recipe [child] — or its section [childSection] (v44) —
  /// on a reference line (v41), at [share] when one was typed (else the
  /// line's own share of it).
  Future<void> pickRecipe(
    int position, {
    required String raw,
    required String child,
    String? childSection,
    double? share,
  }) => _decide(
    position,
    raw: raw,
    child: child,
    childSection: childSection,
    share: share,
  );

  /// Counts [part] of the line, or all of it (1): the server weighs it, so no
  /// grams are sent.
  Future<void> saveEaten(
    int position, {
    required String raw,
    required double part,
  }) => _decide(position, raw: raw, eatenPart: part);

  /// Saves [food] as its form holds it: a new one is stored and picked for
  /// the line (and offered to its other lines, as any pick is); one with an
  /// id is changed on every line that uses it, which decides nothing and
  /// raises no offer. True once it is saved. Until then what its form holds
  /// stays kept ([keepTypedDraft]).
  Future<bool> saveTypedFood(
    int position, {
    required String raw,
    required TypedFood food,
  }) => _decide(position, raw: raw, typed: food);

  /// What was typed on the line reading [raw] at [position], if anything. The
  /// two are one line when the rows shown now have one row for both: the line
  /// may have moved since either was read, also while a save is on its way.
  TypedDraft? _draftAt(int position, String raw) {
    final rows = state.matches ?? const <IngredientMatch>[];
    final row = rowReading(rows, raw, position);
    return row == null
        ? null
        : _repository.typedDrafts
              .where(
                (d) =>
                    d.recipe == idOrSlug &&
                    d.section == section &&
                    d.raw == raw &&
                    identical(rowReading(rows, raw, d.position), row),
              )
              .firstOrNull;
  }

  /// What the typed-food form of row [m] opens with, or null: the text typed
  /// for the food the row stands on (none: a new one). One for a new food
  /// that was refused for its name comes back on any row: it was not saved.
  TypedDraft? typedDraft(IngredientMatch m) {
    final draft = _draftAt(m.position, m.raw);
    final id = draft?.editing?.id;
    return id == m.typed?.id || (id == null && draft?.refused != null)
        ? draft
        : null;
  }

  /// Keeps [boxes], as they stand in the form of row [m], for the next form of
  /// that line; null when they say nothing of their own and no save of them is
  /// unanswered. [editing]: the food
  /// they correct, [sent]: [TypedDraft.sent]. Emits nothing: it runs on every
  /// key, and while the form is being updated.
  void keepTypedDraft(
    IngredientMatch m, {
    required TypedFood? editing,
    required Map<String, String>? boxes,
    Set<String> sent = const {},
  }) {
    final old = _draftAt(m.position, m.raw);
    final same = old != null && old.editing?.id == editing?.id;
    // An untouched form leaves the text typed for another food alone.
    if (boxes == null && !same) {
      return;
    }
    _repository.typedDrafts.remove(old);
    if (boxes != null) {
      _repository.typedDrafts.add(
        TypedDraft(
          recipe: idOrSlug,
          section: section,
          raw: m.raw,
          position: m.position,
          editing: editing,
          boxes: boxes,
          sent: sent,
          refused: same ? old.refused : null,
          stale: same && old.stale && identical(old.editing, editing),
        ),
      );
    }
  }

  /// The form of row [m] was cancelled, or its save landed: what was typed in
  /// it is dropped.
  void dropTypedDraft(IngredientMatch m) {
    _repository.typedDrafts.remove(_draftAt(m.position, m.raw));
    typedFormClosed();
  }

  /// A typed-food form closed: no form says a taken name any more, and the
  /// queue may move on. What was typed in it stays kept.
  void typedFormClosed() {
    if (state.nameTaken) {
      emit(state.copyWith(nameTaken: false));
    }
  }

  /// The last serving-size question of each line, by position.
  final Map<int, int> _servingAsks = {};

  /// What the line at [position] counts on a food typed with [serving], for
  /// the form to say while it is filled. Called on every change of the text:
  /// it asks once the typing has paused for [wait], and only about a serving
  /// size that can be read. Null when there is nothing to say — a later call
  /// for the line, an unreadable text (the form speaks of that one by
  /// itself), a line the server promises nothing for, a request that failed
  /// (which says nothing and blocks nothing): the form clears this answer's
  /// sentence at the change and leaves it alone on a null, so an answer for
  /// an older text never shows.
  Future<ServingPreview?> servingPreview(
    int position, {
    required String raw,
    required String serving,
    Duration wait = const Duration(milliseconds: 300),
  }) async {
    final asked = _servingAsks[position] = (_servingAsks[position] ?? 0) + 1;
    bool latest() => !isClosed && _servingAsks[position] == asked;
    if (parsePackageServing(serving) == null) {
      return null;
    }
    await Future<void>.delayed(wait);
    if (!latest()) {
      return null;
    }
    try {
      final preview = await _repository.servingPreview(
        idOrSlug,
        position,
        raw: raw,
        serving: serving,
        section: section,
      );
      return latest() ? preview : null;
    } on RepositoryException {
      return null;
    }
  }

  /// The last write sent to the server, until it answers.
  Future<void> _write = Future.value();

  /// Ends when no write is on its way, also on a closed cubit: one closed with
  /// its sheet does not take its write back.
  Future<void> get written => _write;

  Future<T> _writing<T>(Future<T> request) {
    _putBack = null;
    _write = request.then((_) {}, onError: (_) {});
    return request;
  }

  /// One write of the line at [position], and what the screen does with its
  /// answer; whether it landed.
  Future<bool> _decide(
    int position, {
    required String raw,
    int? fdcId,
    double? grams,
    bool? confirmed,
    bool? skipped,
    String? child,
    String? childSection,
    double? share,
    double? eatenPart,
    TypedFood? typed,
  }) async {
    if (state.overridingPosition != null) {
      return false;
    }
    emit(
      state.copyWith(
        overridingPosition: position,
        nameTaken: false,
        clearError: true,
      ),
    );
    final List<IngredientMatch> matches;
    try {
      matches = typed != null
          ? await _writing(
              _repository.saveTypedFood(
                idOrSlug,
                position,
                raw: raw,
                food: typed,
                section: section,
              ),
            )
          : (await _writing(
              _repository.overrideMatch(
                idOrSlug,
                position,
                raw: raw,
                fdcId: fdcId,
                grams: grams,
                confirmed: confirmed,
                skipped: skipped,
                child: child,
                childSection: childSection,
                share: share,
                eatenPart: eatenPart,
                section: section,
              ),
            )).matches;
    } on RepositoryException catch (exception) {
      // The name is marked also when the page is gone: the line's next form
      // says it. A stale edit is not: its mark says the person was told, and
      // gone from the page nobody was. Its next save is refused, and says so.
      final draft = typed == null ? null : _draftAt(position, raw);
      final nameTaken =
          draft != null && exception.code == ApiErrorCodes.typedFoodNameTaken;
      if (nameTaken) {
        draft.refused = typed!.name;
      } else if (!isClosed &&
          typed?.id != null &&
          exception.code == ApiErrorCodes.lineMoved) {
        draft?.stale = true;
      }
      if (isClosed) {
        return false;
      }
      // Its open form says so itself; when the form was cancelled meanwhile,
      // the general error below says the save was refused.
      if (nameTaken) {
        emit(state.copyWith(clearOverriding: true, nameTaken: true));
        return false;
      }
      emit(state.copyWith(clearOverriding: true, error: exception.message));
      await _afterFailed(exception);
      return false;
    }
    final row = rowReading(matches, raw, position);
    // Decided, the line has no use for what was typed on it: also when the
    // page is gone. A correction is about the food on every line, so another
    // decision that leaves the line on that food (its grams, a skip) does not
    // answer it.
    final draft = _draftAt(position, raw);
    final correcting = draft?.editing?.id;
    if (typed != null || correcting == null || correcting != row?.typed?.id) {
      _repository.typedDrafts.remove(draft);
    }
    if (isClosed) {
      return true;
    }
    // A pick or a confirm is a decision about the ingredient; if any other
    // undecided line carries that item — on this food or another — offer to
    // push the decision out. The count is the server's, fresh after the
    // write, which is why the offer can only appear once it has landed.
    // A skip or a grams-only change is not a decision to broadcast.
    // The row is the one reading the SENT text, never the row the response
    // has at [position]: the response is read after the server's awaits, and
    // a save in them can stand another line there (Run 052 O7/S6) — then the
    // offer follows the text, or, unplaceable, is not raised.
    // A decision the server derived to a hold that never decides library-
    // wide (a food with no record, `food_gone` / `food_unavailable`: the
    // action table's `decidesLibraryWide`) raises no offer — its apply is
    // a certain 422 (v29, Run 059 S7).
    // A recipe pick or a confirm on a routed reference row travels too
    // (v41: `routedActions.decidesLibraryWide`; a held recipe line never).
    // A food typed for the line is a pick; an EDIT of one and an eaten part
    // decide none, and keep the offer that waits ([offerAfterEdit]).
    final edited = typed?.id != null;
    // A typed food's id is the server's: the resend picks it by it. None when
    // the answer's row is off the food: nothing to offer.
    final pick = typed == null ? fdcId : row?.typed?.id;
    final decided =
        !edited && (pick != null || confirmed == true || child != null);
    final offer =
        decided &&
            row != null &&
            row.others > 0 &&
            holdActionsOf(
              row.hold,
              routed: row.child?.state == 'routed',
            ).decidesLibraryWide
        ? (
            position: row.position,
            raw: raw,
            label: itemLabel(row.item) ?? row.raw,
            fdcId: pick,
            confirmed: confirmed == true,
            // The SAME save: a typed amount travels with the pick, or the
            // resend would recompute this line's grams from the estimate.
            grams: grams,
            others: row.others,
            lines: row.othersLines,
            child: child,
            share: share,
            childSection: childSection,
            recipe: child != null || row.child?.state == 'routed',
          )
        : (edited || eatenPart != null) && state.offer != null
        ? offerAfterEdit(
            state.offer!,
            matches,
            partAt: eatenPart == null ? null : row?.position,
          )
        : null;
    // The PUT persisted: show its fresh match list even if the label
    // refresh below fails — discarding it would render rows the server
    // no longer has.
    emit(
      state.copyWith(
        matches: _fresh(matches),
        clearOverriding: true,
        offer: offer,
        clearOffer: offer == null,
        clearApplied: true,
      ),
    );
    _labelStale = true;
    try {
      final nutrition = await _repository.nutrition(idOrSlug, section: section);
      if (isClosed) {
        return true;
      }
      _labelStale = false;
      emit(state.copyWith(nutrition: nutrition));
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return true;
      }
      emit(
        state.copyWith(
          error:
              'Saved, but refreshing the label failed: '
              '${exception.message}',
        ),
      );
    }
    return true;
  }

  /// Shows freshly fetched [matches]. Every reload of the rows goes through
  /// here, so a pending offer always follows its line by text
  /// ([offerOnReload]); one whose line it cannot place is withdrawn, and the
  /// message (after any already up) says so.
  void _emitRows(List<IngredientMatch> matches) {
    final offer = state.offer;
    final moved = offer == null ? null : offerOnReload(offer, matches);
    final withdrawn = offer != null && moved == null;
    // A shown receipt follows its line the same way; one whose line is gone
    // stays, unanchored ([receiptOnReload]).
    final receipt = state.applied;
    final placed = receipt == null ? null : receiptOnReload(receipt, matches);
    if (_putBack != null && identical(state.error, _putBack)) {
      emit(state.copyWith(clearError: true));
    }
    emit(
      state.copyWith(
        matches: _fresh(matches),
        offer: moved,
        clearOffer: withdrawn,
        applied: placed,
        clearApplied: placed == null,
        error: withdrawn
            ? '${state.error ?? ''} ${_withdrawn(offer)}'.trim()
            : null,
      ),
    );
  }

  static String _withdrawn(ApplyOffer offer) =>
      'The apply-to-all offer for "${offer.raw}" was withdrawn: that line is '
      'no longer in the recipe as it was.';

  /// After a write that failed with [exception], whose message stays up. It
  /// may have landed all the same (its answer lost), so the rows and the label
  /// are read when the sheet next opens; at once after `line_moved`, which
  /// says that they are old.
  Future<void> _afterFailed(RepositoryException exception) async {
    _rowsStale = _labelStale = true;
    if (exception.code != ApiErrorCodes.lineMoved) {
      return;
    }
    try {
      final matches = await _repository.matches(idOrSlug, section: section);
      if (isClosed) {
        return;
      }
      _emitRows(matches);
      await _readLabel();
    } on RepositoryException {
      // The refusal already says to refresh; what could not be read stays as
      // it was until the next opening.
    }
  }

  /// Sends the pending offer's decision again with `apply_to_all`, and shows
  /// the server's receipt in its place. The offer stays on failure, so the
  /// admin can retry or dismiss it.
  Future<void> applyToAll() async {
    final offer = state.offer;
    if (offer == null || state.applying || state.withdrawing != null) {
      return;
    }
    emit(state.copyWith(applying: true, clearError: true));
    final MatchOverrideResult result;
    try {
      result = await _writing(
        _repository.overrideMatch(
          idOrSlug,
          offer.position,
          // The line the offer was raised on — never the row now at its
          // position (a save since: 409, and the reload re-locates it).
          raw: offer.raw,
          fdcId: offer.fdcId,
          grams: offer.grams,
          confirmed: offer.confirmed ? true : null,
          child: offer.child,
          childSection: offer.childSection,
          share: offer.share,
          applyToAll: true,
          section: section,
        ),
      );
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(applying: false, error: exception.message));
      await _afterFailed(exception);
      return;
    }
    if (isClosed) {
      return;
    }
    final applied = result.applied;
    final matches = result.matches;
    // A decision landed on ANOTHER row while this apply was in flight raises
    // its own offer; that newer offer stands — only this one is retired. The
    // newer offer and the receipt are both placed by their line's TEXT on
    // the answer's rows, never by a position alone (Run 052 O7/S6).
    final newer = state.offer == offer ? null : state.offer;
    final kept = newer == null ? null : offerOnReload(newer, matches);
    final receipt = applied == null
        ? null
        : receiptOnReload((
            position: offer.position,
            raw: offer.raw,
            recipes: applied.recipes,
            lines: applied.lines,
            failed: applied.failed,
            completed: applied.completed,
            completedRecipes: applied.completedRecipes,
            moved: applied.moved,
            decided: applied.decided,
            gone: applied.gone,
            failedLines: applied.failedLines,
            unavailable: applied.unavailable,
          ), matches);
    emit(
      state.copyWith(
        matches: _fresh(matches),
        applying: false,
        offer: kept,
        clearOffer: kept == null,
        applied: receipt,
        clearApplied: receipt == null,
        withdrawn: false,
        error: newer != null && kept == null ? _withdrawn(newer) : null,
      ),
    );
    // One of the other lines may be in a sub-recipe of this recipe, whose
    // label then moved too. One that cannot be read stays as it was, and is
    // read when the sheet next opens ([loadMatches]).
    _labelStale = true;
    try {
      await _readLabel();
    } on RepositoryException {
      // Nothing failed that the person asked for.
    }
  }

  /// Run 095 U30: stops using the food decision of row [position]'s
  /// ingredient — the Fix editor's note, or "Undo" on an apply receipt —
  /// for every line that follows it ([lines]: the count the question said).
  /// While it runs the strip under the row says so ([NutritionState
  /// .withdrawing]); its receipt then stands where an apply receipt stands,
  /// replacing one shown, until dismissed. A failure keeps what was shown
  /// and says why ([raw] guarded as an override is: `line_moved` reloads).
  Future<void> stopUsingDecision(
    int position, {
    required String raw,
    required int lines,
  }) async {
    if (state.withdrawing != null ||
        state.applying ||
        state.overridingPosition != null) {
      return;
    }
    emit(
      state.copyWith(
        withdrawing: (position: position, raw: raw, lines: lines),
        clearError: true,
      ),
    );
    final ({List<IngredientMatch> matches, MatchApplied withdrawn}) result;
    try {
      result = await _writing(
        _repository.withdrawDecision(
          idOrSlug,
          position,
          raw: raw,
          section: section,
        ),
      );
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(state.copyWith(clearWithdrawing: true, error: exception.message));
      await _afterFailed(exception);
      return;
    }
    if (isClosed) {
      return;
    }
    final w = result.withdrawn;
    final receipt = receiptOnReload((
      position: position,
      raw: raw,
      recipes: w.recipes,
      lines: w.lines,
      failed: w.failed,
      completed: w.completed,
      completedRecipes: w.completedRecipes,
      moved: w.moved,
      decided: w.decided,
      gone: w.gone,
      failedLines: w.failedLines,
      unavailable: w.unavailable,
    ), result.matches);
    emit(
      state.copyWith(
        matches: _fresh(result.matches),
        clearWithdrawing: true,
        applied: receipt,
        withdrawn: true,
      ),
    );
    _labelStale = true;
    try {
      final nutrition = await _repository.nutrition(idOrSlug, section: section);
      if (isClosed) {
        return;
      }
      _labelStale = false;
      emit(state.copyWith(nutrition: nutrition));
    } on RepositoryException catch (exception) {
      if (isClosed) {
        return;
      }
      emit(
        state.copyWith(
          error:
              'Saved, but refreshing the label failed: '
              '${exception.message}',
        ),
      );
    }
  }

  /// Drops the pending offer. A failed apply's error goes with the offer it
  /// belonged to; leaving it would hold the admin queue on a line that is in
  /// fact resolved. A receipt shown elsewhere stays.
  void dismissOffer() {
    if (state.offer == null) {
      return;
    }
    emit(state.copyWith(clearOffer: true, clearError: true));
  }

  /// Drops the shown receipt — never a newer offer for another line, nor
  /// the error that offer's failed apply carries (Run 054 S8). With no
  /// offer open, an error left up (a withdrawn offer's message) belongs to
  /// nothing still open and goes too: kept, it would hold the admin queue.
  void dismissReceipt() {
    if (state.applied == null) {
      return;
    }
    emit(state.copyWith(clearApplied: true, clearError: state.offer == null));
  }
}
