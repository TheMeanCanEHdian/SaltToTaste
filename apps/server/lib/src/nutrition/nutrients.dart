/// The nutrient set the app reports — the old app's ~30-nutrient panel,
/// keyed by the same names the legacy UI used, mapped to USDA FDC nutrient
/// numbers, with current FDA Daily Values for the %DV column.
library;

/// One reported nutrient: identity, FDC mapping, unit, and Daily Value.
class NutrientDef {
  /// Builds a definition from its parts.
  const NutrientDef({
    required this.key,
    required this.label,
    required this.fdcNumbers,
    required this.unit,
    this.dailyValue,
  });

  /// Stable key (matches the old app's nutrient dictionary keys).
  final String key;

  /// Human label for the FDA panel.
  final String label;

  /// FDC nutrient `number`s that carry this value, in preference order —
  /// Foundation and SR Legacy foods occasionally publish under different
  /// numbers (e.g. Atwater energy variants).
  final List<String> fdcNumbers;

  /// Reporting unit (`g`, `mg`, `µg`, `kcal`) — FDC amounts for the mapped
  /// numbers are already in this unit.
  final String unit;

  /// FDA Daily Value in [unit] for adults, or null when no %DV is defined
  /// (total sugars, trans fat, mono/poly).
  final double? dailyValue;
}

/// Every reported nutrient in panel order.
const List<NutrientDef> nutrientDefs = [
  NutrientDef(
    key: 'energy',
    label: 'Calories',
    // 208 = Energy kcal (SR Legacy); 957/958 are the Atwater variants some
    // Foundation foods publish instead — 958 (Specific) read before 957
    // (General) since matcher v90 (batch M86; docs/API.md).
    fdcNumbers: ['208', '958', '957'],
    unit: 'kcal',
    dailyValue: 2000,
  ),
  NutrientDef(
    key: 'fat',
    label: 'Total Fat',
    fdcNumbers: ['204', '298'],
    unit: 'g',
    dailyValue: 78,
  ),
  NutrientDef(
    key: 'saturated',
    label: 'Saturated Fat',
    fdcNumbers: ['606'],
    unit: 'g',
    dailyValue: 20,
  ),
  NutrientDef(
    key: 'trans',
    label: 'Trans Fat',
    fdcNumbers: ['605'],
    unit: 'g',
  ),
  NutrientDef(
    key: 'monounsaturated',
    label: 'Monounsaturated Fat',
    fdcNumbers: ['645'],
    unit: 'g',
  ),
  NutrientDef(
    key: 'polyunsaturated',
    label: 'Polyunsaturated Fat',
    fdcNumbers: ['646'],
    unit: 'g',
  ),
  NutrientDef(
    key: 'cholesterol',
    label: 'Cholesterol',
    fdcNumbers: ['601'],
    unit: 'mg',
    dailyValue: 300,
  ),
  NutrientDef(
    key: 'sodium',
    label: 'Sodium',
    fdcNumbers: ['307'],
    unit: 'mg',
    dailyValue: 2300,
  ),
  NutrientDef(
    key: 'carbs',
    label: 'Total Carbohydrate',
    fdcNumbers: ['205'],
    unit: 'g',
    dailyValue: 275,
  ),
  NutrientDef(
    key: 'fiber',
    label: 'Dietary Fiber',
    fdcNumbers: ['291'],
    unit: 'g',
    dailyValue: 28,
  ),
  NutrientDef(
    key: 'sugars',
    label: 'Total Sugars',
    // 269.3 is Foundation's "Sugars, Total" (v123, batch PB1): L56 / L57's
    // raw details publish it on 75 of 209 Foundation records and on 0 of 88
    // SR Legacy; both numbers on two records (1750340, 1750342 — apples),
    // where 269 is read first (the totals take a def's first present number).
    fdcNumbers: ['269', '269.3'],
    unit: 'g',
  ),
  NutrientDef(
    key: 'sugars_added',
    label: 'Added Sugars',
    fdcNumbers: ['539'],
    unit: 'g',
    dailyValue: 50,
  ),
  NutrientDef(
    key: 'protein',
    label: 'Protein',
    fdcNumbers: ['203'],
    unit: 'g',
    dailyValue: 50,
  ),
  NutrientDef(
    key: 'vitamin_d',
    label: 'Vitamin D',
    fdcNumbers: ['328'],
    unit: 'µg',
    dailyValue: 20,
  ),
  NutrientDef(
    key: 'calcium',
    label: 'Calcium',
    fdcNumbers: ['301'],
    unit: 'mg',
    dailyValue: 1300,
  ),
  NutrientDef(
    key: 'iron',
    label: 'Iron',
    fdcNumbers: ['303'],
    unit: 'mg',
    dailyValue: 18,
  ),
  NutrientDef(
    key: 'potassium',
    label: 'Potassium',
    fdcNumbers: ['306'],
    unit: 'mg',
    dailyValue: 4700,
  ),
  NutrientDef(
    key: 'vitamin_a',
    label: 'Vitamin A',
    fdcNumbers: ['320'],
    unit: 'µg',
    dailyValue: 900,
  ),
  NutrientDef(
    key: 'vitamin_c',
    label: 'Vitamin C',
    fdcNumbers: ['401'],
    unit: 'mg',
    dailyValue: 90,
  ),
  NutrientDef(
    key: 'vitamin_e',
    label: 'Vitamin E',
    fdcNumbers: ['323'],
    unit: 'mg',
    dailyValue: 15,
  ),
  NutrientDef(
    key: 'vitamin_k',
    label: 'Vitamin K',
    fdcNumbers: ['430'],
    unit: 'µg',
    dailyValue: 120,
  ),
  NutrientDef(
    key: 'thiamin_b1',
    label: 'Thiamin (B1)',
    fdcNumbers: ['404'],
    unit: 'mg',
    dailyValue: 1.2,
  ),
  NutrientDef(
    key: 'riboflavin_b2',
    label: 'Riboflavin (B2)',
    fdcNumbers: ['405'],
    unit: 'mg',
    dailyValue: 1.3,
  ),
  NutrientDef(
    key: 'niacin_b3',
    label: 'Niacin (B3)',
    fdcNumbers: ['406'],
    unit: 'mg',
    dailyValue: 16,
  ),
  NutrientDef(
    key: 'vitamin_b6',
    label: 'Vitamin B6',
    fdcNumbers: ['415'],
    unit: 'mg',
    dailyValue: 1.7,
  ),
  NutrientDef(
    key: 'folate_equivalent',
    label: 'Folate (DFE)',
    fdcNumbers: ['435'],
    unit: 'µg',
    dailyValue: 400,
  ),
  NutrientDef(
    key: 'folate_food',
    label: 'Folate (food)',
    fdcNumbers: ['432'],
    unit: 'µg',
  ),
  NutrientDef(
    key: 'vitamin_b12',
    label: 'Vitamin B12',
    fdcNumbers: ['418'],
    unit: 'µg',
    dailyValue: 2.4,
  ),
  NutrientDef(
    key: 'magnesium',
    label: 'Magnesium',
    fdcNumbers: ['304'],
    unit: 'mg',
    dailyValue: 420,
  ),
  NutrientDef(
    key: 'phosphorus',
    label: 'Phosphorus',
    fdcNumbers: ['305'],
    unit: 'mg',
    dailyValue: 1250,
  ),
];

