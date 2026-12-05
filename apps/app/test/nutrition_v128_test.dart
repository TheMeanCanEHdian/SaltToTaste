// v128 (batch YL1, the yield label): rule W of the approved per-loaf label
// (docs/mockups/per-loaf-label.html) — the label's top block from the
// nutrition body alone (serving_basis, basis_kind, basis_unit, yield_words,
// total_grams). Every row is a real recipe's body as the YL1 server builds
// it on the replay snapshot (SNAPW2; grams = its stored total_grams).
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

/// The contract table (the brief's R4 (c), contract70.md): slug, the body's
/// serving_basis, basis_kind, basis_unit, yield_words, total_grams, then the
/// four strings — header, grey line, serving size, amount. Every header and
/// the eight example labels are the approved page's; the four 0 g sizes are
/// ruling Q1's (option (i)). The 17 cup and 2 jar sizes print the unit
/// alone (re-pinned for Run 095 U3, 2026-12-04, the owner's "Unit only":
/// was "1 cup (Ng)" / "1 jar (Ng)"; sourdough-starter's 0 g "1 cup (0g)").
const List<
  (
    String,
    int,
    String,
    String?,
    String?,
    double,
    String,
    String?,
    String?,
    String,
  )
>
_contract = [
  (
    'almost-no-knead-bread',
    1,
    'per_batch',
    'loaf',
    '1 round loaf',
    540.0,
    'Per loaf',
    'The recipe makes 1 round loaf.',
    '1 loaf (540g)',
    'Amount per loaf',
  ),
  (
    'challah',
    1,
    'per_batch',
    'loaf',
    '1 loaf',
    688.0,
    'Per loaf',
    'The recipe makes 1 loaf.',
    '1 loaf (688g)',
    'Amount per loaf',
  ),
  (
    'classic-banana-bread',
    1,
    'per_batch',
    'loaf',
    'one 9-inch loaf',
    1205.6,
    'Per loaf',
    'The recipe makes one 9-inch loaf.',
    '1 loaf (1206g)',
    'Amount per loaf',
  ),
  (
    'easy-sandwich-bread',
    1,
    'per_batch',
    'loaf',
    '1 loaf',
    493.7,
    'Per loaf',
    'The recipe makes 1 loaf.',
    '1 loaf (494g)',
    'Amount per loaf',
  ),
  (
    'irish-brown-soda-bread',
    1,
    'per_batch',
    'loaf',
    'one 8-inch loaf',
    1059.3,
    'Per loaf',
    'The recipe makes one 8-inch loaf.',
    '1 loaf (1059g)',
    'Amount per loaf',
  ),
  (
    'irish-soda-bread',
    1,
    'per_batch',
    'loaf',
    '1 loaf',
    1039.2,
    'Per loaf',
    'The recipe makes 1 loaf.',
    '1 loaf (1039g)',
    'Amount per loaf',
  ),
  (
    'quick-cheese-bread',
    1,
    'per_batch',
    'loaf',
    'one 8-inch loaf',
    1213.7,
    'Per loaf',
    'The recipe makes one 8-inch loaf.',
    '1 loaf (1214g)',
    'Amount per loaf',
  ),
  (
    'rustic-country-bread',
    1,
    'per_batch',
    'loaf',
    '1 large round loaf',
    952.2,
    'Per loaf',
    'The recipe makes 1 large round loaf.',
    '1 loaf (952g)',
    'Amount per loaf',
  ),
  (
    'southern-cornbread',
    1,
    'per_batch',
    'loaf',
    'one 8-inch loaf',
    409.6,
    'Per loaf',
    'The recipe makes one 8-inch loaf.',
    '1 loaf (410g)',
    'Amount per loaf',
  ),
  (
    'ultimate-banana-bread',
    1,
    'per_batch',
    'loaf',
    'one 9-inch loaf',
    1385.2,
    'Per loaf',
    'The recipe makes one 9-inch loaf.',
    '1 loaf (1385g)',
    'Amount per loaf',
  ),
  (
    'zucchini-bread',
    1,
    'per_batch',
    'loaf',
    '1 loaf',
    1516.3,
    'Per loaf',
    'The recipe makes 1 loaf.',
    '1 loaf (1516g)',
    'Amount per loaf',
  ),
  (
    'best-whole-wheat-sandwich-bread',
    2,
    'per_serving',
    'loaf',
    'two 8-inch loaves',
    1574.3,
    'Per loaf · makes two 8-inch loaves',
    null,
    '1 loaf (787g)',
    'Amount per loaf',
  ),
  (
    'chicago-style-deep-dish-pizza',
    2,
    'per_serving',
    'pizza',
    'two 9-inch pizzas',
    2081.0,
    'Per pizza · makes two 9-inch pizzas',
    null,
    '1 pizza (1041g)',
    'Amount per pizza',
  ),
  (
    'ciabatta',
    2,
    'per_serving',
    'loaf',
    '2 loaves',
    497.2,
    'Per loaf · makes 2 loaves',
    null,
    '1 loaf (249g)',
    'Amount per loaf',
  ),
  (
    'cinnamon-swirl-bread',
    2,
    'per_serving',
    'loaf',
    '2 loaves',
    1321.2,
    'Per loaf · makes 2 loaves',
    null,
    '1 loaf (661g)',
    'Amount per loaf',
  ),
  (
    'multigrain-bread',
    2,
    'per_serving',
    'loaf',
    'two 8-inch loaves',
    1151.2,
    'Per loaf · makes two 8-inch loaves',
    null,
    '1 loaf (576g)',
    'Amount per loaf',
  ),
  (
    'no-knead-brioche',
    2,
    'per_serving',
    'loaf',
    '2 loaves',
    1162.4,
    'Per loaf · makes 2 loaves',
    null,
    '1 loaf (581g)',
    'Amount per loaf',
  ),
  (
    'one-hour-pizza',
    2,
    'per_serving',
    'pizza',
    'two 11½-inch pizzas',
    1048.9,
    'Per pizza · makes two 11½-inch pizzas',
    null,
    '1 pizza (524g)',
    'Amount per pizza',
  ),
  (
    'pane-francese',
    2,
    'per_serving',
    'loaf',
    '2 loaves',
    551.8,
    'Per loaf · makes 2 loaves',
    null,
    '1 loaf (276g)',
    'Amount per loaf',
  ),
  (
    'pepperoni-pan-pizza',
    2,
    'per_serving',
    'pizza',
    'two 9-inch pizzas',
    1540.2,
    'Per pizza · makes two 9-inch pizzas',
    null,
    '1 pizza (770g)',
    'Amount per pizza',
  ),
  (
    'pumpkin-bread',
    2,
    'per_serving',
    'loaf',
    '2 loaves',
    1832.2,
    'Per loaf · makes 2 loaves',
    null,
    '1 loaf (916g)',
    'Amount per loaf',
  ),
  (
    'rosemary-focaccia',
    2,
    'per_serving',
    'loaf',
    'two 9-inch round loaves',
    486.2,
    'Per loaf · makes two 9-inch round loaves',
    null,
    '1 loaf (243g)',
    'Amount per loaf',
  ),
  (
    'the-best-gluten-free-pizza',
    2,
    'per_serving',
    'pizza',
    'two 12-inch pizzas',
    1291.1,
    'Per pizza · makes two 12-inch pizzas',
    null,
    '1 pizza (646g)',
    'Amount per pizza',
  ),
  (
    'thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil',
    2,
    'per_serving',
    'pizza',
    'two 13-inch pizzas',
    963.0,
    'Per pizza · makes two 13-inch pizzas',
    null,
    '1 pizza (482g)',
    'Amount per pizza',
  ),
  (
    'authentic-baguettes-at-home',
    4,
    'per_serving',
    'baguette',
    'four 15-inch-long baguettes',
    478.6,
    'Per baguette · makes four 15-inch-long baguettes',
    null,
    '1 baguette (120g)',
    'Amount per baguette',
  ),
  (
    'all-butter-double-crust-pie-dough',
    1,
    'per_batch',
    'batch',
    'enough for one 9-inch pie',
    642.7,
    'Per batch',
    'The recipe makes enough for one 9-inch pie.',
    '1 batch (643g)',
    'Amount per batch',
  ),
  (
    'all-purpose-cornbread',
    1,
    'per_batch',
    'batch',
    'one 8-inch square',
    981.9,
    'Per batch',
    'The recipe makes one 8-inch square.',
    '1 batch (982g)',
    'Amount per batch',
  ),
  (
    'basic-double-crust-pie-dough',
    1,
    'per_batch',
    'batch',
    'enough for one 9-inch pie',
    657.9,
    'Per batch',
    'The recipe makes enough for one 9-inch pie.',
    '1 batch (658g)',
    'Amount per batch',
  ),
  (
    'classic-tart-dough',
    1,
    'per_batch',
    'batch',
    'enough for one 9-inch tart',
    401.8,
    'Per batch',
    'The recipe makes enough for one 9-inch tart.',
    '1 batch (402g)',
    'Amount per batch',
  ),
  (
    'foolproof-all-butter-dough-for-double-crust-pie',
    1,
    'per_batch',
    'batch',
    'one 9-inch double crust',
    668.8,
    'Per batch',
    'The recipe makes one 9-inch double crust.',
    '1 batch (669g)',
    'Amount per batch',
  ),
  (
    'foolproof-all-butter-dough-for-single-crust-pie',
    1,
    'per_batch',
    'batch',
    'one 9-inch single crust',
    334.4,
    'Per batch',
    'The recipe makes one 9-inch single crust.',
    '1 batch (334g)',
    'Amount per batch',
  ),
  (
    'foolproof-double-crust-pie-dough',
    1,
    'per_batch',
    'batch',
    'enough for one 9-inch pie',
    713.9,
    'Per batch',
    'The recipe makes enough for one 9-inch pie.',
    '1 batch (714g)',
    'Amount per batch',
  ),
  (
    'foolproof-vinaigrette',
    1,
    'per_batch',
    'batch',
    'about ¼ cup',
    65.8,
    'Per batch',
    'The recipe makes about ¼ cup.',
    '1 batch (66g)',
    'Amount per batch',
  ),
  (
    'frozen-yogurt',
    1,
    'per_batch',
    'batch',
    'about 1 quart',
    1186.0,
    'Per batch',
    'The recipe makes about 1 quart.',
    '1 batch (1186g)',
    'Amount per batch',
  ),
  (
    'graham-cracker-crust',
    1,
    'per_batch',
    'batch',
    'enough for one 9-inch pie',
    220.1,
    'Per batch',
    'The recipe makes enough for one 9-inch pie.',
    '1 batch (220g)',
    'Amount per batch',
  ),
  (
    'homemade-vanilla-ice-cream',
    1,
    'per_batch',
    'batch',
    'about 1 quart',
    1060.2,
    'Per batch',
    'The recipe makes about 1 quart.',
    '1 batch (1060g)',
    'Amount per batch',
  ),
  (
    'latin-flan',
    1,
    'per_batch',
    'batch',
    null,
    0.0,
    'Per batch',
    null,
    '1 batch (0g)',
    'Amount per batch',
  ),
  // RE-PIN (M112 batch, v130): its divided salt's ¼ teaspoon is counted
  // since v130, so the batch is 1669.6 g (was 1668.1, '1 batch (1668g)').
  (
    'pistachio-gelato',
    1,
    'per_batch',
    'batch',
    'about 1 quart',
    1669.6,
    'Per batch',
    'The recipe makes about 1 quart.',
    '1 batch (1670g)',
    'Amount per batch',
  ),
  (
    'raspberry-sorbet',
    1,
    'per_batch',
    'batch',
    '1 quart',
    777.4,
    'Per batch',
    'The recipe makes 1 quart.',
    '1 batch (777g)',
    'Amount per batch',
  ),
  (
    'sous-vide-soft-poached-eggs',
    1,
    'per_batch',
    'batch',
    '1 to 16 eggs',
    425.0,
    'Per batch',
    'The recipe makes 1 to 16 eggs.',
    '1 batch (425g)',
    'Amount per batch',
  ),
  (
    'classic-guacamole',
    2,
    'per_serving',
    'cup',
    '2 cups',
    566.7,
    'Per cup · makes 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'classic-tuna-salad',
    2,
    'per_serving',
    'cup',
    'about 2 cups',
    559.1,
    'Per cup · makes about 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'dark-chocolate-fudge-sauce',
    2,
    'per_serving',
    'cup',
    '2 cups',
    573.8,
    'Per cup · makes 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'fresh-bulk-sausage',
    2,
    'per_serving',
    'pound',
    'about 2 pounds sausage',
    907.2,
    'Per pound · makes about 2 pounds sausage',
    null,
    '1 pound (454g)',
    'Amount per pound',
  ),
  (
    'grilled-baba-ghanoush',
    2,
    'per_serving',
    'cup',
    '2 cups',
    972.8,
    'Per cup · makes 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'grilled-tomatoes',
    2,
    'per_serving',
    'cup',
    'about 2 cups',
    815.3,
    'Per cup · makes about 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'homemade-ricotta-cheese',
    2,
    'per_serving',
    'pound',
    'about 2 pounds (4 cups)',
    0.0,
    'Per pound · makes about 2 pounds (4 cups)',
    null,
    '1 pound (0g)',
    'Amount per pound',
  ),
  (
    'sourdough-starter',
    2,
    'per_serving',
    'cup',
    'about 2 cups',
    0.0,
    'Per cup · makes about 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'spiced-pecans-with-rum-glaze',
    2,
    'per_serving',
    'cup',
    'about 2 cups',
    269.8,
    'Per cup · makes about 2 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'cranberry-chutney-with-apples-and-crystallized-ginger',
    3,
    'per_serving',
    'cup',
    'about 3 cups',
    1043.9,
    'Per cup · makes about 3 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'quick-tomato-sauce',
    3,
    'per_serving',
    'cup',
    'about 3 cups',
    887.7,
    'Per cup · makes about 3 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'bread-and-butter-pickles',
    4,
    'per_serving',
    'jar',
    'four 1-pint jars',
    2275.2,
    'Per jar · makes four 1-pint jars',
    null,
    '1 jar',
    'Amount per jar',
  ),
  (
    'classic-strawberry-jam',
    4,
    'per_serving',
    'jar',
    'four 1-cup jars',
    2094.7,
    'Per jar · makes four 1-cup jars',
    null,
    '1 jar',
    'Amount per jar',
  ),
  (
    'marinara-sauce',
    4,
    'per_serving',
    'cup',
    '4 cups',
    1835.9,
    'Per cup · makes 4 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'simple-israeli-couscous',
    4,
    'per_serving',
    'cup',
    'about 4 cups',
    362.4,
    'Per cup · makes about 4 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'beef-short-rib-ragu',
    5,
    'per_serving',
    'cup',
    '5 cups',
    1967.5,
    'Per cup · makes 5 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'meatless-meat-sauce-with-chickpeas-and-mushrooms',
    6,
    'per_serving',
    'cup',
    '6 cups',
    2065.7,
    'Per cup · makes 6 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'ragu-alla-bolognese',
    6,
    'per_serving',
    'cup',
    'about 6 cups',
    3275.4,
    'Per cup · makes about 6 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'simple-italian-style-meat-sauce',
    6,
    'per_serving',
    'cup',
    'about 6 cups',
    2020.5,
    'Per cup · makes about 6 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'strawberries-and-grapes-with-balsamic-and-red-wine-reduction',
    6,
    'per_serving',
    'cup',
    'about 6 cups',
    1089.9,
    'Per cup · makes about 6 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'almond-granola-with-dried-fruit',
    9,
    'per_serving',
    'cup',
    'about 9 cups',
    1330.8,
    'Per cup · makes about 9 cups',
    null,
    '1 cup',
    'Amount per cup',
  ),
  (
    'chocolate-hazelnut-spread',
    1,
    'per_batch',
    'batch',
    '1½ cups',
    443.9,
    'Per batch',
    'The recipe makes 1½ cups.',
    '1 batch (444g)',
    'Amount per batch',
  ),
  (
    'chocolate-toffee-bark',
    1,
    'per_batch',
    'batch',
    'about 1½ pounds',
    795.4,
    'Per batch',
    'The recipe makes about 1½ pounds.',
    '1 batch (795g)',
    'Amount per batch',
  ),
  (
    'classic-cranberry-sauce',
    1,
    'per_batch',
    'batch',
    '2¼ cups',
    540.1,
    'Per batch',
    'The recipe makes 2¼ cups.',
    '1 batch (540g)',
    'Amount per batch',
  ),
  (
    'cold-brew-coffee-concentrate',
    1,
    'per_batch',
    'batch',
    'about 1½ cups',
    0.0,
    'Per batch',
    'The recipe makes about 1½ cups.',
    '1 batch (0g)',
    'Amount per batch',
  ),
  (
    'creamy-herbed-spinach-dip',
    1,
    'per_batch',
    'batch',
    'about 1½ cups',
    621.3,
    'Per batch',
    'The recipe makes about 1½ cups.',
    '1 batch (621g)',
    'Amount per batch',
  ),
  (
    'vegetable-broth-base',
    1,
    'per_batch',
    'batch',
    'about 1¾ cups base',
    431.4,
    'Per batch',
    'The recipe makes about 1¾ cups base.',
    '1 batch (431g)',
    'Amount per batch',
  ),
  (
    'chunky-guacamole',
    1,
    'per_batch',
    'batch',
    '2½ to 3 cups',
    522.3,
    'Per batch',
    'The recipe makes 2½ to 3 cups.',
    '1 batch (522g)',
    'Amount per batch',
  ),
  (
    'simple-farro',
    1,
    'per_batch',
    'batch',
    '2½ cups',
    18.0,
    'Per batch',
    'The recipe makes 2½ cups.',
    '1 batch (18g)',
    'Amount per batch',
  ),
  (
    'simple-applesauce',
    1,
    'per_batch',
    'batch',
    'about 3½ cups',
    1680.3,
    'Per batch',
    'The recipe makes about 3½ cups.',
    '1 batch (1680g)',
    'Amount per batch',
  ),
];

