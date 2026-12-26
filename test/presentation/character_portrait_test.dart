import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spec_battle_game/domain/enums/element_type.dart';
import 'package:spec_battle_game/domain/models/character.dart';
import 'package:spec_battle_game/domain/models/stats.dart';
import 'package:spec_battle_game/presentation/widgets/character_portrait.dart';
import 'package:spec_battle_game/presentation/widgets/pixel_character.dart';

const _gridElements = {
  'fire_0': ElementType.fire,
  'fire_1': ElementType.fire,
  'fire_2': ElementType.fire,
  'fire_3': ElementType.fire,
  'water_0': ElementType.water,
  'water_1': ElementType.water,
  'water_2': ElementType.water,
  'water_3': ElementType.water,
  'earth_0': ElementType.earth,
  'earth_1': ElementType.earth,
  'earth_2': ElementType.earth,
  'earth_3': ElementType.earth,
  'wind_0': ElementType.wind,
  'wind_1': ElementType.wind,
  'wind_2': ElementType.wind,
  'wind_3': ElementType.wind,
  'light_0': ElementType.light,
  'light_1': ElementType.light,
  'light_2': ElementType.light,
  'light_3': ElementType.light,
  'dark_0': ElementType.dark,
  'dark_1': ElementType.dark,
  'dark_2': ElementType.dark,
  'dark_3': ElementType.dark,
};

bool _hasTriad(String key) {
  return File('assets/images/characters/${key}_full.png').existsSync() &&
      File('assets/images/characters/${key}_bust.png').existsSync() &&
      File('assets/images/characters/${key}_battle.png').existsSync();
}

Set<String> _keysWithFullTriad() {
  return {
    for (final key in _gridElements.keys)
      if (_hasTriad(key)) key,
  };
}

MapEntry<String, ElementType>? _firstKeyWithoutBustPng() {
  for (final entry in _gridElements.entries) {
    if (!File('assets/images/characters/${entry.key}_bust.png').existsSync()) {
      return entry;
    }
  }
  return null;
}

Character _character({
  String name = 'フレア・ナイト',
  ElementType element = ElementType.fire,
  int seed = 0,
}) {
  const stats = Stats(hp: 100, maxHp: 100, atk: 10, def: 10, spd: 10);
  return Character(
    name: name,
    element: element,
    baseStats: stats,
    currentStats: stats,
    skills: const [],
    seed: seed,
  );
}

Future<void> _pumpPortrait(
  WidgetTester tester,
  CharacterPortrait portrait,
) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: portrait),
    ),
  );
}

Finder _battleOverlayPaint() {
  return find.descendant(
    of: find.byType(CharacterPortrait),
    matching: find.byType(CustomPaint),
  );
}

Finder _accessoryOverlayImage() {
  return find.descendant(
    of: find.descendant(
      of: find.byType(CharacterPortrait),
      matching: find.byType(ColorFiltered),
    ),
    matching: find.byType(Image),
  );
}

