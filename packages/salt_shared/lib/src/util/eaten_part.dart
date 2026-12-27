/// The eaten part of an ingredient line: the choices a person has, and what
/// each counts (docs/API.md, the match PUT's "The eaten part of a line").
library;

/// The parts of a line a person can say are eaten, largest first (each exact
/// as a double; `shareText` prints them: ⅞ ¾ ½ ¼ ⅛). "All" is 1, not among
/// them.
const List<double> eatenParts = [7 / 8, 3 / 4, 1 / 2, 1 / 4, 1 / 8];

/// The grams that count when [part] of a line weighing [whole] grams is
/// eaten: the plain product, as the server stores it.
double eatenGrams(double whole, double part) => whole * part;

/// Whether [a] and [b] are one weight, the server's and the app's one
/// tolerance: under 0.001 g apart. An eighth of the lightest line is 0.005 g.
bool sameGrams(double a, double b) => (a - b).abs() < 0.001;