/// classic-banana-bread's stored per-serving nutrients (basis 1).
const String _bananaBread =
    r'''{"energy":{"label":"Calories","amount":3852.43,"unit":"kcal","dv_percent":192.6},"fat":{"label":"Total Fat","amount":200.84,"unit":"g","dv_percent":257.5},"saturated":{"label":"Saturated Fat","amount":58.43,"unit":"g","dv_percent":292.1},"trans":{"label":"Trans Fat","amount":2.83,"unit":"g"},"monounsaturated":{"label":"Monounsaturated Fat","amount":39.75,"unit":"g"},"polyunsaturated":{"label":"Polyunsaturated Fat","amount":84.62,"unit":"g"},"cholesterol":{"label":"Cholesterol","amount":602.56,"unit":"mg","dv_percent":200.9},"sodium":{"label":"Sodium","amount":2282.95,"unit":"mg","dv_percent":99.3},"carbs":{"label":"Total Carbohydrate","amount":459.86,"unit":"g","dv_percent":167.2},"fiber":{"label":"Dietary Fiber","amount":22.15,"unit":"g","dv_percent":79.1},"sugars":{"label":"Total Sugars","amount":212.76,"unit":"g"},"protein":{"label":"Protein","amount":78.9,"unit":"g","dv_percent":157.8},"vitamin_d":{"label":"Vitamin D","amount":2.93,"unit":"µg","dv_percent":14.7},"calcium":{"label":"Calcium","amount":369.13,"unit":"mg","dv_percent":28.4},"iron":{"label":"Iron","amount":20.75,"unit":"mg","dv_percent":115.3},"potassium":{"label":"Potassium","amount":2487.42,"unit":"mg","dv_percent":52.9},"vitamin_a":{"label":"Vitamin A","amount":765.51,"unit":"µg","dv_percent":85.1},"vitamin_c":{"label":"Vitamin C","amount":43.54,"unit":"mg","dv_percent":48.4},"vitamin_e":{"label":"Vitamin E","amount":1.97,"unit":"mg","dv_percent":13.2},"vitamin_k":{"label":"Vitamin K","amount":9.2,"unit":"µg","dv_percent":7.7},"thiamin_b1":{"label":"Thiamin (B1)","amount":3.66,"unit":"mg","dv_percent":305.4},"riboflavin_b2":{"label":"Riboflavin (B2)","amount":1.92,"unit":"mg","dv_percent":148.0},"niacin_b3":{"label":"Niacin (B3)","amount":24.5,"unit":"mg","dv_percent":153.1},"vitamin_b6":{"label":"Vitamin B6","amount":2.13,"unit":"mg","dv_percent":125.4},"folate_equivalent":{"label":"Folate (DFE)","amount":2.55,"unit":"µg","dv_percent":0.6},"folate_food":{"label":"Folate (food)","amount":2.55,"unit":"µg"},"vitamin_b12":{"label":"Vitamin B12","amount":1.16,"unit":"µg","dv_percent":48.5},"magnesium":{"label":"Magnesium","amount":446.2,"unit":"mg","dv_percent":106.2},"phosphorus":{"label":"Phosphorus","amount":1264.07,"unit":"mg","dv_percent":101.1}}''';

