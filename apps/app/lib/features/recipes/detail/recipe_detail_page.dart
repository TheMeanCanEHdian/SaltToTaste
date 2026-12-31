import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/document_title.dart';
import 'package:salt_app/core/widgets/async_view.dart';
import 'package:salt_app/core/widgets/photo_fallback.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/core/widgets/salt_nav_bar.dart';
import 'package:salt_app/core/widgets/tag_chip.dart';
import 'package:salt_app/features/auth/auth_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';
import 'package:salt_app/features/recipes/detail/recipe_detail_cubit.dart';
import 'package:salt_app/features/recipes/detail/view_yaml_dialog.dart';
import 'package:salt_app/features/recipes/pdf/pdf_tab_io.dart'
    if (dart.library.js_interop) 'package:salt_app/features/recipes/pdf/pdf_tab_web.dart';
import 'package:salt_app/features/recipes/pdf/recipe_pdf.dart';

/// The recipe detail page (approved P2 design: two-column header on wide
/// screens — title/meta left, hero right — stacking on mobile).
class RecipeDetailPage extends StatelessWidget {
  const RecipeDetailPage({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      // Keyed by slug: navigating from one recipe straight to another reuses
      // this element, and an unkeyed provider would keep showing the old
      // recipe under the new URL.
      key: ValueKey(slug),
      providers: [
        BlocProvider(
          create: (context) =>
              NutritionCubit(context.read<NutritionRepository>(), slug)..load(),
        ),
        // Under the nutrition, which a save makes it read again.
        BlocProvider(
          create: (context) => RecipeDetailCubit(
            context.read<RecipeRepository>(),
            onSaved: () => context.read<NutritionCubit>().reread(),
          )..load(slug),
        ),
      ],
      child: Scaffold(
        appBar: const SaltNavBar(showBack: true),
        body: BlocConsumer<RecipeDetailCubit, RecipeDetailState>(
          // Failed favorite/note writes surface as a toast while the
          // recipe stays on screen.
          listenWhen: (previous, next) =>
              next is RecipeDetailLoaded && next.personalDataError != null,
          listener: (context, state) {
            showFToast(
              context: context,
              variant: FToastVariant.destructive,
              title: Text((state as RecipeDetailLoaded).personalDataError!),
            );
          },
          // One DocumentTitle over every arm, so a same-route move to
          // another recipe (an in-place update, not a new page) drops the
          // old name the moment loading starts rather than keeping it until
          // the new one lands.
          builder: (context, state) => DocumentTitle(
            title: state is RecipeDetailLoaded
                ? state.detail.recipe.title
                : null,
            child: switch (state) {
              RecipeDetailLoading() => const LoadingView(),
              RecipeDetailError(:final message) => ErrorView(
                message: message,
                onRetry: () => context.read<RecipeDetailCubit>().load(slug),
              ),
              RecipeDetailLoaded(:final detail) => _DetailBody(detail: detail),
            },
          ),
        ),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.detail});

  final RecipeDetail detail;

  @override
  Widget build(BuildContext context) {
    final recipe = detail.recipe;
    final wide =
        MediaQuery.sizeOf(context).width >= Breakpoints.detailTwoColumn;
    final isAdmin = context.watch<AuthCubit>().user?.isAdmin ?? false;
    // Members never see the "no nutrition yet" placeholder; admins keep the
    // compute box, so only then is the section worth a heading. select() keeps
    // a compute-in-progress from rebuilding the whole body.
    final hasNutrition = context.select<NutritionCubit, bool>(
      (cubit) => cubit.state.nutrition?.exists ?? false,
    );
    final showNutrition = isAdmin || hasNutrition;
    // Let people select and copy the recipe text (ingredients, steps, notes).
    return SelectionArea(
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(detail: detail),
                  const SizedBox(height: 20),
                  _MyNotesCard(detail: detail),
                  const SizedBox(height: 22),
                  if (recipe.prepNotes != null) ...[
                    _Headnote(text: recipe.prepNotes!),
                    const SizedBox(height: 22),
                  ],
                  _IngredientsAndSteps(recipe: recipe),
                  for (final subsection in recipe.subsections) ...[
                    const SizedBox(height: 26),
                    _SubsectionView(subsection: subsection),
                  ],
                  for (final technique in recipe.techniques) ...[
                    const SizedBox(height: 26),
                    _TechniqueView(
                      technique: technique,
                      sourceSlug: detail.sourceSlug,
                    ),
                  ],
                  if (recipe.notes != null) ...[
                    const SizedBox(height: 26),
                    const _SectionTitle('Notes'),
                    const SizedBox(height: 8),
                    Text(recipe.notes!, style: _prose),
                  ],
                  // Narrow: the label follows the content, full width, with
                  // the match badge ABOVE the numbers (approved P6 mobile
                  // layout). Wide screens carry it in the header's right rail.
                  if (!wide && showNutrition) ...[
                    const SizedBox(height: 28),
                    const _SectionTitle('Nutrition'),
                    const SizedBox(height: 10),
                    NutritionPanel(
                      isAdmin: isAdmin,
                      badgeFirst: true,
                      startExpanded: detail.heroImageUrl == null,
                      parent: (
                        title: recipe.title,
                        hasSections: recipe.subsections.isNotEmpty,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const TextStyle _prose = TextStyle(
  fontSize: 14.5,
  height: 1.6,
  color: Color(0xFF4A4442),
);

class _Header extends StatelessWidget {
  const _Header({required this.detail});

  final RecipeDetail detail;

  @override
  Widget build(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width >= Breakpoints.detailTwoColumn;
    final info = _HeaderInfo(detail: detail);
    // No hero image → show nothing (no placeholder) rather than an empty box.
    final hero = detail.heroImageUrl == null
        ? null
        : _HeroImage(detail: detail);
    final credit = detail.recipe.images.credit?.trim();
    final creditLine = (hero != null && credit != null && credit.isNotEmpty)
        ? _PhotoCredit(credit)
        : null;
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hero != null) ...[
            AspectRatio(aspectRatio: 16 / 10, child: hero),
            if (creditLine != null) ...[const SizedBox(height: 5), creditLine],
            const SizedBox(height: 18),
          ],
          info,
        ],
      );
    }
    // A bounded aspect ratio gives the network image a definite height —
    // Image.network reports no intrinsic size, so an IntrinsicHeight row
    // would leave it collapsed.
    final isAdmin = context.watch<AuthCubit>().user?.isAdmin ?? false;
    final hasNutrition = context.select<NutritionCubit, bool>(
      (cubit) => cubit.state.nutrition?.exists ?? false,
    );
    // The right rail only exists when it has something to hold: the hero, the
    // label, or (admins only) the compute box. With none of those, the info
    // spans the full width and reclaims the empty column.
    final showRail = hero != null || isAdmin || hasNutrition;
    if (!showRail) {
      return info;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 11, child: info),
        const SizedBox(width: 28),
        Expanded(
          flex: 9,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hero != null) ...[
                AspectRatio(aspectRatio: 4 / 3, child: hero),
                if (creditLine != null) ...[
                  const SizedBox(height: 5),
                  creditLine,
                ],
                const SizedBox(height: 16),
              ],
              // The right rail (approved P6 design): the FDA label lives
              // under the hero, match badge below it. A recipe with a hero
              // opens the label collapsed so they don't compete for height.
              NutritionPanel(
                isAdmin: isAdmin,
                startExpanded: hero == null,
                parent: (
                  title: detail.recipe.title,
                  hasSections: detail.recipe.subsections.isNotEmpty,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeaderInfo extends StatelessWidget {
  const _HeaderInfo({required this.detail});

  final RecipeDetail detail;

  @override
  Widget build(BuildContext context) {
    final recipe = detail.recipe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (recipe.category != null)
          Text(
            recipe.category!.toUpperCase(),
            style: const TextStyle(
              fontSize: 12,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
              color: SaltColors.rose,
            ),
          ),
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: Text(
            recipe.title,
            style: const TextStyle(
              fontSize: 29,
              height: 1.12,
              fontWeight: FontWeight.w700,
              color: SaltColors.maroon,
            ),
          ),
        ),
        if (recipe.tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in recipe.tags)
                TagChip(
                  tag,
                  onTap: () => context.push(
                    '/search?q=${Uri.encodeQueryComponent(tagQuery(tag))}',
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        _TimesStrip(recipe: recipe),
        if (recipe.background != null) ...[
          const SizedBox(height: 16),
          Text(recipe.background!, style: _prose),
        ],
        const SizedBox(height: 18),
        // Buttons are chrome, not selectable prose — without this the page's
        // SelectionArea shows a text (I-beam) cursor over their labels.
        SelectionContainer.disabled(
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FButton(
                variant: FButtonVariant.outline,
                mainAxisSize: MainAxisSize.min,
                onPress: () =>
                    context.read<RecipeDetailCubit>().toggleFavorite(),
                prefix: Icon(
                  // Lucide (forui's set) has no filled heart, so the favorited
                  // state reads from the colour (maroon vs grey) plus the label.
                  FLucideIcons.heart,
                  size: 18,
                  color: detail.favorite ? SaltColors.maroon : SaltColors.muted,
                ),
                child: Text(detail.favorite ? 'Favorited' : 'Favorite'),
              ),
              _DownloadPdfButton(detail: detail),
              if (context.watch<AuthCubit>().user?.isAdmin ?? false) ...[
                FButton(
                  variant: FButtonVariant.outline,
                  mainAxisSize: MainAxisSize.min,
                  onPress: () =>
                      showViewYamlDialog(context, recipeId: detail.recipe.id),
                  prefix: const Icon(FLucideIcons.code, size: 18),
                  child: const Text('View YAML'),
                ),
                // Edit goes last: it leaves the page, so it reads as the end of
                // the row rather than something to pass through.
                FButton(
                  variant: FButtonVariant.outline,
                  mainAxisSize: MainAxisSize.min,
                  onPress: () => context.push('/r/${detail.recipe.slug}/edit'),
                  prefix: const Icon(FLucideIcons.pencil, size: 18),
                  child: const Text('Edit'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The viewer's private note (approved P5 design): view mode with an Edit
/// affordance, or an inline editor. Collapsed to a subtle "Add a note"
/// action when empty — personal data, never in the shared YAML.
class _MyNotesCard extends StatefulWidget {
  const _MyNotesCard({required this.detail});

  final RecipeDetail detail;

  @override
  State<_MyNotesCard> createState() => _MyNotesCardState();
}

class _MyNotesCardState extends State<_MyNotesCard> {
  bool _editing = false;
  bool _saving = false;
  late final TextEditingController _controller = TextEditingController(
    text: widget.detail.note ?? '',
  );

  @override
  void didUpdateWidget(covariant _MyNotesCard old) {
    super.didUpdateWidget(old);
    if (!_editing && widget.detail.note != old.detail.note) {
      _controller.text = widget.detail.note ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final saved = await context.read<RecipeDetailCubit>().saveNote(
      _controller.text,
    );
    if (mounted) {
      setState(() {
        _saving = false;
        // A failed save keeps the editor open with the text intact — closing
        // it would make the failure look like success.
        _editing = !saved;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.detail.note;
    if (note == null && !_editing) {
      return Align(
        alignment: Alignment.centerLeft,
        child: SelectionContainer.disabled(
          child: FButton(
            variant: FButtonVariant.ghost,
            mainAxisSize: MainAxisSize.min,
            onPress: () => setState(() => _editing = true),
            prefix: const Icon(FLucideIcons.stickyNote, size: 17),
            child: const Text('Add a private note'),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: SaltColors.panel,
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'My notes',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              const SaltBadge('ONLY YOU', tone: SaltBadgeTone.neutral),
              const Spacer(),
              if (!_editing)
                SelectionContainer.disabled(
                  child: FButton(
                    variant: FButtonVariant.ghost,
                    mainAxisSize: MainAxisSize.min,
                    onPress: () => setState(() => _editing = true),
                    prefix: const Icon(FLucideIcons.pencil, size: 15),
                    child: const Text('Edit'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (_editing) ...[
            Semantics(
              label: 'My notes',
              child: FTextField(
                control: FTextFieldControl.managed(controller: _controller),
                minLines: 3,
                maxLines: 8,
                autofocus: true,
                hint:
                    'Anything future-you should know — tweaks, timings, '
                    'who loved it…',
              ),
            ),
            const SizedBox(height: 10),
            SelectionContainer.disabled(
              child: Row(
                children: [
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    onPress: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save note'),
                  ),
                  const SizedBox(width: 8),
                  FButton(
                    variant: FButtonVariant.ghost,
                    mainAxisSize: MainAxisSize.min,
                    onPress: _saving
                        ? null
                        : () => setState(() {
                            _editing = false;
                            _controller.text = widget.detail.note ?? '';
                          }),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          ] else
            Text(note ?? '', style: _prose),
        ],
      ),
    );
  }
}

/// Free-text photo attribution under the hero (the `images.credit` field —
/// finally rendered; it was write-only before review Y6).
class _PhotoCredit extends StatelessWidget {
  const _PhotoCredit(this.credit);

  final String credit;

  @override
  Widget build(BuildContext context) => Text(
    'Photo: $credit',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 11.5, color: SaltColors.muted),
  );
}

class _HeroImage extends StatelessWidget {
  const _HeroImage({required this.detail});

  final RecipeDetail detail;

  @override
  Widget build(BuildContext context) {
    final url = detail.heroImageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: url == null
          ? const PhotoFallback(iconSize: 110)
          : Image.network(
              apiUrl(url),
              fit: BoxFit.cover,
              // Decorative — the recipe title alongside carries the meaning.
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) =>
                  const PhotoFallback(showIcon: false),
            ),
    );
  }
}

/// Downloads the recipe as a formatted PDF (everyone). Laying the document
/// out means loading the bundled fonts, so this carries its own progress
/// state rather than appearing to do nothing on the first press.
class _DownloadPdfButton extends StatefulWidget {
  const _DownloadPdfButton({required this.detail});

  final RecipeDetail detail;

  @override
  State<_DownloadPdfButton> createState() => _DownloadPdfButtonState();
}

class _DownloadPdfButtonState extends State<_DownloadPdfButton> {
  bool _busy = false;

  Future<void> _openPdf() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    // Open the tab NOW — synchronously inside the click gesture — so the pop-up
    // blocker allows it; the async build then navigates it to the PDF. Off web
    // this is a no-op handle and we fall through to the share/print sheet.
    final tab = openPdfTab();
    final fileName = '${widget.detail.recipe.slug}.pdf';
    try {
      final bytes = await buildRecipePdf(
        recipe: widget.detail.recipe,
        // The reader's own note travels with their copy.
        personalNote: widget.detail.note,
      );
      if (tab.isOpen) {
        // Web: hand the bytes to the tab (browser PDF viewer → print / save).
        tab.showPdf(bytes);
      } else {
        // Off web, or the pop-up was blocked: fall back to a share/download so
        // the user still gets the PDF.
        await Printing.sharePdf(bytes: bytes, filename: fileName);
        if (mounted && kIsWeb) {
          showFToast(
            context: context,
            title: const Text('Pop-up blocked — downloaded the PDF instead.'),
          );
        }
      }
      // The PDF layout engine throws on shapes we cannot foresee; a failed
      // export must explain itself, never take the page down.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      tab.closeIfOpen();
      if (mounted) {
        showFToast(
          context: context,
          variant: FToastVariant.destructive,
          title: Text("Couldn't build the PDF: $error"),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FButton(
      // Outline, matching the rest of the row — a solid button read as the odd
      // one out (heavier than the outlined siblings).
      variant: FButtonVariant.outline,
      mainAxisSize: MainAxisSize.min,
      onPress: _busy ? null : _openPdf,
      prefix: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                // Maroon, not white — the button is now light-filled.
                color: SaltColors.maroon,
              ),
            )
          : const Icon(FLucideIcons.printer, size: 18),
      child: Text(_busy ? 'Building PDF…' : 'Print'),
    );
  }
}

class _TimesStrip extends StatelessWidget {
  const _TimesStrip({required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final serves = recipe.serves;
    final entries = <(String, String)>[
      if (serves != null)
        (
          'Serves',
          serves.min == serves.max
              ? '${serves.min}'
              : '${serves.min}–${serves.max}',
        )
      else if (recipe.servings != null)
        ('Yield', recipe.servings!),
      if (recipe.times.prep != null) ('Prep', '${recipe.times.prep} min'),
      if (recipe.times.cook != null) ('Cook', '${recipe.times.cook} min'),
      if (recipe.times.total != null) ('Total', '${recipe.times.total} min'),
    ];
    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: SaltColors.hairline),
          bottom: BorderSide(color: SaltColors.hairline),
        ),
      ),
      child: Wrap(
        spacing: 26,
        runSpacing: 10,
        children: [
          for (final (label, value) in entries)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w600,
                    color: SaltColors.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Headnote extends StatelessWidget {
  const _Headnote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SaltColors.chip.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: _prose.copyWith(fontStyle: FontStyle.italic)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 14,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w700,
          color: SaltColors.maroon,
        ),
      ),
    );
  }
}

class _IngredientsAndSteps extends StatelessWidget {
  const _IngredientsAndSteps({required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width >= Breakpoints.detailTwoColumn;
    final ingredients = _IngredientsList(groups: recipe.ingredients);
    final steps = _StepsList(steps: recipe.steps);
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [ingredients, const SizedBox(height: 24), steps],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 320, child: ingredients),
        const SizedBox(width: 34),
        Expanded(child: steps),
      ],
    );
  }
}

class _IngredientsList extends StatelessWidget {
  const _IngredientsList({required this.groups});

  final List<IngredientGroup> groups;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Ingredients'),
        const SizedBox(height: 10),
        for (final group in groups) ...[
          if (group.group != null) ...[
            const SizedBox(height: 8),
            Text(
              group.group!,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: SaltColors.rose,
              ),
            ),
            const SizedBox(height: 4),
          ],
          for (final line in group.items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: SaltColors.hairline)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 7, right: 9),
                    decoration: const BoxDecoration(
                      color: SaltColors.rose,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line.raw,
                      style: const TextStyle(fontSize: 13.5, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _StepsList extends StatelessWidget {
  const _StepsList({required this.steps});

  final List<RecipeStep> steps;

  static const _textStyle = TextStyle(
    fontSize: 13.5,
    height: 1.55,
    color: Color(0xFF3F3A38),
  );

  /// A step that is only a heading: no line is drawn for its empty text, and
  /// its heading's line is as high as a line of [_textStyle] at every text
  /// size, so it stands level with the number.
  static bool _headingOnly(RecipeStep step) =>
      step.label != null && step.text.trim().isEmpty;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Directions'),
        const SizedBox(height: 10),
        for (final step in steps)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 11),
            padding: const EdgeInsets.fromLTRB(48, 13, 14, 13),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: SaltColors.hairline),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -35,
                  top: -1,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: SaltColors.maroon,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${step.number}',
                      // Same fixed-badge rule as _StepNumber: don't let a
                      // two-digit number outgrow the 24px circle at large scale.
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (step.label != null)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: _headingOnly(step) ? 0 : 4,
                        ),
                        child: Text(
                          step.label!,
                          style: TextStyle(
                            fontSize: 12,
                            height: _headingOnly(step)
                                ? _textStyle.fontSize! * _textStyle.height! / 12
                                : null,
                            fontWeight: FontWeight.w700,
                            color: SaltColors.rose,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    if (!_headingOnly(step)) Text(step.text, style: _textStyle),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SubsectionView extends StatelessWidget {
  const _SubsectionView({required this.subsection});

  final Subsection subsection;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  subsection.title ?? 'Variation',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: SaltColors.maroon,
                  ),
                ),
              ),
              if (subsection.kind != null) TagChip(subsection.kind!),
            ],
          ),
          if (subsection.servings != null) ...[
            const SizedBox(height: 6),
            Text(
              subsection.servings!,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: SaltColors.muted,
              ),
            ),
          ],
          if (subsection.body != null) ...[
            const SizedBox(height: 8),
            Text(subsection.body!, style: _prose),
          ],
          if (subsection.prepNotes != null) ...[
            const SizedBox(height: 8),
            Text(
              subsection.prepNotes!,
              style: _prose.copyWith(fontStyle: FontStyle.italic),
            ),
          ],
          if (subsection.ingredients case final groups?
              when groups.isNotEmpty) ...[
            const SizedBox(height: 12),
            _IngredientsList(groups: groups),
          ],
          if (subsection.steps case final steps? when steps.isNotEmpty) ...[
            const SizedBox(height: 12),
            _StepsList(steps: steps),
          ],
        ],
      ),
    );
  }
}

class _TechniqueView extends StatelessWidget {
  const _TechniqueView({required this.technique, required this.sourceSlug});

  final Technique technique;
  final String sourceSlug;

  @override
  Widget build(BuildContext context) {
    final hasIntro = technique.heading != null || technique.description != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SaltColors.chip.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (technique.heading != null)
            // Names a technique section; expose it to screen-reader heading
            // navigation like _SectionTitle does for Ingredients/Directions.
            Semantics(
              header: true,
              child: Text(
                technique.heading!,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: SaltColors.maroon,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          if (technique.description != null) ...[
            const SizedBox(height: 6),
            Text(technique.description!, style: _prose),
          ],
          if (technique.steps.isNotEmpty) ...[
            SizedBox(height: hasIntro ? 14 : 0),
            _StepGrid(steps: technique.steps, sourceSlug: sourceSlug),
          ],
        ],
      ),
    );
  }
}

/// The illustrated steps as a responsive photo grid — 3 columns wide, reflowing
/// to 2/1 as the view narrows. Each card is a captioned photo; a step with no
/// photo falls back to a numbered caption line so ordering is preserved.
class _StepGrid extends StatelessWidget {
  const _StepGrid({required this.steps, required this.sourceSlug});

  final List<TechniqueStep> steps;
  final String sourceSlug;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        // 140 rather than 150 so common phones (360–414px) land on two columns,
        // not one; only the narrowest (~320px) drops to a single column.
        const minCard = 140.0;
        final cols = (constraints.maxWidth / minCard).floor().clamp(1, 3);
        final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: 16,
          children: [
            for (final step in steps)
              SizedBox(
                width: cardWidth,
                child: _StepCard(step: step, sourceSlug: sourceSlug),
              ),
          ],
        );
      },
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.step, required this.sourceSlug});

  final TechniqueStep step;
  final String sourceSlug;

  @override
  Widget build(BuildContext context) {
    final image = step.image;
    final caption = Text(
      step.caption,
      style: _prose.copyWith(fontSize: 13, height: 1.5),
    );
    if (image == null || image.trim().isEmpty) {
      // No photo: a numbered caption line keeps the step in reading order.
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StepNumber(step.number),
          const SizedBox(width: 8),
          Expanded(child: caption),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Tint panel UNDER the photo: Flutter web emits no load
                // progress, so this shows through while the image downloads and
                // the photo fades in over it (the recipe-grid convention)
                // rather than popping in.
                const PhotoFallback(showIcon: false),
                Image.network(
                  apiUrl(imageUrl(sourceSlug, image)!),
                  fit: BoxFit.cover,
                  // Decorative — the caption carries the meaning (as the hero).
                  excludeFromSemantics: true,
                  frameBuilder:
                      (context, child, frame, wasSynchronouslyLoaded) {
                        if (wasSynchronouslyLoaded ||
                            MediaQuery.disableAnimationsOf(context)) {
                          return child;
                        }
                        return AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                          child: child,
                        );
                      },
                  // The tint panel is already underneath; a broken image just
                  // reads as a photo-less box (no doubled tint).
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
                Positioned(top: 8, left: 8, child: _StepNumber(step.number)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        caption,
      ],
    );
  }
}

class _StepNumber extends StatelessWidget {
  const _StepNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) => Container(
    width: 23,
    height: 23,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: SaltColors.maroon,
      shape: BoxShape.circle,
    ),
    child: Text(
      '$number',
      // Fixed-size index badge: pin the scale so a two-digit number can't
      // overflow the 23px circle under large OS/browser text scaling. The
      // caption beside it still scales (matches salt_logo's wordmark).
      textScaler: TextScaler.noScaling,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