/// The keys the panel fill may write (v125, batch PB2b — design D5): the
/// label's drawn rows minus energy, fat, carbohydrate and protein. The
/// sixteen undrawn keys reach no reader in the app, so the table fills none.
const panelFillKeys = {
  'saturated',
  'trans',
  'cholesterol',
  'sodium',
  'fiber',
  'sugars',
  'vitamin_d',
  'calcium',
  'iron',
  'potassium',
};

/// The label's 13 drawn lines (v132, batch PB3 — the label-line marks the
/// owner approved on 2026-11-23, docs/mockups/label-line-marks.html): the
/// keys the compute keeps a line's six batch sums for (`line_sums`).
const labelLineKeys = {...panelFillKeys, 'fat', 'carbs', 'protein'};

/// The base of the four lines that have one (v132, PB3; the page: "the fat
/// for saturated and trans fat, the carbohydrate for fiber and sugars"); every
/// other label line's base is the counted weight.
const lineBaseKeys = {
  'saturated': 'fat',
  'trans': 'fat',
  'fiber': 'carbs',
  'sugars': 'carbs',
};

/// One line of the generated panel-fill table (`panel_fills.g.dart`): a
/// same-food record's numbers for the [panelFillKeys] defs a record the
/// totals read publishes under none of its numbers.
class PanelFill {
  /// Creates the entry.
  const PanelFill(this.from, this.fat, this.numbers);

  /// The fill record's FDC id.
  final int from;

  /// The fill record's total fat per 100 g (the `fat` def's first present
  /// number), the divisor of the saturated / trans scaling; null if none.
  final double? fat;

  /// FDC number → per-100 g value: at most one number per filled def, the
  /// first of the def's `fdcNumbers` the fill's raw publishes.
  final Map<String, double> numbers;
}

/// Nutrient defs by every FDC number they map from.
final Map<String, NutrientDef> nutrientByFdcNumber = {
  for (final def in nutrientDefs)
    for (final number in def.fdcNumbers) number: def,
};
