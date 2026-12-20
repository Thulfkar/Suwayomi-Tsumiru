// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// Panelfall's app icon, taken from panelfall.com.
class PanelfallIcon extends StatelessWidget {
  const PanelfallIcon({super.key, this.size = 24});

  static const assetPath = 'assets/icons/panelfall.png';

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    assetPath,
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    semanticLabel: 'Panelfall',
  );
}