void main() {
  test('バトル画像は192×192のPNGで各15KB以内', () {
    for (final key in _gridElements.keys) {
      final bytes =
          File('assets/images/characters/${key}_battle.png').readAsBytesSync();
      expect(bytes.length, lessThanOrEqualTo(15000), reason: key);
      final header = ByteData.sublistView(bytes);
      expect(header.getUint32(0), 0x89504e47, reason: key);
      expect(header.getUint32(16), 192, reason: key);
      expect(header.getUint32(20), 192, reason: key);
    }
  });

  test('battleAccessoryAssetPath は 1–7 を PNG に、0 を null にする', () {
    expect(battleAccessoryAssetPath(0), isNull);
    expect(
      battleAccessoryAssetPath(1),
      'assets/images/accessories/accessory_01_ribbon.png',
    );
    expect(
      battleAccessoryAssetPath(3),
      'assets/images/accessories/accessory_03_earpiece.png',
    );
    expect(
      battleAccessoryAssetPath(7),
      'assets/images/accessories/accessory_07_hairpins.png',
    );
    expect(battleAccessoryAssetPath(8), isNull);
  });

  test('shippedPortraitKeys は三揃い PNG があるキーと一致する', () {
    expect(CharacterPortrait.shippedPortraitKeys, _keysWithFullTriad());
  });

  testWidgets('マニフェスト外の key では PixelCharacter を描く', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.bust,
        height: 80,
        shippedKeysOverride: const {},
      ),
    );

    expect(find.byType(PixelCharacter), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('マニフェストに無い合成キー fire_9 では PixelCharacter を描く', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.bust,
        height: 80,
        shippedKeysOverride: const {'fire_9'},
      ),
    );

    expect(find.byType(PixelCharacter), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('出荷済み fire_2 は fire_2 のアセットを使い、fire_0 にフォールバックしない',
      (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(name: 'ブレイズ・ナイト', seed: 2),
        variant: PortraitVariant.bust,
        height: 80,
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect(
      (image.image as AssetImage).assetName,
      'assets/images/characters/fire_2_bust.png',
    );
  });

  testWidgets('マニフェスト内の key では Image を使い、欠落時は errorBuilder で PixelCharacter にフォールバックする',
      (tester) async {
    final missing = _firstKeyWithoutBustPng();
    final key = missing?.key ?? 'fire_0';
    final element = missing?.value ?? ElementType.fire;
    final seed = int.parse(key.split('_').last);

    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(
          name: key,
          element: element,
          seed: seed,
        ),
        variant: PortraitVariant.bust,
        height: 80,
        shippedKeysOverride: {
          ...CharacterPortrait.shippedPortraitKeys,
          key,
        },
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.errorBuilder, isNotNull);
    expect(
      (image.image as AssetImage).assetName,
      'assets/images/characters/${key}_bust.png',
    );

    if (missing == null) {
      return;
    }

    await tester.pump();

    expect(find.byType(PixelCharacter), findsOneWidget);
  });

  testWidgets('bust + square は正方形 SizedBox と BoxFit.cover で描く', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.bust,
        height: 28,
        square: true,
      ),
    );

    final sizedBox = tester.widget<SizedBox>(
      find.descendant(
        of: find.byType(CharacterPortrait),
        matching: find.byType(SizedBox),
      ),
    );
    expect(sizedBox.width, 28);
    expect(sizedBox.height, 28);

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.cover);
    expect(image.alignment, Alignment.topCenter);
    expect(image.errorBuilder, isNotNull);
  });

  testWidgets('square は full / battle では無視される', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.full,
        height: 80,
        square: true,
      ),
    );

    expect(
      find.descendant(
        of: find.byType(CharacterPortrait),
        matching: find.byType(SizedBox),
      ),
      findsNothing,
    );
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);

    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.battle,
        height: 80,
        square: true,
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.fill);
    expect(image.filterQuality, FilterQuality.medium);
  });

  testWidgets('battle は縮小補間し、装飾と同じ48マスに収める', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0),
        variant: PortraitVariant.battle,
        height: 80,
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.filterQuality, FilterQuality.medium);
    expect(image.width, 48);
    expect(image.height, 48);
    expect(image.errorBuilder, isNotNull);
  });

  testWidgets('battle + accessoryIndex:3 は overlay Image を重ねる', (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0).copyWith(accessoryIndex: 3),
        variant: PortraitVariant.battle,
        height: 48,
      ),
    );

    expect(_accessoryOverlayImage(), findsOneWidget);
    final overlay = tester.widget<Image>(_accessoryOverlayImage());
    expect(
      (overlay.image as AssetImage).assetName,
      'assets/images/accessories/accessory_03_earpiece.png',
    );
    expect(overlay.filterQuality, FilterQuality.low);
    expect(overlay.width, 48);
    expect(overlay.height, 48);
    expect(_battleOverlayPaint(), findsNothing);
  });

  testWidgets('battle + accessoryIndex:0 auraIndex:0 は overlay も CustomPaint もない',
      (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0).copyWith(
          accessoryIndex: 0,
          auraIndex: 0,
        ),
        variant: PortraitVariant.battle,
        height: 48,
      ),
    );

    expect(_accessoryOverlayImage(), findsNothing);
    expect(_battleOverlayPaint(), findsNothing);
  });

  testWidgets('bust / full は accessoryIndex を渡しても overlay Image を重ねない',
      (tester) async {
    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0).copyWith(accessoryIndex: 3),
        variant: PortraitVariant.bust,
        height: 80,
      ),
    );
    expect(_accessoryOverlayImage(), findsNothing);
    expect(_battleOverlayPaint(), findsNothing);

    await _pumpPortrait(
      tester,
      CharacterPortrait(
        character: _character(seed: 0).copyWith(accessoryIndex: 3),
        variant: PortraitVariant.full,
        height: 80,
      ),
    );
    expect(_accessoryOverlayImage(), findsNothing);
    expect(_battleOverlayPaint(), findsNothing);
  });
}
