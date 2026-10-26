// Enabled only for a coordinated deployment of SQL 10 and marketplace-workflow.
class MarketplaceCapabilities {
  static const workflows = bool.fromEnvironment('FINDIPRO_WORKFLOWS');
}
