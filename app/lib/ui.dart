/// The one place the app imports Material from.
///
/// Flutter 3.47 deprecated `package:flutter/material.dart` in favor of the
/// `material_ui` package. That package is a separate copy of the code, so its
/// types don't match the ones third-party packages (like `printing`) still
/// use. Until those move, keep Flutter's copy here; switching later is this
/// one line.
library;

// ignore: deprecated_member_use
export 'package:flutter/material.dart';
