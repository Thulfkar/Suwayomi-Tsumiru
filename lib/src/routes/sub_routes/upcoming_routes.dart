part of '../router_config.dart';

class UpcomingBranch extends StatefulShellBranchData {
  const UpcomingBranch();
}

/// The Upcoming tab: release calendar for the library.
class UpcomingRoute extends GoRouteData with $UpcomingRoute {
  const UpcomingRoute();
  @override
  Widget build(context, state) => const UpcomingScreen();
}