/// pumpkin-bread's stored per-serving nutrients (basis 2).
const String _pumpkinBread =
    r'''{"energy":{"label":"Calories","amount":2855.12,"unit":"kcal","dv_percent":142.8},"fat":{"label":"Total Fat","amount":140.18,"unit":"g","dv_percent":179.7},"saturated":{"label":"Saturated Fat","amount":30.59,"unit":"g","dv_percent":153.0},"trans":{"label":"Trans Fat","amount":0.94,"unit":"g"},"monounsaturated":{"label":"Monounsaturated Fat","amount":40.51,"unit":"g"},"polyunsaturated":{"label":"Polyunsaturated Fat","amount":56.52,"unit":"g"},"cholesterol":{"label":"Cholesterol","amount":485.04,"unit":"mg","dv_percent":161.7},"sodium":{"label":"Sodium","amount":2280.83,"unit":"mg","dv_percent":99.2},"carbs":{"label":"Total Carbohydrate","amount":373.97,"unit":"g","dv_percent":136.0},"fiber":{"label":"Dietary Fiber","amount":15.35,"unit":"g","dv_percent":54.8},"sugars":{"label":"Total Sugars","amount":239.4,"unit":"g"},"protein":{"label":"Protein","amount":45.07,"unit":"g","dv_percent":90.1},"vitamin_d":{"label":"Vitamin D","amount":2.61,"unit":"µg","dv_percent":13.1},"calcium":{"label":"Calcium","amount":676.92,"unit":"mg","dv_percent":52.1},"iron":{"label":"Iron","amount":16.12,"unit":"mg","dv_percent":89.6},"potassium":{"label":"Potassium","amount":1362.28,"unit":"mg","dv_percent":29.0},"vitamin_a":{"label":"Vitamin A","amount":2068.82,"unit":"µg","dv_percent":229.9},"vitamin_c":{"label":"Vitamin C","amount":9.37,"unit":"mg","dv_percent":10.4},"vitamin_e":{"label":"Vitamin E","amount":13.65,"unit":"mg","dv_percent":91.0},"vitamin_k":{"label":"Vitamin K","amount":94.05,"unit":"µg","dv_percent":78.4},"thiamin_b1":{"label":"Thiamin (B1)","amount":1.68,"unit":"mg","dv_percent":140.0},"riboflavin_b2":{"label":"Riboflavin (B2)","amount":1.38,"unit":"mg","dv_percent":105.8},"niacin_b3":{"label":"Niacin (B3)","amount":11.71,"unit":"mg","dv_percent":73.2},"vitamin_b6":{"label":"Vitamin B6","amount":0.81,"unit":"mg","dv_percent":47.8},"folate_equivalent":{"label":"Folate (DFE)","amount":34.11,"unit":"µg","dv_percent":8.5},"folate_food":{"label":"Folate (food)","amount":34.11,"unit":"µg"},"vitamin_b12":{"label":"Vitamin B12","amount":1.22,"unit":"µg","dv_percent":51.0},"magnesium":{"label":"Magnesium","amount":216.85,"unit":"mg","dv_percent":51.6},"phosphorus":{"label":"Phosphorus","amount":1089.63,"unit":"mg","dv_percent":87.2}}''';

