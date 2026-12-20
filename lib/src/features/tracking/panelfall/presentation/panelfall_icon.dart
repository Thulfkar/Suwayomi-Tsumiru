// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';

/// A plain letter mark; Panelfall's own logo isn't bundled.
class PanelfallIcon extends StatelessWidget {
  const PanelfallIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: Text(
        'P',
        style: TextStyle(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.55,
          height: 1,
        ),
      ),
    );
  }
}
