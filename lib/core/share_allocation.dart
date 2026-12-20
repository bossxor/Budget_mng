/// Round cumulative shares to whole won, then take adjacent differences.
/// For nonnegative weights the boundaries never decrease and the last is exact.
List<int> allocateShares(List<int> weights, int amount) {
  final total = weights.fold(BigInt.zero, (sum, w) => sum + BigInt.from(w));
  if (total == BigInt.zero || amount == 0) return List.filled(weights.length, 0);
  final target = BigInt.from(amount);
  var accumulated = BigInt.zero;
  var assigned = BigInt.zero;
  final parts = <int>[];
  for (final weight in weights) {
    accumulated += BigInt.from(weight);
    final boundary = (accumulated * target + (total ~/ BigInt.two)) ~/ total;
    parts.add((boundary - assigned).toInt());
    assigned = boundary;
  }
  return parts;
}