RecipeNutrition _body(
  int basis,
  String kind,
  String? unit,
  String? words,
  double grams, {
  String perServing = '{}',
}) => RecipeNutrition.fromJson({
  'status': 'complete',
  'serving_basis': basis,
  'basis_kind': kind,
  'basis_unit': unit,
  'yield_words': words,
  'total_grams': grams,
  'per_serving': jsonDecode(perServing),
});

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }
}

Future<void> _pump(
  WidgetTester tester,
  RecipeNutrition nutrition, {
  bool startExpanded = true,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildMaterialTheme(buildForuiTheme()),
    home: FTheme(
      data: buildForuiTheme(),
      child: BlocProvider<NutritionCubit>.value(
        value: _Seeded(NutritionState(loading: false, nutrition: nutrition)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: NutritionPanel(isAdmin: false, startExpanded: startExpanded),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  group('A1 rule W, the strings function', () {
    test('the 70 contract recipes: the four strings exactly', () {
      expect(_contract, hasLength(70));
      for (final (slug, b, kind, u, w, g, header, grey, size, amount)
          in _contract) {
        final top = yieldLabelStrings(_body(b, kind, u, w, g));
        expect(
          (top.header, top.grey, top.size, top.amount),
          (header, grey, size, amount),
          reason: slug,
        );
      }
    });

    test('rich-chocolate-bundt-cake (SERVES 12): at its basis 12 the serving '
        "label; at a person's 1 (RULED Q7) 'Per batch', no grey line", () {
      var top = yieldLabelStrings(_body(12, 'per_serving', null, null, 1554.8));
      expect(
        (top.header, top.grey, top.size, top.amount),
        ('Per serving · serves 12', null, '130g', 'Amount per serving'),
      );
      top = yieldLabelStrings(_body(1, 'per_batch', 'batch', null, 1554.8));
      expect(
        (top.header, top.grey, top.size, top.amount),
        ('Per batch', null, '1 batch (1555g)', 'Amount per batch'),
      );
    });

    test("omelet-with-cheddar-and-chives (MAKES 1 OMELET): a single portion "
        "reads 'Per serving · serves 1'", () {
      final top = yieldLabelStrings(
        _body(1, 'per_serving', null, '1 omelet', 187.3),
      );
      expect(
        (top.header, top.grey, top.size, top.amount),
        ('Per serving · serves 1', null, '187g', 'Amount per serving'),
      );
    });

    test('a 0 g total draws its row (RULING Q1, option (i)): a unit label in '
        "the unit format, a serving label '0g'", () {
      // latin-flan and homemade-ricotta-cheese, contract rows 37 and 47.
      // The strings still compute the row (since 2026-12-04, the approved
      // mockup docs/mockups/u1-nothing-counted.html: the PAGE draws the
      // "Nothing to count" note instead for a label that counted nothing —
      // latin-flan and tacos-dorados; the partial ricotta keeps its row).
      final flan = _contract.singleWhere((r) => r.$1 == 'latin-flan');
      final ricotta = _contract.singleWhere(
        (r) => r.$1 == 'homemade-ricotta-cheese',
      );
      expect(
        yieldLabelStrings(_body(flan.$2, flan.$3, flan.$4, flan.$5, 0)).size,
        '1 batch (0g)',
      );
      expect(
        yieldLabelStrings(
          _body(ricotta.$2, ricotta.$3, ricotta.$4, ricotta.$5, 0),
        ).size,
        '1 pound (0g)',
      );
      // tacos-dorados-crispy-tacos (SERVES 4, 0.0 g): today's '0g'.
      final tacos = yieldLabelStrings(_body(4, 'per_serving', null, null, 0));
      expect((tacos.header, tacos.size), ('Per serving · serves 4', '0g'));
    });
  });

  test('a body with no serving_basis (SYNTHESIZED, stated: no stored row '
      'has a null basis — 0 of 1,342 on the replay) draws no header and no '
      'size', () {
    final top = yieldLabelStrings(
      RecipeNutrition.fromJson({'status': 'complete', 'total_grams': 540.0}),
    );
    expect(
      (top.header, top.grey, top.size, top.amount),
      (null, null, null, 'Amount per serving'),
    );
  });

  // The owner gate's pin (2026-11-22, hand-edit verifier round 6): an OLDER
  // server's per-batch body — no basis_unit, no yield_words (SYNTHESIZED,
  // stated: the v128 server sends both on every computed body) — reads the
  // plain serving label, never a unit the app guessed from the kind.
  test("an older server's per-batch body (SYNTHESIZED: no basis_unit, no "
      'yield_words) reads the plain serving label', () {
    final top = yieldLabelStrings(
      RecipeNutrition.fromJson({
        'status': 'complete',
        'serving_basis': 1,
        'basis_kind': 'per_batch',
        'total_grams': 1205.6,
      }),
    );
    expect(
      (top.header, top.grey, top.size, top.amount),
      ('Per serving · serves 1', null, '1206g', 'Amount per serving'),
    );
  });

  group('A2 rule W on the widget', () {
    testWidgets('classic-banana-bread: Per loaf, its yield, its size; no tag '
        '— the same top block collapsed', (tester) async {
      for (final expanded in [true, false]) {
        await _pump(
          tester,
          _body(
            1,
            'per_batch',
            'loaf',
            'one 9-inch loaf',
            1205.6,
            perServing: _bananaBread,
          ),
          startExpanded: expanded,
        );
        expect(find.text('Per loaf'), findsOneWidget);
        expect(find.text('The recipe makes one 9-inch loaf.'), findsOneWidget);
        expect(find.text('Serving size'), findsOneWidget);
        expect(find.text('1 loaf (1206g)'), findsOneWidget);
        expect(find.text('Amount per loaf'), findsOneWidget);
        expect(find.text('per batch'), findsNothing);
        expect(find.textContaining('per serving'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets("pumpkin-bread: 'Per loaf · makes 2 loaves', no grey line", (
      tester,
    ) async {
      await _pump(
        tester,
        _body(
          2,
          'per_serving',
          'loaf',
          '2 loaves',
          1832.2,
          perServing: _pumpkinBread,
        ),
      );
      expect(find.text('Per loaf · makes 2 loaves'), findsOneWidget);
      expect(find.textContaining('The recipe makes'), findsNothing);
      expect(find.text('1 loaf (916g)'), findsOneWidget);
      expect(find.text('Amount per loaf'), findsOneWidget);
    });

    // RE-PIN (since 2026-12-04, the approved mockup
    // docs/mockups/u1-nothing-counted.html: a label that counted nothing
    // draws the "Nothing to count" note in place of the label frame — Run
    // 095 U1, reversing RULING Q1's row on the page). Was: 'Per batch',
    // 'Serving size', '1 batch (0g)' and 'Amount per batch' each drawn once.
    // yieldLabelStrings still computes '1 batch (0g)' (the A1 pins above).
    testWidgets('latin-flan (0 g, RULING Q1 (i)): the widget draws the row — '
        'since 2026-12-04 the "Nothing to count" note instead', (tester) async {
      await _pump(tester, _body(1, 'per_batch', 'batch', null, 0));
      expect(find.text('Nothing to count'), findsOneWidget);
      expect(find.text('Per batch'), findsNothing);
      expect(find.text('Serving size'), findsNothing);
      expect(find.text('1 batch (0g)'), findsNothing);
      expect(find.text('Amount per batch'), findsNothing);
    });
  });

  // Run 095 U3 (2026-12-04, the owner's "Unit only"): a volume container —
  // a cup or a jar — prints the unit alone; the grams are the summed raw
  // ingredient weights before any cook-down (marinara-sauce "1 cup (459g)"
  // = 1.94 g/mL, classic-strawberry-jam "1 jar (524g)" for a 1-cup jar).
  group('U3 a cup or jar label prints no grams', () {
    test('the property over the 70 contract bodies: every cup and jar size '
        "is exactly '1 <unit>'; every other unit keeps '1 <unit> (Ng)'", () {
      final counts = <String, int>{};
      for (final (slug, b, kind, u, w, g, _, _, _, _) in _contract) {
        counts[u!] = (counts[u] ?? 0) + 1;
        final size = yieldLabelStrings(_body(b, kind, u, w, g)).size;
        if (u == 'cup' || u == 'jar') {
          expect(size, '1 $u', reason: slug);
        } else {
          expect(size, '1 $u (${(g / b).round()}g)', reason: slug);
        }
      }
      expect(counts, {
        'batch': 24,
        'loaf': 19,
        'cup': 17,
        'pizza': 5,
        'pound': 2,
        'jar': 2,
        'baguette': 1,
      });
    });

    test(
      'the rows the finding names, and their neighbours that keep grams',
      () {
        String? size(String slug) {
          final r = _contract.singleWhere((r) => r.$1 == slug);
          return yieldLabelStrings(_body(r.$2, r.$3, r.$4, r.$5, r.$6)).size;
        }

        expect(size('marinara-sauce'), '1 cup');
        expect(size('classic-strawberry-jam'), '1 jar');
        expect(size('bread-and-butter-pickles'), '1 jar');
        expect(size('simple-israeli-couscous'), '1 cup');
        // A 0 g cup (ruling Q1 keeps the row): the unit alone.
        expect(size('sourdough-starter'), '1 cup');
        // Neighbours: a loaf, a batch and a 0 g pound keep their grams.
        expect(size('almost-no-knead-bread'), '1 loaf (540g)');
        expect(size('latin-flan'), '1 batch (0g)');
        expect(size('homemade-ricotta-cheese'), '1 pound (0g)');
      },
    );

    testWidgets("marinara-sauce (MAKES 4 CUPS): the widget draws '1 cup', "
        'no grams', (tester) async {
      final r = _contract.singleWhere((r) => r.$1 == 'marinara-sauce');
      await _pump(tester, _body(r.$2, r.$3, r.$4, r.$5, r.$6));
      expect(find.text('Per cup · makes 4 cups'), findsOneWidget);
      expect(find.text('Serving size'), findsOneWidget);
      expect(find.text('1 cup'), findsOneWidget);
      expect(find.textContaining('459g'), findsNothing);
      expect(find.text('Amount per cup'), findsOneWidget);
    });
  });
}
