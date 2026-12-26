/// 192pxの透過画像を装飾用の48マスに換算した位置。
/// centerX はブーツの中心、faceX はバイザーを重ねる顔の中心。
class BattleAnchors {
  final int headTopY;
  final int chestY;
  final int shoulderY;
  final int centerX;
  final int faceX;

  const BattleAnchors({
    required this.headTopY,
    required this.chestY,
    required this.shoulderY,
    required this.centerX,
    this.faceX = 24,
  });
}

/// 未登録キー向けの既定アンカー（RFC §3-5-1）。
const BattleAnchors defaultBattleAnchors = BattleAnchors(
  headTopY: 6,
  chestY: 22,
  shoulderY: 16,
  centerX: 24,
);

/// `PortraitId.key` → 実測アンカー。24 体すべてを載せる。
const Map<String, BattleAnchors> battleSpriteAnchors = {
  'fire_0': BattleAnchors(
      headTopY: 0, chestY: 19, shoulderY: 15, centerX: 26, faceX: 29),
  'fire_1': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 25, faceX: 27),
  'fire_2': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 26, faceX: 28),
  'fire_3': BattleAnchors(
      headTopY: 0, chestY: 19, shoulderY: 15, centerX: 24, faceX: 26),
  'water_0': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 25, faceX: 26),
  'water_1': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 24, faceX: 25),
  'water_2': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 23, faceX: 26),
  'water_3': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 23, faceX: 25),
  'earth_0': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 24, faceX: 26),
  'earth_1': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 27),
  'earth_2': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 27),
  'earth_3': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 24, faceX: 26),
  'wind_0': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 24, faceX: 27),
  'wind_1': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 27),
  'wind_2': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 26, faceX: 28),
  'wind_3': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 22, faceX: 24),
  'light_0': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 26),
  'light_1': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 23, faceX: 25),
  'light_2': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 26, faceX: 28),
  'light_3': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 26),
  'dark_0': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 24, faceX: 26),
  'dark_1': BattleAnchors(
      headTopY: 0, chestY: 17, shoulderY: 13, centerX: 25, faceX: 27),
  'dark_2': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 26, faceX: 28),
  'dark_3': BattleAnchors(
      headTopY: 0, chestY: 18, shoulderY: 14, centerX: 24, faceX: 26),
};

/// [key] のアンカー。未登録なら [defaultBattleAnchors]。
BattleAnchors anchorsFor(String key) =>
    battleSpriteAnchors[key] ?? defaultBattleAnchors;
